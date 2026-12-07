# Privacy Policy

## Introduction

Welcome to Graph Editor. This application is committed to protecting your privacy. This Privacy Policy explains how we handle your personal information.

## Information We Do Not Collect

Graph Editor does not collect any personal information such as your name, phone number, or address.

## Information Handling

While Graph Editor itself does not collect personal information, it facilitates communication with Microsoft Graph. These communications may contain personal information depending on your usage and settings. It is important to note that these communications are initiated by the user, who inputs the Microsoft Graph URLs and executes the actions. Therefore, the developer of Graph Editor do not intentionally communicate with Microsoft Graph.

## Data Storage

All communication data sent and received through Microsoft Graph is stored locally on your computer based on your settings. The developer of Graph Editor do not collect or store any of this information.

Saved apps contain user-entered display names, tenant identifiers, application
identifiers, client secret values, notes, and optional expiry dates. All fields
are encrypted using Windows user-scoped data protection and stored in the app's
private local data folder. Graph Editor does not synchronize or export them.
This protects data at rest, not against malicious software running with the
same Windows user permissions. Deleting an entry is not a guarantee of forensic
erasure or deletion of external backups.

The client-secret access token wizard retains the last successfully used
credentials using the same encrypted local storage. Earlier versions stored
secrets in Windows Credential Locker, where account-dependent roaming may
apply. Existing legacy values are read for compatibility until new last-used
credentials have been saved successfully. Only then does Graph Editor remove
the corresponding legacy settings and secrets. If cleanup fails, the app reports
that old credentials may remain and offers a retry. Unrelated credentials are
not removed.

Adding, editing, importing, or loading saved apps does not send credentials or
verification requests to Microsoft Entra ID or Microsoft Graph. The expiry date
is only a user-supplied reminder. Credentials are sent to Microsoft Entra ID
only when the user explicitly requests token acquisition in the wizard.

## User-Initiated Communications

The communications with Microsoft Graph are initiated by the user. Users input the Microsoft Graph URLs and execute the actions themselves. This means that any data transmitted through these communications is solely based on user actions and settings.

## Changes to This Privacy Policy

We may update our Privacy Policy from time to time. We will notify you of any changes by posting the new Privacy Policy on this page.

## Contact Us

If you have any questions about this Privacy Policy, please contact us by submitting an issue on our GitHub repository: https://github.com/rykoma/Graph-Editor/issues