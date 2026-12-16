# SwiftRip — Repository Instructions

Read the shared `AGENTS.md` first. `README.md` is the product overview;
`RELEASE_CHECKLIST.md` owns the public-release process.

## Application and tool ownership

- SwiftRip is a macOS DVD-to-M4V app. It detects VIDEO_TS volumes, runs bundled
  HandBrakeCLI, presents progress, and records logs.
- Preserve rip lifecycle semantics: cancellation deletes incomplete output;
  completed and failed output and diagnostic logs remain available.
- Bundled tool maintenance belongs to three repositories: SwiftRip-Tools builds
  and packages the tools; SwiftRip-HandBrake carries SwiftRip's HandBrake patch
  (app-bundle libdvdcss loading) in tagged source; SwiftRip-libdvdcss holds the
  tagged VideoLAN libdvdcss source. Follow `Docs/BundledTools.md` when consuming
  updates; do not patch
  downloaded binaries or introduce undeclared Homebrew/MacPorts runtime libraries.
- Tool manifests, package checksums, `THIRD_PARTY_NOTICES.md`, `SOURCE_OFFER.md`,
  and matching source tags must describe the binaries actually shipped.
- Read `SECURITY.md` for vulnerability reporting and `LEGAL.md` for the project's
  existing distribution constraints. Preserve bundled notices and source offers.

## Project and verification

- `SwiftRip.xcodeproj` uses scheme `SwiftRip`; unit tests are `SwiftRipTests`.
- `Scripts/ci-validate-repo.zsh` is the repository validation command. The release
  checklist documents tool restoration and this unit-test command:

  ```sh
  SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT=1 xcodebuild test -project SwiftRip.xcodeproj -scheme SwiftRip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -only-testing:SwiftRipTests
  ```

- Interactive UI, actual DVDs, sandbox permissions, signing, and updates need
  the separate smoke checks in `RELEASE_CHECKLIST.md` when relevant. A successful
  unit test does not establish those checks.

### Choosing checks for a change

Match the checks to what the change touches:

- **Documentation only** (Markdown, release notes, legal text; not files the
  app bundles, such as `SwiftRip/Resources/Licenses/`): run
  `Scripts/ci-validate-repo.zsh`. No build.
- **Settings, toolchain, minimum macOS, dependency pins, workflows, or scripts
  that don't change app behavior:** run the fast check below once on the final
  commit. That's one build with the unit tests, and no UI tests, app launches,
  repeat runs or DVD rips.
- **App code:** run the fast check, with unit tests covering the change. Add
  the screen or hands-on checks below only when the change touches that
  behavior.
- **A public release:** follow `RELEASE_CHECKLIST.md` in full.

The fast check is exactly what CI runs:

```sh
Scripts/ci-validate-repo.zsh
SwiftRip-Tools/Scripts/fetch-swiftrip-tools.zsh
xcodebuild analyze -project SwiftRip.xcodeproj -scheme SwiftRip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT=1 xcodebuild test -project SwiftRip.xcodeproj -scheme SwiftRip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -only-testing:SwiftRipTests
```

A passing GitHub CI run on a PR's exact head is a valid fast-check result for
that commit. Reuse it rather than repeating it on the shared Mac. A local run
needs a booked time on the shared Mac.

Screen and hands-on checks, only when the change touches them:

- `SwiftRipUITests`: for changes to windows, menus, controls, the About or
  Licenses commands, or other on-screen behavior. These drive the screen, so
  the Mac must be hands-off while they run.
- Real-DVD rips and `Scripts/signed-sandbox-rip-smoke.zsh`: for changes to
  ripping, HandBrake arguments, bundled tools, sandbox or volume access, or
  signing. They need a mounted DVD, so Ryan runs them.
- Sparkle update from the previous release: for changes to updating, the
  appcast, or the Sparkle signing key. Ryan runs it on the Mac.

## Distribution

- Follow `Docs/GitHubActionsRelease.md` for the dedicated tag-triggered publisher.
  Public releases are signed, notarized Apple silicon (arm64-only) ZIPs with
  Sparkle appcasts.
- SwiftRip ships for Apple silicon only (fahlman/AgentGuidelines#3): macOS 27
  doesn't run on Intel. Don't reintroduce x86_64 builds, tool packages, or
  `appcast-x86_64.xml` updates.
- Increment Sparkle build numbers; never reuse a published build number. Pin
  Sparkle and tool versions.
- Preserve source tags, tool packages, and release evidence for shipped builds.
  Release scripts and tags publish artifacts and are not routine local checks.

## Toolchain and platforms

Settings inspected on 2026-12-15 in `SwiftRip.xcodeproj/project.pbxproj`,
`.github/workflows/`, and GitHub Actions logs.

- Selected local tools on the shared Mac: Xcode 27.3 (`27C47`), Apple Swift
  6.4.4 (`swiftlang-6.4.4.3.6`), macOS SDK 27.3 (`26C57`). These exact versions
  are not pinned by the project.
- GitHub Actions: CI and release workflows run on the `xcode-27` runner and
  select no Xcode, so they build with the runner image's default Xcode, not the
  local one. On 2026-12-15 the image (`xcode-27-arm64` 20261123.0387) defaulted
  to Xcode 27.1 (`27A9275`) and also carried 27.0 and 27.2; CI printed
  `Xcode 27.1`. The release workflow does not print its Xcode version. Record
  the version a run actually used from its log, and see #27 for moving to 27.3.
- Swift language mode: 6.0 (`SWIFT_VERSION`) for all Swift targets.
- SDK: `SDKROOT = macosx`, with no SDK version pin; builds use the selected
  Xcode's macOS SDK.
- Deployment target: macOS 27.0, set at the project level (used by the app and
  UI tests) and on `SwiftRipTests`.
- Architecture: Apple silicon (arm64) only.

The selected local tools are a dated snapshot. Existing project settings describe
current configuration; they do not override the shared latest-stable policy.
Handle upgrades as separate tasks.
