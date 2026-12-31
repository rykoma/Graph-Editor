$scriptPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Measure-SampleQueryExtraction.ps1'
. $scriptPath -ReportPath 'unused.json'
if (-not ('Graph_Editor.Logic.SampleQueryNormalizer' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot '..\..\Logic\SampleQueryNormalizer.cs')
}

Describe 'Reference application, schema extension, synchronization, and user examples' {
    $base = 'https://graph.microsoft.com/v1.0/'
    $root = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
    $nodes = @((Get-QueryIndex $root).Values | ForEach-Object { $_ } | ForEach-Object { $_ })

    It 'normalizes reference URLs through both the UI and extraction paths to the built-in values' {
        $cases = @(
            @{ Id='4dff00b6-2ac1-52af-bc41-6a7f5fd0fcd0'; Source='application-get'; Method='GET'; Url="applications(appId='46e6adf4-a9cf-4b60-9390-0ba6fb00bf6b')?`$select=id,appId,displayName,requiredResourceAccess" },
            @{ Id='ba19cf5f-acda-5457-9cc9-0e5293d1a30d'; Source='schemaextension-get'; Method='GET'; Url='schemaExtensions/extcivhhslh_sbtest1' },
            @{ Id='91bf0542-f8de-5a71-80fd-def13c01bef7'; Source='schemaextension-update'; Method='PATCH'; Url='schemaExtensions/exto6x7sfft_courses' },
            @{ Id='7133b59b-a37c-5816-b6d1-1c50038bfb8e'; Source='synchronization-synchronizationtemplate-get'; Method='GET'; Url='servicePrincipals/{id}/synchronization/templates/Slack' }
        )
        foreach ($case in $cases) {
            $url = $base + $case.Url
            $node = @($nodes | Where-Object { $_.Id -eq $case.Id })[0]
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($case.Method, $url) | Should Be $node.Url
            $request = ConvertFrom-HttpExample @("$($case.Method) $url") ("api-reference/v1.0/api/$($case.Source).md") 'Example'
            $request.Url | Should Be $node.Url
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($node.Url) | Should Be $node.Url
        }
    }

    It 'leaves unrelated values, existing placeholders, and fixed API paths unchanged' {
        foreach ($path in @(
            "applications(appId='46e6adf4-a9cf-4b60-9390-0ba6fb00bf6c')",
            "applications(appId='46e6adf4-a9cf-4b60-9390-0ba6fb00bf6b')suffix",
            "applications(appId='{id}')",
            'schemaExtensions/{id}',
            'schemaExtensions/{schemaExtension-id}',
            'schemaExtensions/delta',
            'schemaExtensions/$count',
            'schemaExtensions/nameWithoutPrefix',
            'schemaExtensions/_missingPrefix',
            'schemaExtensions/missingSuffix_',
            'other/schemaExtensions/contoso_mySchema',
            'templates/multiTenantOrganizationPartnerConfiguration',
            'policies/crossTenantAccessPolicy/templates/multiTenantOrganizationPartnerConfiguration',
            'servicePrincipals/{id}/synchronization/templates/{id}',
            'servicePrincipals/{id}/synchronization/templates/{templateId}',
            'servicePrincipals/{id}/synchronization/templates/$count',
            'servicePrincipals/{id}/synchronization/templates/delta',
            'servicePrincipals/{id}/synchronization/templates',
            'other/{id}/synchronization/templates/Slack',
            'servicePrincipals/{id}/other/templates/Slack'
        )) {
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($base + $path) | Should Be ($base + $path)
        }
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($base + 'schemaExtensions/extcivhhslh_sbtest1?$select=id') |
            Should Be ($base + 'schemaExtensions/{id}?$select=id')
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($base + 'servicePrincipals/{id}/synchronization/templates/Slack/jobs') |
            Should Be ($base + 'servicePrincipals/{id}/synchronization/templates/{id}/jobs')
    }

    It 'normalizes synchronization template IDs only for application and service principal paths' {
        foreach ($resource in @('applications', 'servicePrincipals')) {
            foreach ($id in @('Slack', 'SlackExtra', 'Azure2Azure', 'custom-template_123', '12345678-1234-1234-1234-123456789abc')) {
                $url = $base + "$resource/{id}/synchronization/templates/$id"
                foreach ($suffix in @('', '?$select=id', '/schema')) {
                    $expected = $base + "$resource/{id}/synchronization/templates/{id}" + $suffix
                    [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url + $suffix) | Should Be $expected
                    (ConvertFrom-HttpExample @("GET $url$suffix")).Url | Should Be $expected
                }
            }
        }
        $url = $base + 'servicePrincipals/12345678-1234-1234-1234-123456789abc/synchronization/templates/Other'
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url) |
            Should Be ($base + 'servicePrincipals/{id}/synchronization/templates/{id}')
        $url = $base + 'servicePrincipals/{id}/synchronization/templates?$filter=id eq ''Slack'''
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url) | Should Be $url
    }

    It 'normalizes both documented schema extension ID formats without touching other URL segments' {
        foreach ($id in @('contoso_mySchema', 'graphlearn_courses', 'extkvbmkofy_mySchema', 'ext1234abcd_other_schema')) {
            $url = $base + "schemaExtensions/$id"
            foreach ($suffix in @('', '?$select=id', '/properties')) {
                $expected = $base + 'schemaExtensions/{id}' + $suffix
                [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url + $suffix) | Should Be $expected
                (ConvertFrom-HttpExample @("GET $url$suffix")).Url | Should Be $expected
            }
        }
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($base + 'schemaExtensions?$filter=id eq ''contoso_mySchema''') |
            Should Be ($base + 'schemaExtensions?$filter=id eq ''contoso_mySchema''')
    }

    It 'normalizes the reference nickname in both paths and matches the built-in user body' {
        $body = '{"accountEnabled":true,"displayName":"Adele Vance","mailNickname":"AdeleV","userPrincipalName":"AdeleV@contoso.com","passwordProfile":{"forceChangePasswordNextSignIn":true,"password":"xWwvJ]6NMw+bWH-d"}}'
        $url = $base + 'users'
        $node = @($nodes | Where-Object { $_.Id -eq '07ba1dd1-246d-5774-9461-c86344d50710' })[0]
        $normalized = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', $url, $body)
        $request = ConvertFrom-HttpExample @("POST $url", 'Content-Type: application/json', '', $body) 'api-reference/v1.0/api/user-post-users.md' 'Example'
        $request.Body | Should Be $normalized
        [System.Text.Json.Nodes.JsonNode]::DeepEquals([System.Text.Json.Nodes.JsonNode]::Parse($normalized), [System.Text.Json.Nodes.JsonNode]::Parse($node.Body)) | Should Be $true
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', $url, $normalized) | Should Be $normalized
    }

    It 'does not replace standalone, nested, malformed, or unrelated nicknames' {
        $url = $base + 'users'
        foreach ($case in @(
            @{ Method='PATCH'; Url=$url; Body='{"mailNickname":"AdeleV"}' },
            @{ Method='POST'; Url=($base + 'groups'); Body='{"mailNickname":"AdeleV"}' },
            @{ Method='POST'; Url=$url; Body='{"description":"AdeleV"}' },
            @{ Method='POST'; Url=$url; Body='{"nested":{"mailNickname":"AdeleV"}}' },
            @{ Method='POST'; Url=$url; Body='{"mailNickname":"AdeleV","nested":{"mailNickname":"AdeleV"}}' },
            @{ Method='POST'; Url=$url; Body='{"mailNickname":"AdeleV"' },
            @{ Method='POST'; Url=$url; Body='{"mailNickname":"Other"}' }
        )) {
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody($case.Method, $case.Url, $case.Body) | Should Be $case.Body
            $request = ConvertFrom-HttpExample @("$($case.Method) $($case.Url)", '', $case.Body)
            $request.Body | Should Be $case.Body
        }
    }
}

