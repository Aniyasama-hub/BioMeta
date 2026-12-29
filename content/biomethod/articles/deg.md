## 定义解释

差异表达分析（Differential Expression Analysis, DEG）干的活很直接，就是帮每个基因回答两个问题：“它到底变了多少？”（效应量，通常看 `log2FoldChange`）以及“把组内重复的波动算进去，这个变化有多大把握不是随机撞上的？”（统计显著性，通常看 `padj`）。先拿到一张覆盖所有受检基因的完整统计表，再去画火山图、热图或做富集分析，顺序不能倒过来。

## 分析原理

### 从“两倍变化”讲起：先把方向和尺度对齐

假设做完测序深度校正后，基因 A 在对照组平均是 50，在处理组平均是 100。拿“处理 / 对照”算比值，正好是 2；取以 2 为底的对数（`log2FoldChange`），就是 `+1`。如果反过来拿“对照 / 处理”算，比值是 0.5，`log2FoldChange` 就是 `-1`。用 `log2` 尺度的好处是上调和下调完全对称：涨一倍是 `+1`，跌一半是 `-1`，画在火山图上左右两边才不会一边挤成一团、一边拉得老长。正式模型里，`log2FoldChange` 不是简单拿两组均值相除，而是广义线性模型结合重复波动和协变量（如批次）估计出来的系数。

<figure class="bm-process"><figcaption>例子：变化幅度和稳定程度要一起看</figcaption><ol><li><strong>确认方向</strong><span>比较“处理 / 对照”，对照均值 50，处理均值 100。</span></li><li><strong>衡量幅度</strong><span>归一化表达的简单比值为 2，log2 比值为 1。</span></li><li><strong>估计不确定性</strong><span>结合各重复的波动和离散度，拟合计数模型并检验。</span></li><li><strong>校正与筛选</strong><span>保存全部结果，再按事先确定的 padj 与 |log2FC| 阈值筛选。</span></li></ol></figure>

### 为什么只看倍数不行，必须算离散度

同样是均值从 50 涨到 100，下面两种情况的含金量天差地别：
- 情况一：对照组 3 个重复是 `48, 50, 52`，处理组是 `98, 100, 102`，稳得像尺子量出来的，统计证据极强。
- 情况二：处理组 3 个重复是 `5, 15, 280`，均值也是 100，但完全是被一个离群样本硬拉上去的，组内离散度大得离谱，模型自然不会给它显著的 P 值。

RNA-seq 的计数数据存在明显的“过离散”（方差远大于均值），不能用简单的泊松分布硬套。DESeq2 采用负二项分布（Negative Binomial）来建模：

$$K_{ij}\sim\operatorname{NB}(\mu_{ij},\alpha_i),\qquad\mu_{ij}=s_jq_{ij}$$

这里 $K_{ij}$ 是基因 $i$ 在样本 $j$ 里的原始观测计数，$s_j$ 是样本 $j$ 的大小因子（校正测序深度和组成），$q_{ij}$ 与实验设计里的分组、批次等变量挂钩，$\alpha_i$ 就是离散度参数，专门刻画超出泊松噪声的生物学波动。

在生物实验里，每组通常只有 3 到 5 个重复，单靠这几个数去估每个基因自己的方差非常不稳。Love 等人在 DESeq2 原始论文（Love et al., 2014, *Genome Biology*）中给出的核心解法是“信息共享”（经验贝叶斯收缩）：把所有基因放在一起拟合一条“表达均值—离散度”趋势线，再把单个基因不稳定的离散度估计往趋势线上适度拉回。同时，论文也展示了对低表达噪声基因做 `log2FoldChange` 收缩的效果——避免那种计数从 `0` 变到 `2` 就蹦出巨大倍数的假阳性基因霸占榜单。

### 为什么必须看 `padj`，不能拿原始 `pvalue` 交差

一次 Bulk RNA-seq 往往同时检验 15,000 到 20,000 个基因。哪怕两组之间完全没有真实差异，按 `p < 0.05` 的标准纯靠随机抽样，也会凭空冒出七八百个“显著”基因。Benjamini–Hochberg（BH）多重检验校正把每个基因的 P 值放回整批检验的数量和排序里重新校准，得到控制错误发现率（FDR）的 `padj`。原始 `pvalue = 0.01` 的基因，校正后 `padj` 很可能超过 `0.05`，这很正常。

