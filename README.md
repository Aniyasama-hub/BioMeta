# biometa / BioMethod (Beta)

**在线官网：[https://aniyasama.us.ci/](https://aniyasama.us.ci/)** · **工作站入口：[https://aniyasama.us.ci/workstation](https://aniyasama.us.ci/workstation)** · **42 项能力图鉴：[https://aniyasama.us.ci/modules](https://aniyasama.us.ci/modules)**

`biometa`（当前版本 `v0.2.3`）是一套面向科研人员的生物信息学分析与科研绘图工作站，与同平台 **BioMethod (Beta)** 方法知识库协同运行。平台支持 **Windows 本机桌面运行**、**`biometa.cmd` 命令行调用**，以及通过 **Cloudflare Tunnel 安全接入公网在线使用**（分析计算与原始数据仍保留在本地，不上传第三方计算服务器）。

---

## 在线官网与使用方式

- **在线官网与图鉴展示（24 小时可访问）**：打开 [https://aniyasama.us.ci/](https://aniyasama.us.ci/) 查看交互式介绍页、系统架构、GitHub 源码与全部 **42 张真实运行出图**。
- **公网远程进入本机工作站**：在运行工作站的电脑双击 `Start-Tunnel.cmd` 建立 Cloudflare Tunnel 隧道后，即可在任意设备打开 [https://aniyasama.us.ci/workstation](https://aniyasama.us.ci/workstation)（状态显示绿色「工作站在线」）点击 **「进入工作站」** 直接在浏览器运行分析。

---

## 真实分析示例与效果展示

工作站内置 **42 项分析与科研绘图能力**（每项均配有可独立运行的 `reproduce.R` 脚本与多格式高清导出）：

| 场景 | 核心能力 | 真实运行预览 |
| --- | --- | --- |
| **Bulk RNA-seq 自动化** | 从计数矩阵与分组自动串联质控 PCA、DESeq2 差异、GO/KEGG/GSEA 与热图组图，支持每步「保存并退出」断点续算 | ![Bulk RNA-seq 自动化分析](app/www/catalog-previews/bulk.png) |
| **单细胞转录组全流程** | 覆盖单/多队列 QC、双细胞过滤、1–3 级 UMAP、细胞通讯、LISI、TF Regulon、单细胞代谢与思维导图手动排序 | ![单细胞转录组全流程](app/www/catalog-previews/sc_workflow.png) |
| **代谢组学与 KEGG 总图** | 支持结构简式/分子质量/SMILES 化合物注释、PCA/OPLS-DA VIP 筛选与串联反应中间物的极简红蓝定量通路总图 | ![代谢组学通路网络](app/www/catalog-previews/metab_pathway_map.png) |
| **多变量与共表达网络** | 提供 PLS-DA / OPLS-DA 判别（VIP 与 S-plot）与 WGCNA 共表达模块-性状关联分析 | ![WGCNA 共表达网络](app/www/catalog-previews/wgcna.png) |
| **通用绘图与科研排版** | 矩阵 PCA/热图、火山图、Circos 圈图、桑基图、韦恩图、雷达图及多面板自由裁切排版 | ![基因组环形图 Circos](app/www/catalog-previews/circos.png) |

<details>
<summary>查看更多真实出图示例（OPLS-DA、差异火山图、科研图片排版）</summary>

| OPLS-DA 正交判别 | 差异表达火山图 | 科研图片排版 |
| --- | --- | --- |
| ![OPLS-DA](app/www/catalog-previews/oplsda.png) | ![火山图](app/www/catalog-previews/volcano.png) | ![科研图片排版](app/www/catalog-previews/figure_layout.png) |

</details>

---

## 核心特性（v0.2.2）

- **全覆盖多组学分析链条**：涵盖 Bulk RNA-seq 自动化分析、单细胞转录组（scRNA-seq）全流程及高阶拓展、代谢组学自动化与通路总图、PCA / PLS / OPLS-DA、WGCNA、GO / KEGG / GSEA / GSVA、免疫浸润（ssGSEA）、PPI 与临床生存/外部队列验证。
- **表头智能识别与多文件上传**：支持矩阵内含多列基因文本注释（如 `gene_id` + `gene_name`）与 `#` 注释行自动分离；智能匹配样本列名并结合分布规律推断分组列；自动化流程首步预选对照组与实验组并自动填充到后续步骤。
- **开袋即食的独立复现包（`reproduce.R`）**：每项成功任务自动提取最小依赖闭包，导出带 8 段式中文注释的 `reproduce.R` 与 `data/` 输入快照，脱离 Shiny 界面即可在 R 环境直接复现。
- **计算与重绘分离 + Rust 原生加速**：调整科研配色（内置 12 套预设）、字号、图例或 PCA 边缘投影时无需重算模型；内置 `app/bin/biometa-core.exe` Rust 加速引擎并自动回退纯 R。
- **GUI + CLI 双入口**：除图形界面与系统托盘外，提供 `biometa.cmd` 终端命令，支持批量调度与自动化工具调用。
- **BioMethod 关联知识库（`/biomethod`）**：收录 **29 篇文章、9 份源码解析、34 条文献**，与工作站分析入口双向联动。

---

## 下载、安装与使用示例

### 1. 获取工作站程序

从 [GitHub Releases](https://github.com/Aniyasama-hub/BioMeta/releases) 下载最新工作站发行包（或克隆仓库）：

```powershell
git clone https://github.com/Aniyasama-hub/BioMeta.git
cd BioMeta
```

### 2. 本地安装与启动

```powershell
# 首次运行：自动探测/安装 R 与依赖包并创建快捷方式
.\Setup.cmd

# 日常启动：后台运行服务并驻留系统托盘（右键托盘支持 打开 / 刷新 / 退出）
.\Start.cmd
```

### 3. 开启公网在线访问（搭配官网 `aniyasama.us.ci`）

```powershell
# 授权 Cloudflare 后自动创建隧道并把本地工作站映射到公网 HTTPS 入口
.\Start-Tunnel.cmd
```

启动后即可在任意浏览器打开 [https://aniyasama.us.ci/workstation](https://aniyasama.us.ci/workstation) 进入工作站（公网部署时建议在 Cloudflare Zero Trust 开启一次性邮箱验证码，详见 [方案 A 部署指南](deploy/cloudflare/OPTION_A_GUIDE.md)）。

### 4. 终端命令行（`biometa.cmd`）示例

完整命令、参数与错误码见 [biometa CLI 详细说明](app/docs/biometa-cli.md)：

```powershell
# 查看全部可用工具、工作流与参数结构
.\biometa.cmd --help
.\biometa.cmd list
.\biometa.cmd schema deg

# 运行差异分析并导出独立复现包
.\biometa.cmd run deg --input "{\"counts\":\"counts.csv\",\"groups\":\"groups.csv\"}" --params "{\"control\":\"Control\",\"treatment\":\"Treatment\"}" --out .\out_deg
.\biometa.cmd export --job .\out_deg --out .\out_deg_export

# 重绘已有任务（仅换配色/DPI，不重算模型）与预缓存注释库
.\biometa.cmd redraw --job .\out_deg --out .\out_deg_redraw --palette npg --dpi 300
.\biometa.cmd db-status
```

---

## 版本文档与数据边界

[v0.2.3 发布说明](RELEASE_NOTES_v0.2.3.md) · [v0.2.2 发布说明](RELEASE_NOTES_v0.2.2.md) · [CLI 说明](app/docs/biometa-cli.md) · [版本记录](CHANGELOG.md) · [项目简介](介绍.md) · [操作指南](操作指南.md) · [安装说明](INSTALL.md) · [项目结构](ARCHITECTURE.md)

个人任务记录、输入快照、系统设置（含本地 Token）与缓存保存在 `app/results/`，运行日志保存在 `logs/`，均不随源码或发行包分发。
