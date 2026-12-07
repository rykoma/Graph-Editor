using Graph_Editor.Data.SavedApp;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading.Tasks;
using Windows.Security.Cryptography;
using Windows.Security.Cryptography.DataProtection;
using Windows.Storage;

namespace Graph_Editor.Logic
{
    public sealed class SavedAppException : Exception
    {
        public string ResourceKey { get; }

        public SavedAppException(string resourceKey) : base(resourceKey)
        {
            ResourceKey = resourceKey;
        }
    }

    public sealed class SavedAppStore
    {
        public const int MaxApps = 100;
        private const int MaxFileBytes = 8 * 1024 * 1024;
        private readonly string directory;
        private string FilePath => Path.Combine(directory, "saved-apps.dat");
        private static readonly Lazy<SavedAppStore> defaultStore = new(() =>
            new SavedAppStore(ApplicationData.Current.LocalFolder.Path));
        public static SavedAppStore Default => defaultStore.Value;

        public SavedAppStore(string directory)
        {
            this.directory = directory;
        }

        public static void ValidateCredentials(AppCredentials credentials)
        {
            if (credentials == null || string.IsNullOrWhiteSpace(credentials.Tenant) ||
                credentials.Tenant.Length > 255 ||
                (!Guid.TryParse(credentials.Tenant, out _) &&
                 (credentials.Tenant.Contains('/') || credentials.Tenant.Contains(':') ||
                  Uri.CheckHostName(credentials.Tenant) != UriHostNameType.Dns ||
                  !credentials.Tenant.Contains('.'))))
            {
                throw new SavedAppException("InvalidTenant");
            }
            if (credentials.ApplicationId == null || credentials.ApplicationId.Length > 68 ||
                !Guid.TryParse(credentials.ApplicationId, out _))
            {
                throw new SavedAppException("InvalidApplicationId");
            }
            if (string.IsNullOrWhiteSpace(credentials.ClientSecret) || credentials.ClientSecret.Length > 4096)
            {
                throw new SavedAppException("InvalidSecret");
            }
        }

        public static void ValidateApp(SavedApp app)
        {
            if (app == null || app.Id == Guid.Empty || string.IsNullOrWhiteSpace(app.DisplayName) ||
                app.DisplayName.Length > 200)
            {
                throw new SavedAppException("InvalidName");
            }
            if (app.Notes == null || app.Notes.Length > 10000)
            {
                throw new SavedAppException("InvalidNotes");
            }
            ValidateCredentials(app.Credentials);
        }

        public Task<List<SavedAppSummary>> GetSummariesAsync() => WithLockAsync(async () =>
        {
            var document = await ReadAsync();
            return document.Apps.Select(app => new SavedAppSummary
            {
                Id = app.Id,
                DisplayName = app.DisplayName,
                Tenant = app.Credentials.Tenant,
                ApplicationId = app.Credentials.ApplicationId,
                SecretExpiry = app.SecretExpiry
            }).ToList();
        });

        public Task<SavedApp> GetAppAsync(Guid id) => WithLockAsync(async () =>
            (await ReadAsync()).Apps.Find(app => app.Id == id) ?? throw new SavedAppException("EntryMissing"));

        public Task<AppCredentials> GetLastUsedAsync() => WithLockAsync(async () => (await ReadAsync()).LastUsed);

        public Task SaveAppAsync(SavedApp app, bool isNew) => WithLockAsync(async () =>
        {
            ValidateApp(app);
            var document = await ReadAsync();
            int index = document.Apps.FindIndex(item => item.Id == app.Id);
            if (isNew)
            {
                if (index >= 0)
                {
                    throw new SavedAppException("EntryChanged");
                }
                if (document.Apps.Count >= MaxApps)
                {
                    throw new SavedAppException("LimitReached");
                }
                document.Apps.Add(app);
            }
            else
            {
                if (index < 0)
                {
                    throw new SavedAppException("EntryMissing");
                }
                document.Apps[index] = app;
            }
            await WriteAsync(document);
            return true;
        });

        public Task DeleteAppAsync(Guid id) => WithLockAsync(async () =>
        {
            var document = await ReadAsync();
            if (document.Apps.RemoveAll(app => app.Id == id) == 0)
            {
                throw new SavedAppException("EntryMissing");
            }
            await WriteAsync(document);
            return true;
        });