Describe 'Confirmed expiration and archived print examples' {
    $base = 'https://graph.microsoft.com/v1.0/'
    $extensionSource = 'api-reference/v1.0/api/opentypeextension-post-opentypeextension.md'
    $cases = @(
        @{ Name='Create a message and extension in the same call'; Url='me/messages'; Body='{"subject":"Annual review","body":{"contentType":"HTML","content":"You should be proud!"},"toRecipients":[{"emailAddress":{"address":"rufus@contoso.com"}}],"extensions":[{"@odata.type":"microsoft.graph.openTypeExtension","extensionName":"Com.Contoso.Referral","companyName":"Wingtip Toys","expirationDate":"2015-12-30T11:00:00.000Z","dealValue":10000}]}' },
        @{ Name='Create an extension in the specified message'; Url='me/messages/AAMkAGE1M2IyNGNmLTI5MTktNDUyZi1iOTVl===/extensions'; Body='{"@odata.type":"microsoft.graph.openTypeExtension","extensionName":"Com.Contoso.Referral","companyName":"Wingtip Toys","dealValue":500050,"expirationDate":"2015-12-03T10:00:00.000Z"}' },
        @{ Name='Create an extension in the specified group event'; Url='groups/f5480dfd-7d77-4d0b-ba2e-3391953cc74a/events/AAMkADVl17IsAAA=/extensions'; Body='{"@odata.type":"microsoft.graph.openTypeExtension","extensionName":"Com.Contoso.Deal","companyName":"Alpine Skis","dealValue":1010100,"expirationDate":"2015-07-03T13:04:00.000Z"}' },
        @{ Name='Create an extension in a new group post'; Url='groups/37df2ff0-0de0-4c33-8aee-75289364aef6/threads/AAQkADJizZJpEWwqDHsEpV_KA==/posts/AAMkADJiUg96QZUkA-ICwMubAAC1heiSAAA=/reply'; Body='{"post":{"body":{"contentType":"html","content":"<html><body><div><div><div><div>When and where? </div></div></div></div></body></html>"},"extensions":[{"@odata.type":"microsoft.graph.openTypeExtension","extensionName":"Com.Contoso.HR","companyName":"Contoso","expirationDate":"2015-07-03T13:04:00.000Z","topPicks":["Employees only","Add spouse or guest","Add family"]}]}}' },
        @{ Name='Create an extension in a new group post using POST operation'; Url='groups/37df2ff0-0de0-4c33-8aee-75289364aef6/conversations'; Body='{"Topic":"Does anyone have a second?","Threads":[{"Posts":[{"Body":{"ContentType":"HTML","Content":"This is urgent!"},"Extensions":[{"@odata.type":"microsoft.graph.openTypeExtension","extensionName":"Com.Contoso.Benefits","companyName":"Contoso","expirationDate":"2016-08-03T11:00:00.000Z","topPicks":["Employees only","Add spouse or guest","Add family"]}]}]}]}' }
    )
    $root = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
    $nodes = @((Get-QueryIndex $root).Values | ForEach-Object { $_ } | ForEach-Object { $_ })

    It 'matches all five reference bodies in every built-in category' {
        foreach ($case in $cases) {
            $url = $base + $case.Url
            $request = ConvertFrom-HttpExample @("POST $url", '', $case.Body) $extensionSource $case.Name
            ($request.Warnings -contains 'expiration_example_changed_needs_review') | Should Be $false
            $request.Body | Should Match '\$\{DateTimeUtc7DaysLater\}'
            $matches = @($nodes | Where-Object { $_.Name -ceq $case.Name -and $_.Method -ceq 'POST' -and $_.Url -ceq $request.Url })
            $matches.Count | Should Be 5
            foreach ($node in $matches) {
                [System.Text.Json.Nodes.JsonNode]::DeepEquals([System.Text.Json.Nodes.JsonNode]::Parse($request.Body), [System.Text.Json.Nodes.JsonNode]::Parse($node.Body)) | Should Be $true
            }
        }
    }

    It 'matches the subscription update and warns on changed examples' {
        $source = 'api-reference/v1.0/api/subscription-update.md'
        $body = '{"expirationDateTime":"2016-11-22T18:23:45.9356913Z"}'
        $request = ConvertFrom-HttpExample @("PATCH $($base)subscriptions/{id}", '', $body) $source 'Example'
        $request.Body | Should Be '{"expirationDateTime":"${DateTimeUtc50MinutesLater}"}'
        $node = @($nodes | Where-Object { $_.Id -eq '4ec4f6dd-9ac9-5667-ae72-ce0f24508029' })[0]
        [System.Text.Json.Nodes.JsonNode]::DeepEquals([System.Text.Json.Nodes.JsonNode]::Parse($request.Body), [System.Text.Json.Nodes.JsonNode]::Parse($node.Body)) | Should Be $true
        $changed = $body.Replace('2016-', '2017-')
        $request = ConvertFrom-HttpExample @("PATCH $($base)subscriptions/{id}", '', $changed) $source 'Example'
        $request.Body | Should Be $changed
        ($request.Warnings -contains 'expiration_example_changed_needs_review') | Should Be $true
    }

    It 'falls back for changed extension bodies, methods, destinations and mismatched example names' {
        foreach ($case in $cases) {
            $url = $base + $case.Url
            $changed = $case.Body.Replace('companyName', 'otherCompanyName')
            foreach ($entry in @(
                @{ Line="POST $url"; Body=$changed; Name=$case.Name },
                @{ Line="PATCH $url"; Body=$case.Body; Name=$case.Name },
                @{ Line="POST $($url)?changed=true"; Body=$case.Body; Name=$case.Name },
                @{ Line="POST $url"; Body=$case.Body; Name=$cases[($cases.IndexOf($case) + 1) % $cases.Count].Name }
            )) {
                $request = ConvertFrom-HttpExample @($entry.Line, '', $entry.Body) $extensionSource $entry.Name
                $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($entry.Body))
                ($request.Warnings -contains 'expiration_example_changed_needs_review') | Should Be $true
            }
            $nonTarget = ConvertFrom-HttpExample @("POST $url", '', $case.Body) 'api-reference/v1.0/api/other.md' $case.Name
            $nonTarget.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($case.Body))
            ($nonTarget.Warnings -contains 'expiration_example_changed_needs_review') | Should Be $false
            $withHeader = ConvertFrom-HttpExample @("POST $url", 'Prefer: test', '', $case.Body) $extensionSource $case.Name
            $withHeader.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($case.Body))
            ($withHeader.Warnings -contains 'expiration_example_changed_needs_review') | Should Be $true
        }
    }

    It 'matches all print URLs and warns on changes' {
        foreach ($case in @(
            @{ Type='User'; Param='userId'; Id='60914edf-1dda-5c2e-afaa-47bcb9a39416' },
            @{ Type='Group'; Param='groupId'; Id='dbaf8d65-d163-5081-8f7d-e1652cb4b54e' },
            @{ Type='Printer'; Param='printerId'; Id='5d08454b-d0b6-5c72-8e7c-75c6491ecef0' }
        )) {
            $source = "api-reference/v1.0/api/reports-get$($case.Type.ToLower())archivedprintjobs.md"
            $url = "$($base)reports/get$($case.Type)ArchivedPrintJobs($($case.Param)='{id}',startDateTime=<timestamp>,endDateTime=<timestamp>)"
            $request = ConvertFrom-HttpExample @("GET $url") $source 'Example'
            $node = @($nodes | Where-Object { $_.Id -eq $case.Id })[0]
            $request.Url | Should Be $node.Url
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $false
            $changed = $url.Replace('<timestamp>', '2020-01-01T00:00:00Z')
            $request = ConvertFrom-HttpExample @("GET $changed") $source 'Example'
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($changed))
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
        }
    }

    It 'preserves policy reference thresholds in order' {
        $node = @($nodes | Where-Object { $_.Id -eq '4d52e189-3aac-51fa-bcad-ae887d505e01' })[0]
        $policy = $node.Body | ConvertFrom-Json -DateKind String
        ($policy.restrictions.passwordCredentials.restrictForAppsCreatedAfterDateTime -join '|') |
            Should Be '2019-10-19T10:37:00Z|2014-10-19T10:37:00Z|2019-10-19T10:37:00Z|2014-10-19T10:37:00Z'
    }
}