看结果时要把效应量和显著性绑在一起读：有些基因 `padj` 极小但 `log2FoldChange` 只有 `0.2`（变化很稳但幅度太小，湿实验很难验证）；有些基因倍数看着很大但重复间波动剧烈。筛选阈值（比如常见的 `padj < 0.05` 且 `|log2FC| > 1`）应当按研究目的事先定好，不要为了凑出理想基因数反复改标准。

### BioWorkbench 工作站里的 DESeq2 可选参数

在工作站的差异表达流程中，除了指定对比分组与批次/配对协变量外，**离散度趋势线拟合方式（`fitType`）**和显著性检验直接决定离散度收缩的稳健程度：

- **`Parametric`（参数化拟合，默认）**：假设基因离散度 $\alpha_i$ 与平均归一化表达量 $\bar{\mu}_i$ 满足平滑的反比例关系 $\alpha = a_1 / \bar{\mu} + \alpha_0$。在常规两万基因级别的 Bulk RNA-seq 数据上拟合最稳、外推能力强。
- **`Local`（局部回归拟合）**：采用 `locfit` 非参数局部平滑拟合均值—离散度曲线。当表达分布出现双峰、或少数高/低表达区间明显偏离单调反比例曲线（如小RNA、靶向 Panel 或过滤后基因数较少）时，`Parametric` 可能无法收敛或拟合残差过大，此时应切换为 `Local`。
- **`Mean`（均值拟合）**：直接取所有受检基因离散度的算术均值作为共同趋势线。仅在基因数量极少（例如不足数百个特征）、均值与离散度之间不存在明显单调依赖关系时作为兜底选项。

在检验阶段，工作站默认执行 **Wald 检验**（将估计出的效应量 $\hat{\beta}$ 除以其标准误 $SE(\hat{\beta})$，与正态分布比对得出双侧 P 值），专门检验“某两组之间或某单个模型系数是否偏离零”，最后统一用 **BH（FDR）** 进行多重检验校正。

### 主流差异表达算法横向对比

除了工作站 Bulk 计数路径采用的 `DESeq2`（Median-of-Ratios + 负二项 Wald 检验），生信领域还有四类广泛使用的差异分析方法，各自针对不同的设计结构、样本量与数据形态：

| 方法 | 核心模型与归一化 | 检验统计量 | 核心优势 | 适用局限 |
| --- | --- | --- | --- | --- |
| **`DESeq2`（Wald，工作站默认）** | Median-of-Ratios + 负二项 GLM | Wald 检验 + BH/FDR | 小样本（每组 3–5 重复）收缩稳健，自动处理离群 Cook 距离 | 仅适合成对对比，一次不能同时检验多组因子整体效应 |
| **`DESeq2 LRT`（似然比检验）** | Median-of-Ratios + 全模型 vs 简化模型 | 似然比卡方检验（LRT） | 一次性检验多组比较、时间序列或交互项整体显著性 | 输出的 `log2FC` 仅对应特定对比，需配合簇模式分析趋势 |
| **`edgeR`（`exactTest` / `glmQLFTest`）** | TMM 归一化 + 负二项 GLM | 精确检验或拟似然 F 检验（QLF） | 拟似然 F 检验结合额外离散度不确定性，I 类错误控制极严、速度极快 | `exactTest` 仅支持单因子两组比较；极低表达区不如收缩后直观 |
| **`limma-voom` / `limma-trend`** | CPM/TMM + 均值-方差精度权重线性模型 | 经验贝叶斯调节 $t$ 检验 | 支持复杂实验设计、随机效应与重复测量；大样本下极快且灵活 | 样本量极小且存在极端零膨胀计数时，精度略逊于直接计数模型 |
| **`Wilcoxon` 秩和检验** | 归一化表达秩次（非参数） | 曼-惠特尼 U 检验 | 不依赖任何分布假设，对极端离群值高度免疫 | 小样本（如每组 3 重复）检验效能极低（最小 P 值受限于排列数），不支持批次协变量 |

#### 1. `DESeq2` Wald 检验 vs `DESeq2 LRT`（似然比检验）

