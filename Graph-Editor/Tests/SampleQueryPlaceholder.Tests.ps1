$sourcePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Pages\MainEditor\MainEditorContainer.xaml.cs'
$source = Get-Content -Path $sourcePath -Raw
$start = $source.IndexOf('        private string ResolveSampleQueryPlaceholder(string OriginalSampleQyeryString)')
$end = $source.IndexOf('        private static string SignInUserDomainName', $start)
if ($start -lt 0 -or $end -lt 0) { throw 'Could not locate sample query placeholder implementation.' }
$implementation = $source.Substring($start, $end - $start)
$prefix = @'
using System;
using System.Collections.Generic;
public class EditorAccessToken
{
    public static EditorAccessToken Instance = new EditorAccessToken();
    public AuthResult AuthenticationResult = null;
}
public class AuthResult { public Account Account; }
public class Account { public HomeAccountId HomeAccountId; }
public class HomeAccountId { public string ObjectId; }
public class SampleQueryPlaceholderTestAdapter
{
    private static string SignInUserDomainName => "contoso.com";
    public string Resolve(string input, DateTime now) => ResolveSampleQueryPlaceholder(input, now);
    public Dictionary<string, string> ResolveHeaders(Dictionary<string, string> headers, DateTime now) => ResolveSampleQueryPlaceholder(headers, now);
'@
Add-Type -TypeDefinition ($prefix + "`n" + $implementation + "`n}")

Describe 'Sample query placeholder resolution' {
    It 'resolves linked work plan placeholders across leap day and year end' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${Date0DayLater}|${DayOfWeek0DayLater}|${DateTime0DayLater9}|${DateTime0DayLater18}|${DateTime1DayLater0}|${DateTime1DayLater235959}'
        $cases = @(
            @{ Now = [datetime]'2024-02-29T23:59:59'; Expected = '2024-02-29|thursday|2024-02-29T09:00:00|2024-02-29T18:00:00|2024-03-01T00:00:00|2024-03-01T23:59:59' },
            @{ Now = [datetime]'2025-12-31T23:59:59'; Expected = '2025-12-31|wednesday|2025-12-31T09:00:00|2025-12-31T18:00:00|2026-01-01T00:00:00|2026-01-01T23:59:59' }
        )
        foreach ($case in $cases) {
            $resolver.Resolve($tokens, $case.Now) | Should Be $case.Expected
        }
    }

    It 'uses the supplied reference time for other dates and Thanksgiving' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${Date7DayAgo}|${DateTime0DayLater0}|${DateTime7DayLater19}|${DateTimeNextThanksGiving9}|${DateTimeNextThanksGiving3DayLater21}|${SampleInternalUser1Name}'
        $resolver.Resolve($tokens, [datetime]'2025-12-31T23:59:59') |
            Should Be '2025-12-24|2025-12-31T00:00:00|2026-01-07T19:00:00|2026-11-26T09:00:00|2026-11-29T21:00:00|Adele Vance'
    }

    It 'applies the same reference date to separate URL, header and body resolutions' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $now = [datetime]'2025-12-31T23:59:59'
        $headers = [System.Collections.Generic.Dictionary[string,string]]::new()
        $headers.Add('Date', '${Date0DayLater}')
        $resolver.Resolve('/${Date0DayLater}', $now) | Should Be '/2025-12-31'
        $resolver.ResolveHeaders($headers, $now)['Date'] | Should Be '2025-12-31'
        $resolver.Resolve('${DayOfWeek0DayLater} ${DateTime1DayLater0}', $now) | Should Be 'wednesday 2026-01-01T00:00:00'
    }

    It 'resolves a 30-minute booking across leap day and year end' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${DateTime1DayLater12}|${DateTime1DayLater1230}'
        $resolver.Resolve($tokens, [datetime]'2024-02-28T23:59:59') |
            Should Be '2024-02-29T12:00:00|2024-02-29T12:30:00'
        $resolver.Resolve($tokens, [datetime]'2025-12-31T23:59:59') |
            Should Be '2026-01-01T12:00:00|2026-01-01T12:30:00'
    }

    It 'resolves the confirmed meeting windows from a single reference date' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${DateTime7DayLater18}|${DateTime7DayLater19}|${DateTime1DayLater12}|${DateTime1DayLater14}|${DateTime1DayLater9}|${DateTime3DayLater17}'
        $resolver.Resolve($tokens, [datetime]'2025-12-31T23:59:59') |
            Should Be '2026-01-07T18:00:00|2026-01-07T19:00:00|2026-01-01T12:00:00|2026-01-01T14:00:00|2026-01-01T09:00:00|2026-01-03T17:00:00'
    }
}
