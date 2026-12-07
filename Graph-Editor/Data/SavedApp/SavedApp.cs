using System;
using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace Graph_Editor.Data.SavedApp
{
    public sealed class AppCredentials
    {
        public string Tenant { get; set; } = "";
        public string ApplicationId { get; set; } = "";
        public string ClientSecret { get; set; } = "";
    }

    public sealed class SavedApp
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public string DisplayName { get; set; } = "";
        public AppCredentials Credentials { get; set; } = new();
        public string Notes { get; set; } = "";
        public DateOnly? SecretExpiry { get; set; }
    }

    internal sealed class SavedAppDocument
    {
        [JsonRequired]
        public int Version { get; set; } = 1;
        [JsonRequired]
        public List<SavedApp> Apps { get; set; } = new();
        public AppCredentials LastUsed { get; set; }
    }

    public sealed class SavedAppSummary
    {
        public Guid Id { get; init; }
        public string DisplayName { get; init; }
        public string Tenant { get; init; }
        public string ApplicationId { get; init; }
        public DateOnly? SecretExpiry { get; init; }
    }
}
