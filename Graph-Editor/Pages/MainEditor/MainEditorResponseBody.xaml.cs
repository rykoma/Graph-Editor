using Graph_Editor.Controls;
using Graph_Editor.Data.ExecutionRecord;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading.Tasks;
using Windows.ApplicationModel.DataTransfer;
using Windows.ApplicationModel.Search;
using Windows.Storage.Pickers;
using Windows.System;
using Windows.UI.Core;
using WinUIEditor;

namespace Graph_Editor.Pages.MainEditor
{
    /// <summary>
    /// An empty page that can be used on its own or navigated to within a Frame.
    /// </summary>
    public sealed partial class MainEditorResponseBody : Page
    {
        public MainEditorResponseBody()
        {
            this.InitializeComponent();
        }

        private void Page_Loaded(object sender, RoutedEventArgs e)
        {
            CodeEditorControl_ResponseBody.Editor.EndAtLastLine = true;
            CodeEditorControl_ResponseBody.Editor.ReadOnly = true;
        }

        public CodeEditorControl TextResponseViewer => CodeEditorControl_ResponseBody;
        public Image ImageResponseViewerContent => Image_ResponseBody;
        public ScrollViewer ImageResponseViewer => ScrollViewer_ImageResponseBody;
        public ScrollViewer CsvResponseViewer => ScrollViewer_CsvResponseBody;
        public CsvViewer CsvResponseViewerContent => CsvViewer_CsvResponseBody;

        private void CodeEditorControl_ResponseBody_KeyDown(object sender, KeyRoutedEventArgs e)
        {
            if (e.Key == VirtualKey.F && (InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control) & CoreVirtualKeyStates.Down) == CoreVirtualKeyStates.Down)
            {
                // Ctrl + F
                ShowSearchPanel();
            }
            else if (e.Key == VirtualKey.F3)
            {
                // F3

                if (SearchPanel.Visibility == Visibility.Collapsed)
                {
                    // F3 key was pushed but SearchPanel is not visible
                    ShowSearchPanel();
                }
                else
                {
                    ExecuteSearchInResponse(IsShiftPressed());
                }
                e.Handled = true;
            }
        }

