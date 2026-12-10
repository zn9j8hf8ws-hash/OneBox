# OneBox

**一款纯本地的 macOS 剪贴板历史 + 常用语快捷工具。** 没有账号、没有云同步、没有网络请求，所有记录只存在你自己的硬盘里。

用 `⌥F` 唤起一个悬在桌面上的毛玻璃窗口，键盘选一条按回车就粘贴到刚才的输入框里；`⌥⇧V` 依次粘贴队列里的下一条；`⌥⇧S` 呼出常用语，一点就把常用话术贴出去。

![Version](https://img.shields.io/badge/version-0.3.0-blue)

## 为什么做这个

macOS 上的剪贴板工具大多是「云同步 + AI 改写 + 团队协作」那一套，功能够多，但两件事让人不舒服：**剪贴板里什么都可能复制**——密码、身份证、客户手机号、合同金额；**窗口一多就打断工作流**——需要的是按一下、粘上、继续干活。

OneBox 的取舍很明确：

- **只在本机**。不联网、不埋点、不上传，连崩溃上报都没有。
- **为键盘设计**。唤起、搜索、挑选、粘贴全程不用摸鼠标。
- **不打断当前应用**。窗口浮在鼠标所在屏幕上，粘贴完自动退回你刚才那个窗口。
- **毛玻璃质感**。半透明玻璃配强调色，悬浮在桌面不刺眼。

## 功能总览

### 一、剪贴板历史

**捕获内容**

| 类型 | 说明 |
| --- | --- |
| 纯文本 | 普通复制内容 |
| 富文本 | 保留 RTF 格式，粘贴时可选保留格式或纯文本 |
| 图片 | PNG / TIFF，落盘保存原图，列表内异步解码缩略图 |
| 文件 | 支持多文件同时复制，记录完整路径列表 |
| 链接 | 自动识别为 URL，单独归类 |

- 记录来源应用名称与 Bundle ID，一眼看出这条是从微信还是浏览器复制的。
- **超过 64 KB 的长文本自动外置**成独立文件，数据库只留前 8000 字符做预览，避免数据库被大段日志撑爆。
- **重复内容自动合并**：内容 SHA-256 命中已有记录时不新增条目，而是更新时间、使用次数 +1，所以你不会看到同一段话出现十遍。可在设置里关闭。
- 图片按内容哈希去重，同一张图截两次只留一条。

**管理与检索**

- 顶部搜索框实时过滤，命中部分用强调色高亮。
- 类型筛选：全部 / 文字 / 图片 / 链接。
- 分组切换：复制记录、下载记录两组分开，可隐藏任一组。
- 排序可切「最新在前」「最旧在前」。
- 置顶、编辑文本、删除单条、清空全部。
- `⌘A` 全选、鼠标框选批量选、`⌘C` 复制选中项。
- 右键菜单：粘贴 / 粘贴为纯文本 / 复制 / 编辑 / 分享 / 删除。

**粘贴行为**

- 回车 = 写回剪贴板并自动粘贴到先前的前台应用（需辅助功能权限）。
- `⌥回车` = 以纯文本粘贴，丢掉富文本格式。
- 粘贴后窗口自动隐藏，回到原来的工作现场。
- 图片和文件支持直接拖出到 Finder 或其他应用。
- 可开「粘贴后置顶第一条」，让最常用的那条始终在顶上。

### 二、顺序粘贴队列

`⌥⇧V` 交替做两件事：

1. 第一次按下，把当前选中的记录放进队列；
2. 之后每按一次，按**复制历史的先后顺序**把下一条写进剪贴板，你手动 `⌘V` 贴出去。

典型场景：一次性复制地址、姓名、电话、单号，然后到表单里一格一格 `⌘V`，不用回头翻记录。

### 三、常用语（Snippets）

把反复要发的话存起来，一次点击贴出去。

- **新建时带标题**：折叠状态只显示标题一行，点标题展开全文；再点标题或右侧箭头收起。
- **展开后可选中**：正文全部可选中，`⌘C` 只复制选中的那一段；也可以点「复制」整段带走。
- **分组**：板材、开票资料、话术……按组归类，组头显示条目数，组可折叠。
- **拖拽排序**：条目可上下拖动改顺序，拖到别的分组即移入该组；分组之间也能拖动换位置，顺序持久化。
- **斑马纹 + 分隔线**并存，密排文字也不会糊成一片。
- 展开态对「多行短内容」（如一批验证码）自动改用等宽字体四列网格排列。
- 全局快捷键 `⌥⇧S` 呼出，可在设置里改；`Esc`、再按一次快捷键、点左上角红叉，三种方式都能关掉。

### 四、下载文件夹监控

- 监听指定文件夹（默认 `~/Downloads`，可改，支持递归子文件夹）。
- **只认写入稳定的文件**：`.crdownload` / `.part` / `.tmp` / `.download` 等临时后缀一律忽略，避免半截文件进列表。
- 双视图：列表 / 图标网格（Finder 风格），缩略图异步加载。
- 置顶、`空格` 调 Quick Look 预览、双击打开、在 Finder 中显示、复制路径。
- 多选、批量删除、一键「清理失效」（清掉磁盘上已不存在的记录）。
- 可选「入库后自动移动文件」到指定目录，下载完自动归档。
- 清空下载列表**不会删除磁盘文件**，只清记录。

### 五、外观与窗口

- **主题**：浅色 / 深色 / 跟随系统，三档可切，切换即时生效。深色不是把白反成黑，而是独立一套取值（画布 `#232325`、卡片 `#2C2C2E`、斑马纹白 3.5%、边线白 13%）。
- **减弱透明**：跟随系统 / 始终开启 / 始终关闭。开启时在玻璃上压 30% 实底纱，保留模糊，不换成不透明灰块。
- **毛玻璃**：`NSVisualEffectView`（`.underWindowBackground` + `behindWindow`）打底，按「模糊 → 冷调底板 → 受光渐变 → 实底纱」四层叠出厚度。白底透明度、玻璃高光、折射强度三项可调。
- **强调色**：多套配色可选，胶囊、选中态、高亮、玻璃折射都跟着变。
- **复制提示胶囊**：复制后屏幕角落弹出一颗弹性胶囊，可显示内容预览，停留 1–3 秒。
- **鼠标离开降低透明度**：不操作时自动变淡，鼠标移上恢复，离开透明度可调。
- **贴边收纳**：窗口拖到屏幕边缘自动缩进，鼠标靠近再滑出。
- **窗口层级**：可让窗口浮在全屏应用之上。
- 回到顶部按钮、静默启动（启动不弹窗，只驻留菜单栏）。

### 六、系统集成

- 菜单栏常驻（可隐藏图标），菜单项：显示 OneBox / 设置 / 清空全部记录 / 退出。
- 开机自启动（`SMAppService`）。
- 可选择是否在 Dock 显示图标。
- 三个独立全局快捷键，可录制自定义（主窗口 / 顺序粘贴 / 常用语）。
- 双通道热键：优先 Carbon `RegisterEventHotKey`，同时用 `NSEvent` 全局监听兜底（需辅助功能权限）。

### 七、Finder 右键菜单

装好之后，Finder 里任意文件夹（含桌面空白处）右键多一个 **OneBox** 子菜单：

- **新建文件**：`新建表格.xlsx` / `新建文档.docx` / `新建文本.txt`，直接建在你右键的那个目录。同名自动递增为 `新建表格2.xlsx`、`新建表格3.xlsx`。
- **复制文件名 / 复制完整路径**：多选后一次复制成多行，做清单、贴目录时省事。
- **批量打印**：多选 PDF 或图片，弹一个确认窗——列出文件名与页数、可以逐条勾掉、打印时逐条显示成功或失败。
- **存入 OneBox**：把选中的图片存进剪贴板历史，其他文件存成文件记录（只记路径，不复制原文件）。
- **保存到常用语**（走「服务」菜单）：在任意 App 里选中文字 → 右键 → 服务 → 保存到 OneBox 常用语，标题默认取首行前 20 字，可改、可选分组。

新建的 docx / xlsx 不依赖任何模板文件：最小的 OOXML 结构在运行时拼出来（约 1.4 KB / 2.2 KB），txt 为 0 字节。所以仓库里没有一个 docx 模板，改结构也只需要改代码。

架构上，Finder 扩展只做两件事：显示菜单、把点击变成一条 `onebox://` URL。落盘、写库、弹窗全部由主程序执行，扩展不读数据库，因此**不需要 App Group，数据目录也不迁移**。

## 快捷键

| 快捷键 | 作用 |
| --- | --- |
| `⌥F` | 唤起 / 隐藏主窗口（可改） |
| `⌥⇧V` | 顺序粘贴：入队 / 取下一条（可改） |
| `⌥⇧S` | 唤起常用语窗口（可改） |
| `↑` `↓` | 上下移动选中 |
| `回车` | 粘贴选中项到原应用 |
| `⌥回车` | 以纯文本粘贴 |
| `⌘C` | 复制选中项 |
| `⌘A` | 全选 |
| `Delete` | 删除选中项 |
| `空格` | Quick Look 预览下载文件 |
| `⌘F` | 定位到搜索框 |
| `⌘,` | 打开设置 |
| `⌘W` / `⌘M` / `Esc` | 隐藏窗口 |
| `⌘Q` | 退出 |
| `⌘⇧Delete` | 删除选中的下载文件（连带磁盘文件，有二次确认） |

## 安装与首次运行

没有公证签名（个人项目，省掉 99 美元年费），首次打开被拦住是正常的：

```sh
# 本机编译产物直接放到应用目录
ditto build/DerivedData/Build/Products/Release/OneBox.app /Applications/OneBox.app
xattr -cr /Applications/OneBox.app
open -a /Applications/OneBox.app
```

```sh
# 下载 Release 包后，去掉隔离属性
xattr -cr /Applications/OneBox.app
```

首次运行建议做两件事：

1. **系统设置 → 隐私与安全性 → 辅助功能**，勾上 OneBox。用于「自动粘贴回原应用」和快捷键兜底；不授权也能用，只是粘贴要手动 `⌘V`。
2. 打开**设置 → 常规**，按需开启「开机自启动」「隐藏菜单栏图标」「在 Dock 中显示」。

> 修改辅助功能权限后需退出并重新打开 OneBox 才生效。

3. **启用访达扩展**：系统设置 → 通用 → 登录项与扩展 → 访达扩展，勾上 OneBox。开启后右键菜单才会出现；没开启时主窗口顶部会有一条提示，点「去开启」直达。

> 首次往桌面、文稿、下载这三个目录新建文件时，系统会弹一次「OneBox 想访问…」的询问，允许后不再重复询问。

## 从源码构建

依赖 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`。

```sh
git clone https://github.com/zn9j8hf8ws-hash/OneBox.git
cd OneBox
xcodegen generate
xcodebuild -project OneBox.xcodeproj -scheme OneBox -configuration Release build
```

工程配置（`project.yml`）：

- 部署目标 macOS 13.0，Swift 5，Bundle ID `com.liu.onebox`
- 主程序关闭 App Sandbox、关闭 Hardened Runtime、构建时不签名
- Finder 扩展（`com.liu.onebox.FinderSyncExt`）必须沙盒 + 有签名，否则 `pluginkit` 不会注册它
- 链接 `libsqlite3`、`Carbon`、`ApplicationServices`、`QuickLookUI`、`QuickLookThumbnailing`

改 Bundle ID 的话，登录项、UserDefaults 域、扩展 ID 都要跟着变，注意一并调整。

一键构建部署（编译 → 签主程序和扩展 → 装到 /Applications → 注册扩展 → 启动）：

```sh
./scripts/deploy.sh
# 想换证书：CODE_SIGN_IDENTITY="Apple Development: 你的邮箱 (TEAMID)" ./scripts/deploy.sh
```

签名这一步不能省。扩展用 adhoc 签名时 `pluginkit` 根本不认，右键菜单永远不会出现；辅助功能授权也会每次重新编译后失效。

## 项目结构

```
OneBox/
├── AppDelegate.swift               应用生命周期、菜单栏、热键、闲置释放缓存
├── OneBoxApp.swift                 SwiftUI App 入口
├── Models/
│   ├── ClipItem.swift              剪贴板条目 + 类型枚举（text/richText/image/url/file）
│   ├── DownloadItem.swift          下载条目
│   └── Snippet.swift               常用语（标题 / 正文 / 分组）
├── Services/
│   ├── ClipDatabase.swift          SQLite 封装：clips / snippets / downloads 三表 + 幂等迁移
│   ├── ClipboardMonitor.swift      轮询 changeCount、五类内容捕获、哈希、长文本外置
│   ├── DownloadMonitor.swift       下载目录监听、临时后缀过滤、写入稳定判定
│   ├── ImageStore.swift            图片/RTF/长文本落盘、缩略图异步解码与缓存
│   ├── PasteboardService.swift     写回剪贴板（纯文本 / 富文本 / 图片 / 文件）
│   ├── RetentionService.swift      按自然日清理过期记录（置顶豁免）
│   ├── SequentialPasteQueue.swift  顺序粘贴队列
│   ├── HotKeyManager.swift         Carbon RegisterEventHotKey
│   ├── GlobalHotKeyMonitor.swift   NSEvent 全局监听兜底
│   ├── EdgeDockingController.swift 贴边收纳状态机
│   ├── LaunchAtLoginService.swift  开机自启动
│   ├── FinderBridge.swift          onebox:// 路由：新建、存入、批量打印
│   ├── NewFileMaker.swift          空白 docx/xlsx/txt 生成、同名递增
│   ├── FinderMenuPreferences.swift 右键菜单项开关（JSON，主程序写、扩展读）
│   ├── FinderExtensionStatus.swift 用 pluginkit 查询扩展开关
│   └── TieZImportService.swift     从 TieZ 只读导入旧历史
├── Support/
│   ├── HotKeySpec.swift            快捷键描述、持久化、录制控件
│   ├── Notifications.swift         应用内通知名
│   └── ZipStoreWriter.swift        极简 ZIP 写入器（存储模式，无三方依赖）
└── UI/
    ├── HistoryView.swift           主界面（搜索、筛选、分组、右键菜单、下载视图）
    ├── HistoryViewModel.swift      选中态、增删改、粘贴、重载
    ├── SnippetsView.swift          常用语窗口（分组、折叠展开、拖拽、编辑器）
    ├── SettingsView.swift          设置面板
    ├── MainWindowController.swift  无边框浮窗、键盘事件、窗口尺寸记忆
    ├── CapsuleWindowController.swift 复制提示胶囊
    ├── AppTheme.swift              全局配色令牌（浅/深各一套，动态解析）
    ├── AppearanceRuntime.swift     主题与减弱透明落到 NSApp 外观
    ├── GlassBackground.swift       毛玻璃四层底板 + 卡片样式修饰器
    └── ...
FinderSyncExt/
├── FinderSync.swift                Finder 右键菜单，只发 onebox:// 请求
├── Info.plist                      NSExtensionPointIdentifier = com.apple.FinderSync
└── FinderSyncExt.entitlements      沙盒（pluginkit 只认沙盒扩展）
```

约 9,100 行 Swift，无第三方运行时依赖；UI 用 SwiftUI，窗口/热键/粘贴等底层走 AppKit。

## 数据存储

全部在 `~/Library/Application Support/OneBox/`：

```
onebox.sqlite      记录数据库
images/            图片原图、RTF、超过 64KB 的长文本
```

数据库结构（简化）：

```sql
CREATE TABLE clips (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL,                       -- text / richText / image / url / file
    text TEXT NOT NULL DEFAULT '',            -- 长文本存前 8000 字符预览
    image_path TEXT,
    rtf_path TEXT,
    file_paths TEXT NOT NULL DEFAULT '[]',    -- 文件路径 JSON 数组
    source_app TEXT NOT NULL DEFAULT '',
    source_bundle_id TEXT,
    created_at REAL NOT NULL,
    pinned INTEGER NOT NULL DEFAULT 0,
    hash TEXT NOT NULL,                       -- SHA-256，用于去重
    use_count INTEGER NOT NULL DEFAULT 0,
    text_path TEXT                            -- 长文本外置文件
);

CREATE TABLE snippets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL DEFAULT '',
    content TEXT NOT NULL,
    created_at REAL NOT NULL,
    group_name TEXT NOT NULL DEFAULT '',
    sort_index INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE downloads (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    file_path TEXT NOT NULL UNIQUE,
    file_name TEXT NOT NULL,
    file_size INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL,
    modified_at REAL NOT NULL,
    pinned INTEGER NOT NULL DEFAULT 0
);
```

**保留策略**：剪贴板记录按自然日清理，可选 1 / 3 / 7 / 15 天；下载记录 3 / 7 / 15 / 30 天。**置顶记录永不自动清理**。表结构升级都用 `ALTER TABLE ... ADD COLUMN` 幂等迁移，老数据库可直接覆盖升级。

想直接看数据：

```sh
sqlite3 ~/Library/Application\ Support/OneBox/onebox.sqlite "select * from clips limit 10;"
```

## 隐私说明

- **不联网**：除系统分享面板、打开 Finder / 文件外无任何网络行为，无统计、无上报。
- **不上传**：图片、文本、文件路径全在本机磁盘。
- **可关掉痕迹**：复制提示胶囊可关闭，关闭后复制动作零视觉残留。
- 第三方能看到的只有系统层面的东西：辅助功能权限（用于模拟粘贴）和你自己的数据库文件。

共享电脑上建议把「保存时长」设为 1 天，并关掉复制提示胶囊。

## 已知限制

- **未签名未公证**：分发靠手动 `xattr -cr` 或自己编译。
- **自动粘贴依赖辅助功能权限**：未授权时只能写回剪贴板后手动 `⌘V`。
- **富文本编辑是纯文本的**：编辑会丢掉 RTF 格式，只保留文字。
- **常用语折叠状态不持久**：关窗重开全部展开。
- **「未分组」固定在最后**，不能拖到其他分组前。
- **四列网格只对特定内容生效**：≥4 行、每行 ≤22 字、无中文标点时才排版成网格，否则按普通段落显示。
- **窗口圆角由系统决定**：无边框浮窗做不出真正自定义的 12px 圆角。
- **批量打印只覆盖 PDF 和图片**：Word / Excel 需要自家应用渲染，OneBox 不代劳，清单里会标出来。
- **右键存入的记录会被保留期清理**：和普通复制一样按天数清，不会自动置顶。
- **Docx / Xlsx 是极简结构**：空白页、无样式、无内置字体设置，打开后自己调格式。
- **Finder 扩展需手动启用**：系统规定，装完要去「登录项与扩展」打开。
- 只在 macOS 13 及以上测试过（扩展在 macOS 26 上验证）。

## 路线图

- [ ] 右键菜单自定义动作（目前固定四类）
- [ ] 常用语折叠状态持久化
- [ ] 常用语导出 / 导入（JSON）
- [ ] 剪贴板条目支持标签与更细筛选
- [ ] 敏感内容识别（密码、银行卡号）自动跳过或不落盘
- [ ] 按应用设置黑名单
- [ ] 签名与公证，提供开箱即用的安装包

路线图只是想法，不承诺时间，欢迎提 issue 讨论取舍。

## 从 TieZ 迁移

设置 → 数据 → **从 TieZ 导入历史**。OneBox 以只读方式打开 TieZ 的数据库（`~/Library/Application Support/com.tiez/clipboard.db`），把文本类历史按时间顺序导入，原数据库不做任何修改。图片类历史暂不迁移。

## 许可证

GPL-3.0，见 [LICENSE](LICENSE)。
