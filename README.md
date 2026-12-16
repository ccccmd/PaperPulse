<div align="center">

# PaperPulse

**悬浮在 macOS 桌面边缘的半透明毛玻璃 CCF 学术截稿、放榜与投稿脉搏罗盘**

[![Platform](https://img.shields.io/badge/macOS-14.0%2B-111111?logo=apple&logoColor=white)](https://github.com/ccccmd/PaperPulse/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0%2B-F05138?logo=swift&logoColor=white)](Package.swift)
[![UI](https://img.shields.io/badge/AppKit_%2B_SwiftUI-BehindWindow_Glass-3FB950)](Sources/PaperPulse)
[![CCF Coverage](https://img.shields.io/badge/CCF_A%2FB%2FC-All_10_CS_Domains-F5B95F)](Sources/PaperPulseCore/Resources)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

面向计算机科学全领域研究者打造的原生态 macOS 桌面悬浮插件（应用包体积仅 `~7.0 MB`，压缩包 `~2.4 MB`，无需 Electron / Tauri 或完整 Xcode IDE）。均衡覆盖 **CCF 官方目录全部 10 大学科方向（A / B / C 类）**，实时感知会议全周期脉搏（摘要截稿、全文截稿、多轮次 Cycle、Rebuttal、**录用放榜通知**）、**149 本核心期刊**与公开 **Special Issue / PACM 期刊通道 / Journal-First** 征稿动态，以及个人科研工作的**跨刊投稿全历程档案与截稿冲刺舱**。

[下载预编译 `.app`](https://github.com/ccccmd/PaperPulse/releases) · [一行命令源码构建](#安装与构建) · [一句话指令速查](#快捷键与一句话指令速查) · [架构设计](#项目结构)

</div>

---

## 界面与交互预览

| 双岛独立毛玻璃 + 历年录用率趋势 + Plan B 转投接力 | `⌘F` 一句话命令台 + 秒级截稿冲刺舱 + 时间光纤轴 |
| :---: | :---: |
| ![双岛联动详情卡](docs/screenshots/relay-detail-card.jpg) | ![冲刺舱与命令台](docs/screenshots/sprint-and-command.jpg) |
| **收起态微缩环形倒计时表盘 + 悬浮快览气泡** | **一键复制至剪贴板的 2x Retina 毛玻璃分享卡** |
| ![收起态微缩环形表盘](docs/screenshots/collapsed-rail.jpg) | ![一键生成高清分享卡](docs/screenshots/share-card.jpg) |

---

## 核心特性

### 1. 空间光学毛玻璃与物理级微交互
- **双岛独立真实壁纸模糊 + 100% 空白穿透**：基于无边框透明 `NSPanel` 与每张卡片独立裁剪连续曲率的 `NSVisualEffectView(.hudWindow, .behindWindow)`，主侧栏与右侧浮出详情卡各自实时模糊底层桌面壁纸，两卡间隙与周围透明区域通过自定义 `hitTest` **完全穿透鼠标点击与滚动**，写代码、看论文零遮挡。
- **微米级磨砂层与三段式落稳动效**：内置光学微粒散射纹理（避免纯白网页/PDF 背景下毛玻璃发灰）；呼出右侧详情卡时呈现 `T+0ms` 指数减速滑移 ➔ `T+45ms` 大号倒计时微散焦凝结 ➔ `T+85ms` 历年投稿柱状图生长与翡翠绿录用率折线一笔绘出。
- **自由拖拽、左右屏幕磁吸贴边 & 触控板物理震动**：按住面板任意非输入空白处即可拖动（跨屏幕中线自动零跳变镜像切换详情卡朝向）；靠近屏幕左/右边缘 `46pt` 触发 MacBook 触控板线性马达（`NSHapticFeedbackManager`）磁吸对齐，并可缩回屏幕边缘化为 **`17pt` 预感知呼吸玻璃感应条**（鼠标移近边缘先微探呼吸，移入自动丝滑滑出）。

### 2. 全学科均衡无偏见的 CCF 会议与核心期刊特刊追踪
- **官方 1–10 顺序均衡覆盖全部 10 大学科**：严格按 CCF 目录顺序无偏见覆盖 `DS`（体系结构/并行/存储）、`NW`（计算机网络）、`SC`（网络与信息安全）、`SE`（软件工程/系统软件/程序设计语言）、`DB`（数据库/数据挖掘/检索）、`CT`（计算机科学理论）、`CG`（图形学与多媒体）、`AI`（人工智能）、`HI`（人机交互与普适计算）、`MX`（交叉/综合/新兴）全部 10 类 **391 个 CCF A/B/C 会议**、**320+ 会议历年录用率（基于 `conference_key` 精准区分跨学科同名缩写）**与 **149 本核心期刊**；任意学科均可按住 `⌥ Option` 点击或右键一键单独聚焦，或自由组合交叉学科。
- **多轮次征稿并行、四阶段推进与全球时区精准换算**：完整保留 `VLDB`、`CCS`、`FAST` 等多轮次会议的所有待截稿 Cycle；精准支持 `AoE (UTC-12)`、`PT (PST/PDT 夏令时感知)`、`ET`、`CET`、`JST`、`UTC±HH:MM` 等全部时区并动态适配本地时区标签；当某轮次全文截稿已过而尚未放榜时，自动切入 **`Rebuttal` / `录用放榜 (Decision Notification)`** 倒计时分组。
- **全学科特刊/期刊通道与变更 Diff 提醒**：内置 10 大学科活跃 Special Issue、PACM 周期截稿（`PACMMOD`、`PACMPL`、`IMWUT`、`PACMHCI`、`TACL` 等）与 Journal-First 征稿，后台增量同步 `ccfddl` 实时源与公开特刊动态，检测到已关注刊物或启用学科旗舰会议延期/放榜更新自动提醒。

### 3. 科研投稿全生命周期战略工具箱
- **个人科研工作投稿全历程档案（Research Work Submission Journey）**：以单篇论文/科研工作为核心实体，完整记录 `立项撰写 → 摘要占坑 → 初稿投递 → Rebuttal → 未中复盘与跨刊转投（如 NeurIPS ➔ TPAMI） → 大修/小修返修 → 🎉 正式录用 → Camera Ready` 的全生命周期时间轴、稿件编号、审稿得分与意见备忘，支持归档完结与一键恢复在研；浏览任意会议或期刊卡时也可一键「投递 / 将已有工作转投至此」并自动关联真实截稿倒计时。
- **Plan B 放榜无缝转投接力链**：以任意会议的 `Decision 放榜日` 为锚点，自动推算放榜后 `8~110 天` 黄金改稿窗内可无缝接力的同领域会议、活跃特刊及常年滚动顶刊，点击接力胶囊直接跳转下一站详情。
- **截稿冲刺舱（Crunch HUD）+ 本地论文 PDF 页数实时监测**：将目标设为「冲刺」后置顶秒级 `dd HH:MM:SS` 倒计时与 5 项投稿前防踩坑 Checklist（摘要占坑、双盲匿名自检、开源复现链接、字体嵌入等），并支持通过 `PDFKit` **绑定本地 LaTeX 编译输出的 `.pdf` 文件**，每次重编译自动核对页数并在超页时高亮预警。
- **硬前置摘要锁预警 & 组会投屏防社死隐私护盾**：对于要求先于全文提前交摘要的会议，摘要截止前 `96h` 自动亮起琥珀金 `摘要锁` 强提醒；顶栏支持一键开启隐私遮罩（外接投影/屏幕镜像时自动激活，且复制分享卡时同样严格脱敏），隐藏个人在投稿件标题与审稿评分。
- **一键复制毛玻璃分享卡 & 原生日历同步**：详情卡点「分享」直接将高清渲染 PNG 写入剪贴板，在微信 / 飞书课题组群内直接 `⌘V` 发送；支持幂等去重写入 **Apple Calendar (`EventKit`)** 或批量导出符合 RFC 5545（75 字节 UTF-8 安全折行）的 **`.ics`** 日历（含提前 7 天 / 1 天 / 3 小时三重提醒）。

---

## 安装与构建

### 方式一：直接下载预编译应用（推荐）

前往 [GitHub Releases](https://github.com/ccccmd/PaperPulse/releases) 下载最新的 `PaperPulse-macOS-arm64.zip`，解压后双击 `PaperPulse.app`（或拖入 `/Applications`）即可运行。

> 若首次打开提示未签名开发者，可在终端执行一次 `xattr -cr /Applications/PaperPulse.app` 后打开。

### 方式二：从源码一行命令构建（无需安装完整 Xcode）

只需系统具备 macOS Command Line Tools（`xcode-select --install`，Swift 6.0+），克隆仓库后一行命令即可完成 Release 编译、脉搏波形图标生成、本地 Ad-hoc 签名与发布包打包：

```bash
git clone https://github.com/ccccmd/PaperPulse.git
cd PaperPulse
bash scripts/build_app.sh
open dist/PaperPulse.app
```

---

## 快捷键与一句话指令速查

### 桌面交互与全局快捷键

| 操作 / 快捷键 | 功能说明 |
| :--- | :--- |
| **`⌘⇧D`**（全局） | 随时从任何应用中**显示 / 隐藏** `PaperPulse` 悬浮毛玻璃面板 |
| **`⌘F`**（面板内） | 聚焦顶部搜索与一句话命令输入框 |
| **`Esc`** | 依次关闭弹窗 / 学科抽屉 / 清空搜索词 / 取消固定详情卡 / 隐藏至状态栏 |
| **按住面板任意空白处拖动** | 自由移动位置；拖至屏幕左右边缘 `46pt` 内自动磁吸贴边 |
| **`⌥ Option` + 点击任意学科** | 在 10 大学科筛选矩阵中一键**单独仅看**该学科（右键菜单同样支持） |
| **顶栏 `⇤` / `⇥` 贴边按钮** | 一键贴边吸附或缩回为屏幕边缘细玻璃感应条（鼠标移至屏幕边缘即滑出） |
| **顶栏 `📌` 图钉按钮** | 在「全局悬浮置顶」与「钉在桌面壁纸层（写代码不挡窗口）」间切换 |
| **顶栏盾牌小人按钮** | 开启/关闭「组会投屏隐私保护」（外接镜像投屏时自动开启） |
| **左键点击条目 / 右键点击面板** | 左键固定右侧浮出趋势详情卡；右键呼出完整贴边/同步/导出快捷菜单 |

### `⌘F` 一句话极速记进展语法

在顶部搜索框以 `+` 或 `/` 开头输入简写并按 `Return` 回车，即可零表单弹窗创建或追加个人科研工作节点：

```text
+ tpami r1 45d 补充跨数据集消融实验  # 创建 45 天后截止的 TPAMI [CCF A] Major Revision (R1)
+ tkde minor 21d                    # 创建 21 天后截止的 TKDE [CCF A] Minor Revision (R2)
+ neurips cr 2027-09-20             # 创建指定日期的 NeurIPS [CCF A] Camera Ready 终稿节点
+ sigmod sub 14d                    # 创建 14 天后截稿的 SIGMOD [CCF A] 论文投递待办
```

---

## 项目结构

```text
PaperPulse/
├── Package.swift                       # SwiftPM 工程定义 (PaperPulseCore + PaperPulse + PaperPulseTestRunner)
├── scripts/
│   ├── build_app.sh                    # 无 Xcode 依赖的一键 Release 编译、图标生成、签名与归档脚本
│   └── generate_seed_data.py           # CCF 全 10 类核心期刊与全学科特刊种子库生成脚本
└── Sources/
    ├── PaperPulseCore/                 # 核心业务与数据引擎
    │   ├── Models/                     # 10 大学科领域(DS..MX)、等级、多轮时间线、投稿历程与偏好模型
    │   ├── Services/
    │   │   ├── DeadlineTimeEngine.swift      # AoE/PT/ET/CET 多时区换算、多轮次并行与硬摘要锁检测
    │   │   ├── CCFDataService.swift          # 离线种子加载、conference_key 防碰撞映射与增量变更 Diff
    │   │   ├── StrategicFeaturesEngine.swift # Plan B 转投接力推荐、防前缀劫持命令解析、PDFKit 页数监测
    │   │   ├── CalendarExportService.swift   # EventKit 幂等日历同步与 RFC 5545 75字节安全折行生成器
    │   │   ├── NotificationScheduler.swift   # UNUserNotificationCenter 多级截稿/放榜本地通知
    │   │   └── CCFDataStore.swift            # 响应式全局状态、未过滤主数据池与无偏见时序排序中心
    │   └── Resources/                  # 内置全量离线种子快照 (391 会议 + 323 录用率 + 149 期刊 + 全学科特刊)
    ├── PaperPulse/                     # 原生 AppKit + SwiftUI 悬浮玻璃界面层
    │   ├── Window/                     # 透明穿透 NSPanel、磁吸贴边引擎、微粒毛玻璃材质与触觉反馈
    │   ├── Views/                      # 微缩环形窄胶囊、时间光纤轴侧栏、三段式详情卡与高清分享卡渲染器
    │   └── MenuBar/                    # macOS 顶部状态栏实时倒计时控制器
    └── PaperPulseTestRunner/           # 29 项全学科数据、DST 时区、防碰撞与战略算法自动化测试套件
```

### 运行自动化测试

```bash
# 1. 运行全学科种子、AoE/PT 夏令时换算、跨学科防碰撞、转投接力与快捷指令 29 项测试
swift run PaperPulseTestRunner

# 2. 运行沙盒隔离的窗口跨中线零跳变拖拽、左右磁吸贴边与隐藏恢复 8 项几何自检
./dist/PaperPulse.app/Contents/MacOS/PaperPulse --verify-window-mechanics
```

---

## 数据源与致谢

- 会议截止时间与历史录用率实时同步自开源社区项目 [ccfddl/ccf-deadlines](https://github.com/ccfddl/ccf-deadlines)（`ccfddl.com`）；
- 核心期刊目录、周期性期刊轨道（PACM 系列 / TACL 等）与特刊征稿源整理自 ACM / IEEE / Elsevier / Springer 各大出版商公开 CFP 页面；
- 学科分类与等级标准参考中国计算机学会《CCF 推荐国际学术会议和期刊目录》。

## License

本项目基于 [MIT License](LICENSE) 开源。祝各位研究者科研顺利，Paper 篇篇中理想顶会顶刊！
