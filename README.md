# SwiftRip

SwiftRip is a small macOS app for ripping DVDs to `.m4v` files.

It bundles the required ripping tools, checks that they are present before starting, shows progress while ripping, and can safely stop an active rip.

## Current features

- Rips the DVD you choose, and checks first that it has a `VIDEO_TS` folder.
- Picks the disc's main movie, as `HandBrakeCLI` judges it.
- Runs bundled `HandBrakeCLI` with the SwiftRip preset.
- Uses bundled `libdvdcss.2.dylib` for encrypted DVD support.
- Shows rip progress.
- Stops an active rip and deletes incomplete output.
- Preserves completed and failed output files.
- Writes rip logs.
- Includes the licenses of the bundled tools and of the libraries inside HandBrakeCLI. **Help → Show Licenses** opens the folder they're in.
- Ships a signed/notarized Apple silicon app ZIP with Sparkle updates.
- Is translated into Dutch, French, German, Italian, Japanese, Korean, Brazilian Portuguese, Russian, Spanish, and Simplified and Traditional Chinese.
- Follows the Mac's light or dark appearance.

## Tests

The unit test suite covers DVD selection, HandBrake arguments, progress parsing, preflight checks, rip lifecycle behavior, cancellation cleanup, logging, and localization formatting. GitHub Actions handles the automated macOS build and release workflow. The macOS UI tests run on a Mac when a change affects what people see or click, when it changes those tests, and before every release. A separate workflow, Screen Tests, also runs them on GitHub's Mac.

## Project docs

- [Release checklist](RELEASE_CHECKLIST.md)
- [Bundled tool maintenance](Docs/BundledTools.md)
- [GitHub Actions release publishing](Docs/GitHubActionsRelease.md)
- [Security policy](SECURITY.md)
- [Support guide](SUPPORT.md)
- [Legal notes](LEGAL.md)
- [Source offer](SOURCE_OFFER.md)
- [Third-party notices](THIRD_PARTY_NOTICES.md)

Process details intentionally live in one place: release steps in the release checklist, bundled tool updates in the bundled tool maintenance note, vulnerability handling in the security policy, and user support intake in the support guide.

## License notes

SwiftRip's own code is licensed under the MIT License; see [LICENSE](LICENSE). The bundled HandBrakeCLI remains under the GNU General Public License version 2, libdvdcss under the GPL version 2 or later, and the linked Sparkle framework under its own license; see [LEGAL.md](LEGAL.md). Review the included COPYING files, [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and [SOURCE_OFFER.md](SOURCE_OFFER.md) before distributing the app.
