## 定义解释

### 单细胞质控与预处理在防什么

单细胞 RNA 测序（scRNA-seq）把成千上万个细胞分别封装测序，难免混入三类“不合格液滴”：一是**破损或垂死的细胞**（细胞质 mRNA 漏光，线粒体基因比例异常飙升）；二是**空液滴或低质量捕获**（只测到极少数 UMI 和基因）；三是**双细胞或多细胞粘连（Doublets）**（两个细胞被封进同一个液滴，基因数和总 UMI 异常翻倍）。

如果不把这些低质量细胞滤掉，它们会在下游降维聚类时单独聚成假细胞群，甚至扭曲拟时序轨迹。质控过滤之后，还需要通过**归一化**消除每个细胞测序深度的差异，并在多样本整合时用**批次校正**剥离实验批次或供体来源带来的技术偏移。

## 分析原理

<figure class="bm-process"><figcaption>单细胞数据从原始 UMI 矩阵到无批次表达矩阵的处理链路</figcaption><ol><li><strong>计算单细胞 QC 指标</strong><span>统计每个细胞的基因数（nFeature）、总 UMI 数（nCount）与线粒体基因比例（percent.mt）。</span></li><li><strong>执行细胞过滤</strong><span>按固定经验阈值或 MAD 自适应阈值剔除低质量细胞与潜在双细胞。</span></li><li><strong>表达量归一化</strong><span>选择 LogNormalize、edgeR_TMM 或 SCTransform 校正细胞测序深度差异。</span></li><li><strong>多样本批次校正</strong><span>在存在建库批次或样本效应时，使用 Harmony 或 limma removeBatchEffect 对齐空间。</span></li></ol></figure>

### 固定阈值过滤 vs `MAD` 自适应过滤（及双细胞检测）

质控围绕三个核心指标展开：检出基因数（`nFeature`）、总 UMI 计数（`nCount`）和线粒体基因百分比（`percent.mt`）。设定过滤边界有两种思路：

- **固定阈值过滤（`threshold`）**：直接划定硬线，例如要求 `nFeature >= 200` 且 `nFeature <= 6000`、`percent.mt <= 15%`。优点是规则直观、跨项目统一；缺点是不同组织天然代谢活性差异极大（例如心肌细胞、肾小管上皮细胞的线粒体比例天然高于静息淋巴细胞），套用同一条死线容易误杀正常高代谢细胞。
- **`MAD`（中位数绝对偏差）自适应过滤**：以当前样本或批次自身的分布为准，先算中位数 $\text{Median}$ 和中位数绝对偏差：

$$\text{MAD} = \text{median}(\lvert x_i - \text{median}(x) \rvert)$$

通常将超过 $\text{Median} \pm k \times \text{MAD}$（常见 $k = 3$）的细胞判为离群值（例如仅过滤右侧过高的线粒体比例 $\text{Median} + 3\text{MAD}$，或双侧过滤对数化后的 UMI 与基因数）。`MAD` 对极端值不敏感，能自动适应不同样本的测序深度与组织背景，但前提是样本中绝大多数细胞本身是高质量的。

#### 补充质控：为什么单靠 UMI 上限不够，还需双细胞检测（`scDblFinder` / `DoubletFinder`）

固定阈值和 `MAD` 的高 UMI 截断只能抓出“同型双细胞”（两个基因表达几乎一样的大细胞粘在一起，总 UMI 翻倍）。如果是**异型双细胞**（例如 1 个 T 细胞 + 1 个单核细胞封进同一液滴），它们的总 UMI 未必超过高表达单核细胞的正常上限，却会同时高表达 CD3 和 CD14，在 UMAP 上伪装成一个全新的“中间过渡亚群”。生信流程中常使用 **`scDblFinder`** 或 **`DoubletFinder`**，通过人工随机两两混合真实细胞表达谱生成“模拟双细胞”，再计算每个真实细胞在邻近空间中被模拟双细胞包围的比例来精准识别并剔除异型双细胞。

### 四种单细胞归一化算法对比

每个细胞捕获到的 UMI 总数可能相差数倍，归一化用来消除“测序捕获效率不同”导致的假差异。除了工作站内置的三种方法，Bioconductor 生态还广泛使用 **`scran` 池化反卷积归一化**：

