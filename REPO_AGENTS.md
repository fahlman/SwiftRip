# SwiftRip — Repository Instructions

Read the shared `AGENTS.md` first. `README.md` is the product overview;
`RELEASE_CHECKLIST.md` owns the public-release process.

## Application and tool ownership

- SwiftRip is a macOS DVD-to-M4V app. It checks that the disc the user chooses
  has a VIDEO_TS folder, runs bundled HandBrakeCLI, presents progress, and
  records logs.
- Preserve rip lifecycle semantics: cancellation deletes incomplete output;
  completed and failed output and diagnostic logs remain available. Only a
  finished movie gets the name of one.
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
- Release, update and validation scripts are Swift, in the `Scripts/` package
  (`SwiftRipScriptsCore` holds the file edits and checks; `swiftrip-script`
  holds the commands). Run them as `Scripts/swiftrip-script COMMAND`; the zsh
  launcher only builds and starts the package with the selected Xcode. Test the
  package with `xcrun swift test --package-path Scripts`. What remains in shell
  says why at its top: the launcher, the Xcode build phase
  `Scripts/copy-bundled-tools.zsh`, and `SwiftRip-Tools/Scripts/`, which that
  phase runs to fetch and check the bundled tools.
- `Scripts/swiftrip-script validate-repo` is the repository validation command.
  `Scripts/swiftrip-script fast-check` fetches the bundled tools, analyzes the
  app, runs its unit tests, compiles its screen tests and checks that the copy of
  Sparkle's license is the pinned version's. `FastCheck` in
  `Scripts/Sources/SwiftRipScriptsCore/RepositoryChecks.swift` holds the only
  copy of those `xcodebuild` commands.
- Interactive UI, actual DVDs, sandbox permissions, signing, and updates need
  the separate smoke checks in `RELEASE_CHECKLIST.md` when relevant. A successful
  unit test does not establish those checks.

### Choosing checks for a change

Match the checks to what the change touches. Every PR still gets GitHub CI
automatically; the lists below say what to run or credit beyond that.

- **Documentation only** (Markdown, release notes, legal text; not files the
  app bundles, such as `SwiftRip/Resources/Licenses/` or the root `LICENSE`):
  run `Scripts/swiftrip-script validate-repo`. No additional local build.
- **Settings, toolchain, minimum macOS, dependency pins, workflows, or scripts
  that don't change app behavior:** one fast-check result on the final commit.
  No separate manual app launches, repeat runs or DVD rips.
- **App code:** the fast check, with unit tests covering the change. The hands-on
  checks below are only for a change that touches that behavior.
- **A public release:** follow `RELEASE_CHECKLIST.md` in full. That includes all
  the UI tests.

#### When the UI tests run

The shared rules decide this, in section 4 of `AGENTS.md`: `SwiftRipUITests` runs
when a change affects what people see or click, when it changes those tests, and
before every public release. For every kind of change, SwiftRip's files fit that
rule like this:

- **Every change to the code counts,** even a rework meant to alter nothing, in
  `SwiftRip/App/`, `SwiftRip/Views/` and `SwiftRip/ViewModels/`, which draw
  SwiftRip's screens or handle their input, and in `SwiftRipUITests/`.
- **Nothing counts in** documents, `.github/`, `Scripts/`, `SwiftRip-Tools/`,
  `SwiftRip/Resources/Licenses/` or `SwiftRipTests/`.
- **Anything else counts only if a screen then shows or does something
  different,** such as a text, a picture, a service, a build setting, or a new
  Xcode or Sparkle. If you can't tell, run them.

For a change, run the tests that cover what it affects, and any it adds or
changes. For a release, run them all. The PR says which ones ran, or why none
had to. A reviewer can still ask for a run by naming what could change on screen.

#### The fast check

CI (`.github/workflows/ci.yml`) runs these on the hosted runner:

```sh
Scripts/swiftrip-script validate-repo
xcrun swift test --package-path Scripts
Scripts/swiftrip-script fast-check
```

If the bundled tools can't be downloaded, the last command still continues: it
builds without them and skips `BundleIntegrityTests`, and the job can still
pass. Tools that download but fail their checks stop it. The reduced run does
not check the bundled tools, preset, license notices or Sparkle configuration.
Before crediting a CI run as the fast check, read its log and confirm:

- the "Fast check" step ends with "Fast check passed, with the bundled tools."
  and `BundleIntegrityTests` ran;
- the tested revision: CI on a PR checks out GitHub's merge of the head into
  the base (`HEAD is now at <sha> Merge <head> into <base>`). If the base has
  moved since, the result counts only if merging the head into the current base
  gives the same tree; otherwise rerun CI;
- the Xcode it printed. A result shows only that Xcode version; it is not
  evidence for a different Xcode, such as the one recorded below.

If anything is missing, record the reduced coverage on the PR, name the
evidence still needed, and reuse only what actually passed.

