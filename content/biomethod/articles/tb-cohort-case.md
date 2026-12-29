## 定义解释

### 为什么用两个真实肺结核队列做整合演示

教科书里的合成数据往往分组分得干干净净，但真实临床队列总伴随离群样本、测序深度波动以及跨组织差异。本案例直接采用两套公开发表的肺结核（Tuberculosis, TB）人类 RNA-seq 队列，完整演示从样本质控、PCA 探索、DESeq2 差异表达、fgsea 通路富集到跨队列重叠验证的全流程：

- **主队列 `GSE107994`（外周全血）**：来自 Singhania 等人（*Nature Communications*, 2018, PMID: 29921861）在英国 Leicester 医院招募的人类外周全血队列，包含 175 例样本和 17,284 个基因符号，涵盖 `Active_TB`（53 例）、`Control`（50 例）、`LTBI`（49 例）和 `LTBI_Progressor`（23 例）四个临床状态。
- **交叉验证队列 `GSE148036`（肺组织）**：来自 Cai 等人（*Communications Biology*, 2020, PMID: 33097805）的人类肺组织 RNA-seq 队列，包含 20 例样本和 17,493 个基因符号，涵盖 `Normal`、`TB`、`Adenocarcinoma` 和 `Sarcoidosis` 四组（每组 5 例）。

把外周全血与病变肺组织摆在一起分析，不仅能复现活动性肺结核的经典外周免疫特征，还能直观检验“血液里看到的强信号，在肺部病灶组织里是不是一回事”。

## 分析原理

<figure class="bm-process"><figcaption>双队列肺结核转录组整合分析路线</figcaption><ol><li><strong>队列质控与离群剔除</strong><span>核对 GSE107994 的 outlier_flag 记录与文库大小分布，保留 158 例合格样本。</span></li><li><strong>PCA 全局结构检查</strong><span>在 Active_TB (42) vs Control (49) 的前 500 高变基因上检查主成分分离度。</span></li><li><strong>DESeq2 差异检验与 fgsea 富集</strong><span>分别拟合全血与肺组织两套双组模型，并按全基因 Wald 统计量做 GO BP 预排序富集。</span></li><li><strong>跨队列重叠与组织特异性比较</strong><span>取两队列 DEG 交集（165 个基因），对比经典干扰素基因在血液与肺组织中的效应量差异。</span></li></ol></figure>

### 主队列 `GSE107994`：质控、PCA 与差异信号

在 `GSE107994` 原始元数据中，有 17 例样本被标记为 `outlier_flag == Yes`（`Active_TB` 11 例、`Control` 1 例、`LTBI` 5 例、`LTBI_Progressor` 0 例）。按表达聚类质控记录剔除这 17 例离群样本后，共保留 158 例样本；其中主对比组为 `Active_TB` 42 例对比 `Control` 49 例。全队列原始中位文库大小为 21,638,197 reads（范围 11,761,965–34,225,374），中位检出基因数 22,569 个；经 `CPM > 1`（至少 3 个样本满足）过滤后的矩阵中位文库大小为 21,618,061 reads，中位检出基因数 17,056 个。

在主对比样本上，对 `log2(CPM + 1)` 矩阵挑选方差最大的前 500 个高变基因做中心化（不按基因缩放）PCA，结果 `PC1` 解释了 **35.88%**（35.877897%）的方差，`PC2` 解释了 **8.14%**（8.138637%）的方差，显示活动性肺结核与对照在第一主成分上存在明显的主导变异轴。

使用 DESeq2 对原始整数计数建立 `~ group` 模型检验 `Active_TB` vs `Control`（`padj < 0.05` 且 `|log2FoldChange| >= 1`）：17,284 个输入基因全部获得了有限的 Wald P 值与 BH 校正 P 值，最终检出 **1,889 个差异基因**（上调 **1,037** 个，下调 **852** 个）。典型高倍上调基因包括补体成分 `C1QC`（`log2FC = 5.42`, `padj = 1.52e-75`）、`GBP1P1`（`log2FC = 5.27`, `padj = 6.99e-96`）、`ANKRD22`（`log2FC = 5.08`, `padj = 4.38e-108`）与 `C1QB`（`log2FC = 4.98`, `padj = 6.02e-94`）；显著下调基因包括 `VSTM4`（`log2FC = -3.08`, `padj = 7.75e-05`）。

下游 `fgseaMultilevel` 对全部 17,284 个基因按 Wald 统计量从高到低排序（其中 11,876 个基因映射到人类 GO Biological Process，4,275 个大小在 15–500 的条目纳入检验），在 `padj < 0.05` 下共检出 **957 个正 NES 通路**与 **169 个负 NES 通路**：

- **向 `Active_TB` 端富集（正 NES）**：以抗细菌固有免疫为主，如 `GO:0009617 response to bacterium`（size=496, `NES = 2.50`, `padj = 1.33e-24`）和 `GO:0042742 defense response to bacterium`（size=192, `NES = 2.89`, `padj = 4.20e-22`）。
- **向 `Control` 端富集（负 NES）**：以核糖体生物发生和 rRNA 加工为主，如 `GO:0022613 ribonucleoprotein complex biogenesis`（size=426, `NES = -2.31`, `padj = 9.04e-17`）。

### 验证队列 `GSE148036` 与跨组织一致性