| 方法 | 核心计算逻辑 | 特点与适用场景 |
| --- | --- | --- |
| **`LogNormalize`（工作站内置）** | 将每个细胞的基因表达除以该细胞总 UMI，乘以缩放因子（默认 `10,000`），再取自然对数 $\ln(x + 1)$ | 速度极快、解释直观，是单细胞探索的标准基线方法 |
| **`edgeR_TMM`（工作站内置）** | 基于加权截尾均值（Trimmed Mean of M-values）估计每个细胞的尺寸因子，再计算归一化后的 `logCPM` | 能稳健应对少数超高表达基因（如血红蛋白基因）占满测序量的情况 |
| **`SCTransform`（工作站内置）** | 对每个基因建立正则化负二项分布回归模型，把测序深度作为协变量回归掉，输出皮尔逊残差（Pearson Residuals） | 有效消除均值—方差依赖，防止高表达基因主导下游 PCA 与聚类，适合深度差异较大的复杂数据集 |
| **`scran`（池化反卷积归一化）** | 先把相似细胞聚成小簇，把同池内细胞计数相加（克服单细胞大量零值导致的中位数失效），再用线性方程反卷积还原出每个单细胞的尺寸因子 | 专门解决单细胞极度稀疏下的文库大小估计偏差，对细胞类型间总 RNA 含量差异大的复杂组织（如肿瘤微环境）极稳健 |

### 批次校正策略对比：`none` vs `limma` vs `Harmony` 及外部主流方案

当数据来自多个供体、不同采样日期或不同测序批次时，同一细胞类型可能按批次分裂成两团。除了工作站的三种选择（不校正 `none`、`limma removeBatchEffect`、`Harmony`），大规模图谱整合还会用到 **`Seurat CCA/RPCA`** 与 **`fastMNN`**：

- **`none`（不做批次校正）**：适用于单样本、或同一批次平行建库的样本。若没有明显技术批次，强行去批次反而会抹掉真实的供体或发育阶段差异，因此先看未校正图是必要的基线步骤。
- **`Harmony`（工作站内置）**（Korsunsky et al., 2019）：在**PCA 低维嵌入空间**内工作。它先对细胞做软聚类，在每个簇内部计算不同批次中心与全局中心的偏移量，再迭代把各批次拉向共享中心，直到批次混合均匀同时保留细胞类型差异。速度极快、内存占用低，不改写原始基因表达矩阵。
- **`limma removeBatchEffect`（工作站内置）**（Ritchie et al., 2015）：在**基因表达矩阵层面**工作。通过线性模型拟合已知批次协变量并直接减去批次效应分量，返回校正后的连续表达矩阵，方便后续需要完整矩阵的下游分析。
- **`Seurat CCA / RPCA`（锚点整合）**：通过典型相关分析（CCA）或互近邻投影（RPCA）跨批次寻找表达模式一致的“细胞锚点（Anchors）”，再计算校正向量对齐表达矩阵。CCA 擅长跨物种或批次效应极其剧烈的整合，但面对共享细胞类型很少的数据集容易“过度矫正”；RPCA 在各自 PCA 空间找锚点，速度更快且更能防止把不同细胞类型硬拉到一起。
- **`fastMNN`（互近邻校正）**：在 PCA 空间寻找不同批次间的互近邻（Mutual Nearest Neighbors, MNN）细胞对，直接利用 MNN 对之间的局部偏移向量纠正批次效应。假设每对批次至少共享一部分相同细胞类型，且细胞类型间的生物差异正交于批次偏移。

## 分析操作

### 在工作站里完成质控与预处理

