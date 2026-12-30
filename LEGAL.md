# SwiftRip Legal Notes

SwiftRip's own source code and documentation are licensed under the MIT License. See `LICENSE` for the full text.

SwiftRip.app also bundles third-party components that are not part of SwiftRip's own code, and the MIT License does not apply to them:

- **HandBrakeCLI** is licensed under the GNU General Public License version 2. SwiftRip launches it as a separate process, passing arguments and reading its output through pipes; the SwiftRip binary does not link it.
- **libdvdcss** is licensed under the GNU General Public License version 2 or (at your option) any later version. HandBrakeCLI loads it at run time from the app bundle; the SwiftRip binary does not link it.
- **Sparkle** is linked into the SwiftRip app for software updates and is licensed under its own MIT-style license, with its own copyright and notices.

SwiftRip's MIT notice (`LICENSE`), Sparkle's license and notices (`Sparkle_LICENSE`, taken from the pinned Sparkle commit), the GPL license texts (`HandBrake_COPYING`, `libdvdcss_COPYING`), and the licenses of the libraries inside HandBrakeCLI (`HandBrake_LIBRARY_LICENSES`) ship in the app's resources, which the app's **Show Licenses** command opens.

Releases published before this license change keep the license they shipped with; the MIT License applies to SwiftRip's own code from this change forward.

## Purpose

SwiftRip is intended to help users make personal backup or archival copies of DVDs they own or otherwise have the legal right to access and copy.

Users are responsible for complying with the laws that apply in their country, state, or region. Copyright law, anti-circumvention law, backup-copy rights, and format-shifting rules vary by jurisdiction.

## No legal advice

This project does not provide legal advice. Nothing in this repository should be interpreted as permission to copy, decrypt, rip, distribute, upload, sell, or share media unless the user already has the legal right to do so.

## Third-party components

HandBrakeCLI, libdvdcss and Sparkle remain under their own copyright notices and license terms, described above. SwiftRip's MIT License does not apply to them.

See `THIRD_PARTY_NOTICES.md` for third-party component information.

## Source availability

SwiftRip's own source code is public in the SwiftRip repository. Whoever distributes a SwiftRip binary must make the complete corresponding source code for the bundled GPL components available as GPLv2 section 3 requires, including the scripts used to build them. Describing a written offer in this repository does not by itself make one.

See `SOURCE_OFFER.md` for source availability information.

## Distribution note

Before distributing a SwiftRip binary, confirm in the final release ZIP that:

- SwiftRip's MIT copyright and permission notice is included;
- Sparkle's copyright, permission and other required notices are included;
- the HandBrakeCLI and libdvdcss license texts are included;
- the licenses of the libraries inside HandBrakeCLI are included; and
- the complete corresponding source for the exact bundled HandBrakeCLI and libdvdcss builds, including their build scripts, is available as GPLv2 requires.

Builds made from SwiftRip 1.7's source or earlier include only the two GPL license texts. SwiftRip 1.8 adds SwiftRip's and Sparkle's, and later builds also list the libraries inside HandBrakeCLI. Still check the notices in the final ZIP before distributing.
