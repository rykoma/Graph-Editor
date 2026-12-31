$sourcePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Pages\MainEditor\MainEditorContainer.xaml.cs'
$source = Get-Content -Path $sourcePath -Raw
$start = $source.IndexOf('        private string ResolveSampleQueryPlaceholder(string OriginalSampleQyeryString)')
$end = $source.IndexOf('        private static string SignInUserDomainName', $start)
if ($start -lt 0 -or $end -lt 0) { throw 'Could not locate sample query placeholder implementation.' }
$implementation = $source.Substring($start, $end - $start)
$prefix = @'
using System;
using System.Collections.Generic;
using System.Linq;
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
    public string ResolveInZone(string input, DateTime now, TimeZoneInfo zone) => ResolveSampleQueryPlaceholder(input, now, zone);
    public Dictionary<string, string> ResolveHeaders(Dictionary<string, string> headers, DateTime now) => ResolveSampleQueryPlaceholder(headers, now);
    public static string LocalStart(DateTime now, int daysFromToday, TimeZoneInfo zone) => FormatLocalDayStartWithOffset(now, daysFromToday, zone);
    public static string TomorrowUtc(DateTime now, bool end, TimeZoneInfo zone) => ConvertTomorrowLocalDayBoundaryToUtc(now, end, zone);
    public static string UtcDay(DateTime now, int daysFromUtcToday, bool end, TimeZoneInfo zone) => FormatUtcDayBoundary(now, daysFromUtcToday, end, zone);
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

    It 'resolves viewing months and padded history dates across year and leap-day boundaries' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${DateTimeNextMonthStart}|${DateTimeFollowingMonthStart}|${LocalDate4DaysAgo}|${LocalDate1DayAgo}|${Date7DayAgo}'
        $resolver.Resolve($tokens, [datetime]'2025-12-31T23:59:59') |
            Should Be '2026-01-01T00:00:00|2026-02-01T00:00:00|2025-12-27|2025-12-30|2025-12-24'
        $resolver.Resolve($tokens, [datetime]'2024-03-02T00:00:00') |
            Should Be '2024-04-01T00:00:00|2024-05-01T00:00:00|2024-02-27|2024-03-01|2024-02-24'
    }

    It 'resolves local dates and month boundaries independently of the supplied time zone' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${DateTimeNextMonthStart}|${DateTimeFollowingMonthStart}|${LocalDate4DaysAgo}|${LocalDate1DayAgo}'
        $now = [datetime]'2025-12-31T23:59:59'
        $japan = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
        $pacific = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        $resolver.ResolveInZone($tokens, $now, $japan) | Should Be '2026-01-01T00:00:00|2026-02-01T00:00:00|2025-12-27|2025-12-30'
        $resolver.ResolveInZone($tokens, $now, $pacific) | Should Be '2026-01-01T00:00:00|2026-02-01T00:00:00|2025-12-27|2025-12-30'
    }

    It 'converts tomorrow local boundaries separately across spring and autumn DST changes' {
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2024-03-09T12:00:00', $false, $zone) | Should Be '2024-03-10T08:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2024-03-09T12:00:00', $true, $zone) | Should Be '2024-03-11T06:59:59Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2024-11-02T12:00:00', $false, $zone) | Should Be '2024-11-03T07:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2024-11-02T12:00:00', $true, $zone) | Should Be '2024-11-04T07:59:59Z'
        [SampleQueryPlaceholderTestAdapter]::LocalStart([datetime]'2024-03-09T12:00:00', 1, $zone) | Should Be '2024-03-10T00:00:00-08:00'
        [SampleQueryPlaceholderTestAdapter]::LocalStart([datetime]'2024-03-09T12:00:00', 7, $zone) | Should Be '2024-03-16T00:00:00-07:00'
        $japan = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2025-12-31T12:00:00', $false, $japan) | Should Be '2025-12-31T15:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2025-12-31T12:00:00', $true, $japan) | Should Be '2026-01-01T14:59:59Z'
        $halfHour = [TimeZoneInfo]::CreateCustomTimeZone('MinusHalfHour', [timespan]::FromMinutes(-30), 'MinusHalfHour', 'MinusHalfHour')
        [SampleQueryPlaceholderTestAdapter]::LocalStart([datetime]'2025-12-31T12:00:00', 1, $halfHour) | Should Be '2026-01-01T00:00:00-00:30'
    }

    It 'uses the first valid time when local midnight is skipped' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Egypt Standard Time')
        $now = [datetime]'2026-04-23T12:00:00'
        $calendar = 'https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=${DateTimeTomorrowStartWithLocalOffset}&endDateTime=${DateTime2DaysLaterStartWithLocalOffset}'
        $occurrences = "https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/occurrencesView(startDateTime='`${DateTimeTomorrowLocalDayStartUtc}',endDateTime='`${DateTimeTomorrowLocalDayEndUtc}')"
        $resolver.ResolveInZone($calendar, $now, $zone) |
            Should Be 'https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=2026-04-24T01:00:00+03:00&endDateTime=2026-04-25T00:00:00+03:00'
        $resolver.ResolveInZone($occurrences, $now, $zone) |
            Should Be "https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/occurrencesView(startDateTime='2026-04-23T22:00:00Z',endDateTime='2026-04-24T20:59:59Z')"
        $resolver.ResolveInZone('${DateTime7DaysLaterStartWithLocalOffset}', [datetime]'2026-04-17T12:00:00', $zone) |
            Should Be '2026-04-24T01:00:00+03:00'
    }

    It 'uses the earliest instant when local midnight occurs twice' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Cuba Standard Time')
        $now = [datetime]'2026-10-31T12:00:00'
        $calendar = 'https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=${DateTimeTomorrowStartWithLocalOffset}&endDateTime=${DateTime2DaysLaterStartWithLocalOffset}'
        $occurrences = "https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/occurrencesView(startDateTime='`${DateTimeTomorrowLocalDayStartUtc}',endDateTime='`${DateTimeTomorrowLocalDayEndUtc}')"
        $resolver.ResolveInZone($calendar, $now, $zone) |
            Should Be 'https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=2026-11-01T00:00:00-04:00&endDateTime=2026-11-02T00:00:00-05:00'
        $resolver.ResolveInZone($occurrences, $now, $zone) |
            Should Be "https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/occurrencesView(startDateTime='2026-11-01T04:00:00Z',endDateTime='2026-11-02T04:59:59Z')"
        $resolver.ResolveInZone('${DateTime7DaysLaterStartWithLocalOffset}', [datetime]'2026-10-25T12:00:00', $zone) |
            Should Be '2026-11-01T00:00:00-04:00'
    }

    It 'uses the latest instant when the last second of the day occurs twice' {
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('E. South America Standard Time')
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2018-02-16T12:00:00', $false, $zone) |
            Should Be '2018-02-17T02:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2018-02-16T12:00:00', $true, $zone) |
            Should Be '2018-02-18T02:59:59Z'
    }

    It 'uses the last valid second when the end of the local day is skipped' {
        $start = [TimeZoneInfo+TransitionTime]::CreateFixedDateRule([datetime]'0001-01-01T23:30:00', 3, 1)
        $end = [TimeZoneInfo+TransitionTime]::CreateFixedDateRule([datetime]'0001-01-01T23:30:00', 10, 1)
        $rule = [TimeZoneInfo+AdjustmentRule]::CreateAdjustmentRule(
            [datetime]'2026-01-01', [datetime]'2026-12-31', [timespan]::FromHours(1), $start, $end)
        $zone = [TimeZoneInfo]::CreateCustomTimeZone('EndOfDayGap', [timespan]::Zero, 'EndOfDayGap', 'Standard', 'Daylight', @($rule))
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2026-02-28T12:00:00', $false, $zone) |
            Should Be '2026-03-01T00:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::TomorrowUtc([datetime]'2026-02-28T12:00:00', $true, $zone) |
            Should Be '2026-03-01T23:29:59Z'
    }

    It 'uses the UTC date rather than the local date for history boundaries' {
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
        $now = [datetime]'2026-01-01T00:30:00'
        [SampleQueryPlaceholderTestAdapter]::UtcDay($now, -15, $false, $zone) | Should Be '2025-12-16T00:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::UtcDay($now, -2, $true, $zone) | Should Be '2025-12-29T23:59:59Z'
        [SampleQueryPlaceholderTestAdapter]::UtcDay($now, -2, $false, $zone) | Should Be '2025-12-29T00:00:00Z'
        [SampleQueryPlaceholderTestAdapter]::UtcDay($now, -1, $false, $zone) | Should Be '2025-12-30T00:00:00Z'
        $pacific = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        [SampleQueryPlaceholderTestAdapter]::UtcDay([datetime]'2025-12-31T20:30:00', -1, $false, $pacific) | Should Be '2025-12-31T00:00:00Z'
    }

    It 'leaves existing UTC placeholder semantics unchanged' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $resolver.Resolve('${DateTime1DayLater0Utc}|${DateTime1DayLater235959Utc}|${DateTime2DayAgo0Utc}', [datetime]'2026-01-01T00:30:00') |
            Should Be '2026-01-02T00:00:00Z|2026-01-02T23:59:59|2025-12-30T00:00:00Z'
        $resolver.Resolve('${DateTime8DayAgo0Utc}|${DateTime1DayAgo0Utc}', [datetime]'2026-01-01T00:30:00') |
            Should Be '2025-12-24T00:00:00Z|2025-12-31T00:00:00Z'
    }

    It 'resolves expiry and inclusive print history from the same UTC instant' {
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $tokens = '${DateTimeUtc7DaysAgo}|${DateTimeUtcNow}|${DateTimeUtc7DaysLater}|${DateTimeUtc50MinutesLater}'
        $japan = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
        $resolver.ResolveInZone($tokens, [datetime]'2026-01-01T00:30:15.9876543', $japan) |
            Should Be '2025-12-24T15:30:15Z|2025-12-31T15:30:15Z|2026-01-07T15:30:15Z|2025-12-31T16:20:15Z'
        $pacific = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        $resolver.ResolveInZone($tokens, [datetime]'2024-03-01T00:30:00', $pacific) |
            Should Be '2024-02-23T08:30:00Z|2024-03-01T08:30:00Z|2024-03-08T08:30:00Z|2024-03-01T09:20:00Z'
        $resolver.ResolveInZone('${DateTimeUtc50MinutesLater}', [datetime]::SpecifyKind([datetime]'2024-02-29T23:30:00', [DateTimeKind]::Utc), $japan) |
            Should Be '2024-03-01T00:20:00Z'
    }

    It 'resolves all built-in print ranges and subscription expiry at load time' {
        function Find-Node($node, $id) {
            if ($node.Id -eq $id) { return $node }
            foreach ($child in $node.Children) { Find-Node $child $id }
        }
        $root = Get-Content (Join-Path $PSScriptRoot '..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $now = [datetime]'2026-01-01T00:30:15'
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Tokyo Standard Time')
        foreach ($id in @('60914edf-1dda-5c2e-afaa-47bcb9a39416', 'dbaf8d65-d163-5081-8f7d-e1652cb4b54e', '5d08454b-d0b6-5c72-8e7c-75c6491ecef0')) {
            $url = $resolver.ResolveInZone((Find-Node $root $id).Url, $now, $zone)
            $url | Should Match 'startDateTime=2025-12-24T15:30:15Z,endDateTime=2025-12-31T15:30:15Z\)$'
        }
        $body = $resolver.ResolveInZone((Find-Node $root '4ec4f6dd-9ac9-5667-ae72-ce0f24508029').Body, $now, $zone)
        $body | Should Match '"expirationDateTime"\s*:\s*"2025-12-31T16:20:15Z"'
    }

    It 'resolves all built-in viewing URLs and bodies with one fixed clock and zone' {
        function Find-Node($node, $id) {
            if ($node.Id -eq $id) { return $node }
            foreach ($child in $node.Children) { Find-Node $child $id }
        }
        $root = Get-Content (Join-Path $PSScriptRoot '..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $resolver = [SampleQueryPlaceholderTestAdapter]::new()
        $now = [datetime]'2024-03-09T12:00:00'
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
        $cases = @(
            @{ Id='4018f074-0fe9-5905-846f-c6b5a8fdf42a'; Url="me/reminderView(startDateTime='2024-03-10T10:00:00',endDateTime='2024-03-12T17:00:00')" },
            @{ Id='d1819c37-ec28-55c2-8698-1852e1ceec57'; Url='me/events/{id}/instances?startDateTime=2024-04-01T00:00:00&endDateTime=2024-05-01T00:00:00&$select=subject,bodyPreview,seriesMasterId,type,recurrence,start,end' },
            @{ Id='4487aeee-e8b5-5782-b926-e9128eb6b75a'; Url='me/calendar/calendarView?startDateTime=2024-03-10T00:00:00-08:00&endDateTime=2024-03-16T00:00:00-07:00' },
            @{ Id='7ddb3407-490b-55e3-b1d7-86e386e213b3'; Url='me/calendarView?startDateTime=2024-03-10T00:00:00-08:00&endDateTime=2024-03-11T00:00:00-07:00' },
            @{ Id='227dbc77-ffa6-5fa4-9837-faacb9ba29dd'; Url="me/settings/workHoursAndLocations/occurrencesView(startDateTime='2024-03-10T08:00:00Z',endDateTime='2024-03-11T06:59:59Z')" },
            @{ Id='f5234e3c-5b35-5183-a313-a70e6d99faed'; Url='reports/getYammerGroupsActivityDetail(date=2024-03-02)' },
            @{ Id='86f62085-1aa6-5d0f-a82c-b10ea61a52cc'; Url='auditLogs/signIns?$filter=createdDateTime ge 2024-02-23T00:00:00Z and createdDateTime le 2024-03-07T23:59:59Z' },
            @{ Id='556b04fd-cda5-5229-a4e4-6bcf2783d8c4'; Url='education/reports/speakerAssignmentSubmissions?$filter=submissionDateTime gt 2024-03-07T00:00:00Z and submissionDateTime lt 2024-03-08T00:00:00Z' },
            @{ Id='b1074c7e-7998-5bf9-950a-d603f023e254'; Url='education/reports/reflectCheckInResponses?$filter=submitDateTime gt 2024-03-07T00:00:00Z and submitDateTime lt 2024-03-08T00:00:00Z' },
            @{ Id='5b29be6f-3d9a-5434-8fe5-b1063ca8562c'; Url="drives/{id}/items/{id}/getActivitiesByInterval(startDateTime='2024-03-05',endDateTime='2024-03-08',interval='day')" },
            @{ Id='07cee6bf-2591-5be8-9759-eb91de043506'; Url="drives/{id}/items/{id}/getActivitiesByInterval(startDateTime='2024-03-05',endDateTime='2024-03-08',interval='day')" }
        )
        foreach ($case in $cases) {
            $node = Find-Node $root $case.Id
            $resolver.ResolveInZone($node.Url, $now, $zone) | Should Be ('https://graph.microsoft.com/v1.0/' + $case.Url)
            $resolver.ResolveInZone($node.Body, $now, $zone) | Should Be ''
        }
    }
}
