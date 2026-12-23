<div align="center">

# PaperPulse

**悬浮在 macOS 与 Windows 桌面边缘的半透明毛玻璃 CCF 学术截稿、放榜与投稿脉搏**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-111111?logo=apple&logoColor=white)](https://github.com/ccccmd/PaperPulse/releases)
[![Windows](https://img.shields.io/badge/Windows-10_%2F_11_(x64)-0078D4?logo=windows&logoColor=white)](https://github.com/ccccmd/PaperPulse/releases)
[![Swift](https://img.shields.io/badge/Swift_6.0-AppKit_%2B_SwiftUI-F05138?logo=swift&logoColor=white)](Package.swift)
[![.NET](https://img.shields.io/badge/.NET_8-WPF_%2B_Win32-512BD4?logo=dotnet&logoColor=white)](windows/PaperPulse.sln)
[![CCF Coverage](https://img.shields.io/badge/CCF_A%2FB%2FC-All_10_CS_Domains-3FB950)](Sources/PaperPulseCore/Resources)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

面向计算机科学全领域研究者打造的原生态 **macOS & Windows 双平台**桌面悬浮毛玻璃插件（零 Electron / WebView 内存开销；macOS 原生 `AppKit + SwiftUI`，Windows 原生 `WPF + Win32` 免安装单文件 `.exe`）。均衡覆盖 **CCF 官方目录全部 10 大学科方向（A / B / C 类）**，实时感知会议全周期脉搏（摘要截稿、全文截稿、多轮次 Cycle、Rebuttal、**录用放榜通知**）、**149 本核心期刊**与公开 **Special Issue / PACM 期刊通道 / Journal-First** 征稿动态，以及个人科研工作的**跨刊投稿全历程档案、双轨学术脉搏月历与截稿冲刺舱**。

[下载 macOS / Windows 预编译版](https://github.com/ccccmd/PaperPulse/releases) · [一行命令源码构建](#安装与构建) · [快捷键与一句话指令](#快捷键与一句话指令速查) · [双平台架构](#项目结构)

</div>

---

## 界面与交互预览

> **UI / 动效设计灵感致敬**：本项目的双岛悬浮磨砂毛玻璃材质、窄胶囊与展开态过渡、行间滑动高光及侧边浮出趋势数据卡交互，灵感源自小红书设计师 **@ColorWayDesign** 的 UI 动效笔记 [《把侧边栏，做成一片悬浮玻璃 🪟》](https://www.xiaohongshu.com/explore/6b1b9874000000000f0294c0?xsec_token=CBro8PMMFftwlIunOzLDbNFZadA5i0iIdjBY05vnM-aI4=&xsec_source=app_share)。

| 双岛独立毛玻璃 + 历年录用率趋势 + Plan B 转投接力 | `⌘F` / `Ctrl+F` 命令台 + 秒级截稿冲刺舱 + 时间光纤轴 |
| :---: | :---: |
| ![双岛联动详情卡](docs/screenshots/relay-detail-card.jpg) | ![冲刺舱与命令台](docs/screenshots/sprint-and-command.jpg) |
| **学术脉搏月历（关注会议四阶段 + 个人投稿记录双轨日历）** | **个人科研工作跨刊投稿全历程档案（NeurIPS ➔ TPAMI）** |
| ![学术脉搏月历](docs/screenshots/academic-calendar.jpg) | ![个人投稿全历程档案](docs/screenshots/paper-journey-timeline.jpg) |
| **收起态微缩环形倒计时表盘 + 悬浮快览气泡** | **一键复制至剪贴板的 2x Retina 毛玻璃分享卡** |
| ![收起态微缩环形表盘](docs/screenshots/collapsed-rail.jpg) | ![一键生成高清分享卡](docs/screenshots/share-card.jpg) |

---

## 核心特性

### 1. 双平台原生空间毛玻璃、光学追光与灵动脉搏动效系统
- **双岛独立悬浮玻璃 + 100% 空白穿透**：macOS 端基于透明无边框 `NSPanel` 与 `NSVisualEffectView(.hudWindow, .behindWindow)`，Windows 端基于透明分层 `WPF Window` + `Win32 WS_EX_TOOLWINDOW` 烟熏黑曜石毛玻璃双岛；两卡间隙与周围透明区域**完全穿透鼠标点击与滚动**，写代码、看论文零遮挡，且不污染 `Alt + Tab` 任务切换栏。
- **实时心电示波脉冲 & 光标追随玻璃切边折射（Cursor-Tracked Specular Rim）**：顶栏徽标搭载实时荧光扫描的心电图（ECG）示波器（常态舒缓翡翠脉冲、`≤7天` 临期珊瑚红预警、冲刺舱高频琥珀金节律）；鼠标划过面板时，`1px` 毛玻璃切边与表层箔光实时跟随光标角度产生细腻的光学折射流动；隐藏至顶部状态栏或系统托盘时自动 **0% CPU/GPU 功耗休眠**，并支持偏好设置一键开关与系统「减少动态效果」自动适配。
- **三段式详情卡交响编排 + 录用流光礼花 & 冲刺舱点火扫光**：双端统一采用无回弹 `Ease-Out-Quint / Expo` 物理曲线——呼出详情卡时依次呈现微缩放滑出 ➔ 大号倒计时微散焦凝结与**里程表数字滚轮翻牌** ➔ 历年柱状图错峰生长与激光游标牵引的录用率折线一笔绘出；开启冲刺舱或完成 `5/5` 投稿自检时掠过 `360°` 边框充能彗星扫光；记录**「🎉 论文正式录用（Accepted）」**时绽放 60fps 翡翠绿 + CCF-A 鎏金 3D 翻飞微粒礼花。
- **自由拖拽、跨中线零跳变镜像、多显示器跨屏召唤 & 左右屏幕磁吸贴边**：按住面板任意非输入空白处即可拖动（越过屏幕中线时自动零像素跳变镜像切换详情卡弹出朝向，严格以可见玻璃主岛而非透明外框归属显示器，兼容多显示器混合 DPI 与窄竖屏/Sidecar）；在多屏幕场景下点击**任意一块屏幕的顶部菜单栏图标**（或按 `⌘⇧D` / `Ctrl+Shift+D`），若面板当前位于其他显示器、已隐藏、已缩回侧边、被常规窗口遮挡（桌面置底模式）或外接屏已拔出，均会**自动就地迁移并置顶唤出至当前点击的屏幕**（外接显示器热插拔与分辨率变更时自动坐标自愈）；靠近屏幕左/右边缘 `46px` 自动平滑磁吸贴边，并可缩回屏幕边缘化为 **`17px` 预感知呼吸玻璃感应条**（双侧内缝限幅，杜绝相邻屏幕鼠标误触）。
- **三种桌面驻留模式、开机自动启动 + 状态栏/系统托盘常驻**：支持「全局悬浮置顶」「钉在桌面底层（`kCGDesktopIconWindowLevel` / `HWND_BOTTOM`，写代码不挡窗口）」与「仅全局快捷键/托盘唤出」；偏好设置与顶部菜单栏 / 系统托盘右键菜单均支持**零管理员权限一键开启「登录系统时开机自动启动」**（macOS 用户级 `LaunchAgents` / Windows `HKCU\...\Run`，移动 `.app` 或便携版 `.exe` 目录后下次启动自动路径自愈），顶部菜单栏（macOS）或右下角系统托盘（Windows）实时显示最近目标倒计时。

### 2. 全学科均衡无偏见的 CCF 会议与核心期刊特刊追踪
- **官方 1–10 顺序均衡覆盖全部 10 大学科**：严格按 CCF 目录顺序无偏见覆盖 `DS`（体系结构/并行/存储）、`NW`（计算机网络）、`SC`（网络与信息安全）、`SE`（软件工程/系统软件/程序设计语言）、`DB`（数据库/数据挖掘/检索）、`CT`（计算机科学理论）、`CG`（图形学与多媒体）、`AI`（人工智能）、`HI`（人机交互与普适计算）、`MX`（交叉/综合/新兴）全部 10 类 **391 个 CCF A/B/C 会议**、**320+ 会议历年录用率（基于 `conference_key` 精准区分跨学科同名缩写）**与 **149 本核心期刊**；任意学科均可按住 `⌥ Option` / `Alt` 点击或右键一键单独聚焦，或自由组合交叉学科。
- **多轮次征稿并行、四阶段推进与全球时区精准换算**：完整保留 `VLDB`、`CCS`、`FAST` 等多轮次会议的所有待截稿 Cycle；精准支持 `AoE (UTC-12)`、`PT (PST/PDT 夏令时自动感知，兼容 IANA 与 Windows 注册表时区)`、`ET`、`CET`、`JST`、`UTC±HH:MM` 等全部时区并动态适配本地时区标签；当某轮次全文截稿已过而尚未放榜时，自动切入 **`Rebuttal` / `录用放榜 (Decision Notification)`** 倒计时分组。
- **全学科特刊/期刊通道与变更 Diff 提醒**：内置 10 大学科活跃 Special Issue、PACM 周期截稿（`PACMMOD`、`PACMPL`、`IMWUT`、`PACMHCI`、`TACL` 等）与 Journal-First 征稿，后台增量同步 `ccfddl` 实时源与公开特刊动态，检测到已关注刊物或启用学科旗舰会议延期/放榜更新自动推送系统提醒。

### 3. 科研投稿全生命周期战略工具箱
- **学术脉搏月历（关注会议全周期 & 个人投稿记录双轨日历）**：顶栏与收起态窄胶囊均配备一键切换的 `6 × 7` 毛玻璃交互月历，支持 **「全部脉搏」**、**「★ 关注会议」** 与 **「✍️ 我的投稿」** 三视图自由过滤与本地时区精准落日——采用色盲友好的**形状 + 色彩双通道编码**：已关注会议与特刊的 `摘要截稿 / 全文截稿 / Rebuttal / 录用放榜` 四阶段以发光圆点标记，个人科研工作的全部历史投稿里程碑与未来待办截止日以微胶囊标记，**「🎉 论文正式录用」纪念日**更在日历格内点亮鎏金翡翠双环光晕；点击任意日期或月度脉搏流即刻在侧边联动浮出 `318px` 详情卡，选中任意过去或未来日期均可一键 **「⊕ 在此日记投稿」** 自动预填该日期，详情卡内的四阶段进度条与投稿时间轴节点亦可一键反向定位回月历。
- **个人科研工作投稿全历程档案（Research Work Submission Journey）**：以单篇论文/科研工作为核心实体，完整记录 `立项撰写 → 摘要占坑 → 初稿投递 → Rebuttal → 未中复盘与跨刊转投（如 NeurIPS ➔ TPAMI） → 大修/小修返修 → 🎉 正式录用 → Camera Ready` 的全生命周期时间轴（最新进展自动置顶高亮，1~3 步紧凑自适应无黑边留白）、稿件编号、审稿得分与意见备忘，支持**工作标题/刊物/截止日期随时编辑（`✎ 编辑`）**、**6.5 秒防误删快照一键撤销（`⌘Z` / `Ctrl+Z`）**、归档完结与恢复在研；浏览任意会议或期刊卡时也可一键「投递 / 将已有工作转投至此」并自动关联真实截稿倒计时。
- **截稿撞期雷达（`±5 天` 多重死线预警）& Plan B 放榜无缝转投接力链**：当所检视会议/返修目标的截止日与你的其他 `★ 已关注会议/特刊` 或 `✍️ 在研个人投稿` 相距 `≤ 5 天` 时，详情卡内自动亮起琥珀金 **「⚡ 截稿撞期雷达」** 并支持一键跳转冲突项；同时以任意会议的 `Decision 放榜日` 为锚点，自动推算放榜后 `8~110 天` 黄金改稿窗内可无缝接力的同领域会议、活跃特刊及常年滚动顶刊（流式自适应多行折行、零裁切）。
- **截稿冲刺舱（Crunch HUD）+ 本地论文 PDF 页数实时监测**：将目标设为「冲刺」后置顶秒级 `dd HH:MM:SS` 倒计时与 5 项投稿前防踩坑 Checklist（摘要占坑、双盲匿名自检、开源复现链接、字体嵌入等），并支持**绑定本地 LaTeX 编译输出的 `.pdf` 文件**，实时自动核对页数并在超页时高亮预警。
- **硬前置摘要锁预警 & 组会投屏防社死隐私护盾**：对于要求先于全文提前交摘要的会议，摘要截止前 `96h` 自动亮起琥珀金 `摘要锁` 强提醒；顶栏支持一键开启隐私遮罩（外接投影/多屏克隆镜像时自动激活，且复制分享卡时同样严格脱敏），隐藏个人在投稿件标题与审稿评分。
- **一键复制毛玻璃分享卡、跨平台档案迁移备份 & 标准日历同步**：详情卡点「分享」直接将 2x Retina（192 DPI）高清渲染 PNG 写入系统剪贴板，在微信 / 飞书课题组群内直接 `⌘V` / `Ctrl+V` 发送；偏好设置内置 **macOS ↔ Windows 100% 互通的 `.json` 科研档案一键导出备份与无损合并恢复**；同时支持导出符合 RFC 5545（75 字节 UTF-8 安全折行、幂等去重 `UID`）的 **`.ics`** 日历（兼容 Apple Calendar、Outlook 与 Google Calendar，含提前 7 天 / 1 天 / 3 小时三重提醒）。

---

## 安装与构建

### 方式一：直接下载预编译免安装版（推荐）

前往 [GitHub Releases](https://github.com/ccccmd/PaperPulse/releases) 下载对应系统压缩包：

- **macOS (`Apple Silicon`, macOS 14.0+)**：下载 [`PaperPulse-macOS-arm64.zip`](https://github.com/ccccmd/PaperPulse/releases/download/v2.0.0/PaperPulse-macOS-arm64.zip)，解压后双击 `PaperPulse.app`（或拖入 `/Applications`）即可运行。
  > 若 macOS 首次打开提示未签名开发者，可在终端执行一次 `xattr -cr /Applications/PaperPulse.app` 后打开。
- **Windows 10 / 11 (`x64` 免安装独立单文件版)**：下载 [`PaperPulse-Windows-x64.zip`](https://github.com/ccccmd/PaperPulse/releases/download/v2.0.0/PaperPulse-Windows-x64.zip)，解压后直接双击 **`PaperPulse.exe`** 即可运行（已内嵌自包含 `.NET 8` 运行时，**无需安装任何额外依赖**；用户配置自动保存在 `%LOCALAPPDATA%\PaperPulse\`）。

### 方式二：从源码一行命令构建

#### macOS（仅需 Command Line Tools，无需完整 Xcode）
```bash
git clone https://github.com/ccccmd/PaperPulse.git
cd PaperPulse
bash scripts/build_app.sh
open dist/PaperPulse.app
```

#### Windows 10 / 11（需 `.NET 8.0 SDK` 与 PowerShell）
```powershell
git clone https://github.com/ccccmd/PaperPulse.git
cd PaperPulse
pwsh ./windows/scripts/build_windows.ps1
Start-Process ./dist/win-x64/PaperPulse.exe
```

---

## 快捷键与一句话指令速查

### 桌面交互与全局快捷键（macOS / Windows 对照）

| macOS 操作 | Windows 操作 | 功能说明 |
| :--- | :--- | :--- |
| **`⌘⇧D`**（全局） | **`Ctrl + Shift + D`**（全局） | 随时将 `PaperPulse` **跨屏召唤至当前光标所在屏幕**（已在当前屏幕最前时则隐藏） |
| **`⌘F`**（面板内） | **`Ctrl + F`**（面板内） | 展开并聚焦顶部搜索与一句话命令输入框 |
| **`↑` / `↓` / `⏎`**（面板内） | **`↑` / `↓` / `Enter`**（面板内） | 纯键盘上下巡航展开列表或月历议程并实时驱动侧边详情卡；回车直达征稿官网 |
| **`⌘Z`**（面板内） | **`Ctrl + Z`**（面板内） | 误删科研工作或投稿节点后 6.5 秒内一键快照恢复（Toast 内亦可点击撤销） |
| **`Esc`** | **`Esc`** | 依次关闭弹窗 / 学科抽屉 / 清空搜索词 / 取消固定详情卡 / 退出月历回列表 / 隐藏至状态栏或托盘 |
| **顶栏 `📅` 月历按钮** | **顶栏 `📅` 月历按钮** | 一键切换**学术脉搏月历**（同屏或分轨查看关注会议四阶段与个人投稿记录） |
| **按住面板任意空白处拖动** | **按住面板任意空白处拖动** | 自由移动位置；跨中线自动镜像翻转；靠近屏幕左右边缘 `46px` 自动磁吸贴边 |
| **`⌥ Option` + 点击学科** | **`Alt` + 点击学科** | 在 10 大学科筛选矩阵中一键**单独仅看**该学科（右键菜单同样支持） |
| **顶栏 `⇤` / `⇥` 贴边按钮** | **顶栏 `⇤` / `⇥` 贴边按钮** | 一键贴边吸附或缩回为屏幕边缘细玻璃感应条（鼠标移至屏幕边缘即自动滑出） |
| **顶栏 `📌` 图钉按钮** | **顶栏 `📌` / `⚓` 按钮** | 在「全局悬浮置顶」与「钉在桌面底层（写代码不挡窗口）」间切换 |
| **顶栏隐私护盾按钮** | **顶栏 `👁` / `🔒` 按钮** | 开启/关闭「组会投屏隐私保护」（外接镜像投屏时自动开启） |
| **左键点条目 / 右键点面板** | **左键点条目 / 右键点面板** | 左键固定浮出趋势详情卡；右键呼出完整贴边/同步/导出快捷菜单 |

### 一句话极速记进展语法（双平台通用）

在顶部搜索框以 `+` 或 `/` 开头输入简写并按回车，即可零表单弹窗创建或追加个人科研工作节点：

```text
+ tpami r1 45d 补充跨数据集消融实验  # 创建 45 天后截止的 TPAMI [CCF A] Major Revision (R1)
+ tkde minor 21d                    # 创建 21 天后截止的 TKDE [CCF A] Minor Revision (R2)
+ neurips cr 2027-09-20             # 创建指定日期的 NeurIPS [CCF A] Camera Ready 终稿节点
+ sigmod sub 14d                    # 创建 14 天后截稿的 SIGMOD [CCF A] 论文投递待办
```

---

## 项目结构

macOS 与 Windows 双端共享同一份离线种子库（`Sources/PaperPulseCore/Resources/*.json`），保证 391 个会议、录用率、149 本期刊与特刊数据 100% 同源同步：

```text
PaperPulse/
├── Package.swift                       # macOS SwiftPM 工程 (PaperPulseCore + PaperPulse + PaperPulseTestRunner)
├── scripts/
│   ├── build_app.sh                    # macOS 无 Xcode 依赖一键编译、图标生成、签名与归档脚本
│   └── generate_seed_data.py           # CCF 全 10 类核心期刊与全学科特刊同源种子库生成脚本
├── Sources/                            # macOS 原生实现 (Swift 6 + AppKit + SwiftUI)
│   ├── PaperPulseCore/
│   │   ├── Models/ & Services/         # 时区引擎、防碰撞录用率映射、转投接力、PDFKit 监测与 EventKit/ICS 服务
│   │   └── Resources/                  # 双端共享离线种子库 (391 会议 + 323 录用率 + 149 期刊 + 全学科特刊)
│   ├── PaperPulse/                     # 透明穿透 NSPanel、磁吸贴边、毛玻璃双岛视图与顶部状态栏控制器
│   └── PaperPulseTestRunner/           # macOS 69 项核心、开机自启自愈、撞期/备份/撤销、隐私脱敏、多屏几何与日历/动效测试套件
├── windows/                            # Windows 10/11 原生实现 (.NET 8 + WPF + Win32)
│   ├── PaperPulse.sln                  # Visual Studio / dotnet 解决方案
│   ├── PaperPulse.Core/                # 跨平台核心业务引擎（直接内嵌同源 Resources/*.json 资源）
│   ├── PaperPulse.Windows/             # WPF 透明分层悬浮双岛、Win32 热键/置底/DPI 互操作、系统托盘与 2x 分享卡渲染
│   ├── PaperPulse.Tests/               # Windows 95 项核心、开机自启自愈、撞期/备份/撤销、隐私脱敏与多屏几何断言自动化测试套件
│   └── scripts/
│       ├── build_windows.ps1           # Windows 一键编译、测试、窗口几何自检、快照渲染与单文件 .exe 打包脚本
│       └── generate_icon.py            # Windows 多分辨率 AppIcon.ico 心电脉搏图标生成脚本
└── .github/workflows/
    └── build-windows.yml               # GitHub Actions windows-latest 自动化构建、测试与 Release 发布流水线
```

### 运行双平台自动化测试

```bash
# macOS 端：69 项核心、开机自启自愈、撞期雷达、跨机备份/撤销、隐私脱敏、多屏召唤与学术日历测试 + 16 项窗口几何自检
swift run PaperPulseTestRunner
./dist/PaperPulse.app/Contents/MacOS/PaperPulse --verify-window-mechanics
```

```powershell
# Windows 端：95 项核心、开机自启自愈、撞期雷达、跨机备份/撤销、隐私脱敏、多屏召唤与学术日历断言 + 11 项 WPF 窗口几何自检
dotnet run --project windows/PaperPulse.Tests -c Release
./dist/win-x64/PaperPulse.exe --verify-window-mechanics
```

---

## 设计灵感、数据源与致谢

- **UI 与交互动效灵感**：悬浮透明毛玻璃侧栏、滑动高光胶囊及右侧独立浮出趋势数据卡的视觉与动效设计参考自小红书 **@ColorWayDesign** 的作品 [《把侧边栏，做成一片悬浮玻璃 🪟》](https://www.xiaohongshu.com/explore/6b1b9874000000000f0294c0?xsec_token=CBro8PMMFftwlIunOzLDbNFZadA5i0iIdjBY05vnM-aI4=&xsec_source=app_share)；
- **会议截稿与录用率数据**：实时同步自开源社区项目 [ccfddl/ccf-deadlines](https://github.com/ccfddl/ccf-deadlines)（`ccfddl.com`）；
- **核心期刊与特刊征稿源**：整理自 ACM / IEEE / Elsevier / Springer 各大出版商公开 CFP 页面及周期性期刊轨道（PACM 系列 / TACL 等）；
- **学科分类与等级标准**：参考中国计算机学会《CCF 推荐国际学术会议和期刊目录》。

## License

本项目基于 [MIT License](LICENSE) 开源。祝各位研究者科研顺利，Paper 篇篇中理想顶会顶刊！
