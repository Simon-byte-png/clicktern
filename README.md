# Clicktern 官网与课程热更新源（`gh-pages` 分支）

本分支托管 [Clicktern](https://github.com/Simon-byte-png/clicktern)（MIT 协议开源）的静态官网页面、macOS 安装包下载入口以及客户端热更新读取的静态课程清单（`courses/manifest.json`）。

## 发版与课程更新步骤

1. 更新课程 JSON 时，将 `main` 分支中已通过 `./test.sh` 的 `CourseLab/workbuddy/explore/*.json` 同步到 `courses/`，并更新 `courses/manifest.json` 的 `revision` 与 `sha256`。
2. 发布新版客户端时，同步更新 `downloads/Clicktern-<version>-macOS-arm64.zip`、对应的 `.sha256` 文件，以及 `index.html` 里的版本号、文件体积、SHA-256 与 GitHub Releases 链接。
3. 推送到 `gh-pages` 分支后，GitHub Pages 自动生效。