Describe 'Confirmed viewing and history examples' {
    $cases = @(
        @{ Source='user-reminderview'; Example='Example'; Id='4018f074-0fe9-5905-846f-c6b5a8fdf42a'; Url="me/reminderView(startDateTime='2017-06-05T10:00:00.0000000',endDateTime='2017-06-11T11:00:00.0000000')" },
        @{ Source='event-list-instances'; Example='Example'; Id='d1819c37-ec28-55c2-8698-1852e1ceec57'; Url='me/events/AAMkAGVmMDEzMTM4LTZmYWUtNDdkNC1hMDZiLTU1OGY5OTZhYmY4OABGAAAAAAAiQ8W967B7TKBjgx9rVEURBwAiIsqMbYjsT5e-T7KzowPTAAAAAAENAAAiIsqMbYjsT5e-T7KzowPTAAAa_WKzAAA=/instances?startDateTime=2019-04-08T09:00:00.0000000&endDateTime=2019-04-30T09:00:00.0000000&$select=subject,bodyPreview,seriesMasterId,type,recurrence,start,end' },
        @{ Source='calendar-list-calendarview'; Example='Example'; Id='4487aeee-e8b5-5782-b926-e9128eb6b75a'; Url='me/calendar/calendarView?startDateTime=2017-01-01T19:00:00-08:00&endDateTime=2017-01-07T19:00:00-08:00' },
        @{ Source='user-list-calendarview'; Example='Example'; Id='7ddb3407-490b-55e3-b1d7-86e386e213b3'; Url='me/calendarView?startDateTime=2020-01-01T19:00:00-08:00&endDateTime=2020-01-02T19:00:00-08:00' },
        @{ Source='workhoursandlocationssetting-occurrencesview'; Example='Example'; Id='227dbc77-ffa6-5fa4-9837-faacb9ba29dd'; Url="me/settings/workHoursAndLocations/occurrencesView(startDateTime='2025-12-01T00:00:00Z',endDateTime='2025-12-01T23:59:59Z')" },
        @{ Source='reportroot-getyammergroupsactivitydetail'; Example='Get Yammer groups activity detail by date'; Id='f5234e3c-5b35-5183-a313-a70e6d99faed'; Url='reports/getYammerGroupsActivityDetail(date=2018-03-05)' },
        @{ Source='signin-list'; Example='List all sign-ins during a specific time period'; Id='86f62085-1aa6-5d0f-a82c-b10ea61a52cc'; Url='auditLogs/signIns?$filter=createdDateTime ge 2024-07-01T00:00:00Z and createdDateTime le 2024-07-14T23:59:59Z' },
        @{ Source='reportsroot-list-speakerassignmentsubmissions'; Example='Get a list of the speaker assignment submissions for a specific date using $filter'; Id='556b04fd-cda5-5229-a4e4-6bcf2783d8c4'; Url='education/reports/speakerAssignmentSubmissions?$filter=submissionDateTime gt 2025-05-28T00:00:00Z and submissionDateTime lt 2025-05-29T00:00:00Z' },
        @{ Source='reportsroot-list-reflectcheckinresponses'; Example='Get a list of the Reflect check-in responses for a specific date using $filter'; Id='b1074c7e-7998-5bf9-950a-d603f023e254'; Url='education/reports/reflectCheckInResponses?$filter=submitDateTime gt 2025-06-11T00:00:00.000Z and submitDateTime lt 2025-06-12T00:00:00Z' },
        @{ Source='itemactivitystat-getactivitybyinterval'; Example='Example'; Id='5b29be6f-3d9a-5434-8fe5-b1063ca8562c'; Url="drives/{drive-id}/items/{item-id}/getActivitiesByInterval(startDateTime='2017-01-01',endDateTime='2017-01-3',interval='day')" },
        @{ Source='itemactivitystat-getactivitybyinterval'; Example='Example'; Id='07cee6bf-2591-5be8-9759-eb91de043506'; Url="drives/{drive-id}/items/{item-id}/getActivitiesByInterval(startDateTime='2017-01-01',endDateTime='2017-01-3',interval='day')" }
    )
    $root = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
    $index = Get-QueryIndex $root
    $nodes = @($index.Values | ForEach-Object { $_ } | ForEach-Object { $_ })

    It 'matches each confirmed reference request to its built-in URL and unchanged body' {
        foreach ($case in $cases) {
            $url = 'https://graph.microsoft.com/v1.0/' + $case.Url
            $source = 'api-reference/v1.0/api/' + $case.Source + '.md'
            $request = ConvertFrom-HttpExample @("GET $url") $source $case.Example
            $node = @($nodes | Where-Object { $_.Id -eq $case.Id })
            $node.Count | Should Be 1
            $expectedUrl = $node[0].Url
            $request.Url | Should Be $expectedUrl
            $request.Body | Should Be $node[0].Body
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $false
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) | Should Be $expectedUrl
        }
    }

    It 'replaces dates before applying the common URL normalization' {
        $url = 'https://graph.microsoft.com/v1.0/' + $cases[1].Url
        $candidate = ''
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('GET', $url, [ref]$candidate) | Should Be $true
        $expected = $url.Replace('2019-04-08T09:00:00.0000000', '${DateTimeNextMonthStart}').
            Replace('2019-04-30T09:00:00.0000000', '${DateTimeFollowingMonthStart}')
        $candidate | Should Be $expected
        $normalized = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url)
        $normalized | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($expected))
        $normalized | Should Match '/events/\{id\}/instances'
    }

    It 'returns the original URL on a failed replacement before common normalization' {
        $url = 'https://graph.microsoft.com/v1.0/' + $cases[1].Url + '&changed=true'
        $candidate = ''
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('GET', $url, [ref]$candidate) | Should Be $false
        $candidate | Should Be $url
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) |
            Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
    }

    It 'applies only common normalization to non-GET requests' {
        $url = 'https://graph.microsoft.com/v1.0/' + $cases[1].Url
        $candidate = ''
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('POST', $url, [ref]$candidate) | Should Be $false
        $candidate | Should Be $url
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('POST', $url) |
            Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
    }

    It 'falls back and warns when a confirmed request changes' {
        foreach ($case in $cases) {
            $url = 'https://graph.microsoft.com/v1.0/' + $case.Url
            $source = 'api-reference/v1.0/api/' + $case.Source + '.md'
            foreach ($changed in @($url + '&changed=true', ($url -replace '(2017|2018|2019|2020|2024|2025)-', '2030-'))) {
                $request = ConvertFrom-HttpExample @("GET $changed") $source $case.Example
                $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($changed))
                ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
            }
            $request = ConvertFrom-HttpExample @("POST $url") $source $case.Example
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
            $request = ConvertFrom-HttpExample @("GET $url", '', '{"changed":true}') $source $case.Example
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
        }
    }

    It 'does not apply the extraction rule to a different source or example' {
        $case = $cases[0]
        $url = 'https://graph.microsoft.com/v1.0/' + $case.Url
        foreach ($source in @('api-reference/v1.0/api/other.md', 'api-reference/v1.0/api/user-list-calendarview.md')) {
            $request = ConvertFrom-HttpExample @("GET $url") $source 'Example'
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
        }
        $request = ConvertFrom-HttpExample @("GET $url") 'api-reference/v1.0/api/user-reminderview.md' 'Another example'
        $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
    }

    It 'does not rewrite changed comparison operators or activity intervals' {
        foreach ($case in @($cases[7], $cases[8], $cases[9])) {
            $url = 'https://graph.microsoft.com/v1.0/' + $case.Url
            $changed = $url.Replace(' gt ', ' ge ').Replace("interval='day'", "interval='week'")
            $source = 'api-reference/v1.0/api/' + $case.Source + '.md'
            $request = ConvertFrom-HttpExample @("GET $changed") $source $case.Example
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($changed))
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
        }
    }
}

Describe 'Group calendar view date range' {
    $base = 'https://graph.microsoft.com/v1.0/'
    $url = $base + 'groups/02bd9fd6-8f93-4758-87c3-1fb73740a315/calendarView?startDateTime=2017-01-01T19:00:00-08:00&endDateTime=2017-10-01T19:00:00.00-08:00'
    $source = 'api-reference/v1.0/api/group-list-calendarview.md'
    $header = 'Prefer: outlook.body-content-type="text"'
    $root = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
    $nodes = @((Get-QueryIndex $root).Values | ForEach-Object { $_ } | ForEach-Object { $_ })
    $node = @($nodes | Where-Object { $_.Id -eq '714d10d5-fa8a-599c-9d5a-1fb9adf9ab98' })[0]

    It 'matches the existing sample through both normalization paths' {
        $request = ConvertFrom-HttpExample @("GET $url", $header) $source 'Example'
        $request.Url | Should Be $node.Url
        $request.Headers.Prefer | Should Be $node.Headers.Prefer
        $request.Body | Should Be $node.Body
        ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $false
        ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) | Should Be $node.Url
    }

    It 'does not replace changed requests and warns in the extraction path' {
        foreach ($lines in @(
            @("GET $($url.Replace('2017-10-01', '2017-10-02'))", $header),
            @("GET $($url.Replace('02bd9fd6-8f93-4758-87c3-1fb73740a315', '12345678-1234-1234-1234-123456789abc'))", $header),
            @("GET $url&changed=true", $header),
            @("POST $url", $header),
            @("GET $url"),
            @("GET $url", 'Prefer: outlook.body-content-type="html"'),
            @("GET $url", $header, 'X-Extra: value'),
            @("GET $url", $header, '', '{"changed":true}')
        )) {
            $request = ConvertFrom-HttpExample $lines $source 'Example'
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($request.OriginalUrl))
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
        }
    }

    It 'does not apply the extraction rule to another source or example' {
        foreach ($case in @(
            @{ Source='api-reference/v1.0/api/other.md'; Example='Example' },
            @{ Source=$source; Example='Another example' }
        )) {
            $request = ConvertFrom-HttpExample @("GET $url", $header) $case.Source $case.Example
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
        }
    }
}

Describe 'Lifecycle subject processing summary date range' {
    $source = 'api-reference/v1.0/api/identitygovernance-subjectprocessingresult-summary.md'
    $url = 'https://graph.microsoft.com/v1.0/identityGovernance/lifecycleWorkflows/workflows/14879e66-9ea9-48d0-804d-8fea672d0341/runs/40efc576-8100-46eb-92c1-73eb43bb09a4/subjectProcessingResults/summary(startDateTime=2026-05-06T00:00:00Z,endDateTime=2026-05-13T00:00:00Z)'
    $expected = 'https://graph.microsoft.com/v1.0/identityGovernance/lifecycleWorkflows/workflows/{id}/runs/{id}/subjectProcessingResults/summary(startDateTime=${DateTime8DayAgo0Utc},endDateTime=${DateTime1DayAgo0Utc})'

    It 'matches the existing sample query through both normalization paths' {
        $root = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $nodes = @((Get-QueryIndex $root).Values | ForEach-Object { $_ } | ForEach-Object { $_ })
        $node = @($nodes | Where-Object { $_.Id -eq '6ccf995b-50ef-50c8-9ea0-19dbcbffacb6' })
        $node.Count | Should Be 1
        $node[0].Url | Should Be $expected
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) | Should Be $expected
        $request = ConvertFrom-HttpExample @("GET $url") $source 'Example'
        $request.Url | Should Be $expected
        $request.Body | Should Be $node[0].Body
        ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
        ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $false
    }

    It 'leaves changed requests unchanged and warns' {
        foreach ($lines in @(
            ,@("GET $($url.Replace('2026-05-06', '2026-05-07'))"),
            ,@("GET $($url.Replace('2026-05-13', '2026-05-14'))"),
            ,@("GET $($url.Replace('14879e66-9ea9-48d0-804d-8fea672d0341', '14879e66-9ea9-48d0-804d-8fea672d0342'))"),
            ,@("GET $($url.Replace('subjectProcessingResults/summary', 'taskProcessingResults/summary'))"),
            ,@("GET $url`?changed=true"),
            ,@("POST $url"),
            ,@("GET $url", 'If-None-Match: example'),
            ,@("GET $url", '', '{"changed":true}')
        )) {
            $request = ConvertFrom-HttpExample $lines $source 'Example'
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($request.OriginalUrl))
            ($request.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
        }
    }

    It 'does not apply the extraction rule to another source or example' {
        foreach ($case in @(
            @{ Source='api-reference/v1.0/api/other.md'; Example='Example' },
            @{ Source=$source; Example='Another example' }
        )) {
            $request = ConvertFrom-HttpExample @("GET $url") $case.Source $case.Example
            $request.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url))
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $true
        }
    }
}

