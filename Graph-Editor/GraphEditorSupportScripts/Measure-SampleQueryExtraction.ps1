[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ReportPath,
    [ValidateRange(1, 100000)]
    [int]$MaxPages = 100,
    [int]$Seed = 741,
    [string]$Revision
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$yammerDateExamples = @{
    'api-reference/v1.0/api/reportroot-getyammergroupsactivitydetail.md' = @{
        Example = 'Get Yammer groups activity detail by date'
        Prefix = 'reports/getYammerGroupsActivityDetail('
    }
    'api-reference/v1.0/api/reportroot-getyammerdeviceusageuserdetail.md' = @{
        Example = 'Get Yammer device usage details by user for a specific date'
        Prefix = 'reports/getYammerDeviceUsageUserDetail('
    }
    'api-reference/v1.0/api/reportroot-getyammeractivityuserdetail.md' = @{
        Example = 'Get Yammer activity user detail by date'
        Prefix = 'reports/getYammerActivityUserDetail('
    }
}

function Get-RepositoryFile {
    param([string]$Path, [string]$Revision)

    $result = & gh api "repos/microsoftgraph/microsoft-graph-docs/contents/${Path}?ref=$Revision" `
        -H 'Accept: application/vnd.github.raw+json'
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to fetch repository file: $Path"
    }
    return ($result -join "`n")
}

function Get-TocPages {
    param([string]$Revision)

    $cache = @{}
    $pages = [System.Collections.Generic.List[object]]::new()

    function Visit-TocItems {
        param([object[]]$Items, [string[]]$Parent)

        foreach ($item in $Items) {
            $path = @($Parent) + @([string]$item.name)
            $href = if ($item.Contains('href')) { [string]$item.href } else { '' }
            if ($href -match '\.yml$') {
                $tocPath = 'api-reference/v1.0/' + ($href -replace '^(\.\./)+', '')
                if (-not $cache.ContainsKey($tocPath)) {
                    $cache[$tocPath] = Get-RepositoryFile -Path $tocPath -Revision $Revision | ConvertFrom-Yaml
                }
                Visit-TocItems -Items @($cache[$tocPath].items) -Parent $path
            }
            else {
                if ($item.Contains('items') -and $item.items) {
                    Visit-TocItems -Items @($item.items) -Parent $path
                }
                if ($href -match '^(\.\./)+api/.*\.md$') {
                    $pages.Add([pscustomobject]@{
                        Path = $path
                        Source = 'api-reference/v1.0/' + ($href -replace '^(\.\./)+', '')
                    })
                }
            }
        }
    }

    $toc = Get-RepositoryFile -Path 'api-reference/v1.0/toc.yml' -Revision $Revision | ConvertFrom-Yaml
    $root = @($toc.items | Where-Object { $_.name -eq 'API v1.0 reference' })
    if ($root.Count -ne 1) { throw 'Expected exactly one API v1.0 reference TOC root.' }
    Visit-TocItems -Items @($root[0].items) -Parent @('v1.0')
    return $pages.ToArray()
}

function Get-QueryIndex {
    param($Root)

    $index = @{}
    function Visit-QueryNode {
        param($Node, [string[]]$Parent)
        $path = @($Parent) + @([string]$Node.Name)
        $key = $path -join "`0"
        if (-not $index.ContainsKey($key)) { $index[$key] = [System.Collections.Generic.List[object]]::new() }
        $index[$key].Add($Node)
        foreach ($child in $Node.Children) { Visit-QueryNode -Node $child -Parent $path }
    }
    Visit-QueryNode -Node $Root -Parent @()
    return $index
}

function Get-RequestExamples {
    param([string]$Markdown)

    $sections = [regex]::Matches($Markdown, '(?im)^##[ \t]+Examples?[ \t]*\r?$')
    if ($sections.Count -eq 0) {
        return [pscustomobject]@{ Status = 'missing_examples_section'; Examples = @() }
    }
    for ($i = 0; $i -lt $sections.Count - 1; $i++) {
        $start = $sections[$i].Index + $sections[$i].Length
        $between = $Markdown.Substring($start, $sections[$i + 1].Index - $start)
        if (-not [string]::IsNullOrWhiteSpace($between)) {
            return [pscustomobject]@{ Status = 'multiple_examples_sections'; Examples = @() }
        }
    }
    $section = $sections[$sections.Count - 1]

    $text = $Markdown.Substring($section.Index + $section.Length)
    $sectionLineOffset = [regex]::Matches($Markdown.Substring(0, $section.Index + $section.Length), "`n").Count
    $groups = [System.Collections.Generic.List[object]]::new()
    $current = $null
    $lines = $text -split "`r?`n"
    $inFence = $false
    $language = ''
    $body = [System.Collections.Generic.List[string]]::new()
    $inResponse = $false
    $inRequest = $false
    $suppressedHeadingLevel = 0
    $exampleHeadingLevel = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*```(.*)$') {
            if (-not $inFence) {
                $inFence = $true
                $language = $Matches[1].Trim()
                $body.Clear()
            }
            else {
                $inFence = $false
                if (-not $inResponse -and ($language -in @('http', 'msgraph-interactive') -or ($language -eq '' -and $inRequest)) -and
                    $body.Count -gt 0 -and $body[0] -match '^(GET|POST|PUT|PATCH|DELETE)\s+\S+') {
                    if ($null -eq $current) {
                        $current = [pscustomobject]@{ Name = 'Example'; Blocks = [System.Collections.Generic.List[object]]::new() }
                        $groups.Add($current)
                    }
                    $current.Blocks.Add([pscustomobject]@{ Lines = $body.ToArray(); Line = $sectionLineOffset + $i + 1 - $body.Count })
                }
            }
            continue
        }
        if ($inFence) { $body.Add($line); continue }
        if ($line -match '^##\s+\S') { break }
        if ($line -match '^(#{3,})\s+(.+?)\s*$') {
            $level = $Matches[1].Length
            $title = $Matches[2]
            if ($title -match '^(Response|Notification)(?:\s+.*)?$') {
                $inResponse = $true
                $inRequest = $false
                $suppressedHeadingLevel = $level
                continue
            }
            if ($title -match '^Request(?:\s+(\d+))?$') {
                $inResponse = $false
                $inRequest = $true
                if ($Matches[1]) {
                    $current = [pscustomobject]@{ Name = "Request $($Matches[1])"; Blocks = [System.Collections.Generic.List[object]]::new() }
                    $groups.Add($current)
                    $exampleHeadingLevel = $level
                }
                continue
            }
            $numberedExample = $title -match '^Example\s+\d+:\s*(.+)$'
            if ($numberedExample) { $title = $Matches[1].Trim() }
            elseif (($inResponse -and $level -gt $suppressedHeadingLevel) -or
                ($null -ne $current -and $exampleHeadingLevel -gt 0 -and $level -gt $exampleHeadingLevel)) {
                continue
            }
            $current = [pscustomobject]@{ Name = $title; Blocks = [System.Collections.Generic.List[object]]::new() }
            $groups.Add($current)
            $exampleHeadingLevel = $level
            $inResponse = $false
            $inRequest = $false
        }
    }
    if ($inFence) { return [pscustomobject]@{ Status = 'unterminated_fence'; Examples = @() } }
    return [pscustomobject]@{ Status = 'ok'; Examples = $groups.ToArray() }
}

function ConvertFrom-HttpExample {
    param([string[]]$Lines, [string]$Source, [string]$Example)

    if ($Lines[0] -notmatch '^(GET|POST|PUT|PATCH|DELETE)\s+(.+?)\s*$' -or
        $Lines[0] -match '\s+HTTP/\d(?:\.\d)?\s*$') {
        return [pscustomobject]@{ Status = 'unsupported_request_line' }
    }
    $method = $Matches[1]
    $url = $Matches[2]
    if ($url.StartsWith('/')) { $url = 'https://graph.microsoft.com/v1.0' + $url }
    if (-not $url.StartsWith('https://graph.microsoft.com/v1.0/')) {
        return [pscustomobject]@{ Status = 'unsupported_url' }
    }
    $headers = @{}
    $jsonContentType = $false
    $binaryContentType = $false
    $i = 1
    $bodyStartsImmediately = $false
    $inferredBodyBoundary = $false
    if ($i -lt $Lines.Count -and -not $Lines[$i].Trim()) {
        while ($i -lt $Lines.Count -and -not $Lines[$i].Trim()) { $i++ }
        $bodyStartsImmediately = $i -lt $Lines.Count -and $Lines[$i] -notmatch '^[A-Za-z0-9!#$%&''*+.^_`|~-]+:'
    }
    while (-not $bodyStartsImmediately -and $i -lt $Lines.Count -and $Lines[$i].Trim()) {
        if ($Lines[$i] -notmatch '^([A-Za-z0-9!#$%&''*+.^_`|~-]+):\s*(.*)$') {
            if ($Lines[$i].TrimStart().StartsWith('{') -or $Lines[$i].TrimStart().StartsWith('[')) {
                $bodyStartsImmediately = $true
                $inferredBodyBoundary = $true
                break
            }
            return [pscustomobject]@{ Status = 'unsupported_header' }
        }
        $name = $Matches[1].Trim()
        $value = $Matches[2].Trim()
        if ($name -ieq 'content-type') {
            $jsonContentType = $value -imatch '^application/json(?:\s*;|$)'
            $binaryContentType = $value -imatch '^(?:image/|audio/|video/|application/(?:octet-stream|zip|pdf)(?:\s*;|$))'
        }
        if (($name -ieq 'content-type' -and $value -ieq 'application/json') -or
            $name -ieq 'content-length' -or ($name -ieq 'authorization' -and $value -imatch '^bearer ')) {
            $i++
            continue
        }
        if ($headers.ContainsKey($name)) { return [pscustomobject]@{ Status = 'duplicate_header' } }
        $headers[$name] = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($value)
        $i++
    }
    if (-not $bodyStartsImmediately -and $i -lt $Lines.Count) { $i++ }
    $requestBody = if ($i -lt $Lines.Count) { ($Lines[$i..($Lines.Count - 1)] -join "`n") } else { '' }
    if ($requestBody -match '^\s*<(?:Image|binary|file)[^>]*>\s*$') {
        return [pscustomobject]@{ Status = 'binary_body_needs_review' }
    }
    $normalizedUrl = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url)
    $warnings = [System.Collections.Generic.List[string]]::new()
    $dateRangeExamples = @{
        'api-reference/v1.0/api/user-reminderview.md' = @('Example', 'me/reminderView(')
        'api-reference/v1.0/api/event-list-instances.md' = @('Example', 'me/events/')
        'api-reference/v1.0/api/calendar-list-calendarview.md' = @('Example', 'me/calendar/calendarView?')
        'api-reference/v1.0/api/user-list-calendarview.md' = @('Example', 'me/calendarView?')
        'api-reference/v1.0/api/group-list-calendarview.md' = @('Example', 'groups/02bd9fd6-8f93-4758-87c3-1fb73740a315/calendarView?')
        'api-reference/v1.0/api/workhoursandlocationssetting-occurrencesview.md' = @('Example', 'me/settings/workHoursAndLocations/occurrencesView(')
        'api-reference/v1.0/api/reportroot-getyammergroupsactivitydetail.md' = @('getYammerGroupsActivityDetail by date', 'reports/getYammerGroupsActivityDetail(')
        'api-reference/v1.0/api/signin-list.md' = @('List all sign-ins during a specific time period', 'auditLogs/signIns?')
        'api-reference/v1.0/api/reportsroot-list-speakerassignmentsubmissions.md' = @('Get a list of the speaker assignment submissions for a specific date using $filter', 'education/reports/speakerAssignmentSubmissions?')
        'api-reference/v1.0/api/reportsroot-list-reflectcheckinresponses.md' = @('Get a list of the Reflect check-in responses for a specific date using $filter', 'education/reports/reflectCheckInResponses?')
        'api-reference/v1.0/api/identitygovernance-subjectprocessingresult-summary.md' = @('Example', 'identityGovernance/lifecycleWorkflows/workflows/')
        'api-reference/v1.0/api/itemactivitystat-getactivitybyinterval.md' = @('Example', 'drives/{drive-id}/items/{item-id}/getActivitiesByInterval(')
        'api-reference/v1.0/api/reports-getuserarchivedprintjobs.md' = @('Example', 'reports/getUserArchivedPrintJobs(')
        'api-reference/v1.0/api/reports-getgrouparchivedprintjobs.md' = @('Example', 'reports/getGroupArchivedPrintJobs(')
        'api-reference/v1.0/api/reports-getprinterarchivedprintjobs.md' = @('Example', 'reports/getPrinterArchivedPrintJobs(')
    }
    $dateRangePrefix = if ($Source -cin $dateRangeExamples.Keys -and $Example -ceq $dateRangeExamples[$Source][0]) {
        $dateRangeExamples[$Source][1]
    } elseif ($Source -cin $yammerDateExamples.Keys -and $Example -ceq $yammerDateExamples[$Source].Example) {
        $yammerDateExamples[$Source].Prefix
    } else { '' }
    if ($dateRangePrefix) {
        $candidateUrl = ''
        $headersMatch = if ($Source -ceq 'api-reference/v1.0/api/group-list-calendarview.md') {
            $headers.Count -eq 1 -and $headers.ContainsKey('Prefer') -and $headers['Prefer'] -ceq 'outlook.body-content-type="text"'
        } else { $headers.Count -eq 0 }
        if ([Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange($method, $url, [ref]$candidateUrl) -and
            $url.StartsWith('https://graph.microsoft.com/v1.0/' + $dateRangePrefix, [StringComparison]::Ordinal) -and
            [string]::IsNullOrWhiteSpace($requestBody) -and $headersMatch) {
            $normalizedUrl = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($candidateUrl)
        }
        else {
            $warnings.Add('date_range_example_changed_needs_review')
        }
    }
    $expirationExamples = @{
        'Create a message and extension in the same call' = 'me/messages'
        'Create an extension in the specified message' = 'me/messages/AAMkAGE1M2IyNGNmLTI5MTktNDUyZi1iOTVl===/extensions'
        'Create an extension in the specified group event' = 'groups/f5480dfd-7d77-4d0b-ba2e-3391953cc74a/events/AAMkADVl17IsAAA=/extensions'
        'Create an extension in a new group post' = 'groups/37df2ff0-0de0-4c33-8aee-75289364aef6/threads/AAQkADJizZJpEWwqDHsEpV_KA==/posts/AAMkADJiUg96QZUkA-ICwMubAAC1heiSAAA=/reply'
        'Create an extension in a new group post using POST operation' = 'groups/37df2ff0-0de0-4c33-8aee-75289364aef6/conversations'
    }
    $isExtensionExpiration = $Source -ceq 'api-reference/v1.0/api/opentypeextension-post-opentypeextension.md' -and $Example -cin $expirationExamples.Keys
    $isSubscriptionExpiration = $Source -ceq 'api-reference/v1.0/api/subscription-update.md' -and $Example -ceq 'Example'
    $meetingExamples = @{
        'api-reference/v1.0/api/event-tentativelyaccept.md' = 'Example'
        'api-reference/v1.0/api/event-post-attachments.md' = 'Item attachment'
        'api-reference/v1.0/api/message-post-attachments.md' = 'Item attachment'
        'api-reference/v1.0/api/post-post-attachments.md' = 'Include an item attachment'
        'api-reference/v1.0/api/group-post-events.md' = 'Example'
        'api-reference/v1.0/api/user-findmeetingtimes.md' = 'Example'
        'api-reference/v1.0/api/bookingbusiness-post-appointments.md' = 'Example'
    }
    if ($isExtensionExpiration -or $isSubscriptionExpiration) {
        $normalizedBody = ''
        $expectedUrl = if ($isExtensionExpiration) { 'https://graph.microsoft.com/v1.0/' + $expirationExamples[$Example] } else { 'https://graph.microsoft.com/v1.0/subscriptions/{id}' }
        if ($url -cne $expectedUrl -or $headers.Count -ne 0 -or -not [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeExpirationBody($method, $url, $requestBody, [ref]$normalizedBody)) {
            $warnings.Add('expiration_example_changed_needs_review')
            $normalizedBody = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($requestBody)
        }
    }
    elseif ($Source -cin $meetingExamples.Keys -and $Example -ceq $meetingExamples[$Source]) {
        $normalizedBody = ''
        if (-not [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeMeetingBody($method, $url, $requestBody, [ref]$normalizedBody)) {
            $warnings.Add('meeting_example_changed_needs_review')
            $normalizedBody = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($requestBody)
        }
    }
    elseif (($Source -ceq 'api-reference/v1.0/api/multivaluelegacyextendedproperty-post-multivalueextendedproperties.md' -and
        $Example -ceq 'Create multi-value extended property for event') -or
        ($Source -ceq 'api-reference/v1.0/api/singlevaluelegacyextendedproperty-post-singlevalueextendedproperties.md' -and
        $Example -ceq 'Create a new event and a single-value extended property')) {
        $normalizedBody = ''
        if (-not [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeThanksgivingBody($method, $url, $requestBody, [ref]$normalizedBody)) {
            $warnings.Add('thanksgiving_example_changed_needs_review')
            $normalizedBody = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($requestBody)
        }
    }
    elseif ($Example -ceq 'Example' -and $Source -cin @(
        'api-reference/v1.0/api/workhoursandlocationssetting-post-occurrences.md',
        'api-reference/v1.0/api/workhoursandlocationssetting-post-recurrences.md',
        'api-reference/v1.0/api/workplanrecurrence-update.md')) {
        $normalizedBody = ''
        if (-not [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeWorkPlanBody($method, $url, $requestBody, [ref]$normalizedBody)) {
            $warnings.Add('work_plan_example_changed_needs_review')
            $normalizedBody = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($requestBody)
        }
    }
    else {
        $normalizedBody = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText(
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUserCreationBody($method, $url, $requestBody))
    }
    $originalParts = ($url -split '\?', 2)[0] -split '/'
    $normalizedParts = ($normalizedUrl -split '\?', 2)[0] -split '/'
    if ($originalParts.Count -eq $normalizedParts.Count) {
        for ($part = 0; $part -lt $originalParts.Count; $part++) {
            if ($normalizedParts[$part] -ceq '{id}' -and
                $originalParts[$part] -notmatch '^\{[^{}]+\}$' -and
                $originalParts[$part] -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') {
                $warnings.Add('literal_path_segment_replaced')
                break
            }
        }
    }
    if ($normalizedUrl -match '(?<!\d)\d{4}-\d{2}-\d{2}(?!\d)' -or $normalizedBody -match '(?<!\d)\d{4}-\d{2}-\d{2}(?!\d)') {
        $warnings.Add('literal_date_needs_review')
    }
    $guidPattern = '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b'
    if ($normalizedUrl -match $guidPattern) { $warnings.Add('literal_guid_in_url_needs_review') }
    if ($normalizedBody -match $guidPattern) { $warnings.Add('literal_guid_in_body_needs_review') }
    if ($normalizedUrl -match '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' -or
        $normalizedBody -match '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}') {
        $warnings.Add('literal_email_needs_review')
    }
    if ($method -eq 'GET' -and -not [string]::IsNullOrWhiteSpace($requestBody)) {
        $warnings.Add('get_with_body_needs_review')
    }
    if ($inferredBodyBoundary) { $warnings.Add('missing_header_body_separator') }
    if ($binaryContentType) { $warnings.Add('binary_content_type_needs_review') }
    if (($jsonContentType -or $requestBody.TrimStart().StartsWith('{') -or $requestBody.TrimStart().StartsWith('[')) -and
        -not [string]::IsNullOrWhiteSpace($requestBody)) {
        try {
            $jsonDocument = [System.Text.Json.JsonDocument]::Parse($requestBody)
            $jsonDocument.Dispose()
        }
        catch [System.Text.Json.JsonException] {
            $warnings.Add('invalid_json_needs_review')
        }
    }
    return [pscustomobject]@{
        Status = 'ok'
        Method = $method
        OriginalUrl = $url
        Url = $normalizedUrl
        Headers = $headers
        Body = $normalizedBody
        Warnings = $warnings.ToArray()
    }
}

function Compare-Request {
    param($Expected, $Actual)

    $differences = [System.Collections.Generic.List[string]]::new()
    foreach ($field in @('Method', 'Url', 'Body')) {
        $expectedValue = [string]$Expected.$field
        $actualValue = [string]$Actual.$field
        if ($field -eq 'Body') {
            $expectedValue = $expectedValue.Replace("`r`n", "`n")
            $actualValue = $actualValue.Replace("`r`n", "`n")
        }
        if ($expectedValue -cne $actualValue) { $differences.Add($field) }
    }
    $expectedHeaders = @{}
    if ($Expected.Headers) {
        foreach ($property in $Expected.Headers.PSObject.Properties) {
            $expectedHeaders[$property.Name] = [string]$property.Value
        }
    }
    if ($expectedHeaders.Count -ne $Actual.Headers.Count) { $differences.Add('Headers') }
    else {
        foreach ($key in $expectedHeaders.Keys) {
            if (-not $Actual.Headers.ContainsKey($key) -or $expectedHeaders[$key] -cne $Actual.Headers[$key]) {
                $differences.Add('Headers')
                break
            }
        }
    }
    return ,$differences.ToArray()
}

function Invoke-Measurement {
    param([string]$ReportPath, [int]$MaxPages, [int]$Seed, [string]$Revision)

    $scriptHash = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'Measure-SampleQueryExtraction.ps1') -Algorithm SHA256).Hash
    $normalizerPath = Join-Path $PSScriptRoot '..\Logic\SampleQueryNormalizer.cs'
    $normalizerHash = (Get-FileHash -LiteralPath $normalizerPath -Algorithm SHA256).Hash
    $reportFullPath = [System.IO.Path]::GetFullPath($ReportPath)
    $repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..')).TrimEnd('\', '/')
    if ($reportFullPath.Equals($repoRoot, [StringComparison]::OrdinalIgnoreCase) -or
        $reportFullPath.StartsWith($repoRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The report may contain private reference content and must be saved outside the repository.'
    }
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'GitHub CLI (gh) is required.' }
    if (-not (Get-Module -ListAvailable powershell-yaml)) { throw 'The powershell-yaml module is required.' }
    Import-Module powershell-yaml
    $normalizerPreloaded = $null -ne ('Graph_Editor.Logic.SampleQueryNormalizer' -as [type])
    if (-not $normalizerPreloaded) {
        Add-Type -Path $normalizerPath
    }
    if (-not $Revision) {
        $Revision = (& gh api 'repos/microsoftgraph/microsoft-graph-docs/commits/main' --jq '.sha')
        if ($LASTEXITCODE -ne 0 -or $Revision -notmatch '^[0-9a-f]{40}$') { throw 'Could not resolve the reference revision.' }
    }
    if ($Revision -notmatch '^[0-9a-fA-F]{40}$') { throw 'Revision must be a full commit SHA.' }
    $builtInPath = Join-Path $PSScriptRoot '..\Data\SampleQuery\BuiltInSampleQuery.json'
    $root = Get-Content -LiteralPath $builtInPath -Raw | ConvertFrom-Json
    $index = Get-QueryIndex $root
    $pages = @(Get-TocPages $Revision)
    $sourcesByPath = @{}
    foreach ($page in $pages) {
        $key = $page.Path -join "`0"
        if (-not $sourcesByPath.ContainsKey($key)) { $sourcesByPath[$key] = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal) }
        [void]$sourcesByPath[$key].Add($page.Source)
    }
    $eligible = @($pages | Where-Object { $index.ContainsKey(($_.Path -join "`0")) })
    $random = [Random]::new($Seed)
    $selected = @($eligible | Sort-Object { $random.Next() } | Select-Object -First $MaxPages)
    $cache = @{}
    $results = [System.Collections.Generic.List[object]]::new()
    $pageNumber = 0
    foreach ($page in $selected) {
        $pageNumber++
        Write-Progress -Activity 'Comparing reference examples' -Status "$pageNumber / $($selected.Count)" -PercentComplete (100 * $pageNumber / $selected.Count)
        $key = $page.Path -join "`0"
        $nodes = $index[$key]
        if ($nodes.Count -ne 1 -or $sourcesByPath[$key].Count -ne 1) {
            $results.Add([pscustomobject]@{ Path = $page.Path; Source = $page.Source; Status = 'ambiguous_toc_path' })
            continue
        }
        if (-not $cache.ContainsKey($page.Source)) {
            $cache[$page.Source] = Get-RequestExamples (Get-RepositoryFile -Path $page.Source -Revision $Revision)
        }
        $parsed = $cache[$page.Source]
        if ($parsed.Status -ne 'ok' -or $parsed.Examples.Count -eq 0) {
            $status = if ($parsed.Status -ne 'ok') { $parsed.Status } else { 'no_request_examples' }
            $results.Add([pscustomobject]@{ Path = $page.Path; Source = $page.Source; Status = $status })
            continue
        }
        $node = $nodes[0]
        $used = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($example in $parsed.Examples) {
            $isYammerDate = $page.Source -cin $yammerDateExamples.Keys -and
                $example.Name -ceq $yammerDateExamples[$page.Source].Example
            $candidates = @(if ($node.Type -eq 1 -and $parsed.Examples.Count -eq 1) { $node }
                else { $node.Children | Where-Object { $_.Type -eq 1 -and $_.Name -ceq $example.Name } })
            $result = [ordered]@{ Path = $page.Path; Source = $page.Source; Example = $example.Name; Status = '' }
            if ($example.Blocks.Count -ne 1) { $result.Status = 'request_block_count_' + $example.Blocks.Count }
            elseif ($candidates.Count -ne 1) {
                $result.Status = 'matching_query_count_' + $candidates.Count
                if ($isYammerDate -and $candidates.Count -eq 0) {
                    $result.SourceLine = $example.Blocks[0].Line
                    $result.Candidate = ConvertFrom-HttpExample $example.Blocks[0].Lines $page.Source $example.Name
                }
            }
            elseif (-not $used.Add([string]$candidates[0].Id)) { $result.Status = 'duplicate_query_match' }
            else {
                $result.QueryId = $candidates[0].Id
                $result.SourceLine = $example.Blocks[0].Line
                $actual = ConvertFrom-HttpExample $example.Blocks[0].Lines $page.Source $example.Name
                if ($actual.Status -ne 'ok') { $result.Status = $actual.Status }
                elseif (($actual.Warnings -contains 'binary_content_type_needs_review') -or
                    ($candidates[0].PSObject.Properties['BinaryBodyRequired'] -and $candidates[0].BinaryBodyRequired)) {
                    $result.Status = 'binary_body_needs_review'
                    $result.Candidate = $actual
                }
                elseif (-not $candidates[0].Method -or -not $candidates[0].Url) {
                    $result.Status = 'existing_query_unimplemented'
                    $result.Candidate = $actual
                }
                else {
                    $differences = Compare-Request $candidates[0] $actual
                    $result.Status = if ($differences.Count -gt 0) { 'different' }
                        elseif ($actual.Warnings.Count -gt 0) { 'match_needs_review' }
                        else { 'match' }
                    $result.Differences = $differences
                    $result.Candidate = $actual
                }
            }
            $results.Add([pscustomobject]$result)
        }
        $existing = if ($node.Type -eq 1) { @($node) } else { @($node.Children | Where-Object { $_.Type -eq 1 }) }
        foreach ($query in $existing) {
            if (-not $used.Contains([string]$query.Id)) {
                $results.Add([pscustomobject]@{ Path = $page.Path; Source = $page.Source; Example = $query.Name; QueryId = $query.Id; Status = 'existing_query_unmatched' })
            }
        }
    }
    Write-Progress -Activity 'Comparing reference examples' -Completed
    $report = [ordered]@{
        SchemaVersion = 2
        Revision = $Revision
        BuiltInSha256 = (Get-FileHash -LiteralPath $builtInPath -Algorithm SHA256).Hash
        ExtractorSha256 = $scriptHash
        NormalizerSha256 = $normalizerHash
        NormalizerTypePreloaded = $normalizerPreloaded
        Seed = $Seed
        TocPagePlacements = $pages.Count
        EligiblePagePlacements = $eligible.Count
        SelectedPagePlacements = $selected.Count
        UniqueSourceFilesFetched = $cache.Count
        Results = $results.ToArray()
    }
    $report | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $reportFullPath -Encoding utf8
    $results | Group-Object Status | Sort-Object Name | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Count }
    Write-Host "Report saved to $reportFullPath"
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Measurement -ReportPath $ReportPath -MaxPages $MaxPages -Seed $Seed -Revision $Revision
}
