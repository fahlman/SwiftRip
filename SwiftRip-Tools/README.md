# SwiftRip-Tools Consumer Files

SwiftRip's tool build, package, publish scripts, patches, and release assets live in:

```text
https://github.com/fahlman/SwiftRip-Tools
```

This directory intentionally keeps only the small consumer-side contract needed by SwiftRip.app:

- pinned package manifests under `Manifest/`
- the artifact fetch script under `Scripts/`
- the artifact verifier that the fetch script runs before it installs a package

The scripts are exact copies of SwiftRip-Tools' own, from commit `4896a2b86b76cb00eb41fe4b0e0d9deb31dccf0a`. Change them there first, then copy all three here again and update this commit. The app build runs the fetch script whenever the manifest or one of these scripts has changed, or the app has no tools yet, so an app gets the tools its manifest names.

GitHub Actions and clean local archive builds restore `HandBrakeCLI` and `libdvdcss.2.dylib` from the checksummed packages referenced in the manifests.
