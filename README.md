# MouseExtension

一个轻量的原生 macOS Finder 右键工具，提供：

- **在终端中打开**：使用 App 中设置的终端打开目标目录，菜单文案保持不变。
- **复制当前路径**：复制绝对路径；多选时按行复制所有所选路径。
- **新建文件 → 文本文档 (.txt) / Markdown (.md)**：创建空文件，自动避开重名，然后在 Finder 中选中；按 Return 即可重命名。

这三个入口在右键菜单中集中为一个区域，使用原生分割线与其他菜单项隔开。位于整个菜单末尾时，Finder 会自动省略末尾多余的分割线。

## 安装使用

当前构建面向本机 Apple Silicon，最低 macOS 13（Otty 本身可能要求更高版本）。双击 `Install.command`，安装到 `/Applications/MouseExtension.app` 并注册扩展。如果当前账户没有该目录的写入权限，可将构建的 App 通过 Finder 拷入“应用程序”，由系统处理授权。首次使用在 App 内点击“打开扩展设置”，开启 **MouseExtension Finder**。系统设置中的位置随 macOS 版本变化，通常位于“通用 → 登录项与扩展 → Finder”。

App 驻留菜单栏；关闭设置窗口不影响使用。设置中的“登录时自动运行”使用 macOS `SMAppService.mainApp` 注册系统登录项，可随时关闭。开启后在开机登录账户时启动，识别登录启动事件后仅显示菜单栏图标。若状态为“等待系统授权”，点击“打开登录项设置”允许运行。右键操作也能按需启动 App。

升级前从菜单栏退出旧版，再运行安装脚本。安装脚本会将原 `~/Applications/MouseExtension.app` 迁移到系统应用程序目录，并将旧副本备份为 `build/previous-install.*/MouseExtension.app.disabled`，取消旧扩展的注册。不要移动已安装的 App，也不要同时保留多个已注册副本。

### 选择终端

在 App 的“打开终端使用”中选择 **Otty**、**终端（系统自带）** 或 **iTerm2**；未安装的选项会禁用。默认使用 Otty，选择会自动保存，退出或重启后仍保留。Finder 菜单、服务和 App 内快捷操作都使用同一设置，菜单名称始终为“在终端中打开”。如果所选终端之后被卸载，会提示重新选择，不会静默改用其他终端。

Otty 通过自带的 `otty-cli open <目录>` 打开；系统终端与 iTerm2 通过 macOS 的应用打开目录接口启动。

### 菜单图标与外观

所有右键菜单图标均使用 Apple SF Symbols：`terminal`、`doc.on.doc`、`doc.badge.plus`、`doc.text` 和 `text.alignleft`。本机 Finder Sync 的跨进程菜单传输未正确保留模板着色，因此每次生成菜单时，使用当前系统外观下的 `NSColor.labelColor` 为原版符号着色后传给 Finder。切换深浅色模式后重新打开菜单即可更新，不缓存固定黑色图标。菜单栏图标仍采用原生模板渲染。

| 右键位置 | 在终端中打开 / 新建文件 | 复制路径 |
| --- | --- | --- |
| 文件夹空白处 | 当前文件夹 | 当前文件夹 |
| 单个文件夹 | 所选文件夹内 | 所选文件夹 |
| 单个普通文件 | 文件所在文件夹 | 文件本身 |
| App 等文件包 | 文件包所在文件夹 | 文件包本身 |
| 多个文件或文件夹 | 不提供，避免目标歧义 | 所有选中项，一行一个 |

新文件依次命名为 `未命名.txt`、`未命名 2.txt` 等。使用 `openat + O_CREAT + O_EXCL` 原子创建，重复点击、并发点击和已有符号链接都不会覆盖旧文件。不会自动执行或打开新文件。

## 菜单消失时

1. 从菜单栏打开 MouseExtension，检查“Finder 扩展已启用”。
2. 点击“重新注册扩展”；如果菜单仍未出现，在系统扩展设置中关闭再开启 MouseExtension Finder，然后重新打开一个 Finder 窗口。
3. 如果 RClick 或其他右键工具仍同时开启，可在系统设置中自行停用不需要的扩展，排查冲突。本项目不修改其他软件。
4. 在 Finder 的“服务”菜单查找 MouseExtension，或直接用 App 内的“选择文件夹”快捷操作。若服务项未显示，可在“系统设置 → 键盘 → 键盘快捷键 → 服务”中启用对应服务。服务项作用于选中项，空白处功能需要 Finder 扩展。

