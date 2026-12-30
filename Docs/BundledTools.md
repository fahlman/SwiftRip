# Bundled Tool Maintenance

SwiftRip consumes reproducible artifacts from the separate `fahlman/SwiftRip-Tools` repository. The app repository should not depend on tools installed through Homebrew, MacPorts, `/usr/local`, `/opt/local`, or another developer's machine state.

For public app releases, use the root [`RELEASE_CHECKLIST.md`](../RELEASE_CHECKLIST.md). This file covers only the bundled HandBrakeCLI and libdvdcss maintenance policy.

## Runtime Contract

The intended app bundle model is documented in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md). At runtime, SwiftRip should use:

- `Contents/MacOS/HandBrakeCLI`
- `Contents/Frameworks/libdvdcss.2.dylib`
- `Contents/Resources/SwiftRip.json`

The expected HandBrake behavior is that bundled `HandBrakeCLI` loads `libdvdcss.2.dylib` from:

```text
@executable_path/../Frameworks/libdvdcss.2.dylib
```

Do not ship a CLI that falls back to `/usr/local/lib/libdvdcss.2.dylib`, `/opt/local/lib/libdvdcss.2.dylib`, or another user-installed path.

## Artifact Manifests

SwiftRip-Tools packages are pinned by architecture:

- `SwiftRip-Tools/Manifest/swiftrip-tools.json` for Apple Silicon.

Those manifests are the app repository's contract with SwiftRip-Tools. The current shipped third-party component versions belong in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) and [`SOURCE_OFFER.md`](../SOURCE_OFFER.md), not in this maintenance note.

## Updating HandBrakeCLI or libdvdcss

The update workflows are switched off, as [`GitHubActionsRelease.md`](GitHubActionsRelease.md#automatic-updates) says. While they're on, they do this by themselves:

1. Detect the new HandBrake or libdvdcss upstream release.
2. Create the matching immutable SwiftRip source tags, applying the single HandBrake app-bundle patch automatically.
3. Build and verify the Apple silicon artifacts.
4. Publish the packages to the SwiftRip-Tools GitHub release.
5. Dispatch the exact tool revision to SwiftRip.
6. Open a pull request in SwiftRip with the new manifest, provenance, and list of the libraries inside HandBrakeCLI.

Before merging that pull request:

- Update the other bundled license notices if the upstream license text or included components changed.
- Confirm its CI run fetched the new tools and ran the app tests with them, as [`REPO_AGENTS.md`](../REPO_AGENTS.md#the-fast-check) says.

Before releasing it, run the signed real-DVD smoke test in [`RELEASE_CHECKLIST.md`](../RELEASE_CHECKLIST.md).

SwiftRip intentionally consumes the exact tool revision delivered by the automatic update event. The app version tag is the release boundary.