`Wald` 检验适合回答“处理组 vs 对照组是否不同”；但如果你有 4 个时间点（0h、6h、12h、24h）或 3 种药物浓度，想知道“基因表达是否在任意时间点发生过变化”，逐一做两两 Wald 检验会急剧增加多重检验负担。**`DESeq2 LRT`** 通过比较包含时间因子的全模型（`~ batch + time`）与去掉时间因子的简化模型（`~ batch`），给出一个统一的整体 P 值，是时间序列和多水平因子筛选的标准方案。

#### 2. `edgeR`（`TMM` + `exactTest` / `glmQLFTest`）

`edgeR` 采用 **TMM（Trimmed Mean of M-values）** 校正文库组成偏差，同样基于负二项分布建模。对于简单的单因子两组比较，早期常用 `exactTest`；对于包含批次、配对的多因素设计，主流推荐 **`glmQLFTest`（拟似然 F 检验）**。它通过拟似然离散度（Quasi-likelihood dispersion）把基因特异性波动的不确定性正式纳入检验分母，在大样本或异质性较高的队列中，假阳性率控制往往比标准 Wald 检验更保守稳健。

#### 3. `limma-voom` 与 `limma-trend`

`limma` 本质上是针对连续正态分布数据的经验贝叶斯线性模型，但通过两套适配机制也能高效处理 RNA-seq 计数：
- **`limma-voom`**：先将计数转为 $\log_2(\text{CPM})$，非参数估计每个观测值对应的“均值—方差趋势”，为每个样本每个基因赋予精确的**逆方差权重（Precision Weights）**，再送入 `limma` 线性模型。它特别擅长测序深度差异极大的复杂设计，也是样本量较大（如每组 > 10 例）时兼顾速度与准确度的优选。
- **`limma-trend`**：当各样本测序深度相近（最大与最小文库大小比值一般不超过 3 倍）时，直接在经验贝叶斯先验方差中引入表达均值趋势，流程更轻量。

#### 4. `Wilcoxon` 秩和检验

非参数 `Wilcoxon` 检验把表达值转成秩次排名比较两组差异，完全摆脱负二项分布和正态分布假设。它在大型临床队列（如 TCGA 数百例肿瘤 vs 正常组织，或单细胞成千上万个细胞）中表现极其稳健，不会像部分参数模型那样在大样本下把极微小的均值波动放大成假阳性（Li et al., 2022）。但在常规 Bulk RNA-seq 每组 3–6 个重复的小样本实验中，`Wilcoxon` 几乎无法产生显著结果（3 vs 3 时双侧最小可能 P 值就是 `0.1`，经 BH 校正后全军覆没），且难以直接校正批次和连续协变量。

## 分析操作

### 输入准备与对比方向核对

跑 DESeq2 路径需要三样东西：**原始非负整数 Count 表**、**样本分组表**，以及实验里存在的批次或配对信息。在界面里选好实验组（Treatment）和对照组（Control）后，正的 `log2FoldChange` 代表实验组高于对照组。最稳妥的防错习惯是：跑完后随手挑一两个已知的阳性对照基因（比如敲除的目标基因，或者明确受药物诱导的标志基因），回看它在原始 Count 表里的数值，一眼就能确认方向有没有写反。

### 标准分析步骤

1. 核对 Count 列名与分组表样本名一一对应；设置低表达过滤（把在绝大多数样本里几乎不表达的基因先滤掉，既减少多重检验负担，也能让离散度拟合更干净）；检查设计矩阵里的变量能否独立区分。
2. 拟合 DESeq2 模型，提取指定对比，**完整保存**包含所有受检基因（含 `NA` 记录）的差异结果表。
3. 按预设的 `padj` 和 `|log2FC|` 阈值整理显著候选基因集。
4. 用火山图扫一遍全局的幅度和显著性分布，再用热图回看重点基因在每个生物学重复里的真实表现。
5. 下游做 ORA（GO/KEGG）时，用显著候选集搭配真实受检背景基因；做 GSEA 时，直接送入完整排序表，不要只传显著子集。

### 差异结果表怎么读，遇到 `NA` 怎么办

拿到结果表，先看 `baseMean`（平均表达量）、`log2FoldChange`（方向和幅度），再看 `pvalue` 和 `padj`。表里出现 `NA` 并不代表程序坏了，DESeq2 官方教程明确列出了三种常见原因：
- 某基因在所有样本里计数全是 0，所有统计量都是 `NA`；
- 某个样本出现极端离群值（Cook's distance 过大），默认会被标为 `pvalue = NA`、`padj = NA`；
- 基因平均表达量太低，被独立过滤（independent filtering）筛掉，此时有 `pvalue` 但 `padj = NA`。

