# 为 AdKit 做贡献

[English](CONTRIBUTING.md) | **简体中文**

感谢你对 AdKit 开源项目的关注与贡献！

## 环境要求

- Dart SDK `>= 3.7.0` / Flutter `>= 3.24.0`
- Xcode 与 CocoaPods（开发 iOS 适配器时需要）

## 工作区初始化

AdKit 使用 [Dart Pub Workspaces](https://dart.dev/tools/pub/workspaces)。在仓库根目录执行：

```bash
flutter pub get
```

## 运行检查

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos packages/adkit packages/adkit_fake packages/adkit_gdt packages/adkit_csj packages/adkit_ks example
(cd packages/adkit && dart test)
(cd packages/adkit_gdt && flutter test)
(cd packages/adkit_csj && flutter test)
(cd packages/adkit_ks && flutter test)
(cd example && flutter test)
```

## 重新生成 Pigeon 通信代码

当修改 `packages/<adapter>/pigeons/` 下的接口定义文件后：

```bash
cd packages/adkit_gdt
dart run pigeon --input pigeons/gdt_messages.dart
```

## 提交与 PR 规范

- 遵循 [Conventional Commits](https://www.conventionalcommits.org/) 规范（`feat:`、`fix:`、`docs:`、`chore:`、`test:`）。
- 确保所有公开 API 均包含 `///` Dartdoc 注释（`dart doc` 零警告）。
- 切勿提交真实的生产环境 App ID、广告位 ID 或私有宿主应用信息。请使用官方测试 ID 或明确占位符（如 `YOUR_APP_ID`）。

## 原生 SDK 升级与发版

维护者可运行 `python3 .agents/skills/sdk-upgrade-release/scripts/check_sdk_versions.py` 检查 CocoaPods Trunk 上游版本，并按项目级 Agent Skill [`.agents/skills/sdk-upgrade-release/SKILL.md`](.agents/skills/sdk-upgrade-release/SKILL.md) 完成升级、iOS 构建校验与 `pub.dev` 发布。
