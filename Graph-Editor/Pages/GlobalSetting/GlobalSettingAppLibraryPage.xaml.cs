using Graph_Editor.Controls;
using Graph_Editor.Logic;
using Graph_Editor.Data.SavedApp;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using System;
using System.Threading.Tasks;

namespace Graph_Editor.Pages.GlobalSetting
{
    public sealed partial class GlobalSettingAppLibraryPage : Page
    {
        private bool ready;
        private bool busy;

        public GlobalSettingAppLibraryPage()
        {
            InitializeComponent();
            TextBlock_Description.Text = SavedAppDialogs.Text("Description");
            TextBlock_Empty.Text = SavedAppDialogs.Text("Empty");
            TextBlock_EmptyTitle.Text = SavedAppDialogs.Text("EmptyTitle");
            TextBlock_ListTitle.Text = SavedAppDialogs.Text("ListTitle");
            TextBlock_StorageNotice.Text = SavedAppDialogs.Text("StorageNotice");
            Panel_Empty.Visibility = Visibility.Collapsed;
            Button_Add.Content = SavedAppDialogs.Text("Add");
            Button_Import.Content = SavedAppDialogs.Text("Import");
            Button_Reload.Content = SavedAppDialogs.Text("Reload");
            UpdateButtons();
        }

        private async void Page_Loaded(object sender, RoutedEventArgs e) => await ReloadAsync();
        private async void Button_Reload_Click(object sender, RoutedEventArgs e) => await ReloadAsync();

        private void UpdateButtons()
        {
            Button_Add.IsEnabled = ready && !busy && ListView_Apps.Items.Count < SavedAppStore.MaxApps;
            Button_Import.IsEnabled = Button_Add.IsEnabled;
            Button_Reload.IsEnabled = !busy;
            ListView_Apps.IsEnabled = ready && !busy;
        }

        private void ShowError(SavedAppException ex)
        {
            InfoBar_Status.Message = SavedAppDialogs.Text(ex.ResourceKey);
            InfoBar_Status.IsOpen = true;
        }

        private async Task ReloadAsync()
        {
            if (busy)
            {
                return;
            }
            busy = true;
            ready = false;
            Panel_Empty.Visibility = Visibility.Collapsed;
            UpdateButtons();
            try
            {
                var apps = await SavedAppStore.Default.GetSummariesAsync();
                ListView_Apps.Items.Clear();
                foreach (var app in apps)
                {
                    ListView_Apps.Items.Add(CreateAppCard(app));
                }
                TextBlock_Count.Text = string.Format(SavedAppDialogs.Text("Count"), apps.Count, SavedAppStore.MaxApps);
                Panel_Empty.Visibility = apps.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                InfoBar_Status.IsOpen = false;
                ready = true;
            }
            catch (SavedAppException ex)
            {
                ShowError(ex);
            }
            finally
            {
                busy = false;
                UpdateButtons();
            }
        }

        private FrameworkElement CreateAppCard(SavedAppSummary app)
        {
            var details = new StackPanel { Spacing = 6 };
            details.Children.Add(new TextBlock
            {
                Text = app.DisplayName, FontSize = 18, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                TextWrapping = TextWrapping.Wrap
            });
            details.Children.Add(new TextBlock
            {
                Text = $"{SavedAppDialogs.Text("TenantLabel")}: {app.Tenant}\n" +
                       $"{SavedAppDialogs.Text("ApplicationIdLabel")}: {app.ApplicationId}",
                TextWrapping = TextWrapping.Wrap,
                Style = (Style)Resources["AppCardSecondaryTextStyle"]
            });
            if (app.SecretExpiry is DateOnly expiry)
            {
                bool expired = expiry < DateOnly.FromDateTime(DateTime.Today);
                details.Children.Add(new TextBlock
                {
                    Text = $"{SavedAppDialogs.Text("Expiry")}: {expiry:d}" +
                        (expired ? $" — {SavedAppDialogs.Text("Expired")}" : ""),
                    TextWrapping = TextWrapping.Wrap,
                    Style = (Style)Resources[expired ? "AppCardCautionTextStyle" : "AppCardSecondaryTextStyle"]
                });
            }
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 6, 0, 0) };
            var edit = new Button { Content = SavedAppDialogs.Text("Edit"), Tag = app };
            var delete = new Button { Content = SavedAppDialogs.Text("Delete"), Tag = app };
            edit.Click += Button_Edit_Click;
            delete.Click += Button_Delete_Click;
            actions.Children.Add(edit);
            actions.Children.Add(delete);
            details.Children.Add(actions);
            return new Border
            {
                Padding = new Thickness(16), CornerRadius = new CornerRadius(6),
                BorderThickness = new Thickness(1),
                Style = (Style)Resources["AppCardBorderStyle"],
                Child = details
            };
        }

        private async void Button_Add_Click(object sender, RoutedEventArgs e) => await EditAsync(null);
        private async void Button_Edit_Click(object sender, RoutedEventArgs e)
        {
            if (sender is Button { Tag: SavedAppSummary app })
            {
                await EditAsync(app.Id);
            }
        }

        private async Task EditAsync(Guid? id)
        {
            bool saved = false;
            busy = true;
            UpdateButtons();
            try
            {
                var existing = id.HasValue ? await SavedAppStore.Default.GetAppAsync(id.Value) : null;
                saved = await SavedAppDialogs.EditAsync(this, existing);
            }
            catch (SavedAppException ex)
            {
                ShowError(ex);
            }
            finally
            {
                busy = false;
                UpdateButtons();
            }
            if (saved)
            {
                await ReloadAsync();
            }
        }

        private async void Button_Import_Click(object sender, RoutedEventArgs e)
        {
            bool saved = false;
            busy = true;
            UpdateButtons();
            try
            {
                var credentials = await SavedAppStore.Default.GetLastUsedAsync()
                    ?? GraphEditorApplication.ReadLegacyAppCredentials();
                if (credentials == null)
                {
                    throw new SavedAppException("NoLastUsed");
                }
                saved = await SavedAppDialogs.EditAsync(this, imported: credentials);
            }
            catch (SavedAppException ex)
            {
                ShowError(ex);
            }
            finally
            {
                busy = false;
                UpdateButtons();
            }
            if (saved)
            {
                await ReloadAsync();
            }
        }

        private async void Button_Delete_Click(object sender, RoutedEventArgs e)
        {
            bool deleted = false;
            if (sender is not Button { Tag: SavedAppSummary selected })
            {
                return;
            }
            busy = true;
            UpdateButtons();
            try
            {
                var dialog = new ContentDialog
                {
                    Title = SavedAppDialogs.Text("Delete"),
                    Content = string.Format(SavedAppDialogs.Text("DeleteConfirm"), selected.DisplayName),
                    PrimaryButtonText = SavedAppDialogs.Text("Delete"),
                    CloseButtonText = SavedAppDialogs.Text("Cancel"),
                    DefaultButton = ContentDialogButton.Close
                };
                if (await SavedAppDialogs.ShowAsync(this, dialog) == ContentDialogResult.Primary)
                {
                    await SavedAppStore.Default.DeleteAppAsync(selected.Id);
                    deleted = true;
                }
            }
            catch (SavedAppException ex)
            {
                ShowError(ex);
            }
            finally
            {
                busy = false;
                UpdateButtons();
            }
            if (deleted)
            {
                await ReloadAsync();
            }
        }
    }
}