Describe 'Yammer report date examples' {
    $base = 'https://graph.microsoft.com/v1.0/reports/'
    $endpoints = @('getYammerGroupsActivityDetail', 'getYammerDeviceUsageUserDetail', 'getYammerActivityUserDetail')

    It 'normalizes each exact current reference URL without quotes and is idempotent' {
        foreach ($endpoint in $endpoints) {
            $url = $base + $endpoint + '(date=2018-03-05)'
            $expected = $base + $endpoint + '(date=${Date7DayAgo})'
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) | Should Be $expected
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $expected) | Should Be $expected
        }
    }

    It 'keeps the previously supported quoted group example but removes its quotes' {
        $url = $base + "getYammerGroupsActivityDetail(date='2018-03-05')"
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('GET', $url) |
            Should Be ($base + 'getYammerGroupsActivityDetail(date=${Date7DayAgo})')
    }

    It 'extracts the current reference examples and warns on changed requests' {
        foreach ($source in $yammerDateExamples.Keys) {
            $case = $yammerDateExamples[$source]
            $url = 'https://graph.microsoft.com/v1.0/' + $case.Prefix + 'date=2018-03-05)'
            $request = ConvertFrom-HttpExample @("GET $url") $source $case.Example
            $request.Status | Should Be 'ok'
            $request.Url | Should Be $url.Replace('2018-03-05', '${Date7DayAgo}')
            $request.Warnings.Count | Should Be 0

            foreach ($lines in @(
                ,@("GET $($url.Replace('2018-03-05', '2018-03-06'))"),
                ,@("POST $url"),
                ,@("GET $url", 'If-None-Match: example'),
                ,@("GET $url", '', '{"changed":true}')
            )) {
                $changed = ConvertFrom-HttpExample $lines $source $case.Example
                ($changed.Warnings -contains 'date_range_example_changed_needs_review') | Should Be $true
                $changed.Url | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($changed.OriginalUrl))
            }
            $other = ConvertFrom-HttpExample @("GET $url") $source 'Another example'
            $other.Url | Should Be $url
            ($other.Warnings -contains 'literal_date_needs_review') | Should Be $true
        }
    }

    It 'does not replace changed requests or unsupported quoted examples' {
        foreach ($endpoint in $endpoints) {
            $url = $base + $endpoint + '(date=2018-03-05)'
            $variants = @(
                $url.Replace('2018-03-05', '2018-03-06'),
                $url.Replace('date=2018-03-05', "period='D7'"),
                $url.Replace('/v1.0/', '/beta/'),
                $url.Replace('graph.microsoft.com', 'graph.microsoft.us'),
                ($url + '?changed=true'),
                $url.Replace('(date=', '(other=')
            )
            if ($endpoint -ne 'getYammerGroupsActivityDetail') {
                $variants += $url.Replace('2018-03-05', "'2018-03-05'")
            }
            foreach ($variant in $variants) {
                $candidate = ''
                [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('GET', $variant, [ref]$candidate) | Should Be $false
                $candidate | Should Be $variant
            }
            $candidate = ''
            [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('POST', $url, [ref]$candidate) | Should Be $false
            $candidate | Should Be $url
        }
        $other = $base + 'getYammerActivityUserCounts(date=2018-03-05)'
        $candidate = ''
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryReplaceDateRange('GET', $other, [ref]$candidate) | Should Be $false
        $candidate | Should Be $other
    }
}

Describe 'Confirmed work plan examples' {
    $root = 'https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/'
    $occurrence = @'
{
  "start": {"dateTime": "2025-12-15T00:00:00.0000000", "timeZone": "Pacific Standard Time"},
  "end": {"dateTime": "2025-12-15T23:59:59.0000000", "timeZone": "Pacific Standard Time"},
  "workLocationType": "timeOff",
  "timeOffDetails": {"subject": "Personal Day", "isAllDay": false}
}
'@
    $recurrence = @'
{
  "start": {"dateTime": "2025-12-11T09:00:00.0000000", "timeZone": "Pacific Standard Time"},
  "end": {"dateTime": "2025-12-11T18:00:00.0000000", "timeZone": "Pacific Standard Time"},
  "workLocationType": "office",
  "recurrence": {
    "pattern": {"type": "weekly", "interval": 1, "firstDayOfWeek": "sunday", "daysOfWeek": ["thursday"]},
    "range": {"type": "noEnd", "startDate": "2025-12-11", "recurrenceTimeZone": "Pacific Standard Time"}
  }
}
'@
    $createSource = 'api-reference/v1.0/api/workhoursandlocationssetting-post-recurrences.md'
    $updateSource = 'api-reference/v1.0/api/workplanrecurrence-update.md'
    $occurrenceSource = 'api-reference/v1.0/api/workhoursandlocationssetting-post-occurrences.md'
    $updateUrl = $root + 'recurrences/AAkALgAAAAAAHYQDEapmEc2byACqAC-EWg0A62lTFlb-Zkev22NJlM7SMwADaJA3YgAA'

    It 'converts the entire confirmed recurrence in create and update requests' {
        foreach ($case in @(
            @{ Method = 'POST'; Url = $root + 'recurrences'; Source = $createSource },
            @{ Method = 'PUT'; Url = $updateUrl; Source = $updateSource }
        )) {
            $expected = $recurrence.Replace('2025-12-11T09:00:00.0000000', '${DateTime0DayLater9}').
                Replace('2025-12-11T18:00:00.0000000', '${DateTime0DayLater18}').
                Replace('"2025-12-11"', '"${Date0DayLater}"').
                Replace('"thursday"', '"${DayOfWeek0DayLater}"').
                Replace('Pacific Standard Time', '${LocalTimeZone}')
            $actual = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody($case.Method, $case.Url, $recurrence)
            $actual | Should Be $expected
            $request = ConvertFrom-HttpExample @("$($case.Method) $($case.Url)", '', $recurrence) $case.Source 'Example'
            $request.Body | Should Be $expected
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
        }
    }

    It 'converts the confirmed time off occurrence together' {
        $expected = $occurrence.Replace('2025-12-15T00:00:00.0000000', '${DateTime1DayLater0}').
            Replace('2025-12-15T23:59:59.0000000', '${DateTime1DayLater235959}').
            Replace('Pacific Standard Time', '${LocalTimeZone}')
        $request = ConvertFrom-HttpExample @("POST $($root)occurrences", '', $occurrence) $occurrenceSource 'Example'
        $request.Body | Should Be $expected
        ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
    }

    It 'leaves all dates and weekdays fixed when the example or related fields change' {
        $cases = @(
            $recurrence.Replace('"thursday"', '"monday"'),
            $recurrence.Replace('"thursday"', '"thursday", "friday"'),
            $recurrence.Replace('"noEnd"', '"endDate"'),
            $recurrence.Replace('"interval": 1', '"interval": 2'),
            $recurrence.Replace('"sunday"', '"monday"'),
            $recurrence.Replace('"office"', '"home"'),
            $recurrence.Replace('2025-12-11T18:00:00.0000000', '2025-12-12T18:00:00.0000000'),
            $recurrence.Replace('"recurrenceTimeZone": "Pacific Standard Time"', '"recurrenceTimeZone": "UTC"'),
            $recurrence.Replace('"workLocationType": "office"', '"workLocationType": "office", "note": "thursday"'),
            $recurrence.Replace('"thursday"', '"thurs\u0064ay"'),
            $recurrence.Replace('"workLocationType": "office"', '"workLocationType": "office", "workLocationType": "office"')
        )
        foreach ($body in $cases) {
            $actual = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', ($root + 'recurrences'), $body)
            $actual | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($body))
            $request = ConvertFrom-HttpExample @("POST $($root)recurrences", '', $body) $createSource 'Example'
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $true
            ($request.Warnings -contains 'work_plan_example_changed_needs_review') | Should Be $true
        }
    }

    It 'leaves occurrence dates fixed if the meaning, time zone or JSON changes' {
        $cases = @(
            $occurrence.Replace('"isAllDay": false', '"isAllDay": true'),
            $occurrence.Replace('Personal Day', 'Holiday'),
            $occurrence.Replace('2025-12-15T23:59:59.0000000', '2025-12-16T23:59:59.0000000'),
            $occurrence.Replace('"timeZone": "Pacific Standard Time"', '"timeZone": "UTC"'),
            $occurrence.Substring(0, $occurrence.Length - 1)
        )
        foreach ($body in $cases) {
            $request = ConvertFrom-HttpExample @("POST $($root)occurrences", '', $body) $occurrenceSource 'Example'
            $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($body))
            ($request.Warnings -contains 'work_plan_example_changed_needs_review') | Should Be $true
        }
    }

    It 'flags a changed confirmed example even when it contains no literal date' {
        $request = ConvertFrom-HttpExample @("POST $($root)recurrences", '', '{"workLocationType":"home"}') $createSource 'Example'
        ($request.Warnings -contains 'work_plan_example_changed_needs_review') | Should Be $true
    }

    It 'does not apply the rule to a different source, example, method or URL' {
        foreach ($case in @(
            @{ Source = 'api-reference/v1.0/api/other.md'; Example = 'Example'; Method = 'POST'; Url = $root + 'recurrences' },
            @{ Source = $createSource; Example = 'Another example'; Method = 'POST'; Url = $root + 'recurrences' },
            @{ Source = $createSource; Example = 'Example'; Method = 'PATCH'; Url = $root + 'recurrences' },
            @{ Source = $createSource; Example = 'Example'; Method = 'POST'; Url = $root + 'other' }
        )) {
            $request = ConvertFrom-HttpExample @("$($case.Method) $($case.Url)", '', $recurrence) $case.Source $case.Example
            $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($recurrence))
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $true
        }
    }

}

