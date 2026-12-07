$sourcePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Pages\MainEditor\ResponseSearch.cs'
$source = Get-Content -Path $sourcePath -Raw
$wrapper = @'
public static class ResponseSearchTestAdapter
{
    public static string Find(string text, string word, int currentIndex, bool previous)
    {
        bool wrapped;
        int index = Graph_Editor.Pages.MainEditor.ResponseSearch.Find(text, word, currentIndex, previous, out wrapped);
        return index + ":" + wrapped;
    }
}
'@
Add-Type -TypeDefinition ($source + "`n" + $wrapper)

Describe 'Response search' {
    It 'finds previous matches and wraps from the start' {
        [ResponseSearchTestAdapter]::Find('one two one', 'ONE', 8, $true) | Should Be '0:False'
        [ResponseSearchTestAdapter]::Find('one two one', 'one', 0, $true) | Should Be '8:True'
    }

    It 'continues to find next matches and wraps from the end' {
        [ResponseSearchTestAdapter]::Find('one two one', 'one', 3, $false) | Should Be '8:False'
        [ResponseSearchTestAdapter]::Find('one two one', 'one', 11, $false) | Should Be '0:True'
    }

    It 'finds adjacent and overlapping previous matches' {
        [ResponseSearchTestAdapter]::Find('abcabc', 'abc', 3, $true) | Should Be '0:False'
        [ResponseSearchTestAdapter]::Find('aaaa', 'aa', 2, $true) | Should Be '1:False'
    }

    It 'moves back and forward after changing direction' {
        [ResponseSearchTestAdapter]::Find('one two one', 'one', 8, $true) | Should Be '0:False'
        [ResponseSearchTestAdapter]::Find('one two one', 'one', 3, $false) | Should Be '8:False'
    }

    It 'handles a single match, missing text, and empty input' {
        [ResponseSearchTestAdapter]::Find('abc', 'abc', 0, $true) | Should Be '0:True'
        [ResponseSearchTestAdapter]::Find('a', 'long', 1, $true) | Should Be '-1:False'
        [ResponseSearchTestAdapter]::Find('', 'a', 0, $true) | Should Be '-1:False'
        [ResponseSearchTestAdapter]::Find('abc', '', 1, $true) | Should Be '1:False'
    }

    It 'uses UTF-16 positions for Unicode matches' {
        [ResponseSearchTestAdapter]::Find("日$([char]::ConvertFromUtf32(0x1F600))x日", '日', 4, $true) | Should Be '0:False'
        [ResponseSearchTestAdapter]::Find("日$([char]::ConvertFromUtf32(0x1F600))x日", '日', 1, $false) | Should Be '4:False'
    }

    It 'finds the nearest match at every position, including overlaps' {
        foreach ($text in @('', 'a', 'aaaa', 'abAbaba')) {
            foreach ($word in @('a', 'aa', 'aba', 'missing')) {
                $matches = @()
                for ($i = 0; $i + $word.Length -le $text.Length; $i++) {
                    if ([string]::Equals($text.Substring($i, $word.Length), $word, [StringComparison]::OrdinalIgnoreCase)) {
                        $matches += $i
                    }
                }
                for ($position = 0; $position -le $text.Length; $position++) {
                    foreach ($previous in @($true, $false)) {
                        $candidates = @($matches | Where-Object {
                            if ($previous) { $_ -lt $position } else { $_ -ge $position }
                        })
                        $wrapped = $candidates.Count -eq 0 -and $matches.Count -gt 0
                        if ($wrapped) { $candidates = $matches }
                        $index = if ($candidates.Count -eq 0) { -1 } elseif ($previous) { $candidates[-1] } else { $candidates[0] }
                        [ResponseSearchTestAdapter]::Find($text, $word, $position, $previous) | Should Be "${index}:${wrapped}"
                    }
                }
            }
        }
    }
}
