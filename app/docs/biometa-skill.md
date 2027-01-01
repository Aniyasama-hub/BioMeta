---
name: biometa-cli
description: 用 BioWorkbench CLI 在本机查询工具、质控、运行分析流程、重绘和导出复现包。
---

# biometa CLI

在 BioWorkbench 项目根目录调用 `.\biometa.cmd`。输入和输出使用绝对路径，含空格的路径加引号。`.\biometa.cmd --help` 显示命令说明。

## 1. 查目录和参数

~~~powershell
.\biometa.cmd list
.\biometa.cmd schema matrix_pca
~~~

`list` 的 `tools` 是可执行的工具，`workflows` 给出 Bulk 和单细胞流程的默认步骤。`schema` 返回主输入字段、默认模式下需要的附加输入、参数默认值、可选值和绘图范围。切换输入模式时，按工具的输入规则补齐附加文件。

## 2. 执行质控或单步分析

~~~powershell
$root = (Get-Location).ProviderPath
$matrix = Join-Path $root 'app\examples\matrix.csv'
$work = Join-Path $root 'biometa-session'
$job = Join-Path $work 'pca'
.\biometa.cmd qc-matrix --input $matrix
.\biometa.cmd run matrix_pca --input $matrix --out $job
~~~

原生命令沿用 `biometa-core.exe` 的参数、输出和退出码。质控、映射或过滤前，用 `.\biometa.cmd <原生子命令> --help` 查看该命令的参数。

`--input` 对应 `schema.inputs.primary`。`--params` 接受 JSON 对象或 UTF-8 JSON 文件路径。在 Windows 命令行优先传文件路径，便于保留引号和非 ASCII 字符。用 `inputs` 指定附加输入文件，用 `params` 指定分析参数，用 `style` 指定绘图设置。以下 JSON 可随 `--params <文件路径>` 传给 `matrix_pca`。

传内联 JSON 时，PowerShell 可用 `--params '{"params":{"pca_scale":true}}'`，CMD 可用 `--params "{\"params\":{\"pca_scale\":true}}"`。

~~~json
{
  "params": { "pca_scale": true },
  "style": { "formats": ["png"], "width": 6, "height": 5, "dpi": 150 }
}
~~~

运行 `deg` 时，`--input` 传 counts 文件，`inputs.groups` 传分组表绝对路径，`params.control` 和 `params.treatment` 使用表中的实际组名。`volcano`、`go`、`kegg` 和 `gsea` 默认将 `--input` 视为完整差异结果表。若从 counts 开始，设 `params.downstream_input` 为 `false` 并提供分组表。使用自备 GMT 时提供实际来源、版本和标识类型。用完整受检基因表为 ORA 提供背景，用完整有效统计量为 GSEA 提供排序。

## 3. 运行多步流程

~~~powershell
$flow = Join-Path $work 'matrix-flow'
.\biometa.cmd workflow bulk --input $matrix --out $flow --steps matrix_pca,matrix_heatmap,figure_layout
.\biometa.cmd workflow bulk --input $matrix --out $flow --steps matrix_pca,matrix_heatmap,figure_layout --resume
~~~

`workflow` 接受 `bulk`、`sc_workflow`、`metabolomics` 或自定义 JSON preset 的绝对路径。`--steps` 接受逗号分隔的工具 ID，优先于 `--params` 的 `steps`、preset 的 `steps` 和内置顺序。自定义 preset 可指定 `kind`，默认为 `bulk`。分组表路径传给 `groups`，组名传给 `control` 和 `treatment`。共用的 `inputs`、`params` 和 `style` 沿用 `run` 的结构。

下面的 preset 用于 Bulk counts。把 `groups` 换成与 counts 匹配的分组表路径，再运行 `biometa workflow <preset.json> --input <counts.csv> --out <workflow_dir>`。

~~~json
{
  "kind": "bulk",
  "groups": "C:/data/groups.csv",
  "control": "Control",
  "treatment": "Treatment",
  "steps": ["pca", {"id": "de", "tool": "deg", "params": {"min_count": 10}}, "volcano"],
  "style": {"formats": ["png"]},
  "stage_params": {"volcano": {"labels": true}}
}
~~~

每步可用字符串工具 ID，也可用对象指定 `id`、`tool`、`inputs`、`params` 和 `style`。重复使用一个工具时给各步设置唯一 ID。`stage_params` 可按工具名或步骤 ID 覆盖分析参数，步骤 ID 优先。命令行 `--params` 可提供相同配置。运行内置流程前，按 `schema` 为所选步骤准备附加输入和参数，例如单细胞目标热图所需的 `targets`。

