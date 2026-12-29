<p align="center"><img src="Resources/AppIcon.png" width="112" alt="字窗的黑底银白 Z 图标"></p>

# 字窗阅读 · ZiChuang 1.3

打开网页，点一下「纯文字」，地址栏、图片和工具栏就会收起。拖动窗口边缘，正文会重新换行。你可以把背景调到透明，把窗口置顶，也可以一边向下滚动一边读下一章。

## 下载

| 平台 | 1.3 下载 | 打开方式 |
| --- | --- | --- |
| macOS 13 及以上，Apple 芯片 | [Mac 版 · arm64](https://github.com/CaesarFeng/ZiChuang/releases/download/v1.3/ZiChuang-1.3-macOS-arm64.zip) | 解压，将「字窗阅读 1.3.app」放到应用程序文件夹 |
| Windows 10 / 11，Intel 或 AMD 64 位 | [Windows 版 · x64](https://github.com/CaesarFeng/ZiChuang/releases/download/v1.3/ZiChuang-1.3-Windows-x64.zip) | 完整解压，打开 ZiChuang 文件夹中的 `ZiChuang.exe`，保留其余文件 |

Mac 版使用本地临时签名，未经 Apple 公证。Windows 版是免安装包，未签名。系统可能提示无法验证开发者。请从[项目发布页](https://github.com/CaesarFeng/ZiChuang/releases/tag/v1.3)下载并核对 SHA-256。

## 先试着读两章

1. 打开字窗，首页是内置的第一篇示例《雾散以前》。
2. 点「纯文字」，向下滚动或按空格，第二篇《风到对岸》会接在下面。
3. 右键点正文可以设置字体、字号、文字颜色、背景色、透明度和置顶。设置保存在本机。
4. 按 Esc 回到当前网页。点击地址栏输入网址，输入搜索词会使用必应搜索。

**按住 Mac 的 ⌘ 或 Windows 的 Ctrl 约 0.3 秒**即可查看快捷键，松开收起。组合键和切换应用会取消提醒。

## 键盘和鼠标

| 操作 | Mac | Windows |
| --- | --- | --- |
| 输入网址 | ⌘ L | Ctrl + L |
| 进入或退出纯文字 | ⇧ ⌘ R | Ctrl + Shift + R |
| 返回网页 | Esc | Esc |
| 外观设置 | ⌘ , | Ctrl + , |
| 置顶或取消置顶 | ⌥ ⌘ P | Ctrl + Alt + P |
| 放大、缩小、恢复字号 | ⌘ =、⌘ −、⌘ 0 | Ctrl + =、Ctrl + −、Ctrl + 0 |
| 复制全部正文 | ⇧ ⌘ C | Ctrl + Shift + C |
| 后退、前进 | ⌘ [、⌘ ] | Alt + ←、Alt + → |
| 刷新或停止网页 | ⌘ R | Ctrl + R |
| 返回本地示例 | ⇧ ⌘ H | Ctrl + Shift + H |
| 关闭窗口 | ⌘ W | Ctrl + W |
| 在文字上拖动窗口 | 按住 ⌥ 拖动 | 按住 Alt 拖动 |

两端都可以拖动留白移动窗口，直接在文字上拖动可选择文字。背景透明度设为 100% 时，文字保持原色，空白处保留约 0.4% 的不透明度，以便接收滚轮和拖动操作。

让阅读窗口成为当前窗口后，用 ↑、↓ 逐行滚动，空格或 Page Down 向下翻页，Shift + 空格或 Page Up 向上翻页，Home 和 End 跳到开头和末尾。

## 链接和连续阅读

- 点击带下划线的文字可以打开正文链接。字窗会尝试把上一章、下一章和页码放到文末。手动点翻章链接会直接跳到目标章。
- 向下滚动接近文末时，字窗会尝试把同一网站明确提供的下一章或下一页接在下面，并保留阅读位置。没有下一页地址时，会尝试触发网站本身的滚动加载。
- 选中一段文字再进入纯文字模式，可以只读这一段，此时不自动续读。单次连续阅读过长时，字窗会从新章节开始显示，减少内存占用。
- 部分动态网页可能需要回原页操作。图片、视频、画布和嵌入框架中的文字无法提取。未加载、需登录或订阅的正文不会被补全。

## 本机数据

正文在本机提取。Mac 版使用系统 WebKit，Windows 版使用 Electron。网页和搜索会向相应网站发送请求。字窗不导入其他浏览器的登录状态。Windows 版网站没有本地工具栏的应用接口，网站的原生权限请求和下载默认关闭。

Mac 1.3 与早期版本使用独立的应用标识和网站数据，首次启动只尝试沿用阅读外观设置。更换本地签名的应用后，macOS 可能询问是否允许 WebKit 使用已保存的 WebCrypto 主密钥。不确定时可点「拒绝」，依赖该密钥的网站功能可能受影响。

## 构建和测试

### macOS

安装包含 macOS 26 SDK 的 Command Line Tools，在项目根目录运行以下命令。

```sh
./build.sh
./build.sh --test
/usr/bin/python3 Tests/run.py
```

正式构建会打印应用路径。若原有构建需要更新，脚本会保留旧应用并另存新构建。本地回归测试需要正常的 macOS 桌面会话，使用独立的 WebKit 测试窗口与本机临时 HTTP 服务。

可用 `open -n "字窗阅读 1.3.app" --args --read "https://example.com/"` 打开公开网页并自动进入阅读模式。不要把私密链接写入命令行。`./build.sh --live-test` 另行构建网页测试程序。两种测试均使用非持久化网站数据存储。

### Windows x64

使用 Node.js 22 或 24 的最新维护版本及 Python 3.10 以上版本。从项目根目录运行，Windows 上可将 python3 换成 py -3。

```sh
npm ci --prefix Windows --ignore-scripts
npm test --prefix Windows
python3 Windows/build.py
```

首次构建会下载并校验指定版本的 Windows x64 Electron 运行时，输出到 `dist/`。打包脚本也能在 Mac 上运行。通过同版本 Electron 运行 `Windows/smoke.cjs` 可在隔离的临时用户目录中检查本地示例的阅读流程。

两端共用 `Resources/Extract.js` 和内置示例。更新图标母版 `Resources/AppIcon.png` 后，在 Mac 上运行 `swift Tools/GenerateIcon.swift` 可重新生成 ICNS 和 ICO。
