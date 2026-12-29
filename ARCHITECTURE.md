# 项目架构与目录结构（v0.2.1）

统一版本号和子项目标识定义于 `shared/platform.json`：`biometa`（Beta，`/workstation`）与 `BioMethod`（Beta，`/biomethod`），当前版本 **0.2.1**。

```text
Setup.cmd → launcher/setup.ps1                 首次安装向导、环境探测与快捷方式创建
Start.cmd → launcher/start.vbs → launcher/tray.ps1 → app/start.R → app/app.R
launcher/                系统托盘（任务直达/检查更新/报告问题）、R 探测、图标与快捷方式生成
installers/              R 4.6.2 分卷安装包、来源清单与许可证
app/bin/                 预编译原生加速可执行文件（biometa-core.exe）
native/biometa-core/     Rust 原生加速源码与 CLI 测试（qc-matrix / map-genes / matrix-algo / ppi-filter / gmt-filter）
app/R/                   工作站分析、多变量判别、WGCNA/单细胞网络、Rust 桥接、绘图、设置、流程与报错封装
app/toolbox_worker.R     独立 R 后台任务执行器；界面状态严格对应真实进程状态
app/config/              分析与工程默认配置
app/examples/            内置合成示例、九套 GEO 示例及预处理脚本
app/www/                 工作站前端界面、三主题样式（night/classic/eyecare）、四语字典、全卡片例图、PPI 与排版编辑器
apps/biomethod/          BioMethod 独立知识布局、只读服务接口与文章/脚本渲染
content/biomethod/       知识库 Markdown 文章、catalog.json、scripts.json 与 references.json
shared/                  项目切换、统一路由、功能映射与公共注释元数据
legacy/                  保留兼容的旧版热图分析脚本
app/tools/               依赖检查（bootstrap.R）、包管理、本机文件选择、环境嗅探与卡片例图生成（generate_previews.R）
app/docs/                工作站帮助、功能说明与配色文档
```

## 核心架构与模块说明

两个子项目共享同一个本机 Shiny 服务，通过 `/workstation` 与 `/biomethod` 路由及 URL 查询参数（如 `?run=<id>`、`?action=check_updates`、`?action=report_issue`）联动，切换知识库不会中断正在后台运行的分析任务。

### 新增与扩展的 R 模块（`app/R/`）

- `app/R/multivariate.R`：实现 `pls`（PLS-DA）与 `oplsda`（OPLS-DA）有监督多变量判别建模，共用 Count/VST 输入链路，输出潜变量得分、VIP、R²/Q² 及 S-plot。
- `app/R/network_analysis.R`：实现 `wgcna` 共表达模块识别与性状相关性计算，以及 `sc_cellcomm` 基于配体-受体表达与置换检验的细胞通讯推断。
- `app/R/rust_bridge.R`：原生 Rust 加速桥接层（调用 `app/bin/biometa-core.exe`），在矩阵质控、方差筛选与缩放、距离计算、K-means、PPI 过滤和 GMT 过滤中按数据规模自动启用加速，二进制缺失或禁用时透明回退纯 R。
- `app/R/issue_reporter.R`：GitHub Issue 报错封装模块，负责凭据脱敏、环境诊断摘要采集、本地 Markdown/JSON 归档（`app/results/toolbox/issues/`），以及经由 GitHub API 或预填链接提交至 `Aniyasama-hub/Biometa`。
- `app/R/portable_export.R`：独立复现脚本编译器，抽取当前任务所需最小函数闭包与参数，生成带 8 段式中文注释的 `reproduce.R` 及 `data/` 输入包。
- `app/R/settings_ui.R` / `app/R/workbench_settings.R`：分组化系统设置面板，管理三主题（`night` / `classic` / `eyecare`）、四语、单细胞与多变量默认参数、科研配色预设、R 包后台静默升级及本地 GitHub Token。

### 工具预览与工程脚本（`app/tools/` & `launcher/`）

- `launcher/setup.ps1` / `Setup.cmd`：独立安装入口，支持交互式与 `-NonInteractive` / `-CheckOnly` / `-WithOptional` / `-Rscript` 模式配置 R 环境、本地包库与 `biometa.lnk`。
- `launcher/tray.ps1`：驻留托盘管理器，读取运行状态并动态展示所有排队/运行中任务及近 3 个已完成任务直达入口，支持四语同步、更新检查与问题反馈跳转。
- `app/tools/generate_previews.R`：根据 `menu_catalog` 与 `tb_tool_catalog()` 为 `app/www/catalog-previews/` 生成并校验全部真实运行例图（30 张 PNG 覆盖 31 个工具/流程 ID）。

### BioMethod 知识库统计与关联

BioMethod 通过文章、技术帖与真实源码 ID 关联，不复制第二套分析实现。当前 `content/biomethod/` 索引包含 **29 篇文章**（涵盖 Bulk 流程、单细胞、PLS/OPLS-DA、WGCNA、热图、GSVA/ssGSEA、PPI 等）、**9 份源码索引（`scripts.json`）** 与 **34 条已核验参考文献（`references.json`）**。

## 本地运行与隐私边界

工作站分析与绘图解耦，任务快照、计算结果、设置、Token、缓存及问题归档保存在 `app/results/`，运行日志保存在 `logs/`。公开打包脚本 `tools/build_public.py` 与 `.gitignore` 严格排除 `app/results/`、`logs/`、本地测试产物与开发规则文件，个人数据与凭据不随源码或发行包分发。控制台排错入口 `launch.ps1` 仍可单独使用。
