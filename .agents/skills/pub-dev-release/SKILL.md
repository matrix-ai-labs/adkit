---
name: pub-dev-release
description: >-
  End-to-end workflow for releasing Dart and Flutter workspace packages to
  pub.dev. Use when the user asks to publish, release, or check release
  readiness for pub.dev packages, including checking existing pub.dev versions,
  auditing git/GitHub diff since last publish, bumping versions, podspecs,
  changelogs, and README installation snippets, running pre-publish checks,
  committing/tagging on GitHub, and publishing in dependency order.
license: MIT
metadata:
  version: "1.3.0"
---

# Pub.dev Release Workflow

Follow this workflow whenever checking release readiness or publishing one or
more packages in a Dart/Flutter Pub Workspace to `pub.dev`.

> For native iOS CocoaPods SDK version upgrades (`Ads-CN`, `GDTMobSDK`,
> `KSAdSDK`), use `.agents/skills/sdk-upgrade-release/SKILL.md` instead.

## Workspace Package Map

| Package | Type | Publish command | Native podspec |
| --- | --- | --- | --- |
| `packages/adkit` | Pure Dart (core) | `dart pub publish` | — |
| `packages/adkit_fake` | Pure Dart (test fake) | `dart pub publish` | — |
| `packages/adkit_gdt` | Flutter iOS plugin | `flutter pub publish` | `ios/adkit_gdt.podspec` |
| `packages/adkit_csj` | Flutter iOS plugin | `flutter pub publish` | `ios/adkit_csj.podspec` |
| `packages/adkit_ks` | Flutter iOS plugin | `flutter pub publish` | `ios/adkit_ks.podspec` |

## Hard Rules

1. **No guessed versions**: Always query `pub.dev` live API and read local
   `pubspec.yaml` files before proposing version bumps.
2. **Minimal scope**: Only bump and publish packages with actual unreleased
   changes or updated dependency constraints.
3. **Zero sensitive data leaks**: Never commit or publish personal emails,
   machine-local absolute paths (such as `/Users/<username>`), Apple
   `DEVELOPMENT_TEAM`, tokens, private keys, or real production App/Unit IDs.
4. **Two explicit approval gates**:
   - **Gate 1 (Git)**: Verify `git status`, `git diff`, and `git config`
     identity (`user.name` / `user.email`), then present exact `git add`
     (explicit file paths only—never blind `git add -A` or `git add .`),
     `git commit`, and `git push` commands for explicit user approval.
   - **Gate 2 (Publish & Tag)**: Confirm explicit user approval before running
     irreversible `dart/flutter pub publish --force` or pushing release tags.
     Never push `<pkg>-v<version>` tags before `pub publish --force` succeeds.

---

## 1. Inspect Current `pub.dev` State

For every publishable package in the workspace (skip `example/` or
`publish_to: none` packages):

1. Query `https://pub.dev/api/packages/<package_name>` to check:
   - Whether the package already exists on `pub.dev` or is a first-time release
     (`404` / `NoSuchKey`).
   - Current `latest.version` and its UTC `published` timestamp.
2. Compare `pub.dev` `latest.version` against each package's local
   `pubspec.yaml` `version`.

## 2. Inspect Git & GitHub Repository State

1. Check working tree and remote sync:
   ```bash
   git fetch origin --tags
   git status -sb --untracked-files=all
   ```
2. Detect unreleased changes for every already-published package:
   - Inspect `git log --format="%h %ai %s" -- <package_dir>` since the last
     release tag (`<pkg>-v<ver>`) or `pub.dev` UTC timestamp.
   - Classify changes:
     - **Breaking API/config changes**
     - **Bug fixes / features / native code updates**
     - **Documentation-only changes** (`README*`, `CHANGELOG.md`, `example/`)
     - **No changes** (skip re-publishing unless dependency constraints changed)

## 3. Pre-Publish Security & Sensitivity Check

Before bumping, committing, or publishing, scan **both tracked and untracked
(non-ignored)** files:

```bash
! git grep --untracked -nE '(/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+/|C:\\Users\\|DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*"?[A-Z0-9]{10}|BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16})'
```

Also verify:
- No real production App IDs, Ad Unit IDs, or private host app identifiers appear
  in code, tests, examples, or docs.
- Each package's `pub publish --dry-run` file tree contains only intended files.
- If **any** leak risk is found, abort immediately and report the exact file
  path and line numbers.

## 4. Plan Version Bumps & Synchronized Updates

Because `pub.dev` versions are immutable once published:

1. **Bump `version` in `pubspec.yaml`** for every package with unreleased
   changes:
   - Breaking changes: bump minor (`0.x.0`) pre-1.0, or major (`x.0.0`)
     post-1.0.
   - Fixes, features, or doc syncs: bump patch (`0.x.y+1`).
2. **Sync native `.podspec`, Pigeon bindings & `Podfile.lock`** (for Flutter
   iOS plugins):
   - If any `packages/<pkg>/pigeons/*_messages.dart` changed, regenerate Pigeon
     `.g.dart` / `.g.swift` bindings before running checks.
   - Keep `packages/<pkg>/ios/<pkg>.podspec` `s.version` equal to
     `pubspec.yaml` `version`.
   - If any `.podspec` `s.version` changed, run:
     ```bash
     flutter pub get
     (cd example && flutter pub get)
     (cd example/ios && pod install)
     ```
     Verify `git diff example/ios/Podfile.lock` updates **only** the expected
     local adapter pod version(s) without unintentionally drifting upstream SDK
     pods.