差异分析后的火山图、富集、热图和网络按各自输入模式接收 `deg_all.csv`、`vst.csv` 和 `sample_mapping.csv`。单细胞步骤接收上游细胞计数及元数据，适用的矩阵工具可使用上游 UMAP 步骤的归一化表达。`figure_layout` 按执行顺序从已有 PNG 的步骤各取一张主图，最多取 12 张。步骤级 `inputs` 可指定输入文件。

每步写入 `<workflow_dir>/<序号>_<步骤ID>/`。使用相同输入路径、步骤与配置运行 `--resume` 时，CLI 从 `workflow_state.json` 校验流程，并复用 `status.json` 为 `completed` 的步骤。未完成步骤重新运行，已有尝试目录保存在同一流程目录。更换输入数据或配置时使用新的输出目录。

流程在 stdout 返回一行 JSON。 `status` 为 `ok` 或 `error`，`workflow` 为内置流程名或 preset 路径。`steps_completed` 和 `steps_skipped` 分别列出本次完成和复用的步骤 ID。`outputs` 含流程目录、状态文件和按步骤 ID 索引的产物，`metrics` 按步骤 ID 索引分析摘要。出错时返回 `error_code` 和 `error`，若已进入某一步则同时返回 `failed_step`。

## 4. 重绘或导出

~~~powershell
.\biometa.cmd redraw --job $job --out (Join-Path $work 'pca-redraw') --palette Quietude --dpi 150 --width 6 --height 5
.\biometa.cmd export --job $job --out (Join-Path $work 'pca-export')
~~~

`--out` 使用新目录或空目录。`--job` 指向可信的本机已完成任务目录，包含 `request.rds` 和 `status.json`。重绘还需要 `render.rds` 或 `batch.rds`，宽高单位为英寸。配色可用 `schema.palettes` 中的全名，或 `Quietude` 等预设英文名。导出生成 `reproduce.R`、输入数据目录和 `reproduce.zip`。解压后在脚本所在目录用具备所需依赖的 R 运行 `Rscript --vanilla reproduce.R`。

## 5. 读取状态与产物

R 命令默认在 stdout 返回一行 UTF-8 JSON，启动、包加载和分析日志在 stderr。检查退出码和 `status`，两者分别为 `0` 和 `ok` 时，从 `outputs` 读取任务路径及产物，从 `metrics` 读取摘要。摘要以实际落盘的表为准，字段随工具而变。PCA 方差单位为百分比，单细胞保留比例为 0 到 1。富集的 `top_pathways` 按调整 P 值排序，GSEA 也报告 NES。GSVA 按 `params.padj` 统计显著通路。批量两组比较的摘要按比较 ID 记录在 `metrics.comparisons`。

失败时依据 `error_code`、`error` 和 stderr 核对输入、参数、依赖或绘制设置。单步任务重试使用新的输出目录，流程续跑使用 `--resume`。

## 6. 单细胞标准流程与临床验证

单细胞质控、过滤、降维、轨迹、群注释与扩展工具支持 CSV、TSV 和 RDS。矩阵行名为基因 ID，列名为细胞 ID。RDS 可包含普通 matrix、dgCMatrix 或带 counts 的 Seurat 对象。Seurat 优先读取 RNA assay，并合并分拆的 counts 层，可直接使用对象元数据，也可上传表格覆盖。

标准顺序为 `sc_qc → sc_filter → sc_umap → sc_lisi → sc_annotate → deg → volcano → custom_heatmap → sc_feature_corr → go → kegg → gsea → gsva → network → sc_cellcomm → sc_trajectory → sc_tf_regulon → sc_metabolism → sc_external_val → immune`。WGCNA 可单独执行或加到自定义流程。

流程接力包含 UMAP 的 PCA 坐标、群注释、细胞矩阵和 DEG 结果。未指定特征相关性目标时，流程使用上游 DEG 按 FDR、绝对效应排序的前六个基因。外部验证需要单独的队列表达矩阵与临床分组，CLI 在该步骤的 `inputs.matrix` 和 `inputs.groups` 提供绝对路径。验证签名、Hub 基因和 ROC 方向根据发现队列提前确定。未填写验证基因时，流程沿用特征相关性步骤的基因。