Finder Sync 由 macOS 托管。搜索结果、最近使用、部分 File Provider / 云盘目录、只读卷等特殊位置不保证支持全部操作；不保证彻底消除系统造成的菜单消失。没有使用 Finder 注入、辅助功能控制、定时强杀 Finder 或自动修改其他扩展开关。

App 在您指定的目录中写文件，遇到 macOS 的桌面、文稿、下载等目录授权时，系统可能询问。拒绝授权、只读目录、目标被删除或所选终端缺失会显示错误。无需完整磁盘访问或辅助功能权限。

## 开发与验证

需要 Xcode / Command Line Tools。无第三方依赖，直接用系统 Swift、AppKit、SwiftUI、FinderSync 编译：

```sh
./scripts/build.sh
./scripts/test.sh
./scripts/install.sh
```

输出：`build/MouseExtension.app`。构建脚本默认使用本机架构和 ad-hoc 本地签名；可用 `ARCH=x86_64 ./scripts/build.sh` 构建 Intel 版本。`SIGN_IDENTITY` 可以指定已有签名身份，但对外分发仍需适当的 Developer ID 签名、时间戳、公证和另一台机器验证，本地构建不包含这些。

核心测试覆盖右键上下文、中文/空格/引号/换行路径的 URL 往返、重名保护、符号链接、32 路并发创建、非法请求和文件系统错误。GUI 与 Finder 托管扩展需要单独实测，不能用核心测试通过代替。

### 本机验收（2026-10-15）

- macOS 27.0 / Apple Silicon / Otty 1.5.1：构建、签名完整性检查、28 项核心检查通过。
- Finder 实际右键菜单出现；文件路径复制、空白处新建 TXT、右键新建 Markdown 均通过。
- 在含中文、空格和 `&` 的路径中打开 Otty 后，通过 Otty pane API 确认工作目录为右键选中的子目录。
- 退出主 App 后再次右键创建 TXT，主 App 按需启动并创建 `未命名 2.txt`，既有文件保持原样。
- 通过系统 `NSPerformService` 调用备用复制路径服务成功。服务菜单是否展示还取决于系统服务开关。
- 1.1.0：安装位置已迁移到 `/Applications`，系统登录项记录确认该路径处于 `enabled, allowed` 状态；深色 Finder 主菜单、子菜单和选中高亮图标均已通过实际截图检查。
- 1.1.1：添加整组菜单前后的原生分割线，已在 Finder 空白处右键实测独立区域显示正常。
- 1.2.0：菜单固定为“在终端中打开”，App 支持选择终端。切换系统终端后重启 App，设置正确保留；Finder 菜单文案保持不变。Otty、系统终端与 iTerm2 的实际 shell 工作目录均确认为包含中文、空格和 `&` 的测试目录；验收后恢复选择 Otty。
- 未验证长时间运行、重启系统、外接盘/云盘、Intel 或其他 macOS 版本；不能据本机验收声称菜单永不消失。

源码布局：

- `Sources/App`：菜单栏、设置、操作执行和 Services 入口。
- `Sources/FinderExtension`：沙盒 Finder 扩展，只构建菜单并传递冻结的右键上下文。
- `Sources/Shared`：受限动作协议、上下文解析、原子文件创建。
- `Config`：App / Extension 元数据与沙盒权限。
- `Tests`：可独立运行的核心回归测试。

扩展与主 App 通过 `mouseextension://perform?request=...` 通信，仅支持四个固定动作；不接受任意命令、文件内容或自定义文件名。Otty 使用参数数组启动，不拼接 shell 命令。扩展只注册目录范围和菜单，不递归扫描目录、不上传数据。

参考：[Apple Finder Sync 文档](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html)、[系统登录项](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp)、[NSImage 模板渲染](https://developer.apple.com/documentation/appkit/nsimage/istemplate)、[Otty CLI 文档](https://docs.otty.sh/reference/cli)。