Running the fast check locally is extra work, not a substitute for CI: book a
time on the shared Mac first, and add
`--derived-data-path .build/DerivedData` (inside the task checkout, ignored by
Git) to `fast-check`. The unit tests run inside the app as their test
host, so a local run starts SwiftRip under XCTest; that is not a separate
manual launch.

#### Screen and hands-on checks

Only when the change touches them, and record each result separately:

- `SwiftRipUITests`: whenever "When the UI tests run" above says so. They drive
  the screen, so the Mac must be hands-off while they run. XCTest closes any
  running app with the tested app's bundle ID, so Debug builds have their own,
  `fahlsing.com.SwiftRip.debug`, and the tests refuse to launch any other build:
  that could close an installed SwiftRip, even during a rip. Get the app from
  `XCUIApplication.testedSwiftRip()`, which launches the app it checked;
  `XCUIApplication()` launches whichever one Xcode is set to. The fast check only
  compiles these tests. To run them in a booked slot, use their own scheme, and
  confirm in the results that the cases ran before claiming UI coverage:
  `xcodebuild test -project SwiftRip.xcodeproj -scheme SwiftRipUITests -destination platform=macOS -derivedDataPath .build/DerivedData`.
  To run only some, add `-only-testing:SwiftRipUITests/CLASS/TEST` for each.
- `.github/workflows/screen-tests.yml` runs all of `SwiftRipUITests` on GitHub's
  Mac, for a pull request that changes the code that always counts, or when it's
  started by hand. It keeps the results and pictures for 30 days, and prints each
  rip's log if a test fails. Then `Scripts/swiftrip-script check-pop-up-menus`
  opens the pop-up menus in Settings the way VoiceOver does. It uses the
  Accessibility permission that GitHub's Mac already gives its shell, and never
  asks for one. It uses and quits only the copy it opened itself (`OwnCopy`), and
  stops if another Debug copy is open. The workflow's SwiftRip is signed for that machine only, without
  the hardened runtime, and disk images stand in for discs and drives. So it says
  nothing about the released app's signing or a real DVD drive.
- The tests take out only a disk image they connected themselves. `DiskImage`
  finds it by its own file, because a name in `/Volumes` or a device can belong
  to someone else's disk. Never eject by either of those in a test. If an image
  can't be taken out, its files stay and the test fails.
- They close only a Finder window that `OpenWindow` says is surely new. A title or
  a count of windows doesn't show that: an older window can get a new tab. If it
  isn't sure, the window stays open.
- `Scripts/swiftrip-script signed-sandbox-rip-smoke --app PATH`: signed-app preflight for
  changes to ripping, HandBrake arguments, bundled tools, sandbox or volume
  access, or signing. It needs a signed app; the DVD and output paths are
  optional. An agent can run the preflight in a booked slot.
- Real-DVD rips (encrypted and unencrypted, as the script and
  `RELEASE_CHECKLIST.md` describe): for the same kinds of change. They need a
  mounted disc and interaction, so Ryan runs them.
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

### Publish paths and release holds

A hold on releasing covers every path below. Before relying on a switch, check
that it's set (`gh workflow list -R fahlman/SwiftRip --all`) and look for
queued or running release jobs (`gh run list -R fahlman/SwiftRip --workflow
release.yml --status in_progress` and `--status queued`), without running a
release. A switch doesn't stop a run that's already past it. Adding a switch
is release work and needs Ryan's task. Checked 2026-12-17: no release job was
queued or running.