1. **导入并观察分布**：进入[单细胞质控](/workstation?tool=sc_qc)工具，上传单细胞表达矩阵及细胞元数据（含批次、样本标签），首先查看 `nFeature`、`nCount` 和 `percent.mt` 的小提琴图与散点分布。
2. **选择过滤策略**：如果各样本分布相近且有明确组织先验，使用固定阈值；如果多样本测序深度参差不齐或线粒体基线未知，切换为 `MAD` 自适应过滤，并核对过滤前后的保留细胞数比例。
3. **选定归一化方法**：常规快速探索选 `LogNormalize`；存在少数超高表达基因干扰时选 `edgeR_TMM`；测序深度跨度大且希望精确挑选高变基因时选 `SCTransform`。
4. **按需开启批次校正**：检查元数据中的 `batch` 列，先观察未校正前的 UMAP 是否按批次分离。仅在确认存在明显技术批次偏移且未与分组完全混杂时，启用 `Harmony`（用于降维聚类）或 `limma removeBatchEffect`（用于矩阵层面校正）。

### 质控常见误区

- **过度追求高细胞保留率而放宽线粒体阈值**：把大量线粒体比例超过 25%–30% 的垂死细胞留下来，会在聚类图上形成一团富集核糖体/线粒体基因的“假亚群”。
- **把去批次后的矩阵拿去做差异检验**：`Harmony` 仅修改降维坐标，`limma removeBatchEffect` 调整后的矩阵仅适合可视化与探索；真正的细胞簇间差异基因检验仍应在原始 Count 或未去批次的标准化矩阵上，将批次作为模型协变量处理。

[进入单细胞质控工具](/workstation?tool=sc_qc) · [单细胞降维与聚类](/biomethod/articles/sc-dimred-cluster) · [拟时序轨迹推断](/biomethod/articles/sc-trajectory)

## 适用范围

- **质控过滤**：组织先验明确时用 `threshold` 固定阈值；多样本测序深度参差或线粒体基线未知时用 `MAD` 自适应过滤（注意：`MAD` 假设主体细胞高质量，若半数以上细胞破损则改用硬阈值）。发现疑似双表达“过渡假亚群”时，补充 `scDblFinder` 或 `DoubletFinder` 排查异型双细胞。
- **归一化**：常规快速探索用 `LogNormalize`；高表达污染基因干扰明显时用 `edgeR_TMM`；深度跨度大且追求方差稳定用 `SCTransform`；极端稀疏且细胞总 RNA 含量差异大时考虑 `scran` 池化反卷积。
- **批次校正**：先检查 `none` 基线图；确认存在技术批次且未与生物学分组完全共线性时，降维聚类优先选 `Harmony`（或 `fastMNN` / `Seurat RPCA`），需要校正后的连续矩阵展示时选 `limma removeBatchEffect`。

无论采用哪种整合方式，细胞簇间的差异表达检验仍应在原始 Count 或未去批次的标准化矩阵上，将批次作为模型协变量显式纳入。

## 参考与致谢

1. Korsunsky I, Millard N, Fan J, et al. 2019. *Fast, sensitive and accurate integration of single-cell data with Harmony*. Nature Methods, 16(12):1289–1296. [DOI: 10.1038/s41592-019-0619-0](https://doi.org/10.1038/s41592-019-0619-0)。基于迭代软聚类的单细胞低维空间批次整合方法。
2. Ritchie ME, Phipson B, Wu D, et al. 2015. *limma powers differential expression analyses for RNA-sequencing and microarray studies*. Nucleic Acids Research, 43(7):e47. [DOI: 10.1093/nar/gkv007](https://doi.org/10.1093/nar/gkv007)。线性模型及 `removeBatchEffect` 批次效应剥离的统计基础。
3. Lun ATL, Bach K, Marioni JC. 2016. *Pooling across cells to normalize single-cell RNA sequencing data with many zero counts*. Genome Biology, 17:75. [DOI: 10.1186/s13059-016-0947-7](https://doi.org/10.1186/s13059-016-0947-7)。`scran` 池化反卷积单细胞归一化方法。
4. Germain PL, Lun A, Garcia Meixide C, Macnair W, Robinson MD. 2021. *Doublet identification in single-cell sequencing data using scDblFinder*. F1000Research, 10:979. [DOI: 10.12688/f1000research.73600.2](https://doi.org/10.12688/f1000research.73600.2)。基于模拟双细胞的 `scDblFinder` 检测框架。

感谢 Bioconductor、Seurat 及 Harmony 开发社区提供的单细胞质控与整合工具链。
