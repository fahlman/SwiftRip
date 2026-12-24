# GitHub Actions Release Publishing

SwiftRip is distributed directly from GitHub as a signed and notarized macOS ZIP. The release pipeline is entirely GitHub-based, and it's switched off between releases.

## Publishing a release

The Release SwiftRip workflow runs only for tags matching `v*`, and only while it's switched on. A tag pushed while it's off publishes nothing, even after it's switched on again. [`REPO_AGENTS.md`](../REPO_AGENTS.md#publish-paths-and-release-holds) records whether each workflow is on, and who decides.

For a release Ryan has approved, once the steps before it in [`RELEASE_CHECKLIST.md`](../RELEASE_CHECKLIST.md) are done:

1. Switch the workflow on:

   ```sh
   gh workflow enable release.yml -R fahlman/SwiftRip
   ```

2. Push the release's `vVERSION` tag.
3. The workflow builds the Apple silicon app on GitHub's `xcode-27` runner. It signs the app and bundled tools with Developer ID, submits the ZIP to Apple's notary service, staples the ticket, publishes the GitHub release, and updates the Sparkle appcast on `gh-pages`.
4. Once the run has finished, switch the workflow off again:

   ```sh
   gh workflow disable release.yml -R fahlman/SwiftRip
   ```

## Required GitHub secrets

SwiftRip-Tools requires `SWIFTRIP_AUTOMATION_TOKEN`, with write access to SwiftRip-Tools, SwiftRip-HandBrake, SwiftRip-libdvdcss, and repository dispatches to SwiftRip.

SwiftRip requires:

- `SWIFTRIP_AUTOMATION_TOKEN` — pushes an automatic update's branch and opens its pull request, so it needs write access to contents and pull requests.
- `DEVELOPER_ID_APPLICATION_P12_BASE64` — base64-encoded Developer ID Application certificate export.
- `DEVELOPER_ID_APPLICATION_P12_PASSWORD` — password for that certificate export.
- `SWIFTRIP_KEYCHAIN_PASSWORD` — temporary CI keychain password.
- `SWIFTRIP_NOTARY_APPLE_ID` — Apple ID used for notarization.
- `SWIFTRIP_NOTARY_PASSWORD` — app-specific password for notarization.
- `SWIFTRIP_SPARKLE_ED_KEY` — Sparkle signing key.

The release workflow uses its short-lived, repository-scoped `GITHUB_TOKEN` to
create the GitHub release, update `gh-pages`, and request the GitHub Pages build.
Its permissions are limited in the workflow to repository contents and Pages.

The repository's existing release scripts perform the build, signing, notarization, ZIP packaging, GitHub release upload, and appcast publication. The workflow does not require a Mac App Store listing or another release service.

## Automatic updates

Two workflows can propose an update as a pull request, on a branch named `automation/…`. They change no version number, push nothing to `main` and release nothing: CI tests the pull request, it's reviewed like any other, and a release stays a separate decision. Ryan had both switched off in December 2026, and they stay off until he decides otherwise:

- **Consume SwiftRip-Tools Update** takes a new HandBrakeCLI or libdvdcss package when SwiftRip-Tools reports one. [`BundledTools.md`](BundledTools.md) describes it. SwiftRip-Tools' own upstream check is switched off too.
- **Sparkle Updates** checks the official `sparkle-project/Sparkle` repository weekly. When a stable release is newer than the locked version, it proposes the new pin and Sparkle's license from the same commit.

Each proposes an update once, until its branch is deleted.

Dependabot checks weekly for a newer Sparkle and newer GitHub Actions, and opens pull requests too. It doesn't change `SwiftRip/Resources/Licenses/Sparkle_LICENSE`. If Sparkle's license changed, the fast check fails and says where to get the new one; add it to the same pull request.