| Path | What starts it | Switch the job reads | State on 2026-12-17 |
|---|---|---|---|
| Release SwiftRip (`release.yml`) | Any pushed `v*` tag. No other job pushes one | The workflow's enabled state: `gh workflow disable` / `enable release.yml`. While disabled, no tag (old or new) starts a run and re-runs are blocked; it uses no approval environment | **Disabled** since 2026-12-17 (Ryan's decision); switched on, through the manager, only for a release Ryan says is next, then off again |
| Consume SwiftRip-Tools Update (`consume-tool-update.yml`) | A `swiftrip-tools-updated` repository dispatch, sent by SwiftRip-Tools' Upstream Updates job or by anyone with a token for this repository. It opens a pull request and publishes nothing | The workflow's enabled state: `gh workflow disable` / `enable consume-tool-update.yml`. Its usual sender, SwiftRip-Tools' Upstream Updates, is also disabled, but only this switch stops a manual dispatch | **Disabled** since 2026-12-17 (Ryan's decision); stays off until he decides |
| Publishing by hand (`Scripts/swiftrip-script release-sparkle`, or the zsh `Scripts/release-sparkle.zsh` in an older checkout) | A person or agent running it. It creates the GitHub release, which also creates its tag, and pushes the appcast to `gh-pages`. `--skip-notarization` only skips notarizing: it still publishes. For a local packaging check, use `Scripts/swiftrip-script release-zip --skip-notarization`, which publishes nothing | **None.** Disabling the workflows doesn't stop it. Only the written hold does, and it binds everyone who could run it | Not to be run, except for a release Ryan says is next |
| Appcast on GitHub Pages (`gh-pages` branch) | Pushes to `gh-pages`, normally by Release SwiftRip; Sparkle offers whatever the appcast lists | Branch rules on `gh-pages`, a repository setting (Ryan's) | Publishes on push |

## Toolchain and platforms

Settings inspected on 2026-12-16 in `SwiftRip.xcodeproj/project.pbxproj`,
`.github/workflows/`, and GitHub Actions logs.

- Compiler: Xcode 27.3 (`27C47`) with Apple Swift 6.4.4
  (`swiftlang-6.4.4.3.6`), on the shared Mac and in every GitHub Actions
  workflow. The workflows run on the `xcode-27` runner, whose default Xcode is
  older. `.github/actions/select-xcode` is the one owner of the CI choice: every
  job runs it right after checkout, and
  before any build, signing or update step. It fails unless
  `/Applications/Xcode_27.3.app/Contents/Developer` exists and reports build
  `27C47`, then exports `DEVELOPER_DIR` for the rest of the job. Change that
  action and this line together when upgrading.
- Swift language mode: 6.0 (`SWIFT_VERSION`) for all Swift targets.
- SDK: `SDKROOT = macosx`, with no SDK version pin; builds use Xcode 27.3's
  macOS SDK 27.3 (`26C57` locally).
- Deployment target: macOS 27.0, set at the project level (used by the app and
  UI tests) and on `SwiftRipTests`. This is behind the newest macOS (27.3):
  the `xcode-27` runner image runs macOS 27.0.1, and the unit tests run inside
  the app, so a 27.3 minimum would stop CI from testing. #27 tracks raising it
  once runners run macOS 27.3 or later.
- Architecture: Apple silicon (arm64) only.

The selected local tools are a dated snapshot. Existing project settings describe
current configuration; they do not override the shared latest-stable policy.
Handle upgrades as separate tasks.

## Tools and recovery

Where each tool the commands above need comes from, and how to get it back.
Anything involving a secret, key, certificate or account stays Ryan's to
restore.

| Tool | Where | If it's missing |
|---|---|---|
| Xcode 27.3 (`27C47`), its Swift and SDK | Shared Mac: `/Applications/Xcode.app` (selected by `xcode-select`). CI: `/Applications/Xcode_27.3.app` on the `xcode-27` image, chosen by `.github/actions/select-xcode` | Mac: Ryan reinstalls the release from the Mac App Store or developer.apple.com, then `sudo xcode-select -s` (needs his password). CI: the action fails closed; wait for an image that has it, or update the action and this file together |
| Swift scripts (`Scripts/swiftrip-script`) | Built from `Scripts/Package.swift` on each run by the launcher | Rebuilt automatically; delete `Scripts/.build` if the build is stale |
| `gh` (GitHub CLI) | Shared Mac: MacPorts, `/opt/local/bin/gh`. CI: preinstalled on the runner image | `sudo port install gh` (Ryan's password), then `gh auth login` (Ryan's account) |
| `git`, `zsh`, `ditto`, `codesign`, `spctl`, `xcrun stapler`/`notarytool`, `shasum`, `otool`, `lipo`, `vtool`, `file`, `plutil`, `tar`, `curl`, `xcrun clang` | macOS and Xcode (`/usr/bin`, via `xcrun`) | Come back with macOS or Xcode; reinstall Xcode as above |
| HandBrakeCLI and `libdvdcss.2.dylib` | Checksummed packages from SwiftRip-Tools' GitHub releases, pinned in `SwiftRip-Tools/Manifest/` | `SwiftRip-Tools/Scripts/fetch-swiftrip-tools.zsh` restores and verifies them; the sources and build scripts are in fahlman/SwiftRip-Tools at the pinned tags |
| Sparkle framework, `generate_appcast` and `sign_update` | Swift package pinned in `Package.resolved`; both tools are in Xcode's resolved package artifacts (`SourcePackages/artifacts/sparkle/Sparkle/bin/`) | `xcodebuild -resolvePackageDependencies -project SwiftRip.xcodeproj`, or pass `--generate-appcast PATH` |
| Developer ID Application certificate | Shared Mac: Ryan's login keychain. CI: secrets `DEVELOPER_ID_APPLICATION_P12_BASE64` and `DEVELOPER_ID_APPLICATION_P12_PASSWORD`, with `SWIFTRIP_KEYCHAIN_PASSWORD` | Ryan only: export or reissue from his Apple Developer account |
| Notarization credentials | Shared Mac: keychain profile `SwiftRip Notary`. CI: secrets `SWIFTRIP_NOTARY_APPLE_ID` and `SWIFTRIP_NOTARY_PASSWORD` | Ryan only: `xcrun notarytool store-credentials`, or a new app-specific password |
| Sparkle EdDSA signing key | Shared Mac: Ryan's keychain. CI: secret `SWIFTRIP_SPARKLE_ED_KEY` | Ryan only. It can't be regenerated: a new key breaks updates for every installed copy |
| Automation token | CI secret `SWIFTRIP_AUTOMATION_TOKEN`, used by Consume SwiftRip-Tools Update | Ryan only: issue a new token and update the secret |
