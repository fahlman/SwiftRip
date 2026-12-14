# SwiftRip Legal Notes

SwiftRip's own source code and documentation are licensed under the MIT License. See `LICENSE` for the full text.

The HandBrakeCLI and libdvdcss binaries bundled in SwiftRip.app are separate programs, not part of SwiftRip's own code. They remain licensed under the GNU General Public License version 2. SwiftRip runs HandBrakeCLI as a separate process and does not link either component into the SwiftRip app itself. Their license texts (`HandBrake_COPYING`, `libdvdcss_COPYING`) ship in the app's resources, which the app's **Show Licenses** command opens.

## Purpose

SwiftRip is intended to help users make personal backup or archival copies of DVDs they own or otherwise have the legal right to access and copy.

Users are responsible for complying with the laws that apply in their country, state, or region. Copyright law, anti-circumvention law, backup-copy rights, and format-shifting rules vary by jurisdiction.

## No legal advice

This project does not provide legal advice. Nothing in this repository should be interpreted as permission to copy, decrypt, rip, distribute, upload, sell, or share media unless the user already has the legal right to do so.

## Third-party components

SwiftRip bundles and invokes third-party GPL components, HandBrakeCLI and libdvdcss. Those components remain under their own copyright notices and license terms; SwiftRip's MIT License does not apply to them.

See `THIRD_PARTY_NOTICES.md` for third-party component information.

## Source availability

SwiftRip's own source code is public. SwiftRip is distributed with corresponding source code and build scripts sufficient to rebuild the GPL-covered components bundled in the app.

See `SOURCE_OFFER.md` for source availability information.

## Distribution note

Before distributing SwiftRip binaries, confirm that the bundled GPL command-line tools and dynamic libraries, their source code, build scripts, license texts, and notices are all included or made available in a GPL-compliant way.
