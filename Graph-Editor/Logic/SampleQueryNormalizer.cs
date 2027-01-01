using System;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Graph_Editor.Logic
{
    public static class SampleQueryNormalizer
    {
        public static string NormalizeUrl(string input)
        {
            const string applicationExample = "https://graph.microsoft.com/v1.0/applications(appId='46e6adf4-a9cf-4b60-9390-0ba6fb00bf6b')";
            string output = input;
            if (input.StartsWith(applicationExample, StringComparison.Ordinal) &&
                (input.Length == applicationExample.Length || "/?#".Contains(input[applicationExample.Length])))
            {
                output = input.Substring(0, applicationExample.Length).Replace(applicationExample, "https://graph.microsoft.com/v1.0/applications(appId='{id}')") + input.Substring(applicationExample.Length);
            }
            // Both documented schema extension ID formats contain a domain or generated prefix and a schema name.
            output = Regex.Replace(output, @"(?<=^https://graph\.microsoft\.com/v1\.0/)schemaExtensions/[^/?#$\{\}_]+_[^/?#$\{\}]+(?=/|[?#]|$)", "schemaExtensions/{id}", RegexOptions.IgnoreCase);
            output = Regex.Replace(output, @"^(https://graph\.microsoft\.com/v1\.0/(?:applications|servicePrincipals)/[^/?#]+/synchronization/templates/)(?!delta(?=/|[?#]|$))[^/?#${}]+(?=/|[?#]|$)", "$1{id}", RegexOptions.IgnoreCase);
            return ReplaceSampleUpnToPlaceholder(ReplaceSampleEntryIdToPlaceholder(ReplaceSampleGuidToPlaceholder(ReplaceProperPhrasesToPlaceholders(output))));
        }

        public static string NormalizeUrl(string method, string input)
        {
            TryReplaceDateRange(method, input, out string result);
            return NormalizeUrl(result);
        }

        public static bool TryReplaceDateRange(string method, string input, out string result)
        {
            const string root = "https://graph.microsoft.com/v1.0/";
            foreach (var target in new[] { ("User", "userId"), ("Group", "groupId"), ("Printer", "printerId") })
            {
                string original = root + $"reports/get{target.Item1}ArchivedPrintJobs({target.Item2}='{{id}}',startDateTime=<timestamp>,endDateTime=<timestamp>)";
                if (method == "GET" && input == original)
                {
                    result = root + $"reports/get{target.Item1}ArchivedPrintJobs({target.Item2}='{{id}}',startDateTime=${{DateTimeUtc7DaysAgo}},endDateTime=${{DateTimeUtcNow}})";
                    return true;
                }
            }
            // Exact request URLs from microsoft-graph-docs revision 337c256781c6d50283a79caf44e0de8ff82332fd.
            var rule = method == "GET" ? input switch
            {
                root + "me/reminderView(startDateTime='2017-06-05T10:00:00.0000000',endDateTime='2017-06-11T11:00:00.0000000')" =>
                    ("2017-06-05T10:00:00.0000000", "2017-06-11T11:00:00.0000000", "${DateTime1DayLater10}", "${DateTime3DayLater17}"),
                root + "me/events/AAMkAGVmMDEzMTM4LTZmYWUtNDdkNC1hMDZiLTU1OGY5OTZhYmY4OABGAAAAAAAiQ8W967B7TKBjgx9rVEURBwAiIsqMbYjsT5e-T7KzowPTAAAAAAENAAAiIsqMbYjsT5e-T7KzowPTAAAa_WKzAAA=/instances?startDateTime=2019-04-08T09:00:00.0000000&endDateTime=2019-04-30T09:00:00.0000000&$select=subject,bodyPreview,seriesMasterId,type,recurrence,start,end" =>
                    ("2019-04-08T09:00:00.0000000", "2019-04-30T09:00:00.0000000", "${DateTimeNextMonthStart}", "${DateTimeFollowingMonthStart}"),
                root + "me/calendar/calendarView?startDateTime=2017-01-01T19:00:00-08:00&endDateTime=2017-01-07T19:00:00-08:00" =>
                    ("2017-01-01T19:00:00-08:00", "2017-01-07T19:00:00-08:00", "${DateTimeTomorrowStartWithLocalOffset}", "${DateTime7DaysLaterStartWithLocalOffset}"),
                root + "me/calendarView?startDateTime=2020-01-01T19:00:00-08:00&endDateTime=2020-01-02T19:00:00-08:00" =>
                    ("2020-01-01T19:00:00-08:00", "2020-01-02T19:00:00-08:00", "${DateTimeTomorrowStartWithLocalOffset}", "${DateTime2DaysLaterStartWithLocalOffset}"),
                root + "groups/02bd9fd6-8f93-4758-87c3-1fb73740a315/calendarView?startDateTime=2017-01-01T19:00:00-08:00&endDateTime=2017-10-01T19:00:00.00-08:00" =>
                    ("2017-01-01T19:00:00-08:00", "2017-10-01T19:00:00.00-08:00", "${DateTime1DayLater0}${LocalTimeZoneOffset}", "${DateTime2DayLater0}${LocalTimeZoneOffset}"),
                root + "me/settings/workHoursAndLocations/occurrencesView(startDateTime='2025-12-01T00:00:00Z',endDateTime='2025-12-01T23:59:59Z')" =>
                    ("2025-12-01T00:00:00Z", "2025-12-01T23:59:59Z", "${DateTimeTomorrowLocalDayStartUtc}", "${DateTimeTomorrowLocalDayEndUtc}"),
                root + "reports/getYammerGroupsActivityDetail(date='2018-03-05')" =>
                    ("'2018-03-05'", "", "${Date7DayAgo}", ""),
                root + "reports/getYammerGroupsActivityDetail(date=2018-03-05)" or
                root + "reports/getYammerDeviceUsageUserDetail(date=2018-03-05)" or
                root + "reports/getYammerActivityUserDetail(date=2018-03-05)" =>
                    ("2018-03-05", "", "${Date7DayAgo}", ""),
                root + "auditLogs/signIns?$filter=createdDateTime ge 2024-07-01T00:00:00Z and createdDateTime le 2024-07-14T23:59:59Z" =>
                    ("2024-07-01T00:00:00Z", "2024-07-14T23:59:59Z", "${DateTimeUtc15DaysAgoStart}", "${DateTimeUtc2DaysAgoEnd}"),
                root + "education/reports/speakerAssignmentSubmissions?$filter=submissionDateTime gt 2025-05-28T00:00:00Z and submissionDateTime lt 2025-05-29T00:00:00Z" =>
                    ("2025-05-28T00:00:00Z", "2025-05-29T00:00:00Z", "${DateTimeUtc2DaysAgoStart}", "${DateTimeUtc1DayAgoStart}"),
                root + "education/reports/reflectCheckInResponses?$filter=submitDateTime gt 2025-06-11T00:00:00.000Z and submitDateTime lt 2025-06-12T00:00:00Z" =>
                    ("2025-06-11T00:00:00.000Z", "2025-06-12T00:00:00Z", "${DateTimeUtc2DaysAgoStart}", "${DateTimeUtc1DayAgoStart}"),
                root + "identityGovernance/lifecycleWorkflows/workflows/14879e66-9ea9-48d0-804d-8fea672d0341/runs/40efc576-8100-46eb-92c1-73eb43bb09a4/subjectProcessingResults/summary(startDateTime=2026-05-06T00:00:00Z,endDateTime=2026-05-13T00:00:00Z)" =>
                    ("2026-05-06T00:00:00Z", "2026-05-13T00:00:00Z", "${DateTime8DayAgo0Utc}", "${DateTime1DayAgo0Utc}"),
                root + "education/reports/readingCoachPassages?$filter=practicedAtDateTime gt 2025-06-22T00:00:00Z and practicedAtDateTime lt 2025-06-23T00:00:00Z" =>
                    ("2025-06-22T00:00:00Z", "2025-06-23T00:00:00Z", "${DateTime2DayAgo0Utc}", "${DateTime1DayAgo0Utc}"),
                root + "education/reports/readingAssignmentSubmissions?$filter=submissionDateTime gt 2025-06-10T00:00:00.000Z and submissionDateTime lt 2025-06-11T00:00:00Z" =>
                    ("2025-06-10T00:00:00.000Z", "2025-06-11T00:00:00Z", "${DateTime2DayAgo0Utc}", "${DateTime1DayAgo0Utc}"),
                root + "drives/{drive-id}/items/{item-id}/getActivitiesByInterval(startDateTime='2017-01-01',endDateTime='2017-01-3',interval='day')" =>
                    ("2017-01-01", "2017-01-3", "${LocalDate4DaysAgo}", "${LocalDate1DayAgo}"),
                _ => default
            } : default;

            if (rule.Item1 == null)
            {
                result = input;
                return false;
            }
            result = input.Replace(rule.Item1, rule.Item3);
            if (rule.Item2.Length > 0) result = result.Replace(rule.Item2, rule.Item4);
            return true;
        }

        public static string NormalizeText(string input)
        {
            return ReplaceProperPhrasesToPlaceholders(input);
        }

        public static string NormalizeBody(string method, string url, string body)
        {
            body = NormalizeUserCreationBody(method, url, body);
            if (TryNormalizeExpirationBody(method, url, body, out string expirationBody))
            {
                return expirationBody;
            }
            if (TryNormalizeThanksgivingBody(method, url, body, out string thanksgivingBody))
            {
                return thanksgivingBody;
            }
            if (TryNormalizeMeetingBody(method, url, body, out string meetingBody))
            {
                return meetingBody;
            }
            if (TryNormalizeWorkPlanBody(method, url, body, out string workPlanBody))
            {
                return workPlanBody;
            }
            return NormalizeText(body);
        }

        public static string NormalizeUserCreationBody(string method, string url, string body)
        {
            if (method == "POST" && url == "https://graph.microsoft.com/v1.0/users")
            {
                const string pattern = "(?<!\\\\)\"mailNickname\"\\s*:\\s*\"AdeleV\"";
                try
                {
                    using var document = JsonDocument.Parse(body);
                    if (document.RootElement.ValueKind == JsonValueKind.Object &&
                        document.RootElement.TryGetProperty("mailNickname", out var nickname) &&
                        nickname.ValueKind == JsonValueKind.String && nickname.GetString() == "AdeleV" &&
                        Regex.Matches(body, pattern).Count == 1)
                    {
                        body = Regex.Replace(body, pattern, match => match.Value.Replace("\"AdeleV\"", "\"${SampleInternalUser1MailNickname}\""));
                    }
                }
                catch (JsonException) { }
            }
            return body;
        }

        public static bool TryNormalizeExpirationBody(string method, string url, string body, out string normalizedBody)
        {
            const string root = "https://graph.microsoft.com/v1.0/";
            // Fingerprints of complete request bodies at microsoft-graph-docs-contrib revision 337c256781c6d50283a79caf44e0de8ff82332fd.
            var rule = (method, url) switch
            {
                ("POST", root + "me/messages") => ("19DB17EAA92BD7C32A6C51095CE6194DFABD141DB0FB349A1783BB38E6904314", "2015-12-30T11:00:00.000Z", "${DateTimeUtc7DaysLater}"),
                ("POST", root + "me/messages/AAMkAGE1M2IyNGNmLTI5MTktNDUyZi1iOTVl===/extensions") => ("5BA83C76BFC90D5EC4E2F1770D2F83EA06013F8B1933574DAB1E33E97D6C1D3E", "2015-12-03T10:00:00.000Z", "${DateTimeUtc7DaysLater}"),
                ("POST", root + "groups/f5480dfd-7d77-4d0b-ba2e-3391953cc74a/events/AAMkADVl17IsAAA=/extensions") => ("5117E35C3F28DDAF53A2E19F4284D723BBD6C5BB59D0E9DDAD4FDC6CB1AA4E65", "2015-07-03T13:04:00.000Z", "${DateTimeUtc7DaysLater}"),
                ("POST", root + "groups/37df2ff0-0de0-4c33-8aee-75289364aef6/threads/AAQkADJizZJpEWwqDHsEpV_KA==/posts/AAMkADJiUg96QZUkA-ICwMubAAC1heiSAAA=/reply") => ("4CAD5798CE6F02308CA53602BB1EE1CC606EC74178B2014AEDEB89DA21ACBBF2", "2015-07-03T13:04:00.000Z", "${DateTimeUtc7DaysLater}"),
                ("POST", root + "groups/37df2ff0-0de0-4c33-8aee-75289364aef6/conversations") => ("E2AAD37335547C25C24B8458122620B0BFA9314AE07EF1CBA0ECB4356B3BFBFC", "2016-08-03T11:00:00.000Z", "${DateTimeUtc7DaysLater}"),
                ("PATCH", root + "subscriptions/{id}") => ("94233B87D8DE14F9802A154502E7994C9EBBE5E8F1A054EC0B8CDA66997B0BE5", "2016-11-22T18:23:45.9356913Z", "${DateTimeUtc50MinutesLater}"),
                _ => default
            };
            bool matched = false;
            if (rule.Item1 != null)
            {
                try
                {
                    using var document = JsonDocument.Parse(body);
                    string hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(CanonicalizeExample(document.RootElement))));
                    string token = "\"" + rule.Item2 + "\"";
                    if (hash == rule.Item1 && Regex.Matches(body, Regex.Escape(token)).Count == 1)
                    {
                        body = body.Replace(token, "\"" + rule.Item3 + "\"");
                        matched = true;
                    }
                }
                catch (JsonException) { }
                catch (ArgumentException) { }
            }
            normalizedBody = matched ? NormalizeText(body) : body;
            return matched;
        }

        public static bool TryNormalizeMeetingBody(string method, string url, string body, out string normalizedBody)
        {
            const string root = "https://graph.microsoft.com/v1.0/";
            // SHA-256 of the complete reference JSON (microsoft-graph-docs-contrib
            // 2ceb6e0e4c8a6d3ecf430b4eb3db582287d43638), with object properties sorted
            // and whitespace removed. Update only after reviewing the changed example.
            var rule = method == "POST" ? url switch
            {
                root + "me/events/{id}/tentativelyAccept" => ("6E19D5A252C9AFE5D62B4335F26003AC1B391858A731DC03FCE0940F36576B94", "2019-12-02T18:00:00", "2019-12-02T19:00:00", "${DateTime7DayLater18}", "${DateTime7DayLater19}", false),
                root + "me/events/AAMkAGI1AAAt9AHjAAA=/attachments" => ("87E652A0B7BFD1AC07420CAD04748D042506BE07A0C7F1AD74A6F1A9FEA84E82", "2016-12-02T18:00:00", "2016-12-02T19:00:00", "${DateTime7DayLater18}", "${DateTime7DayLater19}", false),
                root + "me/messages/AAMkpsDRVK/attachments" => ("87E652A0B7BFD1AC07420CAD04748D042506BE07A0C7F1AD74A6F1A9FEA84E82", "2016-12-02T18:00:00", "2016-12-02T19:00:00", "${DateTime7DayLater18}", "${DateTime7DayLater19}", false),
                root + "groups/1848753d-185d-4c08-a4e4-6ee40521d115/threads/AAQkADJUdfolA==/reply" => ("FC83EA38DA450C3BC75D543769966723D44FD8C76BF5C02AFAF7D1058351E70B", "2019-12-02T18:00:00", "2019-12-02T19:00:00", "${DateTime7DayLater18}", "${DateTime7DayLater19}", false),
                root + "groups/01d4ee64-15ce-491e-bad1-b91aa3223df4/events" => ("C0DEE62653B3356C71AFA916D5EB7F2F4469310FD02B2A676EFAB25F6484DA76", "2019-06-16T12:00:00", "2019-06-16T14:00:00", "${DateTime1DayLater12}", "${DateTime1DayLater14}", false),
                root + "me/findMeetingTimes" => ("76820FCC95E8F5AE7399FE6B9925659D94B5BB60C357A282963F802FF1FAE260", "2019-04-16T09:00:00", "2019-04-18T17:00:00", "${DateTime1DayLater9}", "${DateTime3DayLater17}", false),
                root + "solutions/bookingBusinesses/Contosolunchdelivery@contoso.com/appointments" => ("24E4AF449E15B1B011C1568F6489E979930D2F9E034057ED0900730E997AA95E", "2018-05-01T12:00:00.0000000+00:00", "2018-05-01T12:30:00.0000000+00:00", "${DateTime1DayLater12}", "${DateTime1DayLater1230}", true),
                _ => default
            } : default;

            bool matched = false;
            if (rule.Item1 != null)
            {
                try
                {
                    using var document = JsonDocument.Parse(body);
                    string canonical = CanonicalizeExample(document.RootElement);
                    string hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
                    bool exactTokens = Regex.Matches(body, Regex.Escape("\"" + rule.Item2 + "\"")).Count == 1 &&
                        Regex.Matches(body, Regex.Escape("\"" + rule.Item3 + "\"")).Count == 1;
                    if (rule.Item6)
                    {
                        exactTokens = exactTokens && Regex.Matches(body, "\"UTC\"").Count == 2 &&
                            Regex.Matches(body, "\"America/Chicago\"").Count == 2;
                    }
                    else
                    {
                        exactTokens = exactTokens && Regex.Matches(body, "\"Pacific Standard Time\"").Count == 2;
                    }
                    if (hash == rule.Item1 && exactTokens)
                    {
                        body = body.Replace("\"" + rule.Item2 + "\"", "\"" + rule.Item4 + "\"")
                            .Replace("\"" + rule.Item3 + "\"", "\"" + rule.Item5 + "\"");
                        if (rule.Item6)
                        {
                            body = body.Replace("\"UTC\"", "\"${LocalTimeZone}\"")
                                .Replace("\"America/Chicago\"", "\"${LocalTimeZone}\"");
                        }
                        matched = true;
                    }
                }
                catch (JsonException)
                {
                    // Invalid request bodies remain unchanged apart from existing text normalization.
                }
                catch (ArgumentException)
                {
                    // Duplicate JSON properties are ambiguous and must not be transformed.
                }
            }
            normalizedBody = matched ? NormalizeText(body) : body;
            return matched;
        }

        public static bool TryNormalizeThanksgivingBody(string method, string url, string body, out string normalizedBody)
        {
            const string root = "https://graph.microsoft.com/v1.0/me/events";
            // SHA-256 fingerprints of the complete reference examples at revision 337c256781c6d50283a79caf44e0de8ff82332fd.
            var rules = method == "POST" && url == root
                ? new[]
                {
                    ("B232FAB46C86CC76B48471E03FF1DE53CA9331ECE812712D9475A03397E213A1", "2015-11-26T09:00:00", "2015-11-29T21:00:00", "${DateTimeNextThanksGiving9}", "${DateTimeNextThanksGiving3DayLater21}"),
                    ("C370D634832AC26772445440A6EE34B9AC92ADB96063BB902993C807BA0981C4", "2015-11-26T18:00:00", "2015-11-26T23:00:00", "${DateTimeNextThanksGiving18}", "${DateTimeNextThanksGiving23}")
                }
                : Array.Empty<(string, string, string, string, string)>();

            bool matched = false;
            if (rules.Length > 0)
            {
                try
                {
                    using var document = JsonDocument.Parse(body);
                    string canonical = CanonicalizeExample(document.RootElement);
                    string hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
                    foreach (var rule in rules)
                    {
                        bool exactTokens = Regex.Matches(body, Regex.Escape("\"" + rule.Item2 + "\"")).Count == 1 &&
                            Regex.Matches(body, Regex.Escape("\"" + rule.Item3 + "\"")).Count == 1 &&
                            Regex.Matches(body, "\"Pacific Standard Time\"").Count == 2;
                        if (hash == rule.Item1 && exactTokens)
                        {
                            body = body.Replace("\"" + rule.Item2 + "\"", "\"" + rule.Item4 + "\"")
                                .Replace("\"" + rule.Item3 + "\"", "\"" + rule.Item5 + "\"");
                            matched = true;
                            break;
                        }
                    }
                }
                catch (JsonException)
                {
                    // Invalid request bodies remain unchanged apart from existing text normalization.
                }
                catch (ArgumentException)
                {
                    // Duplicate JSON properties are ambiguous and must not be transformed.
                }
            }

            normalizedBody = matched ? NormalizeText(body) : body;
            return matched;
        }

        private static string CanonicalizeExample(JsonElement element)
        {
            if (element.ValueKind == JsonValueKind.Object)
            {
                var properties = element.EnumerateObject().ToArray();
                if (properties.Select(property => property.Name).Distinct(StringComparer.Ordinal).Count() != properties.Length)
                {
                    throw new ArgumentException("Duplicate JSON properties.");
                }
                return "{" + string.Join(",", properties.OrderBy(property => property.Name, StringComparer.Ordinal)
                    .Select(property => JsonSerializer.Serialize(property.Name) + ":" + CanonicalizeExample(property.Value))) + "}";
            }
            if (element.ValueKind == JsonValueKind.Array)
            {
                return "[" + string.Join(",", element.EnumerateArray().Select(CanonicalizeExample)) + "]";
            }
            return JsonSerializer.Serialize(element);
        }

        public static bool TryNormalizeWorkPlanBody(string method, string url, string body, out string normalizedBody)
        {
            const string root = "https://graph.microsoft.com/v1.0/me/settings/workHoursAndLocations/";
            const string occurrence = "{\"start\":{\"dateTime\":\"2025-12-15T00:00:00.0000000\",\"timeZone\":\"Pacific Standard Time\"},\"end\":{\"dateTime\":\"2025-12-15T23:59:59.0000000\",\"timeZone\":\"Pacific Standard Time\"},\"workLocationType\":\"timeOff\",\"timeOffDetails\":{\"subject\":\"Personal Day\",\"isAllDay\":false}}";
            const string recurrence = "{\"start\":{\"dateTime\":\"2025-12-11T09:00:00.0000000\",\"timeZone\":\"Pacific Standard Time\"},\"end\":{\"dateTime\":\"2025-12-11T18:00:00.0000000\",\"timeZone\":\"Pacific Standard Time\"},\"workLocationType\":\"office\",\"recurrence\":{\"pattern\":{\"type\":\"weekly\",\"interval\":1,\"firstDayOfWeek\":\"sunday\",\"daysOfWeek\":[\"thursday\"]},\"range\":{\"type\":\"noEnd\",\"startDate\":\"2025-12-11\",\"recurrenceTimeZone\":\"Pacific Standard Time\"}}}";

            bool isOccurrence = method == "POST" && url == root + "occurrences";
            bool isRecurrence = (method == "POST" && url == root + "recurrences") ||
                (method == "PUT" && url == root + "recurrences/AAkALgAAAAAAHYQDEapmEc2byACqAC-EWg0A62lTFlb-Zkev22NJlM7SMwADaJA3YgAA");

            bool matched = false;
            if (isOccurrence || isRecurrence)
            {
                try
                {
                    string[] requiredTokens = isOccurrence
                        ? new[] { "\"2025-12-15T00:00:00.0000000\"", "\"2025-12-15T23:59:59.0000000\"" }
                        : new[] { "\"2025-12-11T09:00:00.0000000\"", "\"2025-12-11T18:00:00.0000000\"", "\"2025-12-11\"", "\"thursday\"" };
                    bool exactTokens = Array.TrueForAll(requiredTokens, token => body.Contains(token)) &&
                        Regex.Matches(body, "\"Pacific Standard Time\"").Count == (isOccurrence ? 2 : 3);
                    if (exactTokens && JsonNode.DeepEquals(JsonNode.Parse(body), JsonNode.Parse(isOccurrence ? occurrence : recurrence)))
                    {
                        matched = true;
                        if (isOccurrence)
                        {
                            body = body.Replace("2025-12-15T00:00:00.0000000", "${DateTime1DayLater0}")
                                .Replace("2025-12-15T23:59:59.0000000", "${DateTime1DayLater235959}");
                        }
                        else
                        {
                            body = body.Replace("2025-12-11T09:00:00.0000000", "${DateTime0DayLater9}")
                                .Replace("2025-12-11T18:00:00.0000000", "${DateTime0DayLater18}")
                                .Replace("\"2025-12-11\"", "\"${Date0DayLater}\"")
                                .Replace("\"thursday\"", "\"${DayOfWeek0DayLater}\"");
                        }
                    }
                }
                catch (JsonException)
                {
                    // Invalid request bodies remain unchanged apart from existing text normalization.
                }
                catch (ArgumentException)
                {
                    // Duplicate JSON properties are ambiguous and must not be transformed.
                }
            }

            normalizedBody = matched ? NormalizeText(body) : body;
            return matched;
        }

        private static string ReplaceProperPhrasesToPlaceholders(string Input)
        {
            string output = Input.Replace("/users/{id}", "/users/${UserObjectId}");
            output = output.Replace("/users/{user-id}", "/users/${UserObjectId}");
            output = output.Replace("/users/{userId}", "/users/${UserObjectId}");
            output = output.Replace("/users/{id | userPrincipalName}", "/users/${UserObjectId}");
            output = output.Replace("/groups/{group-id}", "/groups/{id}");
            output = output.Replace("/directoryObjects/{object-id}", "/directoryObjects/{id}");
            output = output.Replace("/deletedItems/{object-id}", "/deletedItems/{id}");
            output = output.Replace("/servicePrincipals/{servicePrincipal-id}", "/servicePrincipals/{id}");
            output = output.Replace("/appRoleAssignments/{appRoleAssignment-id}", "/appRoleAssignments/{id}");
            output = output.Replace("/jobs/{jobId}", "/jobs/{id}");
            output = output.Replace("/subscriptions/{subscriptionsId}", "/subscriptions/{id}");
            output = output.Replace("/activities/{activity-id}", "/activities/{id}");
            output = output.Replace("/historyItems/{item-id}", "/historyItems/{id}");
            output = output.Replace("/items/{cloudClipboardItemId}", "/items/{id}");
            output = output.Replace("/windows/{windowsSettingId}", "/windows/{id}");
            output = output.Replace("/subjectRightsRequests/{subjectRightsRequestId}", "/subjectRightsRequests/{id}");
            output = output.Replace("/instances/{windowsSettingInstanceId}", "/instances/{id}");
            output = output.Replace("/connectors/{printConnectorId}", "/connectors/{id}");
            output = output.Replace("/printers/{printerId}", "/printers/{id}");
            output = output.Replace("/jobs/{printJobId}", "/jobs/{id}");
            output = output.Replace("/documents/{printDocumentId}", "/documents/{id}");
            output = output.Replace("/shares/{printerShareId}", "/shares/{id}");
            output = output.Replace("/operations/{printOperationId}", "/operations/{id}");
            output = output.Replace("/services/{printServiceId}", "/services/{id}");
            output = output.Replace("/endpoints/{printServiceEndpointId}", "/endpoints/{id}");
            output = output.Replace("/taskDefinitions/{printTaskDefinitionId}", "/taskDefinitions/{id}");
            output = output.Replace("/taskDefinitions/{taskDefinitionId}", "/taskDefinitions/{id}");
            output = output.Replace("/tasks/{taskId}", "/tasks/{id}");
            output = output.Replace("/taskTriggers/{printTaskTriggerId}", "/taskTriggers/{id}");
            output = output.Replace("/allowedUsers/{userId}", "/allowedUsers/{id}");
            output = output.Replace("/allowedGroups/{groupId}", "/allowedGroups/{id}");
            output = output.Replace("/mobileApps/{mobileAppId}", "/mobileApps/{id}");
            output = output.Replace("/managedEBooks/{managedEBookId}", "/managedEBooks/{id}");
            output = output.Replace("/deviceStates/{deviceInstallStateId}", "/deviceStates/{id}");
            output = output.Replace("/enterpriseCodeSigningCertificates/{enterpriseCodeSigningCertificateId}", "/enterpriseCodeSigningCertificates/{id}");
            output = output.Replace("/iosLobAppProvisioningConfigurations/{iosLobAppProvisioningConfigurationId}", "/iosLobAppProvisioningConfigurations/{id}");
            output = output.Replace("/assignments/{iosLobAppProvisioningConfigurationAssignmentId}", "/assignments/{id}");
            output = output.Replace("/mobileAppConfigurations/{managedDeviceMobileAppConfigurationId}", "/mobileAppConfigurations/{id}");
            output = output.Replace("/assignments/{managedEBookAssignmentId}", "/assignments/{id}");
            output = output.Replace("/assignments/{managedDeviceMobileAppConfigurationAssignmentId}", "/assignments/{id}");
            output = output.Replace("/deviceStatuses/{managedDeviceMobileAppConfigurationDeviceStatusId}", "/deviceStatuses/{id}");
            output = output.Replace("/userStatuses/{managedDeviceMobileAppConfigurationUserStatusId}", "/userStatuses/{id}");
            output = output.Replace("/assignments/{mobileAppAssignmentId}", "/assignments/{id}");
            output = output.Replace("/mobileAppCategories/{mobileAppCategoryId}", "/mobileAppCategories/{id}");
            output = output.Replace("/contentVersions/{mobileAppContentId}", "/contentVersions/{id}");
            output = output.Replace("/files/{mobileAppContentFileId}", "/files/{id}");
            output = output.Replace("/containedApps/{mobileContainedAppId}", "/containedApps/{id}");
            output = output.Replace("/userStateSummary/{userInstallStateSummaryId}", "/userStateSummary/{id}");
            output = output.Replace("/termsAndConditions/{termsAndConditionsId}", "/termsAndConditions/{id}");
            output = output.Replace("/acceptanceStatuses/{termsAndConditionsAcceptanceStatusId}", "/acceptanceStatuses/{id}");
            output = output.Replace("/assignments/{termsAndConditionsAssignmentId}", "/assignments/{id}");
            output = output.Replace("/importedWindowsAutopilotDeviceIdentities/{importedWindowsAutopilotDeviceIdentityId}", "/importedWindowsAutopilotDeviceIdentities/{id}");
            output = output.Replace("/windowsAutopilotDeviceIdentities/{windowsAutopilotDeviceIdentityId}", "/windowsAutopilotDeviceIdentities/{id}");
            output = output.Replace("/deviceCompliancePolicies/{deviceCompliancePolicyId}", "/deviceCompliancePolicies/{id}");
            output = output.Replace("/deviceConfigurations/{deviceConfigurationId}", "/deviceConfigurations/{id}");
            output = output.Replace("/scheduledActionsForRule/{deviceComplianceScheduledActionForRuleId}", "/scheduledActionsForRule/{id}");
            output = output.Replace("/scheduledActionConfigurations/{deviceComplianceActionItemId}", "/scheduledActionConfigurations/{id}");
            output = output.Replace("/deviceStatuses/{deviceComplianceDeviceStatusId}", "/deviceStatuses/{id}");
            output = output.Replace("/assignments/{deviceCompliancePolicyAssignmentId}", "/assignments/{id}");
            output = output.Replace("/deviceCompliancePolicySettingStateSummaries/{deviceCompliancePolicySettingStateSummaryId}", "/deviceCompliancePolicySettingStateSummaries/{id}");
            output = output.Replace("/deviceComplianceSettingStates/{deviceComplianceSettingStateId}", "/deviceComplianceSettingStates/{id}");
            output = output.Replace("/userStatuses/{deviceComplianceUserStatusId}", "/userStatuses/{id}");
            output = output.Replace("/assignments/{deviceConfigurationAssignmentId}", "/assignments/{id}");
            output = output.Replace("/deviceStatuses/{deviceConfigurationDeviceStatusId}", "/deviceStatuses/{id}");
            output = output.Replace("/userStatuses/{deviceConfigurationUserStatusId}", "/userStatuses/{id}");
            output = output.Replace("/iosUpdateStatuses/{iosUpdateDeviceStatusId}", "/iosUpdateStatuses/{id}");
            output = output.Replace("/deviceSettingStateSummaries/{settingStateDeviceSummaryId}", "/deviceSettingStateSummaries/{id}");
            output = output.Replace("/mobileAppTroubleshootingEvents/{mobileAppTroubleshootingEventId}", "/mobileAppTroubleshootingEvents/{id}");
            output = output.Replace("/appLogCollectionRequests/{appLogCollectionRequestId}", "/appLogCollectionRequests/{id}");
            output = output.Replace("/detectedApps/{detectedAppId}", "/detectedApps/{id}");
            output = output.Replace("/managedDevices/{managedDeviceId}", "/managedDevices/{id}");
            output = output.Replace("/logCollectionRequests/{deviceLogCollectionResponseId}", "/logCollectionRequests/{id}");
            output = output.Replace("/windowsMalwareInformation/{windowsMalwareInformationId}", "/windowsMalwareInformation/{id}");
            output = output.Replace("/deviceMalwareStates/{malwareStateForWindowsDeviceId}", "/deviceMalwareStates/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthApplicationPerformanceByAppVersionDetails/{userExperienceAnalyticsAppHealthAppPerformanceByAppVersionDetailsId}", "/userExperienceAnalyticsAppHealthApplicationPerformanceByAppVersionDetails/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthApplicationPerformanceByAppVersionDeviceId/{userExperienceAnalyticsAppHealthAppPerformanceByAppVersionDeviceIdId}", "/userExperienceAnalyticsAppHealthApplicationPerformanceByAppVersionDeviceId/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthApplicationPerformanceByOSVersion/{userExperienceAnalyticsAppHealthAppPerformanceByOSVersionId}", "/userExperienceAnalyticsAppHealthApplicationPerformanceByOSVersion/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthApplicationPerformance/{userExperienceAnalyticsAppHealthApplicationPerformanceId}", "/userExperienceAnalyticsAppHealthApplicationPerformance/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthDeviceModelPerformance/{userExperienceAnalyticsAppHealthDeviceModelPerformanceId}", "/userExperienceAnalyticsAppHealthDeviceModelPerformance/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthDevicePerformance/{userExperienceAnalyticsAppHealthDevicePerformanceId}", "/userExperienceAnalyticsAppHealthDevicePerformance/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthDevicePerformanceDetails/{userExperienceAnalyticsAppHealthDevicePerformanceDetailsId}", "/userExperienceAnalyticsAppHealthDevicePerformanceDetails/{id}");
            output = output.Replace("/userExperienceAnalyticsAppHealthOSVersionPerformance/{userExperienceAnalyticsAppHealthOSVersionPerformanceId}", "/userExperienceAnalyticsAppHealthOSVersionPerformance/{id}");
            output = output.Replace("/userExperienceAnalyticsBaselines/{userExperienceAnalyticsBaselineId}", "/userExperienceAnalyticsBaselines/{id}");
            output = output.Replace("/userExperienceAnalyticsDevicePerformance/{userExperienceAnalyticsDevicePerformanceId}", "/userExperienceAnalyticsDevicePerformance/{id}");
            output = output.Replace("/userExperienceAnalyticsDeviceScores/{userExperienceAnalyticsDeviceScoresId}", "/userExperienceAnalyticsDeviceScores/{id}");
            output = output.Replace("/userExperienceAnalyticsDeviceStartupHistory/{userExperienceAnalyticsDeviceStartupHistoryId}", "/userExperienceAnalyticsDeviceStartupHistory/{id}");
            output = output.Replace("/userExperienceAnalyticsDeviceStartupProcesses/{userExperienceAnalyticsDeviceStartupProcessId}", "/userExperienceAnalyticsDeviceStartupProcesses/{id}");
            output = output.Replace("/userExperienceAnalyticsMetricHistory/{userExperienceAnalyticsMetricHistoryId}", "/userExperienceAnalyticsMetricHistory/{id}");
            output = output.Replace("/userExperienceAnalyticsModelScores/{userExperienceAnalyticsModelScoresId}", "/userExperienceAnalyticsModelScores/{id}");
            output = output.Replace("/userExperienceAnalyticsScoreHistory/{userExperienceAnalyticsScoreHistoryId}", "/userExperienceAnalyticsScoreHistory/{id}");
            output = output.Replace("/userExperienceAnalyticsWorkFromAnywhereMetrics/{userExperienceAnalyticsWorkFromAnywhereMetricId}", "/userExperienceAnalyticsWorkFromAnywhereMetrics/{id}");
            output = output.Replace("/metricDevices/{userExperienceAnalyticsWorkFromAnywhereDeviceId}", "/metricDevices/{id}");
            output = output.Replace("/userExperienceAnalyticsWorkFromAnywhereModelPerformance/{userExperienceAnalyticsWorkFromAnywhereModelPerformanceId}", "/userExperienceAnalyticsWorkFromAnywhereModelPerformance/{id}");
            output = output.Replace("/detectedMalwareState/{windowsDeviceMalwareStateId}", "/detectedMalwareState/{id}");
            output = output.Replace("/androidManagedAppProtections/{androidManagedAppProtectionId}", "/androidManagedAppProtections/{id}");
            output = output.Replace("/managedAppRegistrations/{managedAppRegistrationId}", "/managedAppRegistrations/{id}");
            output = output.Replace("/defaultManagedAppProtections/{defaultManagedAppProtectionId}", "/defaultManagedAppProtections/{id}");
            output = output.Replace("/iosManagedAppProtections/{iosManagedAppProtectionId}", "/iosManagedAppProtections/{id}");
            output = output.Replace("/managedAppPolicies/{managedAppPolicyId}", "/managedAppPolicies/{id}");
            output = output.Replace("/operations/{managedAppOperationId}", "/operations/{id}");
            output = output.Replace("/managedAppStatuses/{managedAppStatusId}", "/managedAppStatuses/{id}");
            output = output.Replace("/apps/{managedMobileAppId}", "/apps/{id}");
            output = output.Replace("/mdmWindowsInformationProtectionPolicies/{mdmWindowsInformationProtectionPolicyId}", "/mdmWindowsInformationProtectionPolicies/{id}");
            output = output.Replace("/targetedManagedAppConfigurations/{targetedManagedAppConfigurationId}", "/targetedManagedAppConfigurations/{id}");
            output = output.Replace("/assignments/{targetedManagedAppPolicyAssignmentId}", "/assignments/{id}");
            output = output.Replace("/windowsInformationProtectionPolicies/{windowsInformationProtectionPolicyId}", "/windowsInformationProtectionPolicies/{id}");
            output = output.Replace("/exemptAppLockerFiles/{windowsInformationProtectionAppLockerFileId}", "/exemptAppLockerFiles/{id}");
            output = output.Replace("/windowsInformationProtectionAppLearningSummaries/{windowsInformationProtectionAppLearningSummaryId}", "/windowsInformationProtectionAppLearningSummaries/{id}");
            output = output.Replace("/windowsInformationProtectionNetworkLearningSummaries/{windowsInformationProtectionNetworkLearningSummaryId}", "/windowsInformationProtectionNetworkLearningSummaries/{id}");
            output = output.Replace("/deviceEnrollmentConfigurations/{deviceEnrollmentConfigurationId}", "/deviceEnrollmentConfigurations/{id}");
            output = output.Replace("/exchangeConnectors/{deviceManagementExchangeConnectorId}", "/exchangeConnectors/{id}");
            output = output.Replace("/complianceManagementPartners/{complianceManagementPartnerId}", "/complianceManagementPartners/{id}");
            output = output.Replace("/deviceManagementPartners/{deviceManagementPartnerId}", "/deviceManagementPartners/{id}");
            output = output.Replace("/assignments/{enrollmentConfigurationAssignmentId}", "/assignments/{id}");
            output = output.Replace("/mobileThreatDefenseConnectors/{mobileThreatDefenseConnectorId}", "/mobileThreatDefenseConnectors/{id}");
            output = output.Replace("/vppTokens/{vppTokenId}", "/vppTokens/{id}");
            output = output.Replace("/roleAssignments/{deviceAndAppManagementRoleAssignmentId}", "/roleAssignments/{id}");
            output = output.Replace("/roleDefinitions/{roleDefinitionId}", "/roleDefinitions/{id}");
            output = output.Replace("/resourceOperations/{resourceOperationId}", "/resourceOperations/{id}");
            output = output.Replace("/roleAssignments/{roleAssignmentId}", "/roleAssignments/{id}");
            output = output.Replace("/schools/{school-id}", "/schools/{id}");
            output = output.Replace("/classes/{class-id}", "/classes/{id}");
            output = output.Replace("/drives/{drive-id}", "/drives/{id}");
            output = output.Replace("/drives/987def", "/drives/{id}");
            output = output.Replace("/thumbnails/{thumb-id}", "/thumbnails/{id}");
            output = output.Replace("/permissions/{perm-id}", "/permissions/{id}");
            output = output.Replace("/versions/{version-id}", "/versions/{id}");
            output = output.Replace("/bundles/{bundle-id}", "/bundles/{id}");
            output = output.Replace("/children/{item-id}", "/children/{id}");
            output = output.Replace("/domains/{domain-name}", "/domains/{id}");
            output = output.Replace("/accessPackages/{accessPackageId}", "/accessPackages/{id}");
            output = output.Replace("/assignmentRequests/{accessPackageAssignmentRequestId}", "/assignmentRequests/{id}");
            output = output.Replace("/catalogs/{accessPackageCatalogId}", "/catalogs/{id}");
            output = output.Replace("/catalogs/{catalogId}", "/catalogs/{id}");
            output = output.Replace("/connectedOrganizations/{connectedOrganizationId}", "/connectedOrganizations/{id}");
            output = output.Replace("/assignments/{accessPackageAssignmentId}", "/assignments/{id}");
            output = output.Replace("/workflows/{workflowId}", "/workflows/{id}");
            output = output.Replace("/executionScope/{userProcessingResultId}", "/executionScope/{id}");
            output = output.Replace("/reprocessedRuns/{runId}", "/reprocessedRuns/{id}");
            output = output.Replace("/servicePrincipals/{resource-SP-id}", "/servicePrincipals/{id}");
            output = output.Replace("/externalAuthenticationMethods/{externalAuthenticationMethodId}", "/externalAuthenticationMethods/{id}");
            output = output.Replace("/authenticationStrengthPolicies/{authenticationStrengthPolicyId}", "/authenticationStrengthPolicies/{id}");
            output = output.Replace("/policies/{authenticationStrengthPolicyId}", "/policies/{id}");
            output = output.Replace("/riskyUsers/{riskyUserId}", "/riskyUsers/{id}");
            output = output.Replace("/servicePrincipalRiskDetections/{servicePrincipalRiskDetectionId}", "/servicePrincipalRiskDetections/{id}");
            output = output.Replace("/riskyServicePrincipals/{riskyServicePrincipalId}", "/riskyServicePrincipals/{id}");
            output = output.Replace("/domains/{domainsId}", "/domains/{id}");
            output = output.Replace("/certificateBasedAuthConfigurations/{certificateBasedAuthPkiId}", "/certificateBasedAuthConfigurations/{id}");
            output = output.Replace("/certificateAuthorities/{certificateAuthorityDetailId}", "/certificateAuthorities/{id}");
            output = output.Replace("/apiConnectors/{identityApiConnectorId}", "/apiConnectors/{id}");
            output = output.Replace("/webApplicationFirewallProviders/{webApplicationFirewallProviderId}", "/webApplicationFirewallProviders/{id}");
            output = output.Replace("/webApplicationFirewallVerifications/{webApplicationFirewallVerificationModelId}", "/webApplicationFirewallVerifications/{id}");
            output = output.Replace("/sponsors/{sponsorObjectId}", "/sponsors/{id}");
            output = output.Replace("/queries/{auditLogQueryId}", "/queries/{id}");
            output = output.Replace("/ediscoveryCases/{ediscoveryCaseId}", "/ediscoveryCases/{id}");
            output = output.Replace("/searches/{ediscoverySearchId}", "/searches/{id}");
            output = output.Replace("/users/kim@contoso.com", "/users/{id}");
            output = output.Replace("/users/sandeep@contoso.com", "/users/{id}");
            output = output.Replace("/users/anirban@contoso.com", "/users/{id}");
            output = output.Replace("/microsoft.graph.agentUser/{userId}", "/microsoft.graph.agentUser/{id}");
            output = output.Replace("/oneDriveForBusinessBrowseSessions/{oneDriveForBusinessBrowseSessionId}", "/oneDriveForBusinessBrowseSessions/{id}");
            output = output.Replace("/sharePointBrowseSessions/{sharePointBrowseSessionId}", "/sharePointBrowseSessions/{id}");
            output = output.Replace("/alerts/{alert_id}", "/alerts/{id}");
            output = output.Replace("/retentionLabels/{retentionLabelId}", "/retentionLabels/{id}");
            output = output.Replace("/retentionEvents/{retentionEventId}", "/retentionEvents/{id}");
            output = output.Replace("/retentionEventTypes/{retentionEventTypeId}", "/retentionEventTypes/{id}");
            output = output.Replace("/categories/{categoryTemplateId}", "/categories/{id}");
            output = output.Replace("/sites/contoso.sharepoint.com,2C712604-1370-44E7-A1F5-426573FDA80A,2D2244C3-251A-49EA-93A8-39E1C3A060FE", "/sites/{hostname},{id}");
            output = output.Replace("/sites/microsoft.sharepoint.com,b9b0bc03-cbc4-40d2-aba9-2c9dd9821ddf,6a742cee-9216-4db5-8046-13a595684e74", "/sites/{hostname},{id}");
            output = output.Replace("/sites/mycompany.sharepoint.com,8f03a01c-dcfa-4aaf-9be5-b3fb48e538c1,739084f3-c0fa-46ac-b7f8-13b344781ad0", "/sites/{hostname},{id}");
            output = output.Replace("/sites/contoso.sharepoint.com,48f1898f-77d9-4a1b-bddc-1f49bb6dc134,7206fc09-e4af-48b3-8730-ed7321396d7a", "/sites/{hostname},{id}");
            output = output.Replace("/sites/contoso.sharepoint.com:/teams/1drvteam", "/sites/{hostname}:/{server-relative-path}");
            output = output.Replace("/sites/{site-id}", "/sites/{id}");
            output = output.Replace("/sites/{sitesId}", "/sites/{id}");
            output = output.Replace("/categories/{categoryTemplateId}", "/categories/{id}");
            output = output.Replace("/analyzedEmails/{analyzedEmailId}", "/analyzedEmails/{id}");
            output = output.Replace("/lists/{list-id}", "/lists/{id}");
            output = output.Replace("/contentTypes/{contentType-id}", "/contentTypes/{id}");
            output = output.Replace("/columns/{column-id}", "/columns/{id}");
            output = output.Replace("/sites/{siteId}", "/sites/{id}");
            output = output.Replace("/contentTypes/{contentTypeId}", "/contentTypes/{id}");
            output = output.Replace("/pages/{pageId}", "/pages/{id}");
            output = output.Replace("/tasks/{task-id}", "/tasks/{id}");
            output = output.Replace("/plans/{plan-id}", "/plans/{id}");
            output = output.Replace("/resources/{accessPackageResourceId}", "/resources/{id}");
            output = output.Replace("/uploadSessions/{customDataProvidedResourceUploadSessionId}", "/uploadSessions/{id}");
            output = output.Replace("/remoteTenantGroups/{remoteTenantGroupId}", "/remoteTenantGroups/{id}");
            output = output.Replace("/instances/{accessReviewInstanceId}", "/instances/{id}");
            output = output.Replace("/detectionRules/office-encoded-powershell", "/detectionRules/{id}");
            output = output.Replace("/relatedTenants/{relatedTenantId}", "/relatedTenants/{id}");
            output = output.Replace("/teams/19%5bd86ec7f6b247d3b9e519b0bfef5d03%40thread.v2", "/teams/{id}");
            output = output.Replace("/classes/11014", "/classes/{id}");
            output = output.Replace("/jobs/5182", "/jobs/{id}");
            output = output.Replace("Pacific Standard Time", "${LocalTimeZone}").Replace("Eastern Standard Time", "${LocalTimeZone}");
            output = output.Replace("AdeleV@contoso.com", "${SampleInternalUser1Address}", true, null).Replace("Adele Vance", "${SampleInternalUser1Name}");
            output = output.Replace("samanthab@contoso.com", "${SampleInternalUser2Address}", true, null).Replace("Samantha Booth", "${SampleInternalUser2Name}");
            output = output.Replace("DanaS@contoso.com", "${SampleInternalUser3Address}", true, null).Replace("Dana Swope", "${SampleInternalUser3Name}");
            output = output.Replace("AlexW@contoso.com", "${SampleInternalUser4Address}", true, null).Replace("Alex Wilber", "${SampleInternalUser4Name}");
            output = output.Replace("meganb@contoso.com", "${SampleInternalUser5Address}", true, null);
            output = output.Replace("frannis@contoso.com", "${SampleInternalUser6Address}", true, null);
            output = output.Replace("fannyd@contoso.com", "${SampleInternalUser7Address}", true, null);
            output = output.Replace("alexd@contoso.com", "${SampleInternalUser8Address}", true, null).Replace("Alex Darrow", "${SampleInternalUser8Name}");
            output = output.Replace("johndoe@contoso.com", "${SampleInternalUser9Address}", true, null);
            output = output.Replace("amala@contoso.com", "${SampleInternalUser10Address}", true, null);
            output = output.Replace("conrad@contoso.com", "${SampleInternalUser11Address}", true, null);
            output = output.Replace("lothar@contoso.com", "${SampleInternalUser12Address}", true, null);
            output = output.Replace("Terrie@contoso.com", "${SampleInternalUser13Address}", true, null).Replace("Terrie Barrera", "${SampleInternalUser13Name}");
            output = output.Replace("Lauren@contoso.com", "${SampleInternalUser14Address}", true, null).Replace("Lauren Solis", "${SampleInternalUser14Name}");
            output = output.Replace("rufus@contoso.com", "${SampleInternalUser15Address}", true, null);
            output = output.Replace("randiw@contoso.com", "${SampleInternalUser16Address}", true, null).Replace("Randi Welch", "${SampleInternalUser16Name}");
            output = output.Replace("bldg1@contoso.com", "${SamplePlace1Address}", true, null);
            output = output.Replace("bldg2@contoso.com", "${SamplePlace2Address}", true, null);
            output = output.Replace("bldg2@contoso.com", "${SamplePlace2Address}", true, null);
            output = output.Replace("Building1RroomList@contoso.com", "${SampleRoomList1Address}", true, null);
            output = output.Replace("cf100@contoso.com", "${SampleConfRoom1Address}", true, null);
            output = output.Replace("ws100@contoso.com", "${SampleWorkspace1Address}", true, null);
            return output;
        }

        private static string ReplaceSampleGuidToPlaceholder(string Input)
        {
            // Replace GUIDs in various endpoint patterns with {id}
            // Pattern matches endpoints followed by a GUID (with word boundary to handle query params)

            string output = Input;

            // Define endpoint patterns that should have GUIDs replaced with {id}
            string[] endpoints =
            {
                "groups", "deletedItems", "deleteditems", "users", "sites", "drives",
                "applications", "directory", "directoryObjects", "groupSettings", "appManagementPolicies", "servicePrincipals", "tokenLifetimePolicies", "applicationTemplates",
                "teams", "extensionProperties", "federatedIdentityCredentials", "homeRealmDiscoveryPolicies", "targetDeviceGroups",
                "jobs", "ProtectionPolicies", "exchangeProtectionPolicies", "oneDriveForBusinessProtectionPolicies", "sharePointProtectionPolicies", "siteInclusionRules", "driveInclusionRules", "mailboxInclusionRules",
                "protectionUnits", "driveProtectionUnitsBulkAdditionJobs", "mailboxProtectionUnitsBulkAdditionJobs", "siteProtectionUnitsBulkAdditionJobs", "exchangeRestoreSessions", "oneDriveForBusinessRestoreSessions", "sharePointRestoreSessions",
                "driveRestoreArtifactsBulkAdditionRequests", "mailboxRestoreArtifactsBulkAdditionRequests", "siteRestoreArtifactsBulkAdditionRequests",
                "restoreSessions", "serviceApps",
                "masterCategories", "ediscoveryCases", "caseMembers",
                "places", "levels", "fixtures", "sections", "units",
                "subscriptions", "subjectRightsRequests",
                "customQuestions", "customers", "services", "staffMembers",
                "siteLists", "sharedCookies", "cloudPCs", "deviceImages", "provisioningPolicies", "userSettings",
                "connectors",
                "schools", "classes", "assignments", "resources", "categories", "gradingCategories", "assignmentCategories", "submissions", "outcomes",
                "gradingSchemes", "modules", "rubrics",
                "roles", "members",
                "operations",
                "containerTypes", "containerTypeRegistrations","applicationPermissionGrants",
                "recoveryKeys", "devices", "deviceLocalCredentials", "directoryRoles", "directoryRoleTemplates", "settings", "groupSettingTemplates",
                "contacts", "definitions", "instances", "stages", "decisions", "historyDefinitions", "appConsentRequests", "userConsentRequests",
                "accessPackages", "incompatibleAccessPackages", "incompatibleGroups", "accessPackageAssignmentApprovals", "assignmentPolicies",
                "assignmentRequests", "accessPackageAssignmentRequests", "catalogs", "accessPackageCatalogs", "customWorkflowExtensions",
                "connectedOrganizations", "workflows", "tasks", "userProcessingResults", "runs", "taskReports", "executionScope", "reprocessedRuns",
                "taskProcessingResults", "workflowTemplates", "taskDefinitions", "customTaskExtensions", "roleAssignmentScheduleRequests",
                "roleAssignmentSchedules", "roleEligibilityScheduleRequests", "roleEligibilitySchedules",
                "assignmentScheduleRequests", "assignmentSchedules", "eligibilityScheduleRequests", "eligibilitySchedules", "agreements",
                "authenticationEventListeners", "emailMethods", "passwordMethods", "methods", "phoneMethods", "softwareOathMethods",
                "temporaryAccessPassMethods", "authenticationMethodConfigurations", "authenticationStrengthPolicies", "policies",
                "combinationConfigurations", "namedLocations", "templates", "partners", "customAuthenticationExtensions", "fraudProtectionProviders",
                "riskDetections", "riskyUsers", "riskyServicePrincipals", "graph.samlOrWsFedExternalDomainFederation", "federationConfigurations",
                "microsoft.graph.samlOrWsFedExternalDomainFederation", "federationConfiguration", "tenants", "activityBasedTimeoutPolicies",
                "featureRolloutPolicies", "appliesTo", "authenticationEventsFlows", "includeApplications", "apiConnectors",
                "webApplicationFirewallProviders", "delegatedAdminCustomers", "requests",
                "owners", "inheritablePermissions", "approvedClientApps", "microsoft.graph.agentUser",
                "profiles", "profilePropertySettings",
                "userRegistrationDetails", "signIns",
                "simulationAutomations", "trainings", "languageDetails", "sensitivityLabels", "legalholds", "searches",
                "siteSources", "unifiedGroupSources", "userSources", "reviewSets", "cases", "queries", "healthIssues", "sensors",
                "threatAssessmentRequests", "retentionLabels", "authorities", "citations", "departments", "filePlanReferences",
                "subcategories", "availableAccessPackages", "intelligenceProfileIndicators",
                "lists", "pages", "webParts", "sets", "terms", "termStores",
                "recoveryJobs", "recoveryPreviewJobs", "externalOriginResourceConnectors", "subjectProcessingResults",
                "userConfigurations", "teamsApps", "enabledApps", "detectionRules", "crossTenantMigrationJobs", "governanceInvitations",
                "governanceRelationships", "governanceRequests", "governancePolicyTemplates", "calls", "shares", "pullPrintPrinters",
                "lifecyclePolicies", "presences", "participants", "contentSharingSessions", "sessions", "attendanceReports",
                "recordings", "adhocCalls", "presenters", "registrations", "questions"
            };

            foreach (var endpoint in endpoints)
            {
                string pattern = $@"/{endpoint}/[0-9a-fA-F]{{8}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{4}}-[0-9a-fA-F]{{12}}\b";
                string replacement = $"/{endpoint}/{{id}}";
                output = Regex.Replace(output, pattern, replacement, RegexOptions.IgnoreCase);
            }

            return output;
        }

        private static string ReplaceSampleEntryIdToPlaceholder(string Input)
        {
            string output = Input;

            // Define endpoint patterns that should have entry IDs replaced with {id}
            string[] endpoints =
            {
                "messages", "calendars", "events", "attachments", "threads", "posts", "calendarGroups", "calendarPermissions",
                "checkIns", "occurrences", "recurrences", "appointments",
                "issues",
                "communities", "engagementAsyncOperations",
                "connections", "items", "groups", "members",
                "drives", "containers", "deletedContainers", "storageContainers", "permissions", "migrationJobs",
                "administrativeUnits", "subscribedSkus", "organization", "roleDefinitions", "roleAssignments", "roleAssignmentScheduleInstances",
                "roleEligibilityScheduleInstances", "roleManagementPolicies", "rules", "roleManagementPolicyAssignments", "assignmentScheduleInstances",
                "eligibilityScheduleInstances", "appRoleAssignedTo", "appRoleAssignments", "fido2Methods", "microsoftAuthenticatorMethods",
                "platformCredentialMethods", "windowsHelloForBusinessMethods", "oauth2PermissionGrants", "userFlowAttributes", "b2xUserFlows",
                "identityProviders", "userAttributeAssignments", "b2cUserFlows", "languages", "delegatedAdminRelationships", "accessAssignments",
                "mailFolders", "messageRules", "messageTraces", "overrides",
                "notebooks", "sections", "sectionGroups",
                "contacts", "contactFolders",
                "oneDriveForBusinessBrowseSessions", "sharePointBrowseSessions",
                "onPremisesConnections", "sharePointGroups", "mailboxes", "folders", "configurationMonitors", "configurationMonitoringResults",
                "configurationDrifts", "configurationSnapshotJobs",
                "manifests", "acronyms", "bookmarks", "qnas",
                "alerts_v2", "incidents", "simulations", "payloads", "loginPages", "landingPages", "operations", "custodians",
                "noncustodialdatasources", "legalholds", "noncustodialSources", "tags", "identityAccounts", "categories",
                "articles", "articleIndicators", "hosts", "whoisRecords", "hostComponents", "hostCookies", "hostPairs", "hostPorts",
                "hostSslCertificates", "hostTrackers", "intelProfiles", "passiveDnsRecords", "sslCertificates", "subdomains",
                "vulnerabilities", "components",
                "documentSetVersions", "horizontalSections", "columns",
                "buckets",
                "snapshots", "notes", "tasks",
                "numberAssignments", "appDefinitions", "channels", "resourceAccountKeyAuthenticationMethods", "customExtensions", "installedApps",
                "distributionLists", "chats", "callRecords", "onlineMeetings", "webinars", "townhalls",
                "attendanceReports", "onlineMeetingConversations", "recordings", "transcripts"
            };

            foreach (var endpoint in endpoints)
            {
                // Pattern matches: /endpoint/[anything until next / or ? or end of string]
                // [^/\?$]+ means one or more characters that are not /, ?, or $
                // (?!createUploadSession|delete|\$ref) ensures the captured part is not "createUploadSession", "delete", or "$ref"
                string excludedSegments = "createUploadSession|delete|\\$ref|filterByCurrentUser|delta|getOrder|setOrder|getRecentNotebooks|GetNotebookFromWebUrl|detectionRules|getPstnCalls|telephoneNumberManagement|updateNumber|getAllRetainedMessages|getAllMessages|add|remove|archive|unfavorite|markUnread|permanentDelete|applyHold|assignNumber|unassignNumber|microsoft\\.graph\\.user|removeHold|markRead|unarchive|getAllRecordings|getAllTranscripts|getByUserRole|getByUserIdAndRole";
                if (endpoint == "mailFolders")
                {
                    excludedSegments += "|inbox(?=/messageRules(?:/|[?]|$))";
                }

                string pattern = $@"/{endpoint}/(?!{excludedSegments})([^/\?$]+)";
                string replacement = $"/{endpoint}/{{id}}";
                output = Regex.Replace(output, pattern, replacement, RegexOptions.IgnoreCase);
            }

            return output;
        }

        private static string ReplaceSampleUpnToPlaceholder(string Input)
        {
            string output = Input;

            // Define endpoint patterns that should have UPNs replaced with {id}
            string[] endpoints =
            {
                "bookingBusinesses"
            };

            foreach (var endpoint in endpoints)
            {
                // Pattern matches: /endpoint/[UPN format: username@domain]
                // [a-zA-Z0-9._-]+ matches the username part
                // @ is the literal @ symbol
                // [a-zA-Z0-9.-]+ matches the domain part
                // \b ensures word boundary to handle query params
                string pattern = $@"/{endpoint}/[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+\b";
                string replacement = $"/{endpoint}/{{id}}";
                output = Regex.Replace(output, pattern, replacement, RegexOptions.IgnoreCase);
            }

            return output;
        }

    }
}
