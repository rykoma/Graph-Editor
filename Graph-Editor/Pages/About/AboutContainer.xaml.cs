using Microsoft.Identity.Client;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading.Tasks;
using System.Xml.Linq;
using Windows.Foundation;
using Windows.Foundation.Collections;
using Windows.Storage;
using WASDK = Microsoft.WindowsAppSDK;

// To learn more about WinUI, the WinUI project structure,
// and more about our project templates, see: http://aka.ms/winui-project-info.

namespace Graph_Editor.Pages.About
{
    /// <summary>
    /// An empty page that can be used on its own or navigated to within a Frame.
    /// </summary>
    public sealed partial class AboutContainer : Page
    {
        private static bool _isLicenseDialogOpen;

        public AboutContainer()
        {
            this.InitializeComponent();
            LoadVersionInfo();
        }

        private async void License_Click(object sender, RoutedEventArgs e)
        {
            if (_isLicenseDialogOpen || XamlRoot == null)
            {
                return;
            }

            var (title, fileName) = sender switch
            {
                HyperlinkButton button when button == Button_WinUIEditLicense => ("WinUIEdit 0.0.5-prerelease", "WinUIEdit.txt"),
                HyperlinkButton button when button == Button_SizersLicense => ("CommunityToolkit.WinUI.Controls.Sizers 8.2.251219", "CommunityToolkit.WinUI.Controls.Sizers.txt"),
                HyperlinkButton button when button == Button_MsalLicense => ("Microsoft.Identity.Client 4.92.0", "Microsoft.Identity.Client.txt"),
                HyperlinkButton button when button == Button_NewtonsoftJsonLicense => ("Newtonsoft.Json 13.0.4", "Newtonsoft.Json.txt"),
                _ => throw new ArgumentException("Unknown license button.", nameof(sender))
            };

            var xamlRoot = XamlRoot;
            _isLicenseDialogOpen = true;
            try
            {
                string text;
                try
                {
                    var file = await StorageFile.GetFileFromApplicationUriAsync(new Uri($"ms-appx:///Licenses/{fileName}"));
                    text = await FileIO.ReadTextAsync(file);
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or COMException)
                {
                    GraphEditorApplication.UpdateStatusBarMainStatus(string.Format(
                        GraphEditorApplication.GetResourceString("Resources", "Message_LicenseReadFailed"), title, ex.Message));
                    return;
                }

                if (XamlRoot != xamlRoot)
                {
                    return;
                }

                // Do not open a second dialog, including while another popup is active.
                if (VisualTreeHelper.GetOpenPopupsForXamlRoot(xamlRoot).Any())
                {
                    GraphEditorApplication.UpdateStatusBarMainStatus(
                        GraphEditorApplication.GetResourceString("Resources", "Message_LicenseDialogBlocked"));
                    return;
                }

                var dialog = new ContentDialog
                {
                    XamlRoot = xamlRoot,
                    Title = title,
                    CloseButtonText = GraphEditorApplication.DialogCloseButtonText,
                    Content = new ScrollViewer
                    {
                        MaxHeight = 400,
                        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                        Content = new TextBlock
                        {
                            Text = text,
                            TextWrapping = TextWrapping.Wrap,
                            IsTextSelectionEnabled = true
                        }
                    }
                };
                await dialog.ShowAsync();
            }
            finally
            {
                _isLicenseDialogOpen = false;
            }
        }

        private void LoadVersionInfo()
        {
            string buildType = "Release";

#if DEBUG
            buildType = "Debug";
#endif

            var appVersion = Windows.ApplicationModel.Package.Current.Id.Version;
            TextBlock_Version.Text = "Version " + appVersion.Major + "." + appVersion.Minor + "." + appVersion.Build + " (" + buildType + " Build)";

            var msalVersion = typeof(PublicClientApplication).Assembly.GetName().Version.ToString();
            TextBlock_MsalVersion.Text = $"MSAL Version: {msalVersion}";

            var windowsAppSdkVersion = string.Format("{0}.{1}", WASDK.Release.Major, WASDK.Release.Minor);
            TextBlock_WindowsAppSdkVersion.Text = $"Windows App SDK Version: {windowsAppSdkVersion}";
        }
    }
}
