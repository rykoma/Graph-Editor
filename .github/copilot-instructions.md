# Dependency licensing

When adding or updating an external dependency:

- Check the license and third-party notices for the exact package version, including changes to affected transitive dependencies. Do not assume the source repository and distributed package have the same license.
- Distinguish build-only tools, components supplied separately by the platform, and files or code distributed with Graph Editor. Inspect the relevant build or package output when needed.
- Update `THIRD-PARTY-NOTICES.md` with the applicable copyright notices, license texts, third-party notices, versions, and sources. Preserve the upstream text and copyright notices; share a text between components only when appropriate.
- Keep the bundled notices and offline About display consistent with the distributed components. Do not infer that a notice applies or does not apply solely from its presence in a package.
- Report material uncertainty or checks that could not be completed. Do not assume that previous licensing conclusions apply to a new version.
