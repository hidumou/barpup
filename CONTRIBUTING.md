# 参与 BarPup · Contributing

欢迎使用中文或英文提交 Issue 和 Pull Request。请先阅读[行为准则](CODE_OF_CONDUCT.md)。涉及屏幕内容泄露、权限或其他安全问题，请[私下报告](SECURITY.md)。

## 复现问题

请说明 macOS 和 BarPup 版本、芯片、屏幕数量、菜单栏是否自动隐藏，以及问题出现在收纳、取消还是取回阶段。请用最少的操作描述预期和实际结果。上传演示前裁掉无关区域，遮住应用名称、通知、账号和个人信息。

## 本地开发

macOS 14+，Swift 工具链和 macOS SDK。原生构建使用 Xcode 命令行工具，通用构建需要完整 Xcode。无需安装第三方运行时依赖。

```sh
swift test
./scripts/build.sh
open "dist/BarPup.app"
```

- `Sources/BarPup/BarController.swift` 负责状态项身份和位置，`SlotCovers.swift` 负责原位遮挡。
- `MenuBarCapture.swift` 读取菜单栏图像。请将采集范围限制在所需区域，避免将图像保存到磁盘、写入日志或上传。
- `RelayController.swift` 和 `ReturnJourney.swift` 负责收纳和送回，`HoundArt.swift` 绘制像素狗，`AppIcon.swift` 生成应用图标。
- 修改行为时请在 `Tests/BarPupTests` 补充回归测试。若变更影响用户，在 [CHANGELOG.md](CHANGELOG.md) 的 Unreleased 下记录。

## 桌面验证

使用有足够空位的可见菜单栏。测试过程中请保持当前桌面和前台应用不变。可在每条命令后加 `--secondary` 指定最后一块副屏。测试只选择自身或测试子进程的临时状态项，不投递鼠标事件。

```sh
app="dist/BarPup.app/Contents/MacOS/BarPup"
"$app" --smoke-test
"$app" --relay-test --synthetic-art
"$app" --relay-test
```

第一项检查窗口、菜单、焦点和退出本轮后的鼠标命中。第二项在三枚临时状态项上使用合成图案，核对连续点选、Esc、送回与全部展开。第三项还会比对真实屏幕像素，需要屏幕录制权限。CI 只执行单元测试和打包校验。

## 提交变更

从 `main` 建分支，每个 PR 聚焦一项变更。描述用户能观察到的区别、复现步骤和已运行的测试。请标明未验证的硬件、屏幕配置或权限场景。无需提交 `.build/`、`dist/` 或签名凭据。

## 发版 CLI

1. 更新 `Resources/Info.plist` 中的 `CFBundleShortVersionString` 和递增的 `CFBundleVersion`。在更新日志中为版本增加唯一且非空的 `## X.Y.Z - YYYY-MM-DD` 章节。该章节会成为发行说明。
2. 运行 `./scripts/release.sh --dry-run`。省略参数同样只做本地验证。脚本会执行单元测试、构建通用版、解压验证两种架构与临时签名，并在 `dist/` 输出 ZIP 和 `SHA256SUMS`。在桌面检查应用后再提交。
3. 维护者确认 GitHub 上的 `main` 已通过 CI 后，在干净的对应提交上使用已登录的 GitHub CLI 执行 `./scripts/release.sh --publish`。脚本会检查远端提交和标签，从 Git 快照重新构建并向 `hidumou/barpup` 发布 `vX.Y.Z`、通用 ZIP 和校验文件。已有标签不会被覆盖。
4. 从公开发行页下载两个文件，在下载目录执行 `shasum -a 256 -c SHA256SUMS`。解压后执行 `codesign --verify --strict --all-architectures "BarPup.app"`。检查版本、下载链接和安装说明。

## Quick guide in English

Use macOS 14 or newer. Run `swift test` and `./scripts/build.sh`. For desktop changes, run the commands above with a visible menu bar and room for three items. Add `--secondary` for the last external display. The real pixel check needs Screen Recording permission. Include the tested configuration and any skipped checks in your PR. Crop and redact screenshots before posting.

With full Xcode, `./scripts/release.sh --dry-run` tests, packages and verifies the Universal app locally. Only maintainers should use `--publish`. It requires a clean checkout at the current upstream main commit and publishes to `hidumou/barpup`.
