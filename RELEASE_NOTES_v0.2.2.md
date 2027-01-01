# biometa / BioMethod v0.2.2 发布说明 — 2027-01-01

`v0.2.2` 在保持本地计算与数据隐私边界的前提下，新增**公网在线访问与隧道穿透支持**，重点修复了多列基因注释矩阵读取与多样化样本/分组表头识别问题，并全面升级多文件上传、自动化流程断点续算、代谢组学、单细胞高阶分析与 `biometa` 命令行接口。

- **官方在线门户**：[https://aniyasama.us.ci/](https://aniyasama.us.ci/)
- **工作站在线入口（经 Cloudflare Tunnel 接入）**：[https://aniyasama.us.ci/workstation](https://aniyasama.us.ci/workstation)
- **GitHub 仓库**：[Aniyasama-hub/BioMeta](https://github.com/Aniyasama-hub/BioMeta) · Release Tag：`v0.2.2`

---

## 1. 支持公网在线使用（Cloudflare Tunnel 一键穿透）

- **跨端健康探测接口（`app/app.R`）**：新增 `GET /api/health`（支持 CORS 跨域请求），供在线官网门户实时检测本机工作站在线状态与版本号。
- **一键隧道启动器（`Start-Tunnel.cmd` / `launcher/cloudflare-tunnel.ps1`）**：集成 `cloudflared` 账号授权校验、命名隧道创建、DNS CNAME 自动绑定与本地工作站动态端口识别，一键将本机 `biometa` 映射至公网 HTTPS 地址；支持搭配 Cloudflare Zero Trust Access 开启一次性邮箱验证码保护（详见 [deploy/cloudflare/OPTION_A_GUIDE.md](deploy/cloudflare/OPTION_A_GUIDE.md)）。

## 2. 修复文件上传与矩阵 / 分组表头识别问题

- **多注释列与科学表头识别（`tb_split_matrix_table()`）**：修复表达/计数矩阵同时包含 `gene_id` 与 `gene_name`（或更多文本注释列）时，旧逻辑强制将首列以外全部转为数值导致出现 `NA` 报错（`[BW-I03]`）的问题；支持自动跳过 `#` 注释行，并仅对真实样本数值列执行严格数值校验，注释列保留为文本。
- **智能样本与分组列推断（`tb_infer_group_schema()`）**：不再局限于固定大小写或下划线表头，结合矩阵样本列名交集匹配、归一化别名识别（如 `sample_title`、`gsm_id`、`group`、`condition` 等）及分类重复规律，自动识别样本 ID 列与分组列。
- **多文件上传与防竞态锁（`app/www/uploads.js`）**：所有上传控件支持多文件上传，展示精简文件名并提供可滚动的已传文件选择列表；文件上传期间自动锁定提交与「保存并退出」按钮，防止未传完触发状态异常。
- **全流程对照组 / 实验组预选与向下游自动填充**：Bulk、单细胞与代谢组学自动化流程均在文件导入阶段直接配置对照组、实验组与分组列，并作为默认值自动填充至后续所有步骤（每步仍支持独立切换）。

## 3. 新增分析能力、流程编排与断点续算

- **代谢组学自动化与通路总图（`app/R/metabolomics.R`）**：新增化合物注释（支持结构简式/SMILES、分子质量、核质比等字段补充）、差异代谢物筛选（VIP + 倍数变化 + 显著性）、代谢物 KEGG 富集与度中心性 Impact，以及串联 KEGG 反应与组别对比红蓝定量色块的通路总图。
- **单细胞高阶扩展与临床验证（`app/R/sc_advanced.R` / `app/R/clinical_sc_ext.R`）**：新增单细胞 Marker 与群注释、批次整合评估（LISI）、供体特征基因相关性、转录因子活性（TF Regulon）、单细胞代谢评分、外部临床队列验证与生存分析（KM / Log-rank / Cox），首页图鉴扩展至 **42 张真实运行预览图**。
- **单细胞思维导图与手动排序（`app/www/mindmap.js` / `app/R/workflow_graph.R`）**：在单细胞自动化流程中提供极简白底黑框点阵思维导图画布（可选开启，支持连线、备注与 PNG 导出）及确认后手动执行顺序调整步骤。
- **每步「保存并退出」与托盘安全退出**：自动化流程每步底部栏常驻「保存并退出」，支持从「任务记录」一键恢复或直接重开弹窗确认继续（放弃则标记为 `false`）；系统托盘菜单精简为「打开 / 刷新 / 退出」，退出前先向工作站发送保存信号并清理本工程关联子进程。
- **统一 CLI 与本地参考库缓存（`biometa.cmd` / `tools/sync_references.R`）**：提供终端命令入口 `biometa.cmd`（支持 `list` / `schema` / `run` / `workflow` / `redraw` / `export`）及离线 KEGG / GO / Reactome 参考库预缓存工具。

[项目首页](README.md) · [项目简介](介绍.md) · [操作指南](操作指南.md) · [安装说明](INSTALL.md) · [版本记录](CHANGELOG.md)