遇到 `NA` 保留原样并查清原因即可，不要顺手填成 `0` 或 `1`。没过阈值的基因说明本次数据里的证据未达到筛选线，不等于它绝对没有生物学变化。

### 遇到设计矩阵报错或非 Count 矩阵怎么处理

如果软件提示设计矩阵不满秩（model matrix is not full rank），九成是因为两个变量完全重合或重复编码——比如对照全在批次 1、处理全在批次 2，模型在数学上无解，必须回到实验设计排查混杂。如果你的数据只有处理好的 `log2 CPM` 或芯片表达矩阵（像工作站内置的两套 GEO 示例那样），不要硬塞进 DESeq2，请走连续表达对应的 limma 路径。

[差异表达](/workstation?tool=deg) · [火山图](/workstation?tool=volcano) · [DESeq2 逐行代码](/biomethod/articles/deg-code) · [limma 介绍](/biomethod/articles/limma)

## 适用范围

- **小样本重复（每组 3–10 例）的 Bulk RNA-seq 原始 Count**：首选工作站默认的 `DESeq2`（默认 `Parametric` 拟合 + Wald 检验）或 `edgeR glmQLFTest`，依托跨基因信息共享稳定离散度估计。当拟合散点明显偏离参数曲线时切换为 `Local`，基因极少时使用 `Mean`。
- **多组时间序列或交互设计**：需要检验整体变化趋势时使用 `DESeq2 LRT` 或 `limma-voom` 的 F 检验。
- **测序深度差异悬殊或复杂随机效应设计**：优先选用 `limma-voom` 配合 `duplicateCorrelation` 等线性模型扩展。
- **大样本人群队列（每组数十至数百例）**：可补充 `Wilcoxon` 非参数检验交叉验证，剔除因参数分布失配带来的高假阳性基因。
- **已归一化的连续矩阵（芯片、`log2 CPM`、TPM）**：直接走 `limma` 线性模型，切勿四舍五入硬塞进整数 Count 模型。

无论采用哪种统计模型，无重复样本（1 vs 1）都无法可靠估计组内离散度，转录水平的差异也只是筛选候选靶点的起点，因果机制仍需独立队列或湿实验验证。

## 参考与致谢

1. Love MI, Huber W, Anders S. 2014. *Moderated estimation of fold change and dispersion for RNA-seq data with DESeq2*. Genome Biology, 15:550. [DOI: 10.1186/s13059-014-0550-8](https://doi.org/10.1186/s13059-014-0550-8)。负二项分布建模、离散度与倍数变化收缩的原始方法论文。
2. Love MI, Anders S, Huber W. *Analyzing RNA-seq data with DESeq2*. [Bioconductor 官方教程](https://bioconductor.org/packages/release/bioc/vignettes/DESeq2/inst/doc/DESeq2.html)。涵盖独立过滤、Cook's distance 离群检测、设计矩阵与 `NA` 原因说明。
3. Ritchie ME, Phipson B, Wu D, Hu Y, Law CW, Shi W, Smyth GK. 2015. *limma powers differential expression analyses for RNA-sequencing and microarray studies*. Nucleic Acids Research, 43(7):e47. [DOI: 10.1093/nar/gkv007](https://doi.org/10.1093/nar/gkv007)。连续表达值与 `limma-voom` / `limma-trend` 差异分析的经典参考框架。
4. Robinson MD, McCarthy DJ, Smyth GK. 2010. *edgeR: a Bioconductor package for differential expression analysis of digital gene expression data*. Bioinformatics, 26(1):139–140. [DOI: 10.1093/bioinformatics/btp616](https://doi.org/10.1093/bioinformatics/btp616)。`TMM` 归一化与负二项拟似然检验体系。
5. Li Y, Ge X, Peng F, Li W, Li JJ. 2022. *Exaggerated false positives by popular differential expression methods when analyzing human population samples*. Genome Biology, 23:79. [DOI: 10.1186/s13059-022-02648-4](https://doi.org/10.1186/s13059-022-02648-4)。大样本人群队列下参数模型与 Wilcoxon 检验的假阳性对比研究。

感谢 DESeq2、limma 及 Bioconductor 生态的作者与维护者。
