<p align="center">
  <img src="docs/assets/logo.png" width="128" height="128" alt="BarPup">
</p>
<h1 align="center">BarPup · 菜单栏小狗</h1>
<p align="center"><strong>让像素小狗把 Mac 菜单栏图标叼回窝，再原样送回来。</strong></p>
<p align="center">
  <a href="https://github.com/hidumou/barpup/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/hidumou/barpup?sort=date&amp;color=7553cc"></a>
  <a href="https://github.com/hidumou/barpup/releases"><img alt="ZIP downloads" src="https://img.shields.io/github/downloads/hidumou/barpup/BarPup-macOS-universal.zip?displayAssetName=false&amp;color=16836a"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-333333?logo=apple">
  <a href="https://github.com/hidumou/barpup/actions/workflows/ci.yml"><img alt="macOS CI" src="https://github.com/hidumou/barpup/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/hidumou/barpup?color=4266bc"></a>
</p>
<p align="center">
  <a href="https://github.com/hidumou/barpup/releases/latest/download/BarPup-macOS-universal.zip"><strong>下载 macOS 通用版</strong></a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="README.en.md">English</a>
</p>

![演示动画，三只小狗分别叼走图标，再把它们逐一送回](docs/assets/demo.gif)

按 **⌃⇧B**，点一下晃动的图标，一只小狗就会跑出来把它叼走。连点几枚图标，每只狗各领一枚。想取回时，**点狗窝**。只藏了一枚时小狗会直接送回，藏了多枚时可以在狗窝下方滚动挑选。

小狗只把图标**藏在原位**。其他图标留在原来的位置，菜单栏的可用宽度不变。右键狗窝选「全部展开」或退出 BarPup，所有图标立即恢复。

## 安装

需要 macOS 14 或更高版本。通用版支持 Apple 芯片和 Intel，应用菜单为简体中文。

1. 从 [GitHub Releases](https://github.com/hidumou/barpup/releases/latest) 下载 `BarPup-macOS-universal.zip` 和 `SHA256SUMS`。在两个文件所在的目录运行 `shasum -a 256 -c SHA256SUMS`，确认结果为 `OK`。
2. 解压后将 `BarPup.app` 拖入「应用程序」并打开。发布包采用临时签名，**未经 Apple 公证**，macOS 可能阻止打开。你也可以[从源码构建](#构建与验证)。
3. 在菜单栏找到狗窝，右键选「允许读取菜单栏原图…」。按照系统提示允许屏幕录制并重新打开应用。已授权时菜单会隐藏此项。

## 操作

| 操作 | 效果 |
| --- | --- |
| 按 ⌃⇧B，或右键狗窝选「收纳图标」 | 进入待命。空窝时也可直接点狗窝 |
| 在同一格按下并松开 | 一次派一只狗，重复点同一枚不会重复派狗 |
| 按下后移出原格 | 放弃这次点击，继续待命 |
| 按 Esc、再次按 ⌃⇧B 或点狗窝 | 取消本轮。图标立即归位，小狗从当前位置掉头回窝。之前藏好的图标保持收纳 |
| 取回途中按 Esc | 关闭选择条，或让尚未放下图标的小狗叼着它折返 |
| 右键狗窝选「全部展开」 | 立即恢复所有图标，无需重新读取屏幕 |
| 退出 BarPup | 清除遮挡，恢复原有操作 |

交互出现在唤醒时指针所在的屏幕。菜单栏自动隐藏时，按快捷键后请在 8 秒内将鼠标移到屏幕顶部。待命时 20 秒无操作会退出。奔跑不受此限制。可在右键菜单开关音效和「减少动态效果」。开启后图标保持静止，省略奔跑和撕咬动画。系统已开启该设置时会优先跟随系统。

## 原位隐藏的范围

- BarPup 保留系统给每枚图标分配的位置，不会腾出额外的菜单栏宽度。小狗叼走图标后，程序用该格的菜单栏空白背景覆盖原窗口，拦住这个位置的鼠标点击和滚动。相邻图标仍可正常使用。原应用和状态项继续运行，其快捷键和辅助技术入口仍可能可用。
- 程序不移动指针、不模拟按键或拖拽，也不要求辅助功能权限。用户自己按 ⌘ 拖出菜单栏是系统的移除操作。第三方应用可以选择是否允许，甚至可以在移除时退出。恢复方式由原应用决定。参见 [Apple 状态项行为说明](https://developer.apple.com/documentation/appkit/nsstatusitem/behavior-swift.struct)。
- 系统项目、Surge、其他 BarPup 实例、身份不明、过宽和重叠的项目会被跳过。副屏图标按进程、宽度和距右边缘的距离匹配主屏原件。匹配不唯一时不操作。收纳时再次核对位置与窗口身份。
- 有已藏项目时，程序定期读取状态窗口的位置和进程信息。菜单栏自动收起时暂时撤下对应覆盖，应用退出或状态窗口被销毁时移除相应记录。窗口刚换位、桌面或外观切换时，背景可能短暂不匹配。无法确认目标时优先移开遮挡。任何时候都可右键狗窝选「全部展开」。

## 屏幕录制权限

- 右键狗窝选「允许读取菜单栏原图…」，在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」允许 BarPup，按提示重新打开。部分系统称此项为「屏幕录制」。本机临时签名会随构建改变，更新后可能需要重新授权。
- 进入待命时，程序通过 ScreenCaptureKit 读取可选状态窗口和目标所在的菜单栏窄条。图标保留原来的颜色、角标和透明边缘。原图读取失败时不收纳。收纳完成后，仅在内存中保留选中的图标和相应格子的空白背景。其他屏幕及布局、桌面或外观变更时按需刷新。程序不持续录屏、不采集音频、不保存截图或上传图像。

## 构建与验证

需要 macOS 14 或更高版本和 Xcode 命令行工具。项目使用 Swift 和 AppKit，无第三方依赖。默认按本机架构构建，采用临时签名，未公证。

```sh
swift test
./scripts/build.sh
open "dist/BarPup.app"
```

构建通用版需完整 Xcode。运行 `./scripts/build.sh --universal` 可同时构建两个架构。桌面测试、提交规范和发版 CLI 见[贡献指南](CONTRIBUTING.md)。

## 参与项目

欢迎[报告问题或建议功能](https://github.com/hidumou/barpup/issues/new/choose)。涉及隐私或安全的缺陷请按[安全政策](SECURITY.md)私下报告。项目采用 [MIT 许可证](LICENSE)。

## Star History

<a href="https://www.star-history.com/?repos=hidumou%2Fbarpup&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=hidumou/barpup&amp;type=date&amp;theme=dark&amp;legend=top-left">
    <img alt="Star History for hidumou/barpup" src="https://api.star-history.com/chart?repos=hidumou/barpup&amp;type=date&amp;legend=top-left" width="680">
  </picture>
</a>