        private static bool IsShiftPressed()
        {
            return (InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Shift) & CoreVirtualKeyStates.Down) == CoreVirtualKeyStates.Down;
        }

        private void TextBox_Search_KeyDown(object sender, KeyRoutedEventArgs e)
        {
            if (e.Key == VirtualKey.Enter || e.Key == VirtualKey.F3)
            {
                ExecuteSearchInResponse(IsShiftPressed());
                e.Handled = true;
            }
        }

        private void Button_SearchPrevious_Click(object sender, RoutedEventArgs e)
        {
            ExecuteSearchInResponse(true);
        }

        private void Button_SearchNext_Click(object sender, RoutedEventArgs e)
        {
            ExecuteSearchInResponse(false);
        }

        private void Button_CloseSearchPanel_Click(object sender, RoutedEventArgs e)
        {
            CodeEditorControl_ResponseBody.Focus(FocusState.Programmatic);
            SearchPanel.Visibility = Visibility.Collapsed;
        }

        private void ShowSearchPanel()
        {
            SearchPanel.Visibility = Visibility.Visible;
            TextBox_Search.Focus(FocusState.Programmatic);
            TextBox_Search.SelectAll();
        }

        private void ExecuteSearchInResponse(bool searchPrevious)
        {
            string wordToFind = TextBox_Search.Text;

            var editor = CodeEditorControl_ResponseBody.Editor;
            string allCurrentText = editor.GetText(editor.TextLength);
            long selectionPosition = searchPrevious ? editor.SelectionStart : editor.SelectionEnd;
            int currentIndex = (int)editor.CountCodeUnits(0, selectionPosition);
            int foundIndex = ResponseSearch.Find(allCurrentText, wordToFind, currentIndex, searchPrevious, out bool wrapped);

            if (foundIndex < 0)
            {
                GraphEditorApplication.UpdateStatusBarMainStatus(GraphEditorApplication.GetResourceString("Pages.MainEditor.MainEditorResponseHeader", "Message_CouldNotFindText"));
                TextBox_Search.Focus(FocusState.Programmatic);
                return;
            }
            if (wrapped)
            {
                string message = searchPrevious ? "Message_StartOfResponseReached" : "Message_EndOfResponseReached";
                GraphEditorApplication.UpdateStatusBarMainStatus(GraphEditorApplication.GetResourceString("Pages.MainEditor.MainEditorResponseHeader", message));
            }
            else
            {
                GraphEditorApplication.UpdateStatusBarMainStatus(GraphEditorApplication.GetResourceString("Pages.MainEditor.MainEditorResponseHeader", "Message_PressF3ToSearchNext"));
            }

            long foundStart = editor.PositionRelativeCodeUnits(0, foundIndex);
            long foundEnd = editor.PositionRelativeCodeUnits(foundStart, wordToFind.Length);
            editor.SetSelection(foundEnd, foundStart);

            editor.ScrollCaret();
            TextBox_Search.Focus(FocusState.Programmatic);
        }

        public void HideAllViewer()
        {
            CodeEditorControl_ResponseBody.Visibility = Visibility.Collapsed;
            ScrollViewer_ImageResponseBody.Visibility = Visibility.Collapsed;
            ScrollViewer_CsvResponseBody.Visibility = Visibility.Collapsed;
        }

        private async void MenuFlyoutItem_Image_ResponseBody_SaveAs_Click(object sender, RoutedEventArgs e)
        {
            ResponseRecord responseRecord = (ResponseRecord)Image_ResponseBody.Tag;

            if (responseRecord == null || responseRecord.Base64EncodedBinaryBody == null)
            {
                GraphEditorApplication.UpdateStatusBarMainStatus(GraphEditorApplication.GetResourceString("Pages.MainEditor.MainEditorResponseBody", "Message_NoImageToSave"));
                return;
            }

            // Create a file picker
            FileSavePicker savePicker = new FileSavePicker();

            // Retrieve the window handle (HWND) of the main window.
            var window = (Application.Current as App)?.MainWindowAccessor;
            var hWnd = WinRT.Interop.WindowNative.GetWindowHandle(window);

            // Initialize the file picker with the window handle (HWND).
            WinRT.Interop.InitializeWithWindow.Initialize(savePicker, hWnd);

            // Set options
            savePicker.SuggestedStartLocation = Windows.Storage.Pickers.PickerLocationId.PicturesLibrary;

            // Set the file type choices
            string fileExtension = ".png"; // Default to PNG if ContentType is null or not recognized

            if (!string.IsNullOrEmpty(responseRecord.ContentType))
            {
                string contentType = responseRecord.ContentType.ToLowerInvariant();
                if (contentType.Contains("image/png"))
                {
                    fileExtension = ".png";
                    savePicker.FileTypeChoices.Add("PNG Image", new List<string> { fileExtension });
                }
                else if (contentType.Contains("image/jpeg"))
                {
                    fileExtension = ".jpg";
                    savePicker.FileTypeChoices.Add("JPEG Image", new List<string> { fileExtension });  
                }
                else if (contentType.Contains("image/gif"))
                {
                    fileExtension = ".gif";
                    savePicker.FileTypeChoices.Add("GIF Image", new List<string> { fileExtension });
                }
                else if (contentType.Contains("image/bmp"))
                {
                    fileExtension = ".bmp";
                    savePicker.FileTypeChoices.Add("BMP Image", new List<string> { fileExtension });
                }
                else
                {
                    // If the content type is not recognized, default to PNG
                    savePicker.FileTypeChoices.Add("PNG Image", new List<string> { fileExtension });
                }
            }
            else
            {
                // If ContentType is null or empty, default to PNG
                savePicker.FileTypeChoices.Add("PNG Image", new List<string> { fileExtension });
            }

            savePicker.SuggestedFileName = $"ResponseImage{fileExtension}";
            

            var saveFile = await savePicker.PickSaveFileAsync();
            if (null == saveFile)
            {
                return; // User cancelled the save operation                
            }

            byte[] imageBytes = Convert.FromBase64String(responseRecord.Base64EncodedBinaryBody);

            try
            {
                await Windows.Storage.FileIO.WriteBytesAsync(saveFile, imageBytes);
            }
            catch (Exception ex)
            {
                // Handle any exceptions that may occur during the save operation
                // Show ContentDialog as an error dialog
                var dialog = new ContentDialog
                {
                    Title = "Error",
                    Content = $"Failed to save the image: {ex.Message}",
                    CloseButtonText = "Ok"
                };

                await dialog.ShowAsync();
                
                return;
            }
            
            GraphEditorApplication.UpdateStatusBarMainStatus(GraphEditorApplication.GetResourceString("Pages.MainEditor.MainEditorResponseBody", "Message_ImageSavedSuccessfully"));
        }
    }
}
