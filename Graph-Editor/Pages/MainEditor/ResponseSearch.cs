using System;

namespace Graph_Editor.Pages.MainEditor
{
    internal static class ResponseSearch
    {
        internal static int Find(string text, string word, int currentIndex, bool previous, out bool wrapped)
        {
            int foundIndex;
            if (previous && word.Length > 0)
            {
                // Include overlapping matches whose start precedes the selection.
                int lastCharacterIndex = (int)Math.Min(text.Length - 1L, (long)currentIndex + word.Length - 2);
                foundIndex = currentIndex > 0 && lastCharacterIndex >= 0
                    ? text.LastIndexOf(word, lastCharacterIndex, StringComparison.OrdinalIgnoreCase)
                    : -1;
            }
            else
            {
                foundIndex = text.IndexOf(word, currentIndex, StringComparison.OrdinalIgnoreCase);
            }

            wrapped = false;
            if (foundIndex < 0)
            {
                foundIndex = previous
                    ? text.LastIndexOf(word, StringComparison.OrdinalIgnoreCase)
                    : text.IndexOf(word, StringComparison.OrdinalIgnoreCase);
                wrapped = foundIndex >= 0;
            }

            return foundIndex;
        }
    }
}
