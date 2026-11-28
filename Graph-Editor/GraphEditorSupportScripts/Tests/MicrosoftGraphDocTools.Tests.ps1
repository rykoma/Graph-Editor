$scriptPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'MicrosoftGraphDocTools.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) {
    throw "Failed to parse ${scriptPath}: $($parseErrors -join '; ')"
}

$functionAst = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-CommitHistoryV2'
}, $true)
if (-not $functionAst) {
    throw 'Get-CommitHistoryV2 was not found.'
}
Invoke-Expression $functionAst.Extent.Text

function Invoke-GitHubApi { throw 'Unexpected GitHub API call.' }
function Get-RepositoryContentUrl { return 'https://example.invalid/toc.yml' }
function Search-FilenameInYaml { throw 'Unexpected TOC lookup.' }

Describe 'Get-CommitHistoryV2 PR exclusions' {
    BeforeEach {
        $script:GitHubOrganization = 'microsoftgraph'
        $script:TargetRepositories = @('microsoft-graph-docs-contrib', 'microsoft-graph-docs')
        $originalAccessToken = Get-Variable AccessTokenCache -Scope Global -ErrorAction SilentlyContinue
        $script:hadAccessToken = $null -ne $originalAccessToken
        $script:originalAccessToken = if ($script:hadAccessToken) { $originalAccessToken.Value } else { $null }
        $global:AccessTokenCache = 'test-token'
        $script:requests = @()
        $script:progressStatuses = @()
        $script:mergedAt = (Get-Date '2026-11-26T12:00:00').ToUniversalTime().ToString('o')
        $script:logPath = Join-Path $TestDrive "$([guid]::NewGuid()).log"

        $script:pullRequests = @{
            'microsoft-graph-docs-contrib' = @(
                [pscustomobject]@{ number = 1234; title = 'Excluded change'; user = @{ login = 'one' }; merged_at = $script:mergedAt; updated_at = $script:mergedAt; html_url = 'https://example.invalid/1234' }
                [pscustomobject]@{ number = 3000; title = 'Shared change'; user = @{ login = 'two' }; merged_at = $script:mergedAt; updated_at = $script:mergedAt; html_url = 'https://example.invalid/3000' }
                [pscustomobject]@{ number = 4000; title = 'Repo sync for protected branch'; user = @{ login = 'learn-build-service-prod[bot]' }; merged_at = $script:mergedAt; updated_at = $script:mergedAt; html_url = 'https://example.invalid/4000' }
            )
            'microsoft-graph-docs' = @(
                [pscustomobject]@{ number = 1234; title = 'Other repository'; user = @{ login = 'three' }; merged_at = $script:mergedAt; updated_at = $script:mergedAt; html_url = 'https://example.invalid/docs-1234' }
                [pscustomobject]@{ number = 5678; title = 'Other excluded change'; user = @{ login = 'four' }; merged_at = $script:mergedAt; updated_at = $script:mergedAt; html_url = 'https://example.invalid/5678' }
            )
        }
        $script:files = @{
            'microsoft-graph-docs-contrib#1234' = @(
                [pscustomobject]@{ filename = 'api-reference/v1.0/api/shared.md'; status = 'modified' }
                [pscustomobject]@{ filename = 'api-reference/v1.0/api/excluded-only.md'; status = 'added' }
            )
            'microsoft-graph-docs-contrib#3000' = @(
                [pscustomobject]@{ filename = 'api-reference/v1.0/api/shared.md'; status = 'modified' }
            )
            'microsoft-graph-docs#1234' = @(
                [pscustomobject]@{ filename = 'api-reference/v1.0/api/other-repo.md'; status = 'modified' }
            )
            'microsoft-graph-docs#5678' = @(
                [pscustomobject]@{ filename = 'api-reference/v1.0/api/docs-excluded.md'; status = 'modified' }
            )
        }

        Mock Invoke-GitHubApi {
            param($Uri, $Method)
            $script:requests += $Uri
            if ($Uri -match '/repos/microsoftgraph/([^/]+)/pulls/([0-9]+)/files\?') {
                return $script:files["$($Matches[1])#$($Matches[2])"]
            }
            if ($Uri -match '/repos/microsoftgraph/([^/]+)/pulls\?') {
                return $script:pullRequests[$Matches[1]]
            }
            throw "Unexpected API URI: $Uri"
        }
        Mock Search-FilenameInYaml { return 'Test TOC' }
        Mock Write-Progress {
            param($Activity, $Status, $PercentComplete, $Completed)
            if ($Status) {
                $script:progressStatuses += "$Activity $Status"
            }
        }
    }

    AfterEach {
        if ($script:hadAccessToken) {
            $global:AccessTokenCache = $script:originalAccessToken
        }
        else {
            Remove-Variable AccessTokenCache -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'preserves existing output and automatic sync filtering when no exclusions are specified' {
        $output = Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath 6>&1 | Out-String

        $output | Should Match 'Excluded change'
        $output | Should Match 'Shared change'
        $output | Should Match 'Other repository'
        $output | Should Match 'Excluded 1 repo-sync PR\(s\) for microsoft-graph-docs-contrib: #4000'
        $output | Should Match 'PRs \(2\):'
        @($script:requests | Where-Object { $_ -match '/pulls/(1234|3000|5678)/files' }).Count | Should Be 4
    }

    It 'excludes only matching repository and number, retaining shared files and same numbers elsewhere' {
        $output = Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath `
            -ExcludePullRequest 'MICROSOFT-GRAPH-DOCS-CONTRIB#1234', 'microsoft-graph-docs-contrib#1234', 'microsoft-graph-docs-contrib#4000', 'microsoft-graph-docs#5678' 6>&1 | Out-String

        $output | Should Match 'shared\.md'
        $output | Should Match 'Shared change'
        $output | Should Match 'Other repository'
        $output | Should Not Match 'excluded-only\.md|Excluded change|Other excluded change|docs-excluded\.md|#4000|#5678'
        $output | Should Not Match 'repo-sync PR'
        $output | Should Match '1 files in 1 PR\(s\)'
        @($script:requests | Where-Object { $_ -match 'microsoft-graph-docs-contrib/pulls/(1234|4000)/files|microsoft-graph-docs/pulls/5678/files' }).Count | Should Be 0
        @($script:requests | Where-Object { $_ -match 'microsoft-graph-docs/pulls/1234/files' }).Count | Should Be 1
        ($script:progressStatuses -join "`n") | Should Not Match 'contrib.*#1234|#4000|#5678'
        $log = Get-Content $script:logPath -Raw
        @([regex]::Matches($log, 'Files: 1, PRs: 1')).Count | Should Be 2
    }

    It 'handles all PRs excluded and valid PRs absent from the date' {
        $output = Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath `
            -ExcludePullRequest 'microsoft-graph-docs-contrib#1234', 'microsoft-graph-docs-contrib#3000', 'microsoft-graph-docs-contrib#4000', 'microsoft-graph-docs#9999' 6>&1 | Out-String

        $output | Should Match 'No merged pull requests found'
        $output | Should Match 'Other repository'
        $output | Should Match 'Other excluded change'
        @($script:requests | Where-Object { $_ -match 'microsoft-graph-docs-contrib/pulls/[0-9]+/files' }).Count | Should Be 0
        Get-Content $script:logPath -Raw | Should Match 'microsoft-graph-docs-contrib.*No merged PRs'
    }

    It 'handles a single returned PR and file without persisting exclusions' {
        $script:pullRequests['microsoft-graph-docs-contrib'] = @()
        $script:pullRequests['microsoft-graph-docs'] = @($script:pullRequests['microsoft-graph-docs'][0])

        $excludedOutput = Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath `
            -ExcludePullRequest 'microsoft-graph-docs#1234' 6>&1 | Out-String
        $excludedOutput | Should Not Match 'Other repository|other-repo\.md'

        $output = Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath 6>&1 | Out-String
        $output | Should Match 'Other repository'
        $output | Should Match 'other-repo\.md'
        @($script:requests | Where-Object { $_ -match 'microsoft-graph-docs/pulls/1234/files' }).Count | Should Be 1
    }

    It 'rejects invalid entries before API calls or log writes' {
        foreach ($invalid in @('', '1234', 'microsoft-graph-docs#0', 'microsoft-graph-docs#-1', 'microsoft-graph-docs#2147483648', 'other-repo#1234', 'microsoft-graph-docs#1234#1')) {
            $errorMessage = $null
            try {
                Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath -ExcludePullRequest $invalid
            }
            catch {
                $errorMessage = $_.Exception.Message
            }
            if ($errorMessage -notmatch 'ExcludePullRequest') {
                throw "Expected an exclusion error for '$invalid', got '$errorMessage'."
            }
        }
        foreach ($invalid in @(@{ Value = @(); Label = 'empty array' }, @{ Value = $null; Label = 'null' })) {
            $errorMessage = $null
            try {
                Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath -ExcludePullRequest $invalid.Value
            }
            catch {
                $errorMessage = $_.Exception.Message
            }
            if ($errorMessage -notmatch 'ExcludePullRequest') {
                throw "Expected an exclusion error for $($invalid.Label), got '$errorMessage'."
            }
        }
        $errorMessage = $null
        try {
            Get-CommitHistoryV2 -Date (Get-Date '2026-11-26') -LogPath $script:logPath -ExcludePullRequest 'microsoft-graph-docs#1234', 'invalid'
        }
        catch {
            $errorMessage = $_.Exception.Message
        }
        $errorMessage | Should Match 'ExcludePullRequest'
        $script:requests.Count | Should Be 0
        Test-Path $script:logPath | Should Be $false
    }
}
