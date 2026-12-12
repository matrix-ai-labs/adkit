---
name: sdk-upgrade-release
description: >-
  Checks upstream CocoaPods Trunk versions for AdKit iOS adapters (CSJ Ads-CN,
  GDT GDTMobSDK, KS KSAdSDK), upgrades podspecs and synchronized docs/lockfiles,
  verifies native iOS builds and full CI checks, and publishes to pub.dev with
  explicit approval gates. Use when upgrading native ad SDKs or releasing AdKit
  adapter packages.
license: MIT
metadata:
  version: "1.0.0"
---

# AdKit Native SDK Upgrade & Release

Upgrade one or more native iOS ad SDKs in the `adkit` Dart Pub Workspace and
release the affected package(s) to `pub.dev` with zero drift and zero sensitive
data leaks.

## Scope & Adapter Map

| Adapter package | Native Pod(s) | Swift plugin |
| --- | --- | --- |
| `packages/adkit_csj` | `Ads-CN/BUAdSDK`, `Ads-CN/CSJMediation-Only` | `ios/Classes/AdkitCsjPlugin.swift` |
| `packages/adkit_gdt` | `GDTMobSDK` | `ios/Classes/AdkitGdtPlugin.swift` |
| `packages/adkit_ks` | `KSAdSDK` | `ios/Classes/AdkitKsPlugin.swift` |

## Hard Rules

1. **No guessed versions**: Always run `scripts/check_sdk_versions.py` to
   discover current repo versions, `Podfile.lock` versions, `pub.dev` versions,
   and latest pure-numeric stable CocoaPods Trunk versions (never `-beta`/`-rc`).
2. **Minimal, reversible edits**: Only touch packages that actually need an
   upgrade. Never bump unaffected packages or unrelated `Podfile.lock` pods.
3. **Public open-source security (mandatory)**:
   - Never commit personal or device info, machine-local absolute paths (such as
     `/Users/<username>`), credentials, tokens, signing Team IDs, private keys,
     or content from unrelated projects.
   - Review `git status` and `git diff` line by line before every commit.
4. **Two explicit approval gates**:
   - **Gate 1**: Never run `git commit` or `git push` without explicit user
     approval.
   - **Gate 2**: Never run `flutter pub publish` or `git tag`/`git push <tag>`
     until CI is green and the user explicitly approves publishing.

## Workflow

### Step 1: Discover Versions & Compatibility

1. Confirm clean working tree (`git status -sb`) and pull latest `main`.
2. Run the deterministic version matrix script from the repo root:
   ```bash
   python3 .agents/skills/sdk-upgrade-release/scripts/check_sdk_versions.py
   ```
3. For each target SDK with a newer stable version, inspect the upstream
   podspec (via CocoaPods Trunk spec URL or `pod spec cat <Pod>`) and confirm:
   - Minimum iOS deployment target is `<= 13.0` (compatible with AdKit).
   - Required subspec names, frameworks, libraries, and `-ObjC` linker flags
     still match the adapter's `.podspec`.
4. If every target SDK is already at the latest stable version, report the
   table and stop (no unnecessary release).

### Step 2: Update Package Files & Synchronized Docs

For each adapter package being upgraded (patch bump for non-breaking SDK
upgrades; minor/major if Dart public API changes):

1. `packages/<pkg>/ios/<pkg>.podspec`: bump `s.version` and update `s.dependency`
   version constraint(s) to `'~> <NEW_SDK_VER>'`.
2. `packages/<pkg>/pubspec.yaml`: bump `version` to match `s.version`.
3. `packages/<pkg>/CHANGELOG.md`: prepend a `## <NEW_PKG_VER>` entry noting the
   upgraded SDK constraint and verified version.
4. Sync version tables in:
   - `README.md` & `README.en.md` (package version column)
   - `packages/adkit/README.md` & `packages/adkit/README.en.md` (native SDK
     constraint column, if listed)
5. Check whether `pigeons/*_messages.dart`, `lib/src/*_adapter.dart`, or
   `ios/Resources/PrivacyInfo.xcprivacy` require changes (usually no).

### Step 3: Update `Podfile.lock` & Verify Native iOS Build

Run from the repo root (update ONLY the target pod(s)):

```bash
flutter pub get
(cd example && flutter pub get)
(cd example/ios && pod update <PodName> --repo-update)
```

1. Inspect `git diff example/ios/Podfile.lock` and verify **only** the targeted
   adapter version and target SDK pod(s) changed; other SDKs must stay pinned.
2. Build the iOS example without codesigning:
   ```bash
   (cd example && flutter build ios --no-codesign --debug)
   (cd example && flutter build ios --no-codesign --release)
   ```
   - If compilation fails or emits new deprecation warnings, read
     [references/sdk-compatibility-checklist.md](references/sdk-compatibility-checklist.md)
     and inspect the installed headers under `example/ios/Pods/` before making
     minimal Swift adaptations.
3. **Restore Flutter tool side effects**: `flutter build ios` may auto-migrate
   files under `example/ios/`. Restore everything in `example/ios/` **except**
   `example/ios/Podfile.lock`:
   ```bash
   git checkout -- example/ios/Flutter example/ios/Runner example/ios/Runner.xcodeproj example/ios/Podfile
   ```
   Verify with `git status -sb` that only intended files are modified.

### Step 4: Full Verification Suite (Matches `.github/workflows/ci.yml`)

Always run `flutter pub get` before `dart format` (missing `package_config.json`
causes false formatting diffs).

```bash
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos packages/adkit packages/adkit_fake packages/adkit_gdt packages/adkit_csj packages/adkit_ks example
(cd packages/adkit && dart test && dart doc --validate-links)
(cd packages/adkit_gdt && flutter test)
(cd packages/adkit_csj && flutter test)
(cd packages/adkit_ks && flutter test)
(cd example && flutter test)
! git grep -nE '(/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+/|C:\\Users\\|DEVELOPMENT_TEAM\s*=\s*"?[A-Z0-9]{10}|BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{36}|sk-[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16})'
```

Run a pre-commit publish dry-run on each changed package (the only acceptable
warning before committing is "checked-in files are modified in git"):

```bash
(cd packages/<pkg> && flutter pub publish --dry-run)
```

### Step 5: Security Review, Commit & CI (Approval Gate 1)

1. Review `git status` and `git diff` line by line.
2. Summarize the diff, test results, and iOS build results to the user and
   **wait for explicit approval** before committing or pushing.
3. Stage **explicit file paths only** (avoid blind `git add .` in case tools
   touched unrelated files), commit with a Conventional Commit message, push to
   `origin/main`, and verify GitHub Actions (`dart_and_flutter` and `ios_build`)
   both finish green.

### Step 6: Publish to `pub.dev` & Tag (Approval Gate 2)

1. Confirm user approval for publishing.
2. Publish in dependency order: `packages/adkit` first (if modified), then
   modified adapters (`adkit_csj`, `adkit_gdt`, `adkit_ks`, `adkit_fake`).
3. On a clean git tree, verify `0 warnings` before uploading:
   ```bash
   (cd packages/<pkg> && flutter pub publish --dry-run && flutter pub publish --force)
   ```
   - If pub.dev rejects with insufficient permissions, instruct the user to run
     `flutter pub logout` and authenticate with the authorized uploader Google
     account. Never guess credentials.
4. Create and push lightweight tags on the release commit:
   ```bash
   git tag <pkg>-v<NEW_PKG_VER>
   git push origin <pkg>-v<NEW_PKG_VER>
   ```
5. Report the commit hash, published `pub.dev` URLs/versions, tags, and CI
   status.
