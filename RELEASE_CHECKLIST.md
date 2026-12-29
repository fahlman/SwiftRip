# SwiftRip Release Checklist

Use this checklist for every public SwiftRip release, including hotfixes. Stop the release if any item is uncertain enough that future-you would not trust the artifact.

## 1. Confirm the Release Scope

- Confirm the user-facing version to ship.
- Confirm `CURRENT_PROJECT_VERSION` will be higher than every previously published Sparkle build.
- Confirm the release is meant to be public, not a local packaging test.
- Confirm the release still targets the intended minimum macOS version, currently macOS 27.0.
- Confirm the dedicated GitHub Actions release workflow is the intended publisher.
- Confirm any user-facing changes are reflected in `README.md`, `ROADMAP.md`, or release notes as needed.
- Confirm third-party tool versions and the Sparkle pin are the intended versions in `THIRD_PARTY_NOTICES.md`, `SOURCE_OFFER.md`, `SwiftRip-Tools/Manifest/`, and `Package.resolved`.

## 2. Check Repository State

- Work from `main` for a public release.
- Pull the latest remote state.
- Confirm `git status --short --branch` is clean before starting release packaging.
- Confirm GitHub Actions is passing on the release commit.
- Run repository validation:

```sh
Scripts/swiftrip-script validate-repo
```

## 3. Run Local Tests

- Restore bundled tool artifacts for Apple Silicon:

```sh
SwiftRip-Tools/Scripts/fetch-swiftrip-tools.zsh
```

- Run the unit test suite:

```sh
SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT=1 xcodebuild test -project SwiftRip.xcodeproj -scheme SwiftRip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -only-testing:SwiftRipTests
```


## 4. Run the Real App Smoke Test

Run this against a signed release build whenever changes touch ripping, bundled tools, sandbox access, signing, Sparkle, or app lifecycle behavior.

- Launch SwiftRip from a clean install with no saved output folder bookmark.
- Confirm "Use SwiftRip Responsibly" appears first, and that **I Understand** goes on to the output folder.
- Choose an output folder when prompted and confirm Settings shows the same folder.
- Relaunch SwiftRip and confirm the output folder bookmark is reused without a new prompt.
- Select a mounted DVD and confirm macOS asks for removable volume access when expected.
- Rip an encrypted DVD and confirm the output appears in the selected folder.
- Rip a non-encrypted DVD and confirm the output appears in the selected folder.
- During an active rip, reveal the log and confirm HandBrake output is being written live.
- Cancel an active rip and confirm the incomplete output file is deleted.
- Force a rip failure and confirm the failed output and log are preserved for inspection.
- Confirm Reveal Output and Reveal Log work after success and failure.
- Confirm auto-eject runs after a successful rip when enabled, and does not run after failure.
- Eject a disc that another app has a file open on, and confirm SwiftRip says why it couldn't.
- Rip a DVD folder on an external drive with auto-eject on, and confirm Eject stays dimmed and the drive stays connected.
- Confirm the app does not require Homebrew, MacPorts, `/usr/local`, or `/opt/local` runtime libraries.

## 5. Version the Release

- Update `MARKETING_VERSION` for the public version.
- Increment `CURRENT_PROJECT_VERSION` for Sparkle. Never reuse a Sparkle build number.
- Commit and push the version bump.
- Wait for GitHub Actions to pass on the exact release commit.

## 6. Build and Publish Release Artifacts

Before publishing, and before any tag that triggers publishing:

