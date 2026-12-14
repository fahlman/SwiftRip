# Source Offer

SwiftRip's own source code is licensed under the MIT License (see `LICENSE`). The HandBrakeCLI bundled in SwiftRip.app is licensed under the GNU General Public License version 2, and the bundled libdvdcss under the GNU General Public License version 2 or (at your option) any later version.

This file explains how SwiftRip provides its own source code and the corresponding source code for the GPL-covered third-party components that SwiftRip builds, bundles, or invokes.

## SwiftRip source code

The SwiftRip application source code is available from the SwiftRip project repository:

```text
https://github.com/fahlman/SwiftRip
```

The repository is intended to include the Swift application source, Xcode project files, configuration files, build scripts, legal notices, and documentation needed to inspect, modify, and rebuild SwiftRip.

The bundled tool source/build workspace is maintained separately. The exact SwiftRip-Tools revision whose build scripts and manifest match the tools bundled in the current SwiftRip build is:

```text
https://github.com/fahlman/SwiftRip-Tools/tree/11a279262d223ac65476a1372116a45f5c343ff2
```

This link names a fixed commit, so it does not move when SwiftRip-Tools changes. SwiftRip's tool-update script rewrites it whenever SwiftRip consumes a new tool package. For older releases, check the app tag's `SwiftRipTools/Manifest/` directory for v1.0, or `SwiftRip-Tools/Manifest/` for v1.1 onward. Use `swiftrip-tools.json` for Apple silicon, or `swiftrip-tools-x86_64.json` for Intel where present (through v1.5). Each records the tool package and its checksum. Tool-update release notes, such as those for v1.3, also identify the SwiftRip-Tools revision.

## Third-party source code

SwiftRip may build, bundle, or invoke third-party GPL components, including HandBrakeCLI and libdvdcss.

Major third-party components are listed in `THIRD_PARTY_NOTICES.md`.

## libdvdcss source and build process

SwiftRip-Tools builds libdvdcss from a SwiftRip-controlled source tag that points at VideoLAN upstream source.

The pinned source tag is:

```text
https://github.com/fahlman/SwiftRip-libdvdcss/tree/swiftrip-libdvdcss-1.6.0
```

The build script is:

```text
https://github.com/fahlman/SwiftRip-Tools/blob/11a279262d223ac65476a1372116a45f5c343ff2/Scripts/build-libdvdcss.zsh
```

The top-level tools build script is:

```text
https://github.com/fahlman/SwiftRip-Tools/blob/11a279262d223ac65476a1372116a45f5c343ff2/Scripts/build-swiftrip-tools.zsh
```

The intended generated artifact is:

```text
Artifacts/macos-arm64/libdvdcss.2.dylib
```

Generated source archives, extracted source trees, build folders, and binary artifacts are intentionally not committed to Git. They are produced locally by the build scripts.

## HandBrakeCLI source and build process

SwiftRip uses HandBrakeCLI as the encoding backend. SwiftRip's app-specific HandBrake source pin is tracked in:

```text
https://github.com/fahlman/SwiftRip-HandBrake/tree/swiftrip-handbrake-1.11.2
```

The HandBrake build script and configuration for the bundled build are in the SwiftRip-Tools revision named above. That revision's `Manifest/swiftrip-tools.json` gives the URL and SHA-256 checksum of the packaged tools, which are published as a SwiftRip-Tools GitHub release asset rather than stored in the repository. The patched HandBrake source is at the SwiftRip-HandBrake tag above.

## Binary distribution requirement

If SwiftRip is distributed in binary form with bundled GPL-covered tools or libraries, recipients must be able to obtain the corresponding source code for the exact shipped binaries.

The preferred approach for this project is to make the corresponding app source available through the public SwiftRip repository, the bundled-tool source/build scripts available through the public SwiftRip-Tools repository, and the app-specific third-party source pins available through the public SwiftRip-HandBrake and SwiftRip-libdvdcss repositories. If binary releases are published separately, each release should identify the exact source revision and third-party component versions used to build it.

## Written offer fallback

If a SwiftRip binary is distributed without complete corresponding source accompanying it, the distributor must meet GPLv2 section 3 another way: for example, equivalent access to the source from the same place, or a written source offer valid for the period the GPL requires. This section describes that obligation; it is not itself a written offer.

That offer should provide the complete corresponding machine-readable source code for the bundled GPL-covered components, including build scripts and any project-specific modifications. SwiftRip's own source code remains available from the SwiftRip repository.

## No warranty

SwiftRip and its bundled GPL-covered components are provided without warranty. See `LICENSE` for SwiftRip's MIT warranty disclaimer, and the bundled `HandBrake_COPYING` and `libdvdcss_COPYING` files for the GPLv2 warranty disclaimer that covers those components.
