# biometa / BioMethod v0.2.1 发布说明 — 2026-12-29

`v0.2.1` 将 **biometa** 从单一 Bulk RNA-seq 工作站扩展为覆盖 **Bulk 转录组、单细胞转录组、多变量判别、共表达网络与通用科研绘图** 的本地分析与复现平台，继续围绕「开箱即用、开袋即食的可独立运行脚本」与「降低生信分析门槛」推进能力与体验升级。

仓库地址：[Aniyasama-hub/Biometa](https://github.com/Aniyasama-hub/Biometa) · Release Tag：`v0.2.1`

---

## 1. 分析与绘图能力扩展（30 个首页卡片 / 31 项能力）

- **单细胞转录组（scRNA-seq）全流程与单项工具**：
  - 新增向导式 **单细胞转录组（`sc_workflow`）** 14 步分析流程，串联质控、过滤、多级降维、单细胞差异分析（支持 **Wilcoxon** 与按生物样本汇总的**伪批量 DESeq2**）、下游通路、WGCNA、PPI、细胞通讯与免疫浸润。
  - 提供独立单细胞工具：**GSE 数据 QC（单队列 / 多队列）**、**异常细胞剔除**（阈值或 MAD 过滤，可选内置 `pANN_kNN` 与 `scDblFinder` 双细胞检测）、**多级 UMAP 降维**（支持 1–3 级逐级亚群、归一化与 `limma`/`Harmony` 批次校正、`UMAP`/`tSNE`/`PCA`、`Louvain`/`Leiden`/`Walktrap`，结果区带独立 **数据表 / Count 阅读框**）、**拟时序轨迹分析**（内置 `MST_Diffusion`、`Slingshot`、`Monocle3`）以及 **细胞通讯分析**（配体-受体置换检验）。
- **多变量判别与共表达网络**：
  - 新增 **PLS（PLS-DA）** 与 **OPLS-DA**（`app/R/multivariate.R`），共用 Count → VST 输入流程，输出潜变量得分、VIP、R²/Q² 及 S-plot，并支持置信椭圆与得分边缘投影重绘。
  - 新增 **WGCNA 共表达网络分析**（`app/R/network_analysis.R`），支持有符号/无符号网络、模块识别与模块-性状相关性分析。
- **首页检索与全卡片真实结果例图**：
  - 首页共 **30 个工具卡片 / 31 个分析与绘图能力**（目标基因表达与通路注释热图在首页合并为同一入口，由 `app/tools/generate_previews.R` 校验覆盖），新增首页关键词搜索与分类筛选，且每张首页卡片均配备基于真实运行结果渲染的预览图。

## 2. 开袋即食的独立复现脚本与 BioMethod 知识库扩容

- **8 段式人类可读注释的 `reproduce.R`（`app/R/portable_export.R`）**：每次导出结果包时自动提取当前分析所需的最小函数闭包与参数，打包为带有「运行环境与工作目录 → 加载软件包 → 输入文件 → 分析参数 → 图像与结果导出设置 → 分析函数 → 运行分析与保存结果 → 记录 R 会话信息」8 段清晰注释的独立脚本与 `data/` 数据包，脱离 Shiny 界面即可运行复现。
- **BioMethod 知识库扩容**：`content/biomethod/` 内容扩充至 **29 篇文章**（新增单细胞 QC/过滤/降维/轨迹/细胞通讯、PLS/OPLS-DA、WGCNA、热图聚类、GSVA/ssGSEA、PPI、TB 队列案例等）、**9 份源码索引（`scripts.json`）** 与 **34 条已核验文献（`references.json`）**。

## 3. 安装、原生加速与界面交互体验升级

- **一键安装向导 `Setup.cmd`（`launcher/setup.ps1`）**：支持交互式与 `-NonInteractive` / `-CheckOnly` / `-WithOptional` / `-Rscript` 参数，自动探测/安装 R、配置专用包库、通过国内镜像安装必需包并可选安装高级单细胞包（`Rtsne`、`Seurat`、`harmony`、`slingshot`、`monocle3`），自动生成 `biometa.lnk`。
- **原生 Rust 计算加速（`app/bin/biometa-core.exe` & `native/biometa-core/`）**：通过 `app/R/rust_bridge.R` 为矩阵质控（`qc-matrix`）、基因映射（`map-genes`）、方差筛选与缩放/距离/K-means（`matrix-algo`）、PPI 过滤（`ppi-filter`）与 GMT 过滤（`gmt-filter`）提供原生加速，不可用或关闭时自动回退纯 R 实现。
- **三主题丝滑切换与分组默认参数**：在「设置 → 界面与交互」支持 **黑夜（默认）/ 亮色 / 护眼** 三主题平滑切换；在「设置 → 分析与绘图默认」按差异/PCA、热图、单细胞、图形样式与导出分组扩展默认参数，内置 **12 套科研配色预设** 供新分析与向导流程直接选用。
- **R 包后台静默升级与逐包提示窗**：在「设置 → R 软件包」触发安装或更新后在独立目录后台执行，可关闭弹窗继续使用工作站，右上角逐包弹出绿色成功 / 红色失败自动淡化提示窗。
- **扩展托盘菜单与 GitHub Issue 报错封装**：右键系统托盘可一键触发**检查更新**、**报告问题**，并直接点击进入**全部运行中任务**与**最近 3 个已完成任务**详情页；报错弹窗（`app/R/issue_reporter.R`）自动脱敏凭据并在本机 `app/results/toolbox/issues/` 归档，支持配置 GitHub Token 直连 API 提交或一键复制 Markdown / 打开 GitHub 预填页面。

## 4. 本地隐私与分发边界

所有个人任务记录、输入快照、系统设置（含 `github_token`）、缓存及报错归档均保存在本机 `app/results/`，运行日志保存在本机 `logs/`；打包脚本 `tools/build_public.py` 与 `.gitignore` 严格禁止将上述本地数据随源码或发行包分发。

[项目首页](README.md) · [项目简介](介绍.md) · [操作指南](操作指南.md) · [安装说明](INSTALL.md) · [项目结构](ARCHITECTURE.md) · [版本记录](CHANGELOG.md)