Describe 'Confirmed meeting examples' {
    # Request bodies copied from microsoft-graph-docs-contrib revision
    # 2ceb6e0e4c8a6d3ecf430b4eb3db582287d43638.
    $fixtureDir = Join-Path $PSScriptRoot 'Fixtures\MeetingExamples'
    $root = 'https://graph.microsoft.com/v1.0/'
    $cases = @(
        @{ Name = 'event-tentativelyaccept'; Example = 'Example'; Url = 'me/events/{id}/tentativelyAccept'; Start = '2019-12-02T18:00:00'; End = '2019-12-02T19:00:00'; NewStart = '${DateTime7DayLater18}'; NewEnd = '${DateTime7DayLater19}' },
        @{ Name = 'event-post-attachments'; Example = 'Item attachment'; Url = 'me/events/AAMkAGI1AAAt9AHjAAA=/attachments'; Start = '2016-12-02T18:00:00'; End = '2016-12-02T19:00:00'; NewStart = '${DateTime7DayLater18}'; NewEnd = '${DateTime7DayLater19}' },
        @{ Name = 'message-post-attachments'; Example = 'Item attachment'; Url = 'me/messages/AAMkpsDRVK/attachments'; Start = '2016-12-02T18:00:00'; End = '2016-12-02T19:00:00'; NewStart = '${DateTime7DayLater18}'; NewEnd = '${DateTime7DayLater19}' },
        @{ Name = 'post-post-attachments'; Example = 'Include an item attachment'; Url = 'groups/1848753d-185d-4c08-a4e4-6ee40521d115/threads/AAQkADJUdfolA==/reply'; Start = '2019-12-02T18:00:00'; End = '2019-12-02T19:00:00'; NewStart = '${DateTime7DayLater18}'; NewEnd = '${DateTime7DayLater19}' },
        @{ Name = 'group-post-events'; Example = 'Example'; Url = 'groups/01d4ee64-15ce-491e-bad1-b91aa3223df4/events'; Start = '2019-06-16T12:00:00'; End = '2019-06-16T14:00:00'; NewStart = '${DateTime1DayLater12}'; NewEnd = '${DateTime1DayLater14}' },
        @{ Name = 'user-findmeetingtimes'; Example = 'Example'; Url = 'me/findMeetingTimes'; Start = '2019-04-16T09:00:00'; End = '2019-04-18T17:00:00'; NewStart = '${DateTime1DayLater9}'; NewEnd = '${DateTime3DayLater17}' },
        @{ Name = 'bookingbusiness-post-appointments'; Example = 'Example'; Url = 'solutions/bookingBusinesses/Contosolunchdelivery@contoso.com/appointments'; Start = '2018-05-01T12:00:00.0000000+00:00'; End = '2018-05-01T12:30:00.0000000+00:00'; NewStart = '${DateTime1DayLater12}'; NewEnd = '${DateTime1DayLater1230}'; Booking = $true }
    )

    It 'replaces both dates and all relevant time zones for each exact example' {
        foreach ($case in $cases) {
            $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
            $expected = $body.Replace($case.Start, $case.NewStart).Replace($case.End, $case.NewEnd)
            if ($case.ContainsKey('Booking')) {
                $expected = $expected.Replace('"UTC"', '"${LocalTimeZone}"').Replace('"America/Chicago"', '"${LocalTimeZone}"')
            }
            $expected = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($expected)
            $source = "api-reference/v1.0/api/$($case.Name).md"
            $url = $root + $case.Url
            $request = ConvertFrom-HttpExample @("POST $url", '', $body) $source $case.Example
            $request.Body | Should Be $expected
            ($request.Warnings -contains 'meeting_example_changed_needs_review') | Should Be $false
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', $url, $body) | Should Be $expected
        }
    }

    It 'flags changed examples without partially replacing either date or booking time zones' {
        foreach ($case in $cases) {
            $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
            $source = "api-reference/v1.0/api/$($case.Name).md"
            $url = $root + $case.Url
            foreach ($changed in @(
                $body.Replace($case.End, '2030-01-01T00:00:00'),
                $body.Replace($case.Start, $case.Start.Replace('T', '\u0054')),
                $body.Insert(1, '"newProperty":true,'),
                $body.Substring(0, $body.Length - 1),
                $body.Insert(1, '"duplicate":1,"duplicate":1,')
            )) {
                $request = ConvertFrom-HttpExample @("POST $url", '', $changed) $source $case.Example
                $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($changed))
                ($request.Warnings -contains 'meeting_example_changed_needs_review') | Should Be $true
            }
        }
    }

    It 'accepts reordered properties but not altered booking time zones' {
        $case = $cases[6]
        $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
        $source = "api-reference/v1.0/api/$($case.Name).md"
        $url = $root + $case.Url
        $reordered = $body.Replace('"customerTimeZone": "America/Chicago",', '')
        $reordered = $reordered.Insert($reordered.LastIndexOf('}'), ',"customerTimeZone": "America/Chicago"')
        $request = ConvertFrom-HttpExample @("POST $url", '', $reordered) $source $case.Example
        ($request.Warnings -contains 'meeting_example_changed_needs_review') | Should Be $false
        $request.Body.Contains('${DateTime1DayLater1230}') | Should Be $true
        $changed = $body.Replace('America/Chicago', 'Europe/London')
        $request = ConvertFrom-HttpExample @("POST $url", '', $changed) $source $case.Example
        $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($changed))
        ($request.Warnings -contains 'meeting_example_changed_needs_review') | Should Be $true
    }

    It 'limits extraction to the confirmed source and heading and reports a changed method or URL' {
        $case = $cases[0]
        $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
        $source = "api-reference/v1.0/api/$($case.Name).md"
        foreach ($entry in @(
            @{ Source = 'api-reference/v1.0/api/other.md'; Example = $case.Example; Method = 'POST'; Url = $case.Url; Warning = $false },
            @{ Source = $source; Example = 'Another example'; Method = 'POST'; Url = $case.Url; Warning = $false },
            @{ Source = $source; Example = $case.Example; Method = 'PATCH'; Url = $case.Url; Warning = $true },
            @{ Source = $source; Example = $case.Example; Method = 'POST'; Url = 'me/events/other/tentativelyAccept'; Warning = $true }
        )) {
            $request = ConvertFrom-HttpExample @("$($entry.Method) $root$($entry.Url)", '', $body) $entry.Source $entry.Example
            $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($body))
            ($request.Warnings -contains 'meeting_example_changed_needs_review') | Should Be $entry.Warning
        }
    }

    It 'keeps all related built-in samples consistent with their confirmed dates' {
        $builtIn = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $index = Get-QueryIndex $builtIn
        foreach ($sample in @(
            @{ Id = 'ae0bc906-c339-5ea9-b477-a9fe812b9ff0'; Start = '${DateTime7DayLater18}'; End = '${DateTime7DayLater19}' },
            @{ Id = '0ac3593d-0632-5737-b67a-d699250c2407'; Start = '${DateTime7DayLater18}'; End = '${DateTime7DayLater19}' },
            @{ Id = '99713ea4-ba87-56cf-8332-dcffdb949d73'; Start = '${DateTime7DayLater18}'; End = '${DateTime7DayLater19}' },
            @{ Id = '32610ffb-c21d-5e00-9d7d-37e0daa8a618'; Start = '${DateTime7DayLater18}'; End = '${DateTime7DayLater19}' },
            @{ Id = '9d1dc683-0c04-53c0-86d7-c05469ab5004'; Start = '${DateTime7DayLater18}'; End = '${DateTime7DayLater19}' },
            @{ Id = 'b024cf89-78fe-50ad-b1d8-624c924a6b62'; Start = '${DateTime1DayLater12}'; End = '${DateTime1DayLater14}' },
            @{ Id = 'cf87ae58-720f-54d5-b332-f8e1cbd27ca1'; Start = '${DateTime1DayLater9}'; End = '${DateTime3DayLater17}' }
        )) {
            $matching = @($index.Values | ForEach-Object { $_ } | Where-Object { $_.Id -eq $sample.Id })
            $matching.Count | Should Be 1
            $matching[0].Body.Contains($sample.Start) | Should Be $true
            $matching[0].Body.Contains($sample.End) | Should Be $true
        }
        $booking = @($index.Values | ForEach-Object { $_ } | Where-Object { $_.Id -eq 'f03d87e7-ef49-5e7c-84ce-44cdecf1f37e' })
        $booking.Count | Should Be 1
        $body = $booking[0].Body | ConvertFrom-Json
        $body.start.dateTime | Should Be '${DateTime1DayLater12}'
        $body.end.dateTime | Should Be '${DateTime1DayLater1230}'
        $body.start.timeZone | Should Be '${LocalTimeZone}'
        $body.end.timeZone | Should Be '${LocalTimeZone}'
        $body.customerTimeZone | Should Be '${LocalTimeZone}'
        $body.customers[0].timeZone | Should Be '${LocalTimeZone}'
    }
}