肺组织队列 `GSE148036` 中位文库大小为 18,011,469 reads（范围 12,361,704–20,131,602），中位检出基因 23,495 个。在 `TB`（5 例）vs `Normal`（5 例）的 DESeq2 分析中，17,493 个基因中有 17,028 个获得有限 Wald P 值与 BH 校正 P 值（465 个非零基因因独立过滤或离散度原因未产生 Wald P 值），共检出 **1,397 个 DEG**（上调 **792** 个，下调 **605** 个），头部上调基因为 `IBSP`（`log2FC = 8.94`）和 `COL11A1`（`log2FC = 8.08`），头部下调基因为 `UPK1B`（`log2FC = -7.20`）和 `ITLN1`（`log2FC = -6.75`）。

将两队列的 DEG 列表按基因符号精确取交集，共有 **165 个重叠 DEG**：其中仅 **54 个方向一致**（39 个同上调、15 个同下调），另外 **111 个方向相反**（50 个在全血上调而在肺组织下调，61 个在全血下调而在肺组织上调）。进一步查看经典的活动性肺结核外周血干扰素/固有免疫标记基因，能清晰看到显著的**组织特异性**：

| 基因 | 全血 `log2FC` | 全血 `padj` | 全血 DEG | 肺组织 `log2FC` | 肺组织 `padj` | 肺组织 DEG |
| --- | ---: | ---: | --- | ---: | ---: | --- |
| `GBP1` | 2.65 | 2.36e-86 | 是 | 0.45 | 0.699 | 否 |
| `GBP5` | 3.04 | 5.02e-151 | 是 | 1.44 | 0.204 | 否 |
| `STAT1` | 1.71 | 1.77e-65 | 是 | 1.23 | 0.180 | 否 |
| `BATF2` | 4.30 | 3.01e-130 | 是 | 0.02 | 0.994 | 否 |
| `IFITM3` | 2.95 | 3.18e-42 | 是 | -0.74 | 0.127 | 否 |
| `FCGR1A` | 3.57 | 7.85e-110 | 是 | -0.29 | 0.854 | 否 |

这些基因在外周血中呈现极强的上调信号，但在 5 vs 5 的肺组织样本中均未达到显著阈值（`IFITM3` 和 `FCGR1A` 甚至呈轻微负向变化）。这说明外周全血转录组更多反映循环白细胞组成与系统性干扰素激活，而肺组织匀浆混杂了大量肺实质上皮与基质重构信号，两者不能简单画等号。

## 分析操作

### 在工作站复现该整合分析的步骤

1. **全血主队列分析**：在[Bulk 自动流程](/workstation?tool=bulk)导入 `GSE107994` 原始整数 Count 矩阵与样本元数据，先过滤 `outlier_flag == Yes` 的 17 例离群样本，选择 `Active_TB` (42) 对比 `Control` (49)。
2. **PCA 与差异检验**：在 [PCA 工具](/workstation?tool=pca)中基于前 500 个高变基因确认 `PC1`（35.88%）与 `PC2`（8.14%）的样本结构，随后运行 DESeq2 导出完整 17,284 个基因的统计表，按 `padj < 0.05` 且 `|log2FoldChange| >= 1` 筛选 1,889 个 DEG。
3. **全基因排序 GSEA**：将全血完整差异表的 `Wald statistic` 送入 [GSEA 工具](/workstation?tool=gsea)，使用人类 GO BP 注释库与 15–500 基因集大小限制，验证抗细菌免疫通路的正向富集与核糖体生物发生通路的负向富集。
4. **肺组织交叉验证**：对 `GSE148036`（`TB` 5 vs `Normal` 5）执行相同的 DESeq2 阈值筛选获得 1,397 个 DEG，导出两份 DEG 列表后取基因符号交集（165 个重叠基因），并按调控方向拆分同向（54 个）与反向（111 个）基因集做独立生物学解释。

[进入 Bulk 流程](/workstation?tool=bulk) · [PCA 原理](/biomethod/articles/pca) · [DEG 原理](/biomethod/articles/deg) · [GSEA 原理](/biomethod/articles/gsea)

## 适用范围

本案例展示的整合策略适用于需要跨队列或跨组织（如外周血生物标志物与病变原发组织）验证转录组发现的研究。解读跨队列比较结果时需注意样本量与统计检验效能的不对称：`GSE107994` 主对比拥有 42 vs 49 例大样本，统计检验力极高；而 `GSE148036` 每组仅 5 例样本，部分中等效应量基因（如 `GBP5` `log2FC = 1.44`、`STAT1` `log2FC = 1.23`）在肺组织中虽呈同向升高趋势但未过多重校正阈值，不能简单将“不显著”等同于“无变化”。

## 参考与致谢

1. Singhania A, Verma R, Graham CM, et al. 2018. *A modular transcriptional signature identifies phenotypic heterogeneity of human tuberculosis infection*. Nature Communications, 9:2308. [DOI: 10.1038/s41467-018-04579-w](https://doi.org/10.1038/s41467-018-04579-w)（GSE107994 人类全血队列来源，PMID: 29921861）。
2. Cai Y, Dai Y, Wang Y, et al. 2020. *Human lung tissue tuberculosis RNA-seq cohort (GSE148036)*. Communications Biology. [PubMed PMID: 33097805](https://pubmed.ncbi.nlm.nih.gov/33097805/)（GSE148036 人类肺组织队列来源）。
3. Love MI, Huber W, Anders S. 2014. *Moderated estimation of fold change and dispersion for RNA-seq data with DESeq2*. Genome Biology, 15:550. [DOI: 10.1186/s13059-014-0550-8](https://doi.org/10.1186/s13059-014-0550-8)。
4. Bioconductor `fgsea`：预排序基因集富集分析实现（[Bioconductor fgsea](https://bioconductor.org/packages/release/bioc/html/fgsea.html)）。
