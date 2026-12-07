using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Foundation;
using Windows.Foundation.Collections;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.Identity.Client;
using System.Threading.Tasks;
using Windows.ApplicationModel.DataTransfer;
using static System.Net.Mime.MediaTypeNames;
using Graph_Editor.Controls;
using Graph_Editor.Data.SavedApp;
using Graph_Editor.Logic;

// To learn more about WinUI, the WinUI project structure,
// and more about our project templates, see: http://aka.ms/winui-project-info.

namespace Graph_Editor.Pages.AccessTokenWizard
{
    /// <summary>
    /// An empty page that can be used on its own or navigated to within a Frame.
    /// </summary>
    public sealed partial class AccessTokenWizardClientSecretPage : Page
    {
        private int navigationVersion;
        private Task restoreTask = Task.CompletedTask;
        public AccessTokenWizardClientSecretPage()
        {
            this.InitializeComponent();
            Button_LoadSavedApp.Content = SavedAppDialogs.Text("Load");
        }

        protected override void OnNavigatedTo(NavigationEventArgs e)
        {
            base.OnNavigatedTo(e);
            int version = ++navigationVersion;
            restoreTask = RestorePreviousAsync(version);
        }

        private async Task RestorePreviousAsync(int version)
        {
            IsEnabled = false;
            Button_LoadSavedApp.IsEnabled = false;
            try
            {
                var credentials = await SavedAppStore.Default.GetLastUsedAsync()
                    ?? GraphEditorApplication.ReadLegacyAppCredentials();
                if (credentials != null && version == navigationVersion)
                {
                    ApplyCredentials(credentials);
                }
            }
            catch (SavedAppException ex)
            {
                if (version == navigationVersion)
                {
                    ShowSavedAppError(ex);
                }
            }
            finally
            {
                if (version == navigationVersion)
                {
                    IsEnabled = true;
                    Button_LoadSavedApp.IsEnabled = true;
                }
            }
        }

        private void ApplyCredentials(AppCredentials credentials)
        {
            TextBox_TenantName.Text = credentials.Tenant;
            TextBox_ApplicationId.Text = credentials.ApplicationId;
            PasswordBox_ClientSecret.Password = credentials.ClientSecret;
        }

        private void ShowSavedAppError(SavedAppException ex)
        {
            InforBar_AuthStatus.Message = SavedAppDialogs.Text(ex.ResourceKey);
            InforBar_AuthStatus.Severity = InfoBarSeverity.Error;
            InforBar_AuthStatus.IsOpen = true;
        }

        private async void Button_LoadSavedApp_Click(object sender, RoutedEventArgs e)
        {
            Button_LoadSavedApp.IsEnabled = false;
            try
            {
                var credentials = await SavedAppDialogs.SelectAsync(this);
                if (credentials != null)
                {
                    ApplyCredentials(credentials);
                    InforBar_AuthStatus.IsOpen = false;
                }
            }
            catch (SavedAppException ex)
            {
                ShowSavedAppError(ex);
            }
            finally
            {
                Button_LoadSavedApp.IsEnabled = true;
            }
        }

        protected override void OnNavigatedFrom(NavigationEventArgs e)
        {
            base.OnNavigatedFrom(e);
            navigationVersion++;

            // Do not save app information at this time. Save it when the app has successfully acquired the access token.
            PasswordBox_ClientSecret.Password = "";
        }

        public async Task<AuthenticationResult> AcquireAccessTokenAsync()
        {
            // Acquire the access token using MSAL.

            await restoreTask;
            AuthenticationResult result = null;
            var credentials = new AppCredentials
            {
                Tenant = TextBox_TenantName.Text.Trim(),
                ApplicationId = TextBox_ApplicationId.Text.Trim(),
                ClientSecret = PasswordBox_ClientSecret.Password
            };

            try
            {
                SavedAppStore.ValidateCredentials(credentials);
                var app = ConfidentialClientApplicationBuilder
                    .Create(credentials.ApplicationId)
                    .WithTenantId(credentials.Tenant)
                    .WithClientSecret(credentials.ClientSecret)
                    .Build();
                result = await app.AcquireTokenForClient(new string[] { "https://graph.microsoft.com/.default" })
                    .ExecuteAsync();
            }
            catch (SavedAppException ex)
            {
                ShowSavedAppError(ex);
            }
            catch (MsalClientException ex)
            {
                if (ex.ErrorCode == "authentication_canceled")
                {
                    // Inform the user that the authentication was canceled using InforBar.
                    InforBar_AuthStatus.Message = GraphEditorApplication.GetResourceString("Pages.AccessTokenWizard.AccessTokenWizardClientSecretPage", "Message_AuthenticationCanceled");
                    InforBar_AuthStatus.Severity = InfoBarSeverity.Warning;
                    InforBar_AuthStatus.IsOpen = true;
                }
                else
                {
                    // Handle other MSAL client exceptions
                    InforBar_AuthStatus.Message = GraphEditorApplication.GetResourceString("Pages.AccessTokenWizard.AccessTokenWizardClientSecretPage", "Message_UnexpectedMsalException");
                    InforBar_AuthStatus.Severity = InfoBarSeverity.Error;
                    InforBar_AuthStatus.IsOpen = true;
                }
            }
            catch (Exception)
            {
                // Handle non-MSAL exceptions
                InforBar_AuthStatus.Message = GraphEditorApplication.GetResourceString("Pages.AccessTokenWizard.AccessTokenWizardClientSecretPage", "Message_UnexpectedMsalException");
                InforBar_AuthStatus.Severity = InfoBarSeverity.Error;
                InforBar_AuthStatus.IsOpen = true;
            }

            if (result != null)
            {
                await SaveLastUsedAsync(credentials);
            }
            return result;
        }

        private async Task SaveLastUsedAsync(AppCredentials credentials)
        {
            bool committed = false;
            while (true)
            {
                try
                {
                    if (!committed)
                    {
                        await SavedAppStore.Default.SaveLastUsedAsync(credentials);
                        committed = true;
                    }
                    GraphEditorApplication.RemoveLegacyAppCredentials();
                    return;
                }
                catch (SavedAppException ex)
                {
                    var dialog = new ContentDialog
                    {
                        Title = SavedAppDialogs.Text("TokenAcquired"),
                        Content = SavedAppDialogs.Text(ex.ResourceKey),
                        PrimaryButtonText = SavedAppDialogs.Text("Retry"),
                        CloseButtonText = SavedAppDialogs.Text("Continue"),
                        DefaultButton = ContentDialogButton.Close
                    };
                    if (await SavedAppDialogs.ShowAsync(this, dialog) != ContentDialogResult.Primary)
                    {
                        return;
                    }
                }
            }
        }

        private void MenuFlyoutItem_Copy_Click(object sender, RoutedEventArgs e)
        {
            var message = InforBar_AuthStatus.Message;
            if (!string.IsNullOrEmpty(message))
            {
                var dataPackage = new DataPackage();
                dataPackage.SetText(message);
                Clipboard.SetContent(dataPackage);
            }
        }
    }
}