Describe 'Confirmed Thanksgiving examples' {
    $fixtureDir = Join-Path $PSScriptRoot 'Fixtures\ThanksgivingExamples'
    $root = 'https://graph.microsoft.com/v1.0/'
    $cases = @(
        @{
            Name = 'multivaluelegacyextendedproperty-post-multivalueextendedproperties'
            Example = 'Create multi-value extended property for event'
            Url = 'me/events'
            Start = '2015-11-26T09:00:00'
            End = '2015-11-29T21:00:00'
            NewStart = '${DateTimeNextThanksGiving9}'
            NewEnd = '${DateTimeNextThanksGiving3DayLater21}'
        },
        @{
            Name = 'singlevaluelegacyextendedproperty-post-singlevalueextendedproperties'
            Example = 'Create a new event and a single-value extended property'
            Url = 'me/events'
            Start = '2015-11-26T18:00:00'
            End = '2015-11-26T23:00:00'
            NewStart = '${DateTimeNextThanksGiving18}'
            NewEnd = '${DateTimeNextThanksGiving23}'
        }
    )

    It 'replaces both dates only for each complete Thanksgiving event example' {
        foreach ($case in $cases) {
            $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
            $expected = $body.Replace('"' + $case.Start + '"', '"' + $case.NewStart + '"').
                Replace('"' + $case.End + '"', '"' + $case.NewEnd + '"')
            $expected = [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($expected)
            $source = "api-reference/v1.0/api/$($case.Name).md"
            $url = $root + $case.Url
            $request = ConvertFrom-HttpExample @("POST $url", '', $body) $source $case.Example
            $request.Body | Should Be $expected
            ($request.Warnings -contains 'thanksgiving_example_changed_needs_review') | Should Be $false
            ($request.Warnings -contains 'literal_date_needs_review') | Should Be $false
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', $url, $body) | Should Be $expected
        }
    }

    It 'leaves both dates unchanged when either example date, meaning or timezone changes' {
        foreach ($case in $cases) {
            $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
            $source = "api-reference/v1.0/api/$($case.Name).md"
            $url = $root + $case.Url
            foreach ($changed in @(
                $body.Replace($case.End, '2030-01-01T00:00:00'),
                $body.Replace($case.Start, $case.Start.Replace('T', '\u0054')),
                $body.Replace('Thanksgiving', 'Thursday'),
                $body.Replace('Pacific Standard Time', 'UTC'),
                $body.Insert(1, '"newProperty":true,'),
                $body.Substring(0, $body.Length - 1)
            )) {
                $request = ConvertFrom-HttpExample @("POST $url", '', $changed) $source $case.Example
                $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($changed))
                ($request.Warnings -contains 'thanksgiving_example_changed_needs_review') | Should Be $true
            }
        }
    }

    It 'limits reference extraction to the confirmed source and heading and reports a changed request' {
        $case = $cases[0]
        $body = (Get-Content (Join-Path $fixtureDir "$($case.Name).json") -Raw).TrimEnd()
        $source = "api-reference/v1.0/api/$($case.Name).md"
        foreach ($entry in @(
            @{ Source = $source; Example = $case.Example; Method = 'POST'; Url = $case.Url; Warning = $false },
            @{ Source = $source; Example = $case.Example; Method = 'PATCH'; Url = $case.Url; Warning = $true },
            @{ Source = $source; Example = $case.Example; Method = 'POST'; Url = 'users'; Warning = $true },
            @{ Source = 'api-reference/v1.0/api/other.md'; Example = $case.Example; Method = 'POST'; Url = $case.Url; Warning = $false },
            @{ Source = $source; Example = 'Another example'; Method = 'POST'; Url = $case.Url; Warning = $false }
        )) {
            $request = ConvertFrom-HttpExample @("$($entry.Method) $root$($entry.Url)", '', $body) $entry.Source $entry.Example
            if ($entry.Warning) {
                $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($body))
                ($request.Warnings -contains 'thanksgiving_example_changed_needs_review') | Should Be $true
            }
            else {
                ($request.Warnings -contains 'thanksgiving_example_changed_needs_review') | Should Be $false
                if ($entry.Source -eq $source -and $entry.Example -eq $case.Example) {
                    $request.Body.Contains('${DateTimeNextThanksGiving9}') | Should Be $true
                    $request.Body.Contains('${DateTimeNextThanksGiving3DayLater21}') | Should Be $true
                }
                else {
                    $request.Body | Should Be ([Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeText($body))
                }
            }
        }
    }

    It 'keeps every built-in Thanksgiving sample on its matching date pair' {
        $builtIn = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $index = Get-QueryIndex $builtIn
        foreach ($sample in @(
            @{ Id = '2e76a439-4341-596b-88d0-81eaa16c7587'; Start = '${DateTimeNextThanksGiving9}'; End = '${DateTimeNextThanksGiving3DayLater21}' },
            @{ Id = '80c09051-4c44-5526-b16e-21a55f7ae6b9'; Start = '${DateTimeNextThanksGiving9}'; End = '${DateTimeNextThanksGiving3DayLater21}' },
            @{ Id = '83aaf2c1-d240-5122-b2e7-375a688b1c10'; Start = '${DateTimeNextThanksGiving9}'; End = '${DateTimeNextThanksGiving3DayLater21}' },
            @{ Id = 'd4d0ba95-0cee-5fdf-9841-3eae8a113ffd'; Start = '${DateTimeNextThanksGiving18}'; End = '${DateTimeNextThanksGiving23}' },
            @{ Id = 'a14fd8d2-0af3-5e66-9cb0-4ae735155d6c'; Start = '${DateTimeNextThanksGiving18}'; End = '${DateTimeNextThanksGiving23}' }
        )) {
            $matching = @($index.Values | ForEach-Object { $_ } | Where-Object { $_.Id -eq $sample.Id })
            $matching.Count | Should Be 1
            $matching[0].Body.Contains($sample.Start) | Should Be $true
            $matching[0].Body.Contains($sample.End) | Should Be $true
        }
    }

    It 'uses sample user placeholders for Lauren in every built-in multi-value Thanksgiving sample' {
        $builtIn = Get-Content (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json') -Raw | ConvertFrom-Json
        $index = Get-QueryIndex $builtIn
        foreach ($id in @(
            '2e76a439-4341-596b-88d0-81eaa16c7587',
            '80c09051-4c44-5526-b16e-21a55f7ae6b9',
            '83aaf2c1-d240-5122-b2e7-375a688b1c10'
        )) {
            $matching = @($index.Values | ForEach-Object { $_ } | Where-Object { $_.Id -eq $id })
            $matching.Count | Should Be 1
            $matching[0].Body.Contains('${SampleInternalUser14Address}') | Should Be $true
            $matching[0].Body.Contains('${SampleInternalUser14Name}') | Should Be $true
            $matching[0].Body.Contains('Lauren@contoso.com') | Should Be $false
            $matching[0].Body.Contains('Lauren Solis') | Should Be $false
        }
    }
}

Describe 'Reference request extraction' {
    It 'applies text normalization when neither specialized body rule matches' {
        $body = '{"timeZone":"Pacific Standard Time"}'
        $normalized = ''
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeMeetingBody('POST', 'https://graph.microsoft.com/v1.0/other', $body, [ref]$normalized) | Should Be $false
        $normalized | Should Be $body
        [Graph_Editor.Logic.SampleQueryNormalizer]::TryNormalizeWorkPlanBody('POST', 'https://graph.microsoft.com/v1.0/other', $body, [ref]$normalized) | Should Be $false
        $normalized | Should Be $body
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeBody('POST', 'https://graph.microsoft.com/v1.0/other', $body) |
            Should Be '{"timeZone":"${LocalTimeZone}"}'
    }

    It 'associates HTTP tabs and response blocks with the correct examples' {
        $markdown = @'
## Examples
### Example 1: Get a user
#### Request
# [HTTP](#tab/http)
```http
GET /users/{user-id}
ConsistencyLevel: eventual
```
# [C#](#tab/csharp)
```csharp
// SDK example
```
#### Response
```http
HTTP/1.1 200 OK
```
### Example 2: Update a user
#### Request
```msgraph-interactive
PATCH https://graph.microsoft.com/v1.0/users/{user-id}
Content-Type: application/json

{"displayName":"Example"}
```
#### Response
```http
HTTP/1.1 204 No Content
```
## Related content
```http
GET /not-an-example
```
'@
        $parsed = Get-RequestExamples $markdown
        $parsed.Status | Should Be 'ok'
        $parsed.Examples.Count | Should Be 2
        $parsed.Examples[0].Name | Should Be 'Get a user'
        $parsed.Examples[0].Blocks.Count | Should Be 1
        $parsed.Examples[1].Name | Should Be 'Update a user'
        $request = ConvertFrom-HttpExample $parsed.Examples[1].Blocks[0].Lines
        $request.Status | Should Be 'ok'
        $request.Url | Should Be 'https://graph.microsoft.com/v1.0/users/${UserObjectId}'
        $request.Body | Should Be '{"displayName":"Example"}'
        $request.Headers.Count | Should Be 0
    }

    It 'keeps multiple requests in one example ambiguous' {
        $parsed = Get-RequestExamples @'
## Example
### Request
```http
GET /me
```
```http
GET /users
```
'@
        $parsed.Examples.Count | Should Be 1
        $parsed.Examples[0].Blocks.Count | Should Be 2
    }

    It 'ignores notification and nested response headings but resumes at a request heading' {
        $parsed = Get-RequestExamples @'
## Examples
### Example 1: Reject a call
##### Notification - incoming
```http
POST https://bot.contoso.com/api/calls
```
##### Request
```http
POST https://graph.microsoft.com/v1.0/communications/calls/123/reject
```
##### Response
###### Response details
```http
HTTP/1.1 200 OK
```
'@
        $parsed.Examples.Count | Should Be 1
        $parsed.Examples[0].Name | Should Be 'Reject a call'
        $parsed.Examples[0].Blocks.Count | Should Be 1
        $parsed.Examples[0].Blocks[0].Line | Should Be 9
    }

    It 'accepts an unlabelled HTTP block only under a request heading' {
        $parsed = Get-RequestExamples @'
## Examples
### Request
```
GET https://graph.microsoft.com/v1.0/users
```
### Response
```
POST https://bot.contoso.com/api/calls
```
'@
        $parsed.Examples.Count | Should Be 1
        $parsed.Examples[0].Blocks.Count | Should Be 1
    }

    It 'reports a missing section instead of inventing an example' {
        (Get-RequestExamples '## HTTP request').Status | Should Be 'missing_examples_section'
    }

    It 'skips an empty Example section before the actual Examples section' {
        $parsed = Get-RequestExamples @'
## Example

## Examples
### Request
```http
GET /me
```
'@
        $parsed.Status | Should Be 'ok'
        $parsed.Examples.Count | Should Be 1
        $parsed.Examples[0].Blocks[0].Line | Should Be 6
    }

    It 'flags multiple non-empty example sections instead of silently ignoring one' {
        $parsed = Get-RequestExamples @'
## Example
### Request
```http
GET /me
```
## Examples
### Request
```http
GET /users
```
'@
        $parsed.Status | Should Be 'multiple_examples_sections'
    }

    It 'reports binary placeholders for review' {
        $result = ConvertFrom-HttpExample @('PUT /me/photo/$value', 'Content-Type: image/jpeg', '', '<Image>')
        $result.Status | Should Be 'binary_body_needs_review'
    }

    It 'does not silently accept multiple requests in a request line' {
        $result = ConvertFrom-HttpExample @('GET /users HTTP/1.1')
        $result.Status | Should Be 'unsupported_request_line'
    }

    It 'accepts spaces in OData expressions and normalizes the URL' {
        $result = ConvertFrom-HttpExample @("GET /users?`$filter=displayName eq 'Ada'")
        $result.Status | Should Be 'ok'
        $result.Url | Should Be "https://graph.microsoft.com/v1.0/users?`$filter=displayName eq 'Ada'"
    }

    It 'parses headers after a blank line following the request line' {
        $result = ConvertFrom-HttpExample @('POST /me/sendMail', '', 'Content-Type: application/json', 'ConsistencyLevel: eventual', '', '{"message":{}}')
        $result.Status | Should Be 'ok'
        $result.Headers.Count | Should Be 1
        $result.Headers['ConsistencyLevel'] | Should Be 'eventual'
        $result.Body | Should Be '{"message":{}}'
    }

    It 'parses a request body without headers' {
        $result = ConvertFrom-HttpExample @('POST /me/sendMail', '', '{"message":{}}')
        $result.Status | Should Be 'ok'
        $result.Headers.Count | Should Be 0
        $result.Body | Should Be '{"message":{}}'
    }

    It 'retains a JSON body without a separator but flags it for review' {
        $result = ConvertFrom-HttpExample @('POST /me/sendMail', '{"message":{}}')
        $result.Status | Should Be 'ok'
        $result.Body | Should Be '{"message":{}}'
        ($result.Warnings -contains 'missing_header_body_separator') | Should Be $true
    }

    It 'preserves the telephone number management route' {
        $result = ConvertFrom-HttpExample @('GET /admin/teams/telephoneNumberManagement/numberAssignments')
        $result.OriginalUrl | Should Be 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments'
        $result.Url | Should Be 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments'
        ($result.Warnings -contains 'literal_path_segment_replaced') | Should Be $false
    }

    It 'preserves the getAllRetainedMessages action route' {
        $result = ConvertFrom-HttpExample @('GET /teams/8b081ef6-4792-4def-b2c9-c363a1bf41d5/channels/getAllRetainedMessages')
        $result.Url | Should Be 'https://graph.microsoft.com/v1.0/teams/{id}/channels/getAllRetainedMessages'
    }

    It 'preserves the getAllMessages action in regular and delta routes' {
        $result = ConvertFrom-HttpExample @('GET /users/0b4f1cf6-54c8-4820-bbb7-2a1f4257ade5/chats/getAllMessages?$top=2')
        $result.Url | Should Be 'https://graph.microsoft.com/v1.0/users/{id}/chats/getAllMessages?$top=2'

        $deltaResult = ConvertFrom-HttpExample @('GET /users/5ed12dd6-24f8-4777-be3d-0d234e06cefa/chats/getAllMessages/delta?$deltatoken=token')
        $deltaResult.Url | Should Be 'https://graph.microsoft.com/v1.0/users/{id}/chats/getAllMessages/delta?$deltatoken=token'
    }

    It 'preserves the add action in a table columns route' {
        $result = ConvertFrom-HttpExample @('POST /me/drive/items/{id}/workbook/tables/{id|name}/columns/add')
        $result.Url | Should Be 'https://graph.microsoft.com/v1.0/me/drive/items/{id}/workbook/tables/{id|name}/columns/add'
    }

    It 'preserves inbox only when requesting message rules' {
        $result = ConvertFrom-HttpExample @('GET /me/mailFolders/inbox/messageRules')
        $result.Url | Should Be 'https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messageRules'
        ($result.Warnings -contains 'literal_path_segment_replaced') | Should Be $false

        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('https://graph.microsoft.com/v1.0/me/mailFolders/inbox') |
            Should Be 'https://graph.microsoft.com/v1.0/me/mailFolders/{id}'
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl('https://graph.microsoft.com/v1.0/me/mailFolders/sentItems/messageRules') |
            Should Be 'https://graph.microsoft.com/v1.0/me/mailFolders/{id}/messageRules'
    }

    It 'preserves operation names while normalizing resource IDs' {
        $cases = @(
            @{
                Input = 'https://graph.microsoft.com/v1.0/teams/e4183b04-c9a2-417c-bde4-70e3ee46a6dc/members/remove'
                Expected = 'https://graph.microsoft.com/v1.0/teams/{id}/members/remove'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/archive'
                Expected = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/archive'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/unfavorite'
                Expected = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/unfavorite'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/markUnread'
                Expected = 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages/markUnread'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/users/b4c80c57-5c59-4a3d-912a-a83985988b82/calendars/permanentDelete'
                Expected = 'https://graph.microsoft.com/v1.0/users/{id}/calendars/permanentDelete'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/security/cases/ediscoveryCases/b0073e4e-4184-41c6-9eb7-8c8cc3e2288b/noncustodialdatasources/applyHold'
                Expected = 'https://graph.microsoft.com/v1.0/security/cases/ediscoveryCases/{id}/noncustodialdatasources/applyHold'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/assignNumber'
                Expected = 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/assignNumber'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/unassignNumber'
                Expected = 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/unassignNumber'
            },
            @{
                Input = "https://graph.microsoft.com/v1.0/admin/teams/policy/getPolicyId(type='TeamsMeetingPolicy',name='AllOn')"
                Expected = "https://graph.microsoft.com/v1.0/admin/teams/policy/getPolicyId(type='TeamsMeetingPolicy',name='AllOn')"
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/teams/policy/userAssignments/unassign'
                Expected = 'https://graph.microsoft.com/v1.0/admin/teams/policy/userAssignments/unassign'
            },
            @{
                Input = 'https://graph.microsoft.com/v1.0/admin/teams/userConfigurations/5c802b19-3600-83f1-1767-7b9edc7f38ab'
                Expected = 'https://graph.microsoft.com/v1.0/admin/teams/userConfigurations/{id}'
            }
        )

        foreach ($case in $cases) {
            [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($case.Input) | Should Be $case.Expected
        }
    }

    It 'normalizes the encoded Teams chat ID after excluding teams from generic entry ID replacement' {
        $url = 'https://graph.microsoft.com/v1.0/teams/19%5bd86ec7f6b247d3b9e519b0bfef5d03%40thread.v2/channels/19:abc@thread.v2/messages/123'
        $expected = 'https://graph.microsoft.com/v1.0/teams/{id}/channels/{id}/messages/{id}'
        [Graph_Editor.Logic.SampleQueryNormalizer]::NormalizeUrl($url) | Should Be $expected
    }

    It 'flags literal dates but not GUID or placeholder substitutions' {
        $result = ConvertFrom-HttpExample @('POST /groups/12345678-1234-1234-1234-123456789abc', 'Content-Type: application/json', '', '{"date":"2025-03-01"}')
        ($result.Warnings -contains 'literal_date_needs_review') | Should Be $true
        ($result.Warnings -contains 'literal_path_segment_replaced') | Should Be $false
    }

    It 'flags ISO 8601 date-times in request bodies and URLs' {
        $body = ConvertFrom-HttpExample @('POST /me/events', '', '{"dateTime":"2019-12-02T18:00:00"}')
        $url = ConvertFrom-HttpExample @('GET /me/events?$filter=start/dateTime ge 2019-12-02T18:00:00Z')
        ($body.Warnings -contains 'literal_date_needs_review') | Should Be $true
        ($url.Warnings -contains 'literal_date_needs_review') | Should Be $true
    }

    It 'flags GUIDs and email addresses left after normalization' {
        $result = ConvertFrom-HttpExample @('POST /webinars/12345678-1234-1234-1234-123456789abc@12345678-1234-1234-1234-123456789abc/presenters', 'Content-Type: application/json', '', '{"id":"12345678-1234-1234-1234-123456789abc","email":"unknown@example.com"}')
        ($result.Warnings -contains 'literal_guid_in_url_needs_review') | Should Be $true
        ($result.Warnings -contains 'literal_guid_in_body_needs_review') | Should Be $true
        ($result.Warnings -contains 'literal_email_needs_review') | Should Be $true
    }

    It 'flags GET requests with bodies and invalid JSON for review' {
        $result = ConvertFrom-HttpExample @('GET /me', 'Content-Type: application/json', '', '{"name": "example" // comment', '}')
        ($result.Warnings -contains 'get_with_body_needs_review') | Should Be $true
        ($result.Warnings -contains 'invalid_json_needs_review') | Should Be $true
    }

    It 'flags binary content types even if the body is a filename' {
        $result = ConvertFrom-HttpExample @('PUT /appCatalogs/teamsApps/123', 'Content-Type: application/zip', '', 'app.zip')
        ($result.Warnings -contains 'binary_content_type_needs_review') | Should Be $true
    }

    It 'compares normalized request fields and case-insensitive header names' {
        $request = ConvertFrom-HttpExample @('GET /users/{user-id}', 'ConsistencyLevel: eventual')
        $expected = [pscustomobject]@{
            Method = 'GET'
            Url = 'https://graph.microsoft.com/v1.0/users/${UserObjectId}'
            Body = ''
            Headers = [pscustomobject]@{ consistencylevel = 'eventual' }
        }
        $differences = Compare-Request $expected $request
        $differences.Count | Should Be 0
        $expected.Body = 'different'
        $differences = Compare-Request $expected $request
        $differences[0] | Should Be 'Body'
    }
}

Describe 'TOC traversal' {
    It 'preserves distinct placements for the same source file' {
        Mock Get-RepositoryFile {
            param($Path, $Revision)
            if ($Path -eq 'api-reference/v1.0/toc.yml') {
                return @'
items:
- name: API v1.0 reference
  items:
  - name: First
    items:
    - name: List
      href: ../../api/shared.md
  - name: Second
    items:
    - name: List
      href: ../../api/shared.md
'@
            }
            throw "Unexpected path: $Path"
        }
        Import-Module powershell-yaml
        $pages = @(Get-TocPages 'abc')
        $pages.Count | Should Be 2
        ($pages[0].Path -join '/') | Should Be 'v1.0/First/List'
        ($pages[1].Path -join '/') | Should Be 'v1.0/Second/List'
        $pages[0].Source | Should Be $pages[1].Source
    }

    It 'keeps a page that has both its own reference and nested items' {
        Mock Get-RepositoryFile {
            return @'
items:
- name: API v1.0 reference
  items:
  - name: Parent
    href: ../../api/parent.md
    items:
    - name: Child
      href: ../../api/child.md
'@
        }
        Import-Module powershell-yaml
        $pages = @(Get-TocPages 'abc')
        $pages.Count | Should Be 2
        @($pages | Where-Object { $_.Source -eq 'api-reference/v1.0/api/parent.md' }).Count | Should Be 1
        @($pages | Where-Object { $_.Source -eq 'api-reference/v1.0/api/child.md' }).Count | Should Be 1
    }
}

Describe 'Yammer end-to-end comparison' {
    It 'matches current Yammer date examples and includes candidates when they are missing' {
        Mock Get-TocPages {
            @(
                [pscustomobject]@{ Path = @('v1.0', 'Reports', 'Microsoft 365 usage reports', 'Report root', 'Viva Engage groups activity', 'Get group detail'); Source = 'api-reference/v1.0/api/reportroot-getyammergroupsactivitydetail.md' },
                [pscustomobject]@{ Path = @('v1.0', 'Reports', 'Microsoft 365 usage reports', 'Report root', 'Viva Engage device usage', 'Get user detail'); Source = 'api-reference/v1.0/api/reportroot-getyammerdeviceusageuserdetail.md' },
                [pscustomobject]@{ Path = @('v1.0', 'Reports', 'Microsoft 365 usage reports', 'Report root', 'Viva Engage activity', 'Get user detail'); Source = 'api-reference/v1.0/api/reportroot-getyammeractivityuserdetail.md' }
            )
        }
        Mock Get-RepositoryFile {
            param($Path, $Revision)
            $case = $yammerDateExamples[$Path]
            return @"
## Examples
### Example 1: Period
#### Request
``````http
GET https://graph.microsoft.com/v1.0/$($case.Prefix)period='D7')
``````
### Example 2: $($case.Example)
#### Request
``````http
GET https://graph.microsoft.com/v1.0/$($case.Prefix)date=2018-03-05)
``````
"@
        }
        $builtIn = Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json'
        $before = (Get-FileHash $builtIn).Hash
        $reportPath = Join-Path $TestDrive 'yammer-comparison.json'
        Invoke-Measurement -ReportPath $reportPath -MaxPages 3 -Seed 1 -Revision ('a' * 40) | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        $expectedIds = @{
            'api-reference/v1.0/api/reportroot-getyammergroupsactivitydetail.md' = 'f5234e3c-5b35-5183-a313-a70e6d99faed'
            'api-reference/v1.0/api/reportroot-getyammerdeviceusageuserdetail.md' = 'b4a6a779-2cc5-5f11-a930-5d68411f99a6'
            'api-reference/v1.0/api/reportroot-getyammeractivityuserdetail.md' = 'ec8e2be1-7b74-5804-9b96-1cbe4a36a9f6'
        }
        foreach ($source in $yammerDateExamples.Keys) {
            $case = $yammerDateExamples[$source]
            $result = @($report.Results | Where-Object { $_.Source -ceq $source -and $_.Example -ceq $case.Example })
            $result.Count | Should Be 1
            $result[0].Status | Should Be 'match'
            $result[0].QueryId | Should Be $expectedIds[$source]
            $result[0].Candidate.Url | Should Be ('https://graph.microsoft.com/v1.0/' + $case.Prefix + 'date=${Date7DayAgo})')
            $result[0].Candidate.Warnings.Count | Should Be 0
            @($report.Results | Where-Object { $_.Status -eq 'existing_query_unmatched' -and $_.QueryId -eq $expectedIds[$source] }).Count | Should Be 0
        }

        $index = Get-QueryIndex (Get-Content $builtIn -Raw | ConvertFrom-Json)
        foreach ($nodes in $index.Values) {
            foreach ($node in $nodes) {
                if ($node.Children) {
                    $node.Children = @($node.Children | Where-Object { $_.Id -notin $expectedIds.Values })
                }
            }
        }
        Mock Get-QueryIndex { return $index }
        Invoke-Measurement -ReportPath $reportPath -MaxPages 3 -Seed 1 -Revision ('a' * 40) | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        foreach ($source in $yammerDateExamples.Keys) {
            $case = $yammerDateExamples[$source]
            $result = @($report.Results | Where-Object { $_.Source -ceq $source -and $_.Example -ceq $case.Example })
            $result.Count | Should Be 1
            $result[0].Status | Should Be 'matching_query_count_0'
            $result[0].Candidate.Url | Should Be ('https://graph.microsoft.com/v1.0/' + $case.Prefix + 'date=${Date7DayAgo})')
            $result[0].Candidate.Warnings.Count | Should Be 0
        }
        (Get-FileHash $builtIn).Hash | Should Be $before
    }
}

Describe 'End-to-end comparison' {
    It 'reports matching and unmatched examples without modifying the built-in data' {
        Mock Get-TocPages {
            return [pscustomobject]@{
                Path = @('v1.0', 'Users', 'User', 'List')
                Source = 'api-reference/v1.0/api/test.md'
            }
        }
        Mock Get-RepositoryFile {
            return @'
## Examples
### Example 1: Get all users
#### Request
```http
GET https://graph.microsoft.com/v1.0/users
```
### Example 2: A new example
#### Request
```http
GET https://graph.microsoft.com/v1.0/me
```
'@
        }
        $reportPath = Join-Path $TestDrive 'comparison.json'
        $revision = 'a' * 40
        $before = (Get-FileHash (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json')).Hash
        Invoke-Measurement -ReportPath $reportPath -MaxPages 1 -Seed 1 -Revision $revision | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        $report.SelectedPagePlacements | Should Be 1
        $report.SchemaVersion | Should Be 2
        $report.ExtractorSha256 | Should Be (Get-FileHash $scriptPath -Algorithm SHA256).Hash
        @($report.Results | Where-Object Status -eq 'match').Count | Should Be 1
        @($report.Results | Where-Object Status -eq 'matching_query_count_0').Count | Should Be 1
        @($report.Results | Where-Object Status -eq 'existing_query_unmatched').Count | Should BeGreaterThan 0
        (Get-FileHash (Join-Path $PSScriptRoot '..\..\Data\SampleQuery\BuiltInSampleQuery.json')).Hash | Should Be $before
    }

    It 'does not classify a binary sample as a complete match' {
        Mock Get-TocPages {
            return [pscustomobject]@{ Path = @('v1.0', 'Photo'); Source = 'api-reference/v1.0/api/test.md' }
        }
        Mock Get-QueryIndex {
            $node = [pscustomobject]@{
                Id = 'test'
                Type = 1
                Name = 'Photo'
                Method = 'PUT'
                Url = 'https://graph.microsoft.com/v1.0/me/photo/$value'
                BinaryBodyRequired = $true
                Children = @()
            }
            return @{ ("v1.0`0Photo") = @($node) }
        }
        Mock Get-RepositoryFile {
            return @'
## Examples
### Request
```http
PUT /me/photo/$value
```
'@
        }
        $reportPath = Join-Path $TestDrive 'binary.json'
        Invoke-Measurement -ReportPath $reportPath -MaxPages 1 -Seed 1 -Revision ('a' * 40) | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        $report.Results[0].Status | Should Be 'binary_body_needs_review'
    }

    It 'retains a reviewable candidate for an unimplemented query' {
        Mock Get-TocPages {
            return [pscustomobject]@{ Path = @('v1.0', 'Example'); Source = 'api-reference/v1.0/api/test.md' }
        }
        Mock Get-QueryIndex {
            $node = [pscustomobject]@{
                Id = 'pending'
                Type = 1
                Name = 'Example'
                Method = ''
                Url = ''
                Children = @()
            }
            return @{ ("v1.0`0Example") = @($node) }
        }
        Mock Get-RepositoryFile {
            return @'
# Page title

## Examples
### Request
```http
GET /me
```
'@
        }
        $reportPath = Join-Path $TestDrive 'candidate.json'
        Invoke-Measurement -ReportPath $reportPath -MaxPages 1 -Seed 1 -Revision ('a' * 40) | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        $report.Results[0].Status | Should Be 'existing_query_unimplemented'
        $report.Results[0].QueryId | Should Be 'pending'
        $report.Results[0].SourceLine | Should Be 6
        $report.Results[0].Candidate.Url | Should Be 'https://graph.microsoft.com/v1.0/me'
    }

    It 'does not treat an unrecognized literal path replacement as a clean match' {
        Mock Get-TocPages {
            return [pscustomobject]@{ Path = @('v1.0', 'Action'); Source = 'api-reference/v1.0/api/test.md' }
        }
        Mock Get-QueryIndex {
            $node = [pscustomobject]@{
                Id = 'action'
                Type = 1
                Name = 'Action'
                Method = 'POST'
                Url = 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/{id}'
                Headers = [pscustomobject]@{}
                Body = ''
                Children = @()
            }
            return @{ ("v1.0`0Action") = @($node) }
        }
        Mock Get-RepositoryFile {
            return @'
## Examples
### Request
```http
POST /admin/teams/telephoneNumberManagement/numberAssignments/customOperation
```
'@
        }
        $reportPath = Join-Path $TestDrive 'unsafe-match.json'
        Invoke-Measurement -ReportPath $reportPath -MaxPages 1 -Seed 1 -Revision ('a' * 40) | Out-Null
        $report = Get-Content $reportPath -Raw | ConvertFrom-Json
        $report.Results[0].Status | Should Be 'match_needs_review'
        $report.Results[0].Candidate.OriginalUrl | Should Be 'https://graph.microsoft.com/v1.0/admin/teams/telephoneNumberManagement/numberAssignments/customOperation'
    }
}
