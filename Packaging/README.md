# macOS 本地构建与打包指南

本文档说明如何从源码构建 Clicktern（MIT 开源版）以及打包可分发的 `.pkg` / `.zip` 安装包。

- 目标平台：Apple Silicon（`arm64`），最低编译目标 macOS 14.0（已在 macOS 26.6.2 + WorkBuddy 5.13.1 中文版验证）。
- 所有临时构建产物均写入系统临时目录或被 `.gitignore` 忽略的 `dist/`，不会覆盖 `/Applications` 中已安装的应用。

## 目录结构

- `product.json`：应用名称、版本号、构建号与已测 WorkBuddy 版本列表。
- `Pilot/`：五门开源实操课（`CourseLab/workbuddy/explore/`）随包离线说明文档。
- `Help/`：通用离线说明模板。
- `PilotInstallerScripts/preinstall`：覆盖升级时保留同身份权限与安全路径检查脚本。
- `package.py`：编译、签名校验、`.pkg`/`.zip` 打包及内容一致性自检脚本。

## 日常开发构建

```sh
./test.sh
./build.sh
```

`./build.sh` 会编译开发版到 `~/Library/Application Support/RealityCoach/Development/Clicktern 开发版.app`（使用本地 ad-hoc 签名）。

## 打包五门课发布包（`.pkg` + `.zip`）

```sh
python3 Packaging/package.py pilot
```

运行后会在 `dist/` 生成：
- `Clicktern-<version>-WorkBuddy-五课-M芯片.zip`（内含 `安装 Clicktern.pkg` 与 `先读我.txt`）
- `安装 Clicktern-<version>.pkg`
- `.manifest.json` 与 `.sha256` 校验文件

打包脚本会自动展开生成的 `.pkg` 并校验 Bundle ID（`dev.samuel.realitycoach.pilot`）、版本号、代码签名与 5 份课程 JSON 的 SHA-256 一致性。如需发布到 GitHub Releases，可将生成的 `.zip` 与 `.pkg` 重命名为规范英文名（如 `Clicktern-1.0.0-macOS-arm64.zip`）并附带 `SHA256SUMS.txt`。

## 可选：Developer ID 签名与 Apple 公证

若维护者拥有 Apple Developer Program 证书，可按标准流程签名与公证（请勿将私钥或凭据提交至仓库）：

```sh
python3 Packaging/package.py check \
  --identity 'Developer ID Application: Maintainer (TEAMID)' \
  --profile 'clicktern-notary'
```

参考 Apple 官方文档：[Developer ID 分发](https://developer.apple.com/developer-id/)、[macOS 应用公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。