        public Task SaveLastUsedAsync(AppCredentials credentials) => WithLockAsync(async () =>
        {
            ValidateCredentials(credentials);
            var document = await ReadAsync();
            document.LastUsed = credentials;
            await WriteAsync(document);
            return true;
        });

        private async Task<T> WithLockAsync<T>(Func<Task<T>> action)
        {
            try
            {
                Directory.CreateDirectory(directory);
                using var fileLock = await AcquireLockAsync();
                return await action();
            }
            catch (SavedAppException)
            {
                throw;
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException ||
                                       ex is System.Runtime.InteropServices.COMException ||
                                       ex is CryptographicException || ex is ArgumentException)
            {
                throw new SavedAppException("StorageError");
            }
        }

        private async Task<FileStream> AcquireLockAsync()
        {
            for (int attempt = 0; attempt < 50; attempt++)
            {
                try
                {
                    return new FileStream(Path.Combine(directory, "saved-apps.lock"),
                        FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
                }
                catch (IOException ex) when ((ex.HResult & 0xffff) == 32 || (ex.HResult & 0xffff) == 33)
                {
                    await Task.Delay(100);
                }
            }
            throw new SavedAppException("StorageBusy");
        }

        private async Task<SavedAppDocument> ReadAsync()
        {
            byte[] encrypted;
            try
            {
                using var stream = new FileStream(FilePath, FileMode.Open, FileAccess.Read, FileShare.Read);
                if (stream.Length == 0 || stream.Length > MaxFileBytes)
                {
                    throw new SavedAppException("InvalidStorage");
                }
                encrypted = new byte[(int)stream.Length];
                await stream.ReadExactlyAsync(encrypted);
            }
            catch (FileNotFoundException)
            {
                return new SavedAppDocument();
            }

            var buffer = await new DataProtectionProvider().UnprotectAsync(
                CryptographicBuffer.CreateFromByteArray(encrypted));
            CryptographicBuffer.CopyToByteArray(buffer, out byte[] plaintext);
            try
            {
                var document = JsonSerializer.Deserialize(plaintext, SourceGenerationContext.Default.SavedAppDocument);
                if (document == null || document.Version != 1 || document.Apps == null ||
                    document.Apps.Count > MaxApps ||
                    document.Apps.Any(app => app == null) ||
                    document.Apps.Select(app => app.Id).Distinct().Count() != document.Apps.Count)
                {
                    throw new SavedAppException("InvalidStorage");
                }
                foreach (var app in document.Apps)
                {
                    ValidateApp(app);
                }
                if (document.LastUsed != null)
                {
                    ValidateCredentials(document.LastUsed);
                }
                return document;
            }
            catch (JsonException)
            {
                throw new SavedAppException("InvalidStorage");
            }
            catch (SavedAppException ex) when (ex.ResourceKey != "InvalidStorage")
            {
                throw new SavedAppException("InvalidStorage");
            }
            finally
            {
                CryptographicOperations.ZeroMemory(plaintext);
            }
        }

        private async Task WriteAsync(SavedAppDocument document)
        {
            byte[] plaintext = JsonSerializer.SerializeToUtf8Bytes(document,
                SourceGenerationContext.Default.SavedAppDocument);
            byte[] encrypted;
            try
            {
                var buffer = await new DataProtectionProvider("LOCAL=user").ProtectAsync(
                    CryptographicBuffer.CreateFromByteArray(plaintext));
                CryptographicBuffer.CopyToByteArray(buffer, out encrypted);
            }
            finally
            {
                CryptographicOperations.ZeroMemory(plaintext);
            }
            if (encrypted.Length > MaxFileBytes)
            {
                throw new SavedAppException("InvalidStorage");
            }
            string temporaryPath = Path.Combine(directory, $"saved-apps-{Guid.NewGuid():N}.tmp");
            try
            {
                using (var stream = new FileStream(temporaryPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    await stream.WriteAsync(encrypted);
                    stream.Flush(true);
                }
                if (File.Exists(FilePath))
                {
                    File.Replace(temporaryPath, FilePath, null);
                }
                else
                {
                    File.Move(temporaryPath, FilePath);
                }
            }
            finally
            {
                if (File.Exists(temporaryPath))
                {
                    File.Delete(temporaryPath);
                }
            }
        }
    }
}
