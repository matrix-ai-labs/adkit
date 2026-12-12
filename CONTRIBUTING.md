# Contributing to AdKit

**English** | [简体中文](CONTRIBUTING.zh-CN.md)

Thank you for your interest in contributing to AdKit!

## Prerequisites

- Dart SDK `>= 3.7.0` / Flutter `>= 3.24.0`
- Xcode & CocoaPods (for iOS adapter development)

## Workspace Setup

AdKit uses [Dart Pub Workspaces](https://dart.dev/tools/pub/workspaces). From the repository root:

```bash
flutter pub get
```

## Running Checks

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos packages/adkit packages/adkit_fake packages/adkit_gdt packages/adkit_csj packages/adkit_ks example
(cd packages/adkit && dart test)
(cd packages/adkit_gdt && flutter test)
(cd packages/adkit_csj && flutter test)
(cd packages/adkit_ks && flutter test)
(cd example && flutter test)
```

## Regenerating Pigeon Bindings

When modifying files in `packages/<adapter>/pigeons/`:

```bash
cd packages/adkit_gdt
dart run pigeon --input pigeons/gdt_messages.dart
```

## Commit & PR Guidelines

- Follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `chore:`, `test:`).
- Ensure all public APIs have `///` Dartdoc comments (`dart doc` zero warnings).
- Never commit real production App IDs, Ad Unit IDs, or private host application details. Use official test IDs or explicit placeholders (`YOUR_APP_ID`).

## Native SDK Upgrades & Releases

Maintainers can check upstream CocoaPods Trunk versions with `python3 .agents/skills/sdk-upgrade-release/scripts/check_sdk_versions.py` and follow the project-level agent skill in [`.agents/skills/sdk-upgrade-release/SKILL.md`](.agents/skills/sdk-upgrade-release/SKILL.md) for upgrades, iOS build verification, and `pub.dev` releases.