3. **Propagate dependency constraints**:
   - If a core package bumps incompatibly (e.g., `adkit` `0.2.x` → `0.3.0`),
     update `dependencies` / `dev_dependencies` in all dependent workspace
     packages and `example/pubspec.yaml`, and include those dependent packages
     in the release.
4. **Update `CHANGELOG.md`** for every package being released (the top heading
   `## <version>` must match `pubspec.yaml` `version`).
5. **Sync all README & workspace references** (prevent version drift):
   - Root `README.md` & `README.en.md`: package version table.
   - Core package `packages/adkit/README.md` & `README.en.md`:
     - Supported adapters / underlying SDK table.
     - Installation `pubspec.yaml` snippet (`dependencies:` /
       `dev_dependencies:` `^x.y.z` lower bounds should reflect the latest
       recommended patch releases).
   - If `packages/adkit/README*` is updated and you want the updated page live
     on `pub.dev` immediately, include `adkit` with a patch bump and
     `CHANGELOG.md` entry.
   - If a brand-new package is added to the workspace, also register it in root
     `pubspec.yaml`, root `CHANGELOG.md`, `example/pubspec.yaml`,
     `.github/workflows/ci.yml`, and `CONTRIBUTING*.md`.
6. **Check `pub.dev` scoring hygiene**:
   - Ensure `homepage`, `repository`, and `issue_tracker` return HTTP `200` on
     `HEAD` requests (repository must be public), and `topics`, `LICENSE`,
     `CHANGELOG.md`, and `example/main.dart` are present and valid.
   - Note: `pub.dev` Pana expects package-level `README.md` to be primarily
     ASCII/English for the full 5/5 README score; keep this trade-off in mind if
     defaulting `README.md` to non-English text.
7. Present the version bump plan to the user for confirmation whenever there are
   multiple valid versioning choices (e.g. `0.2.0` vs `0.1.3`).

## 5. Run Verification & Dry-Run Checks

Always run `flutter pub get` before `dart format` (missing `package_config.json`
causes false formatting diffs):

```bash
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos packages/adkit packages/adkit_fake packages/adkit_gdt packages/adkit_csj packages/adkit_ks example
(cd packages/adkit && dart test && dart doc --validate-links)
(cd packages/adkit_gdt && flutter test)
(cd packages/adkit_csj && flutter test)
(cd packages/adkit_ks && flutter test)
(cd example && flutter test)
```

- When native iOS code or `.podspec` changed, also verify native compilation
  and restore any unintended Flutter tool migrations in `example/ios/`:
  ```bash
  (cd example && flutter build ios --no-codesign --debug)
  (cd example && flutter build ios --no-codesign --release)
  git checkout -- example/ios/Flutter example/ios/Runner example/ios/Runner.xcodeproj example/ios/Podfile
  ```
- Run pre-commit publish dry-run on each package being released:
  - Pure-Dart packages (`adkit`, `adkit_fake`): `dart pub publish --dry-run`
  - Flutter plugins (`adkit_gdt`, `adkit_csj`, `adkit_ks`):
    `flutter pub publish --dry-run`
  - Inspect the listed archive file tree. Before committing, `--dry-run` exits
    `65` solely for `checked-in files are modified in git`; ensure there are
    **zero other warnings**.

## 6. Commit, Push & Verify Clean State (Gate 1)

Publish only from a clean git state so GitHub and `pub.dev` stay in sync:

1. Run `git status --short --untracked-files=all`, review `git diff`, and verify
   `git config user.name` and `git config user.email` match the intended
   repository identity.
2. Present the exact `git add <explicit paths>`, `git commit`, and `git push`
   commands to the user and obtain explicit approval.
3. Execute commit and push to `origin/main`, and confirm GitHub Actions CI is
   green (`dart_and_flutter`, plus `ios_build` when native code/podspecs
   changed).
4. Re-run `dart/flutter pub publish --dry-run` on each target package on the
   clean git tree and confirm **`Package has 0 warnings.`** (exit code `0`).

## 7. Publish in Topological Order & Push Tags (Gate 2)

Publish **base/core packages before dependent packages** so `pub.dev`
server-side dependency resolution succeeds:

1. Confirm explicit user approval for publishing.
2. Publish core package first (if included):
   ```bash
   (cd packages/adkit && dart pub publish --force)
   ```
   *(Note: workspace `dev_dependencies` such as `adkit -> adkit_fake` are
   resolved locally via `resolution: workspace` and do not block uploading
   `adkit` before `adkit_fake`.)*
3. Before publishing dependent packages, verify `https://pub.dev/api/packages/adkit`
   shows the newly published `latest.version`.
4. Publish remaining packages:
   - Pure-Dart: `(cd packages/adkit_fake && dart pub publish --force)`
   - Flutter plugins: `(cd packages/<pkg> && flutter pub publish --force)` for
     `adkit_gdt`, `adkit_csj`, `adkit_ks`.
   - If `pub.dev` rejects with authentication/permission errors, instruct the
     user to run `dart pub logout` / `flutter pub logout` and re-authenticate
     with the authorized uploader account. Never guess credentials.
5. **Only after each package's `pub publish --force` succeeds**, create and push
   one lightweight release tag per successfully published package (never push a
   tag for a package whose upload failed):
   ```bash
   git tag <pkg>-v<version>
   git push origin <pkg>-v<version>
   ```
6. Query `https://pub.dev/api/packages/<pkg>` for every released package to
   confirm `latest.version` and `published` UTC timestamp, then report the
   commit hash, tags, CI status, published versions, and `pub.dev` URLs.
