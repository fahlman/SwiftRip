# SwiftRip-Tools Consumer Files

SwiftRip's tool build, package, publish scripts, patches, and release assets live in:

```text
https://github.com/fahlman/SwiftRip-Tools
```

This directory intentionally keeps only the small consumer-side contract needed by SwiftRip.app:

- pinned package manifests under `Manifest/`
- the artifact fetch script under `Scripts/`
- the artifact verifier that the fetch script runs before it installs a package

The scripts are SwiftRip's own. They began as SwiftRip-Tools' last shell versions, from commit `475651d4d260412a5b868d06121388676b600c07`, and keep only what an app build needs. SwiftRip-Tools now makes the same checks in Swift, in `Verify.swift`, before it publishes a package, so change both when the rules for a tool change. The app build runs the fetch script whenever the manifest or one of these scripts has changed, or the app has no tools yet, so an app gets the tools its manifest names.

GitHub Actions and clean local archive builds restore `HandBrakeCLI` and `libdvdcss.2.dylib` from the checksummed packages referenced in the manifests.