- The first release after 1.8 is the first with a signed appcast. Before it goes live, try its appcast with 1.8 and with the new version.
- If Sparkle changed, confirm `Package.resolved` points to the exact official Sparkle release tag commit and that `SwiftRip/Resources/Licenses/Sparkle_LICENSE` matches that commit's `LICENSE`.
- The publisher (`Scripts/swiftrip-script release-sparkle`) expands the final ZIP after notarization and stops before uploading unless `SwiftRip.app/Contents/Resources` holds `LICENSE` (SwiftRip's MIT notice), `Sparkle_LICENSE`, `HandBrake_COPYING`, and `libdvdcss_COPYING`, each byte-for-byte identical to the copy at the release commit. Publication stays blocked whenever that check cannot run or fails; never publish a ZIP by another route around it.

Prerequisites:

- GitHub Actions release workflow builds a Developer ID signed macOS app.
- GitHub Actions secrets are configured for GitHub release publishing, notarization, and Sparkle signing.
- Sparkle `generate_appcast` available from Xcode's resolved package artifacts.
- The Apple silicon SwiftRip-Tools package available from the pinned manifest.

GitHub Actions release publishing is documented in [`Docs/GitHubActionsRelease.md`](Docs/GitHubActionsRelease.md). Official releases should use the dedicated GitHub Actions tag workflow. Publishing locally is only a fallback for a release Ryan has approved. No workflow switch stops it, and it publishes even with `--skip-notarization`; for a packaging check that publishes nothing, use `Scripts/swiftrip-script release-zip --skip-notarization`. The fallback command does it all: package, notarize, staple, upload the Apple silicon ZIP, generate the Sparkle appcast, and publish it to GitHub Pages:

```sh
Scripts/swiftrip-script release-sparkle --notary-profile "SwiftRip Notary"
```

The expected public artifacts are:

- `SwiftRip-VERSION.zip`
- `https://github.com/fahlman/SwiftRip/releases/tag/vVERSION`
- `https://fahlman.github.io/SwiftRip/appcast.xml`
- a compatibility appcast copy at `appcast-arm64.xml` for previously released builds (`appcast-x86_64.xml` is no longer updated: Intel Macs cannot run macOS 27)

## 7. Verify Published Artifacts

- Confirm the GitHub release points at the intended commit.
- Confirm the Apple silicon ZIP is attached to the release.
- Confirm the generated release manifest exists in `dist/VERSION/`.
- Confirm the appcast references the new version and ZIP.
- Download the published ZIP from GitHub, expand it, and launch the app.
- Confirm Gatekeeper accepts the downloaded app on a clean machine or clean user account.
- Confirm Sparkle updates from the previous public release to the new release.
- Test Sparkle on Apple Silicon.

## 8. Check Source and License Availability

- If HandBrakeCLI or libdvdcss changed, follow [`Docs/BundledTools.md`](Docs/BundledTools.md).
- If Sparkle changed, confirm the release workflow can access the Sparkle signing key.
- Confirm the published ZIP still contains the four license notices that step 6 checked before upload.
- Confirm `THIRD_PARTY_NOTICES.md` lists the exact HandBrake and libdvdcss versions shipped.
- Confirm `SOURCE_OFFER.md` points to the matching SwiftRip, SwiftRip-Tools, SwiftRip-HandBrake, and SwiftRip-libdvdcss sources.
- Confirm SwiftRip-Tools release assets and checksums match the manifests consumed by this repository.
- Do not delete release-critical source tags, tool packages, or source-offer documentation for shipped binaries.

## 9. After Release

- Confirm GitHub Actions remains green after the release commit.
- Watch GitHub issues for install, update, sandbox, and DVD read failures.
- If a serious release problem appears, prefer publishing a fixed release with a higher `CURRENT_PROJECT_VERSION`.

## Broken Release Response

If a published update should no longer be offered:

- Preserve the released source, tags, and license trail.
- Remove or replace the bad entry from the published Sparkle appcast, then sign it again with Sparkle's `sign_update`. SwiftRip refuses a feed that was changed after it was signed.
- Mark the GitHub release as a prerelease or add a warning to the release notes if users should avoid it.
- Publish a fixed build with a higher `CURRENT_PROJECT_VERSION` as soon as practical.
- Do not silently replace a public binary unless the replacement has the same source, same version, and same intended behavior.