| 扩展工具 | 输入与计算 | 主要产物 |
| --- | --- | --- |
| `sc_lisi` | 细胞元数据含 `batch` 和 `cell_type`、`lineage` 或 `cluster`。可提交表达矩阵，或以 `embedding_after` 和可选 `embedding_before` 提供降维表，首列为细胞 ID。计算等权 kNN 逆 Simpson 指数、批次混合轮廓分数 `1 − abs(s)` 和细胞类型原始轮廓宽度。 | `integration_cell_metrics.csv`、`integration_metric_summary.csv`、分面箱线图。 |
| `sc_feature_corr` | 元数据含 `donor_id` 或 `sample_id`。在 `params.target_genes` 或 `inputs.targets` 提供至少两个匹配基因。默认逐细胞做每万计数归一化并取 log1p，再按供体求均值。至少三位供体参与 Spearman 与 BH 校正。输入已归一化时设 `sc_score_input=normalized`。 | `donor_expression.csv`、`spearman.csv`、表达分布及散点图。 |
| `sc_tf_regulon` | `inputs.tf_network` 可提供 `tf,target,weight`，负权重表示抑制。留空使用紧凑的人鼠核心靶标集，鼠基因符号按唯一的大小写匹配识别。基于有符号权重计算 ULM 活性并按供体、细胞群求均值。 | `tf_activity_matrix.csv`、`donor_tf_activity.csv`、`differential_tf.csv`、覆盖率、热图和差异柱状图。 |
| `sc_metabolism` | 用自建 `inputs.gmt`，或从物种匹配的 MSigDB C2 KEGG／Reactome 筛选代谢通路。参考不可用或无匹配时使用内置核心集合。默认对排名前 20% 的基因计算秩 AUC；`sc_score_method=ssgsea` 使用 GSVA。通路得分反映转录活性。 | `cell_metabolic_scores.csv`、`donor_metabolic_scores.csv`、`differential_metabolic_pathways.csv`、覆盖率、点图和热图。 |
| `sc_external_val` | 输入已归一化表达及 `sample_id,condition`。目标表用 `gene` 标识基因，`set` 用于区分签名，`role=hub` 指定单基因检验。单列清单同时计算合并签名和各 Hub 表达。可用 ssGSEA 或秩 AUC。根据预设的 `sc_roc_direction` 计算 AUC 和 DeLong 95% CI。 | `external_validation_statistics.csv`、样本分数、ROC 坐标、ROC 图和分组箱线图。 |

三个组间评分工具使用 limma 与 BH-FDR。每组每个细胞群至少需要两位独立供体才能比较，缺少重复的细胞群在 CLI 摘要中列出。建议显式给定 `control` 和 `treatment`，差值为实验组减对照组；恰有两组且未指定方向时，按组名排序取前者为对照。外部队列每行代表一位独立受试者。ROC 的 `higher` 表示预期实验组高分，`lower` 表示预期实验组低分。

### 群注释与生存分析

| 工具 | 输入与参数 | 主要产物 |
| --- | --- | --- |
| `sc_annotate` | 表格首列是基因，其余列是细胞。`inputs.groups` 提供含 `cell_id`（也接受 `sample_id` 或 `barcode`）及 `cluster` 的元数据。`sc_expression_scale` 接受 `linear`、`log1p`、`log2p1`。 | `sc_markers.csv`、`sc_annotated_cells.csv`、`sc_cluster_annotations.csv`、Marker 点图和群注释图。 |
| `survival` | 表格首列是特征，其余列是样本。也支持以 `sample_id` 为键的特征表。`inputs.groups` 提供 `sample_id,time,status`，1 表示事件、0 表示删失。`target_gene` 选择基因或特征。 | `survival_summary.csv`、`survival_groups.csv` 和 KM 曲线。摘要含 Log-rank P、High 相对 Low 的 Cox HR 和 95% CI。 |

单细胞 Marker 默认使用 Wilcoxon 检验，按群做 BH 校正。`sc_marker_test=welch` 可直接选择 Welch。可用 `inputs.targets` 上传含 `cell_type,gene` 的 CSV 或 JSON，也可用 `params.marker_dict` 传入如 `{"T cell":["CD3D","CD3E"],"B cell":["MS4A1","CD79A"]}` 的对象。注释评分结合群间表达比例差和正向 log2FC，无正向支持时标记为 `Unassigned`。

`survival_cutoff` 默认 `median`，大于分界值划入 High。`best` 搜索满足 `survival_min_fraction` 的切点，报告原始及 Bonferroni 校正后的 Log-rank P。该模式下 HR 和区间描述所选分组。Cox 估计不稳定时由 `cox_status` 标记。特征表支持数值特征和有序 I–IV 分期。

## 7. 代谢组学流程

代谢定量表每行一个化合物或峰特征，每个样本一列。分组表支持 `sample_id,condition`，按样本 ID 对齐定量列，其余列可存放化合物注释。使用 `control` 和 `treatment` 明确指定比较方向。

~~~powershell
.\biometa.cmd workflow metabolomics --input $metabolites --params $metabParams --out $output
~~~

