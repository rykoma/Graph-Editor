using Graph_Editor.Data.SavedApp;
using Graph_Editor.Logic;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Windows.Foundation;

namespace Graph_Editor.Controls
{
    internal static class SavedAppDialogs
    {
        public static string Text(string key) => GraphEditorApplication.GetResourceString("SavedApps", key);

        public static ListViewItem ListItem(SavedAppSummary app)
        {
            string expiry = app.SecretExpiry is DateOnly date
                ? $"\n{Text("Expiry")}: {date:d}" +
                  (date < DateOnly.FromDateTime(DateTime.Today) ? $" — {Text("Expired")}" : "")
                : "";
            return new ListViewItem
            {
                Tag = app,
                Content = new TextBlock
                {
                    Text = $"{app.DisplayName}\n{app.Tenant}\n{app.ApplicationId}{expiry}",
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 4, 0, 4)
                },
                HorizontalContentAlignment = HorizontalAlignment.Stretch
            };
        }

        public static SavedAppSummary SelectedApp(ListView list) =>
            (list.SelectedItem as ListViewItem)?.Tag as SavedAppSummary;

        public static async Task<ContentDialogResult> ShowAsync(FrameworkElement owner, ContentDialog dialog)
        {
            dialog.XamlRoot = owner.XamlRoot;
            dialog.RequestedTheme = owner.ActualTheme;
            TypedEventHandler<FrameworkElement, object> themeChanged =
                (_, _) => dialog.RequestedTheme = owner.ActualTheme;
            owner.ActualThemeChanged += themeChanged;
            try
            {
                return await dialog.ShowAsync();
            }
            finally
            {
                owner.ActualThemeChanged -= themeChanged;
            }
        }

        public static async Task<bool> EditAsync(FrameworkElement owner, SavedApp existing = null,
            AppCredentials imported = null)
        {
            var credentials = existing?.Credentials ?? imported ?? new AppCredentials();
            var name = new TextBox { Header = Text("DisplayName"), MaxLength = 200, Text = existing?.DisplayName ?? "" };
            var tenant = new TextBox { Header = Text("Tenant"), MaxLength = 255, Text = credentials.Tenant };
            var applicationId = new TextBox { Header = Text("ApplicationId"), MaxLength = 68, Text = credentials.ApplicationId };
            var secret = new PasswordBox
            {
                Header = Text("Secret"), MaxLength = 4096, Password = credentials.ClientSecret,
                PasswordRevealMode = PasswordRevealMode.Peek
            };
            var notes = new TextBox
            {
                Header = Text("Notes"), MaxLength = 10000, Text = existing?.Notes ?? "",
                AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MinHeight = 90, MaxHeight = 160
            };
            var expiry = new CalendarDatePicker { Header = Text("Expiry"), PlaceholderText = Text("Optional") };
            if (existing?.SecretExpiry is DateOnly date)
            {
                expiry.Date = new DateTimeOffset(date.ToDateTime(TimeOnly.MinValue));
            }
            var clearExpiry = new Button { Content = Text("ClearExpiry") };
            clearExpiry.Click += (_, _) => expiry.Date = null;
            var expiryNotice = new TextBlock { Text = Text("ExpiryNotice"), TextWrapping = TextWrapping.Wrap };
            var error = new InfoBar { Severity = InfoBarSeverity.Error, IsOpen = false };
            var fields = new StackPanel { Spacing = 12, Margin = new Thickness(0, 0, 24, 0) };
            fields.Children.Add(error);
            fields.Children.Add(name);
            fields.Children.Add(tenant);
            fields.Children.Add(applicationId);
            fields.Children.Add(secret);
            fields.Children.Add(notes);
            fields.Children.Add(expiry);
            fields.Children.Add(clearExpiry);
            fields.Children.Add(expiryNotice);
            var dialog = new ContentDialog
            {
                Title = Text(existing == null ? "Add" : "Edit"),
                Content = new ScrollViewer
                {
                    Content = fields, MaxHeight = 440,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
                },
                PrimaryButtonText = Text("Save"), CloseButtonText = Text("Cancel"),
                DefaultButton = ContentDialogButton.Primary
            };
            bool saved = false;
            dialog.PrimaryButtonClick += async (_, args) =>
            {
                var deferral = args.GetDeferral();
                dialog.IsPrimaryButtonEnabled = false;
                dialog.IsSecondaryButtonEnabled = false;
                try
                {
                    var app = new SavedApp
                    {
                        Id = existing?.Id ?? Guid.NewGuid(),
                        DisplayName = name.Text.Trim(),
                        Credentials = new AppCredentials
                        {
                            Tenant = tenant.Text.Trim(),
                            ApplicationId = applicationId.Text.Trim(),
                            ClientSecret = secret.Password
                        },
                        Notes = notes.Text,
                        SecretExpiry = expiry.Date is DateTimeOffset selectedDate
                            ? DateOnly.FromDateTime(selectedDate.Date) : null
                    };
                    await SavedAppStore.Default.SaveAppAsync(app, existing == null);
                    saved = true;
                }
                catch (SavedAppException ex)
                {
                    args.Cancel = true;
                    error.Message = Text(ex.ResourceKey);
                    error.IsOpen = true;
                }
                finally
                {
                    dialog.IsPrimaryButtonEnabled = true;
                    deferral.Complete();
                }
            };
            try
            {
                await ShowAsync(owner, dialog);
                return saved;
            }
            finally
            {
                secret.Password = "";
            }
        }

        public static async Task<AppCredentials> SelectAsync(FrameworkElement owner)
        {
            List<SavedAppSummary> apps = await SavedAppStore.Default.GetSummariesAsync();
            var list = new ListView { SelectionMode = ListViewSelectionMode.Single, MaxHeight = 360 };
            foreach (var app in apps)
            {
                list.Items.Add(ListItem(app));
            }
            var error = new InfoBar { Severity = InfoBarSeverity.Error };
            var content = new StackPanel { Spacing = 12 };
            content.Children.Add(new TextBlock
            {
                Text = Text(apps.Count == 0 ? "LoadEmpty" : "LoadNotice"),
                TextWrapping = TextWrapping.Wrap
            });
            content.Children.Add(error);
            content.Children.Add(list);
            var dialog = new ContentDialog
            {
                Title = Text("Load"),
                Content = content, PrimaryButtonText = apps.Count == 0 ? "" : Text("Load"),
                CloseButtonText = Text(apps.Count == 0 ? "Close" : "Cancel"), IsPrimaryButtonEnabled = false
            };
            list.SelectionChanged += (_, _) => dialog.IsPrimaryButtonEnabled = SelectedApp(list) != null;
            AppCredentials selected = null;
            dialog.PrimaryButtonClick += async (_, args) =>
            {
                var deferral = args.GetDeferral();
                dialog.IsPrimaryButtonEnabled = false;
                try
                {
                    var app = await SavedAppStore.Default.GetAppAsync(SelectedApp(list).Id);
                    selected = app.Credentials;
                }
                catch (SavedAppException ex)
                {
                    args.Cancel = true;
                    error.Message = Text(ex.ResourceKey);
                    error.IsOpen = true;
                }
                finally
                {
                    dialog.IsPrimaryButtonEnabled = SelectedApp(list) != null;
                    deferral.Complete();
                }
            };
            await ShowAsync(owner, dialog);
            return selected;
        }
    }
}
