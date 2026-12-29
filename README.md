<p align="center"><img src="Resources/AppIcon.png" width="88" alt="字窗的黑底银白 Z 图标"></p>

<h1 align="center">字窗阅读 · ZiChuang 1.4</h1>

<p align="center"><strong>透明窗口阅读，让正文浮在桌面上。</strong><br>
Mac 按 <kbd>⌘ H</kbd>，Windows 按 <kbd>Ctrl + Alt + H</kbd>，随时隐藏字窗，再按一次回到原处。</p>

<p align="center"><a href="#下载">下载字窗</a> · <a href="#透明窗口阅读">设置透明窗口</a> · <a href="#全局隐藏和恢复">全局隐藏</a> · <a href="#历史记录">历史记录</a> · <a href="#快捷键提醒">快捷键提醒</a></p>

![透明窗口阅读示意图。背景透明度从 0% 调到 100%，桌面壁纸逐渐显露，正文始终保持白色。](Docs/transparent-reading.svg)

## 下载

| 平台 | 1.4 下载 | 打开方式 |
| --- | --- | --- |
| macOS 13 及以上，Apple 芯片 | [Mac 版 · arm64](https://github.com/CaesarFeng/ZiChuang/releases/download/v1.4/ZiChuang-1.4-macOS-arm64.zip) | 解压，将「字窗阅读 1.4.app」放到应用程序文件夹 |
| Windows 10 / 11，Intel 或 AMD 64 位 | [Windows 版 · x64](https://github.com/CaesarFeng/ZiChuang/releases/download/v1.4/ZiChuang-1.4-Windows-x64.zip) | 完整解压，打开 ZiChuang 文件夹中的 `ZiChuang.exe`，保留其余文件 |

Mac 版使用本地临时签名，未经 Apple 公证。Windows 版是免安装包，未签名。系统可能提示无法验证开发者。请从[项目发布页](https://github.com/CaesarFeng/ZiChuang/releases/tag/v1.4)下载并核对 SHA-256。

## 透明窗口阅读

1. 打开网页，点 **「纯文字」**。地址栏、工具栏和图片随即隐藏，正文会随窗口宽度自动换行。
2. 打开 **「纯文字外观」**。Mac 按 <kbd>Command</kbd> + <kbd>,</kbd>，Windows 按 <kbd>Ctrl</kbd> + <kbd>,</kbd>。也可以右键点正文，在 Mac 上再选「纯文字外观…」。
3. 点 **「全透明」**，或拖动「背景透明度」滑块。背景变透明，文字保持原色。想让正文一直浮在其他窗口上方，可以勾选「纯文字模式下窗口置顶」。

拖动留白可以移动窗口，滚轮和方向键仍能滚动正文。想恢复底色，在外观设置里点「不透明」。按 <kbd>Esc</kbd> 则回到原网页，保留上次的阅读设置。

## 全局隐藏和恢复

在其他应用里也能用。Mac 按 **⌘ H**，Windows 按 **Ctrl + Alt + H**，字窗和它在程序坞或任务栏的运行图标会一起隐藏。再按一次，窗口回到原来的阅读位置，透明度和置顶状态保持不变。也可以重新打开同一份应用来找回窗口。

- 更新前请先退出旧版，避免两个版本争用快捷键。字窗运行期间会占用该组合键，退出后释放。
- 快捷键被占用时，Mac 版应用菜单会标明「仅前台」，隐藏时保留程序坞入口。Windows 版可按住 Ctrl 查看冲突提示，释放冲突的快捷键后重新启动字窗。

## 快捷键提醒

**按住约 0.3 秒查看，松开就收起。** 在字窗里浏览网页或读纯文字时，单独按住下方对应的键，就能查看翻页、置顶、调整字号等操作。无需退出阅读模式。

| Mac | Windows |
| --- | --- |
| 按住 <kbd>⌘ Command</kbd>，左右两侧均可 | 按住 <kbd>Ctrl</kbd> |

<p align="center"><img src="Docs/shortcuts-mac.png" width="560" alt="Mac 版快捷键提醒窗口，分为纯文字阅读、外观与窗口、网页与应用、文字编辑四组"></p>

按下其他键或切换应用时，提醒也会收起。

## 键盘和鼠标

| 操作 | Mac | Windows |
| --- | --- | --- |
| 查看快捷键提醒 | 单独按住 <kbd>Command</kbd> 约 0.3 秒 | 单独按住 <kbd>Ctrl</kbd> 约 0.3 秒 |
| 输入网址 | ⌘ L | Ctrl + L |
| 历史记录 | ⌘ Y | Ctrl + H |
| 全局隐藏或显示字窗 | ⌘ H | Ctrl + Alt + H |
| 进入或退出纯文字 | ⇧ ⌘ R | Ctrl + Shift + R |
| 返回网页 | Esc | Esc |
| 外观设置 | <kbd>Command</kbd> + <kbd>,</kbd>（逗号键） | <kbd>Ctrl</kbd> + <kbd>,</kbd>（逗号键） |
| 置顶或取消置顶 | ⌥ ⌘ P | Ctrl + Alt + P |
| 放大、缩小、恢复字号 | ⌘ =、⌘ −、⌘ 0 | Ctrl + =、Ctrl + −、Ctrl + 0 |
| 复制全部正文 | ⇧ ⌘ C | Ctrl + Shift + C |
| 后退、前进 | ⌘ [、⌘ ] | Alt + ←、Alt + → |
| 刷新或停止网页 | ⌘ R | Ctrl + R |
| 返回本地示例 | ⇧ ⌘ H | Ctrl + Shift + H |
| 关闭窗口 | ⌘ W | Ctrl + W |
| 在文字上拖动窗口 | 按住 ⌥ 拖动 | 按住 Alt 拖动 |

直接在文字上拖动可选择文字。背景透明度设为 100% 时，空白处保留约 0.4% 的不透明度，以便接收滚轮和拖动操作。

让阅读窗口成为当前窗口后，用 ↑、↓ 逐行滚动，空格或 Page Down 向下翻页，Shift + 空格或 Page Up 向上翻页，Home 和 End 跳到开头和末尾。

## 链接和连续阅读

打开字窗首页的《雾散以前》，点「纯文字」，向下滚动或按空格，第二篇《风到对岸》就会接在下面。按 Esc 回到网页，可在地址栏输入网址或搜索词。搜索使用必应。

- 点击带下划线的文字可以打开正文链接。字窗会尝试把上一章、下一章和页码放到文末。手动点翻章链接会直接跳到目标章。
- 向下滚动接近文末时，字窗会尝试把同一网站明确提供的下一章或下一页接在下面，并保留阅读位置。没有下一页地址时，会尝试触发网站本身的滚动加载。
- 选中一段文字再进入纯文字模式，可以只读这一段，此时不自动续读。单次连续阅读过长时，字窗会从新章节开始显示，减少内存占用。
- 部分动态网页可能需要回原页操作。图片、视频、画布和嵌入框架中的文字无法提取。未加载、需登录或订阅的正文不会被补全。

## 历史记录

点工具栏的时钟按钮，或按 **⌘ Y**（Mac）或 **Ctrl + H**（Windows）。在纯文字模式下也能用快捷键查看，按 Esc 关闭面板，回到原来的阅读位置。

输入网页标题或网址即可筛选。点击一条记录，或用 ↑ / ↓ 选择后按回车，即可在当前窗口打开网页。点记录右侧的垃圾桶可删除单条记录。「清空历史记录」需要确认，会删除全部记录，包括搜索时未显示的记录。

字窗在本机保存最近访问的 **500 个不同网址**、网页标题和最后访问时间，重访同一网址会移到最前。完整网址可能包含搜索词等参数。内置示例、加载失败的页面和包含用户名或密码的网址不计入记录。清空列表不会删除网站数据，也不会重置当前窗口的后退、前进记录。

## 本机数据

字体、字号、颜色、透明度和置顶设置保存在本机。正文在本机提取。Mac 版使用系统 WebKit，Windows 版使用 Electron。网页和搜索会向相应网站发送请求。字窗不导入其他浏览器的登录状态。Windows 版网站没有本地工具栏的应用接口，网站的原生权限请求和下载默认关闭。

Mac 本地构建沿用 1.3 的历史记录和阅读外观。为避免新构建向钥匙串请求旧版 WebCrypto 主密钥，程序或资源变动后生成的应用使用独立的网站数据，首次打开网站可能需要重新登录。重复打开同一构建会沿用它的网站数据。旧版网站数据和钥匙串项目不会被删除。

## 构建和测试

### macOS

安装包含 macOS 26 SDK 的 Command Line Tools，在项目根目录运行以下命令。

```sh
./build.sh
./build.sh --test
/usr/bin/python3 Tests/run.py
```

正式构建会打印应用路径。若原有构建需要更新，脚本会保留旧应用并另存新构建。本地回归测试需要正常的 macOS 桌面会话，使用独立的 WebKit 测试窗口与本机临时 HTTP 服务。

可用 `open -n "字窗阅读 1.4.app" --args --read "https://example.com/"` 打开公开网页并自动进入阅读模式。不要把私密链接写入命令行。`./build.sh --live-test` 另行构建网页测试程序。两种测试均使用非持久化网站数据存储。

### Windows x64

使用 Node.js 22 或 24 的最新维护版本及 Python 3.10 以上版本。从项目根目录运行，Windows 上可将 python3 换成 py -3。

```sh
npm ci --prefix Windows --ignore-scripts
npm test --prefix Windows
python3 Windows/build.py
```

首次构建会下载并校验指定版本的 Windows x64 Electron 运行时，输出到 `dist/`。打包脚本也能在 Mac 上运行。通过同版本 Electron 运行 `Windows/smoke.cjs` 可在隔离的临时用户目录中检查阅读、隐藏与恢复、历史记录。测试直接调用窗口切换逻辑，不注册全局快捷键。

两端共用 `Resources/Extract.js` 和内置示例。更新图标母版 `Resources/AppIcon.png` 后，在 Mac 上运行 `swift Tools/GenerateIcon.swift` 可重新生成 ICNS 和 ICO。