~~~json
{
  "groups": "C:/data/metab-groups.csv",
  "control": "Control",
  "treatment": "Treatment",
  "ion_mode": "positive",
  "mass_tolerance_ppm": 10,
  "metab_norm": "median",
  "metab_scaling": "pareto",
  "vip_cutoff": 1,
  "metab_p_cutoff": 0.05,
  "log2fc": 1,
  "target_pathways": "map00010,map00020",
  "style": {"formats": ["png", "svg", "pdf"]}
}
~~~

1. `metab_annotate` 从原表、KEGG 化合物快照和 PubChem 缓存读取注释，缺失时查询公共 API。保留样本定量列，输出 `metabolites_annotated.csv`、覆盖率图和 `mapping_quality.json`。按 ppm 限定质量候选，按每行的 `adduct` 计算 `theoretical_mz`。该行未填写加合离子时，使用 `ion_mode` 对应的默认值。`annotation_status` 为 `ambiguous_candidate` 时，`candidate_matches` 列出最多 5 个候选。联网查询发送化合物名称、结构字符串、公式、质量或公共编号。`reference_offline=true` 时使用本地缓存。
2. `metab_diff` 做缺失过滤、Min/2 填补、TIC 或中位数归一化、log2(x+1) 和 Pareto 或 Auto 缩放，再运行 PCA、OPLS-DA 与单变量检验。默认差异标准为 VIP > 1、BH FDR ≤ 0.05、|log2FC| ≥ 1。`metab_test` 可选 Welch 或 Wilcoxon，`metab_p_metric` 可选 FDR 或原始 p 值。输出完整及显著 DEM 表、处理后矩阵、PCA 坐标、OPLS-DA 模型指标、QC、火山图和聚类热图。Q² 使用整张表预处理后的输入，逐折重拟合判别模型。
3. `metab_kegg` 用通过检验且能映射到 KEGG BRITE 代谢分类的实测化合物构建背景，对 DEM 做超几何检验及 BH 校正。对已有 KGML 或用户指定的命中通路计算化合物度占比，并尝试为排名前 `pathway_top` 的命中通路补齐 KGML。输出富集表和 Impact 气泡图。`topology_status` 记录逐条通路的拓扑计算状态。
4. `metab_pathway_map` 默认使用富集结果中排名靠前的有命中通路，也可用 `target_pathways` 或 `inputs.pathway_names` 指定通路。按 DEM 间的最短反应路径保留中间物，绘制有向反应边。节点旁两格色块依次显示对照组和处理组的组均 Z 分数，灰色表示缺少定量。独立运行时，将归一化矩阵传给 `--input`（`matrix`），分组表传给必填的 `inputs.groups`，DEM 表传给可选的 `inputs.deg`。如果 `--input` 同时包含差异结果列（含 `significant`）和分组表对应的样本定量列，可省略 `inputs.deg`。通路 ID 文件 `inputs.pathway_names` 也为可选输入。

流程自动传递注释表、DEM 表、归一化矩阵和 KEGG 通路 ID。缺少 KEGG 参考或没有通路命中时，步骤输出状态和相应的空结果表。纯代谢物分析采用 KEGG 富集与拓扑 Impact。方法参见 [MetaboAnalyst 经典协议](https://www.nature.com/articles/nprot.2011.319) 和 [MetaboAnalyst 通路拓扑说明](https://www.metaboanalyst.ca/MetaboAnalyst/Secure/pathinteg/IntegParamView.xhtml)。

## 8. 本地注释库

~~~powershell
.\biometa.cmd db-status
.\biometa.cmd db-sync --sources go --species mouse
.\biometa.cmd db-sync --sources kegg,reactome,kegg_compound --species human,mouse --pathways map00010,map00020 --force
~~~

`db-status` 完全离线，返回一行 JSON 并检查快照和 SHA-256。`db-sync` 默认同步 GO、KEGG、Reactome 与 KEGG 化合物参考库，物种为人和小鼠。GO 从本地 `GO.db`、`AnnotationDbi` 与物种注释包提取。远端失败时输出警告到 stderr 并保留旧缓存。定期任务可调用 `db-sync --force` 刷新缓存，查看 stdout 的 `status` 与 `sync` 判断更新结果。

快照位于 `app/results/toolbox/references/`，`manifest.json` 记录物种、时间、版本、条目数和校验值。`BIOMETA_REFERENCE_DIR` 可为一次命令指定单独的快照目录。GO 富集优先使用有效的对应物种快照。API 格式参见 [KEGG REST 文档](https://www.kegg.jp/kegg/rest/keggapi.html) 和 [PubChem PUG REST](https://pubchem.ncbi.nlm.nih.gov/docs/pug-rest)。
