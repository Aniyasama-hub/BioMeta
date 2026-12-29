## 定义解释

拿到一份转录组表达矩阵，动辄一两万个基因，很多时候我们关心的不只是“哪个基因在两组间有差异”，而是：**哪些基因在跨样本间总是同起同落？这些抱团变化的基因群，跟体重、炎症指标或临床分期到底有没有关系？**

WGCNA（Weighted Gene Co-expression Network Analysis，加权基因共表达网络分析）干的就是这件事。它先把跨样本变化模式相似的基因聚成不同的“模块”（Module），再拿这些模块去跟临床性状做关联，帮你把上万个基因的筛查问题，压缩成“重点盯哪几个模块”的问题。这套框架最早由 Langfelder 和 Horvath 在 2008 年的[方法论文](https://link.springer.com/article/10.1186/1471-2105-9-559)中系统提出。

在往下看之前，有两个常见误区必须先拎清：
1. **共表达不等于因果调控**：两个基因在样本里一起升高，可能只是因为某种免疫细胞比例增加了，或者受同一个上游信号影响。网络里连了一条线，只能说明它们统计上“步调一致”，不能直接当成谁调控谁。
2. **模块颜色只是代号**：WGCNA 习惯用 `blue`、`turquoise`、`brown` 这些颜色给模块命名，它们纯粹是编号。换一批样本或改一下参数，原本叫 `blue` 的模块下次可能就叫 `yellow` 了，颜色本身没有任何生物学含义。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/01-coexpression.png" alt="共表达：比较跨样本的变化模式">
<figcaption>图1｜A、B各代表一组变化相似的基因；曲线为概念示意，横向排列的是不同样本，不代表时间。</figcaption>
</figure>

## 分析原理

WGCNA 的核心逻辑分四步走：算相关、加权、算拓扑重叠、提特征向量。

### 1. 软阈值（Soft Thresholding）：为什么不直接画“硬”连线？

传统的共表达网络喜欢设一个硬阈值（比如相关系数 $r > 0.8$ 才连线，否则不连）。这种一刀切的做法很粗暴：$0.79$ 和 $0.81$ 差了 $0.02$，结果一个被砍掉、一个保留，丢失了大量连续的强弱信息。

WGCNA 改用**软阈值**，也就是给相关系数做幂运算（$\beta$ 次方），把强弱关系连续地拉开差距。实际分析中最常用的是**有符号网络（signed network）**：强正相关的基因对权重保留得高，负相关的基因对权重被压到接近 0；而无符号网络（unsigned network）会把强负相关也当成强连接，解释生物学意义时容易混淆正负调控方向，因此多数场景推荐用有符号网络。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/02-soft-power.png" alt="软阈值：把相关性转为连接权重">
<figcaption>图2｜有符号网络的公式演示：β越大，较弱相关对应的权重越小；β＝6仅为举例。</figcaption>
</figure>

### 2. 拓扑重叠度（TOM）：不只看“俩人熟不熟”，还看“共同好友多不多”

算完加权邻接矩阵后，WGCNA 不会直接拿它去聚类，而是再算一步 **TOM（Topological Overlap Measure，拓扑重叠度）**。

TOM 的直觉很简单：如果基因 A 和基因 B 不仅自己相关性高，而且它俩共同连接着一大批相同的“邻居基因”，那它俩在网络里的关系就非常稳固，TOM 值就高。这样能有效过滤掉个别样本噪声导致的偶然相关。随后基于 TOM 距离做层次聚类和动态树剪切，就能把基因划分成一个个模块（未归入任何模块的散兵游勇统一放进 `grey` 灰色模块）。

### 3. 模块特征向量（ME）与性状关联

一个模块里可能有几百个基因，怎么拿去跟临床指标算相关？WGCNA 对每个模块内部做一次主成分分析（PCA），取第一主成分作为该模块的**模块特征向量（Module Eigengene, ME）**。你可以把 ME 理解成这个模块在每个样本里的“综合打分”，它既不是某一个具体基因，也不是所有基因的简单算术平均，而是最能代表这组基因整体波动方向的那条主线。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/03-module-me.png" alt="模块：把一组基因概括成一条曲线">
<figcaption>图3｜左侧为构造举例的三条标准化表达曲线；右侧为同一矩阵的第一主成分得分，方向已对齐。</figcaption>
</figure>

有了 ME，就可以直接把它跟临床指标（比如体重、血糖、肿瘤分期）算相关或做回归，先锁定显著相关的模块。锁定模块后，再回头挑模块里的核心基因，主要看两个指标：
- **模块成员度（MM, Module Membership）**：单个基因的表达谱与所在模块 ME 的相关系数，反映它有多“合群”。
- **模块内连接度（kWithin）**：这个基因跟同模块其他基因的连接权重总和，反映它在模块内部是不是“社交中心”。

这两个指标通常正相关，但并不等价。挑枢纽基因（Hub gene）时，不能只看 MM 或 kWithin 高，还得结合该基因本身与临床性状的相关性（GS, Gene Significance），以及后续的生物学验证。[模块与性状教程](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-03-relateModsToExt.pdf)里给出了完整的计算细节。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/04-trait.png" alt="从模块到临床问题">
<figcaption>图4｜先汇总模块，再检验其与性状的关系；混杂因素和多重比较影响证据强度。</figcaption>
</figure>

## 分析操作

### 1. 准备两张表，先核对样本再干活

WGCNA 需要两张输入表：表达矩阵和样本性状表。**注意格式坑**：常规差异分析习惯“行是基因、列是样本”，但 WGCNA 的大多数核心函数要求表达矩阵**“行是样本、列是基因”**，读取后记得先转置。

两张表必须按样本 ID 严格对齐，绝对不能看着行数一样就直接拼接。动工前先做三项体检：检查缺失值（`goodSamplesGenes`）、排查重复样本、用样本聚类树抓出离群样本（Outlier）。发现离群样本时，先去核对测序质量（如比对率、测序深度）和临床记录，确认是技术异常再剔除，不要为了图好看随便删样本。[输入教程](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-01-dataInput.pdf)就是从这步开始的。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/05-input.png" alt="两张输入表：样本必须一一对应">
<figcaption>图5｜表达矩阵与性状表使用相同样本编号和顺序；表内文字为字段示意，没有真实患者数据。</figcaption>
</figure>

### 2. 表达数据预处理与基因过滤

如果是 RNA-seq 原始计数（counts），必须先过滤掉在绝大多数样本里都不表达的低表达基因，做完样本间归一化后，再进行方差稳定化变换（如 DESeq2 的 VST 或 `voom` 转换），千万不要拿原始 counts 直接算皮尔逊相关。

**基因过滤的一个关键原则**：不要先做差异分析、只拿差异基因去建网！那样相当于提前把网络限制在了“已知差异”的小圈子里，违背了无监督建网的初衷。正确的做法是保留所有经过质控的基因，或者按表达量均值、方差/中位绝对偏差（MAD）过滤掉波动极小的“僵尸基因”（例如保留前 5000–10000 个高变异基因）。同时，务必检查批次效应、取材部位和细胞组成，否则建出来的模块可能只是“不同批次”或“不同免疫细胞比例”的代名词。

### 3. 选软阈值与建网

调用 `pickSoftThreshold` 考察一系列候选 $\beta$ 值。选 $\beta$ 时要同时看两张图：左图看无尺度拓扑拟合指数（$R^2$，一般希望达到 $0.8$ 或 $0.85$ 以上），右图看平均连接度（Mean Connectivity，不能掉得太低，否则网络就散架了）。如果 $R^2$ 迟迟上不去，先回头检查是不是样本里有离群值或混杂批次，而不是硬把 $\beta$ 拉得很高。图 2 里的 $\beta = 6$ 只是演示，实际项目必须按自己数据的曲线来定。

定好 $\beta$ 后，用 `blockwiseModules` 一步建网并划分模块。动手时把关键参数记下来：网络类型（`signed` / `unsigned`）、相关性算法（`pearson` 或抗离群值更强的 `bicor`）、最小模块基因数（`minModuleSize`，常见 30）、动态剪切深度（`deepSplit`）以及相似模块合并阈值（`mergeCutHeight`，常见 0.25，即 ME 相关性高于 0.75 就合并）。[建网教程](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-02-networkConstr-auto.pdf)提供了标准参数示范。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/06-workflow.png" alt="分析操作：每一步都有检查对象">
<figcaption>图6｜流程从输入检查走向独立验证；软阈值与模块参数需记录，不能只保留最终热图。</figcaption>
</figure>

### 4. 性状关联与结果保存

拿到每个模块的 ME 后，连续型临床指标可以直接算相关（如 `cor` + `corPvalueStudent`）；如果样本存在年龄、性别、测序批次等混杂因素，建议把 ME 当作因变量放进线性回归模型里校正协变量。汇报结果时，除了相关性 $r$ 和 $p$ 值，还要写清样本量、多重比较校正结果（FDR），再结合 GO/KEGG 富集、MM 和 kWithin 筛选候选基因。最后把清洗后的表达矩阵、模块归属表、关联结果和全部参数保存好，方便在独立队列里做模块保守性（Module Preservation）验证。

### 5. 真实案例：小鼠肝脏与体重

WGCNA 最经典的教科书级案例来自 Ghazalpour 等人 2006 年发表在 *PLoS Genetics* 的[原始研究](https://journals.plos.org/plosgenetics/article?id=10.1371/journal.pgen.0020130)。作者在 135 只雌性小鼠中测定了肝脏基因表达谱和体重、脂肪量等生理性状，通过共表达网络锁定了与体重高度相关的蓝色模块（Blue module）。

这里有一个阅读文献时很容易搞混的细节：原文报告蓝色模块与体重的**模块显著性（MS, Module Significance）为 0.395**，与腹部脂肪质量的 MS 为 0.323。**MS 指的是该模块内所有基因与性状相关系数绝对值的均值**，它和“模块特征向量 ME 与体重的相关系数”是两个不同的统计量，写论文或做汇报时千万不要把 MS 当成 ME 的相关系数来引述。该研究随后还结合了遗传连锁信息（eQTL）去追查驱动这些模块的遗传位点。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/07-real-case.png" alt="真实案例：小鼠肝脏与体重相关模块">
<figcaption>图7｜据2006年原文摘录重绘：蓝色模块的MS是模块内基因与性状相关系数绝对值的均值，不是模块特征向量相关系数。</figcaption>
</figure>

后来的 WGCNA 官方教程从这项研究的 135 只小鼠数据里整理出 3600 个表达探针作为演示数据集。由于教程做了探针筛选和流程简化，最终跑出来的模块划分和 2006 年原文并不完全一致。自己复现或写方法学说明时，要明确交代用的是原文全集还是教程精简版，不要把两套结果混在一起。[教程数据说明](https://edo98811.github.io/WGCNA_official_documentation/)对数据来源有详细交代。

## 适用范围

WGCNA 最擅长的场景是：**样本量充足、同质性较好，且带有连续型临床指标或表型数据**。它和单基因差异分析是互补关系——差异分析抓“单个变化剧烈的基因”，WGCNA 抓“成群结队协同变化的模块”，哪怕单个基因的变化幅度不算特别大，只要步调一致也能被捞出来。

关于样本量和实验设计，有几条硬边界需要注意：
- **样本量下限**：[WGCNA 官方 FAQ](https://edo98811.github.io/WGCNA_official_documentation/faq.html) 明确不建议对少于 15 个样本的数据跑常规 WGCNA，条件允许最好在 20 个以上。样本太少时，相关系数本身波动极大，算出来的模块极不稳定。
- **独立样本数**：如果是单细胞数据或同一批病人多次采样，不能把细胞数或重复次数直接当成独立样本数。
- **混杂与批次**：如果疾病组和对照组恰好分别在不同批次测序，或者两组间某种细胞比例差异巨大，WGCNA 会忠实地把批次差异或细胞比例差异聚成模块，统计校正也很难完全剥离。

<figure class="bm-process">
<img src="/biomethod-assets/figures/wgcna/08-scope.png" alt="适用范围：从发现线索到验证机制">
<figcaption>图8｜左侧列出适合回答的问题；右侧列出需要其他设计或证据支持的结论。</figcaption>
</figure>

最后，WGCNA 给出的是高维数据里的“统计关联线索”。哪怕一个基因在模块里连接度再高、跟临床表型相关性再强，要证明它真的推动了疾病发生，依然需要敲低/过表达等干预实验或时间序列证据；要做成临床诊断模型，也必须拿到独立队列里去验证预测性能。把网络筛选和下游验证接上，这套工具才算真正发挥了价值。

## 参考与致谢

1. Langfelder P, Horvath S. WGCNA: an R package for weighted correlation network analysis. *BMC Bioinformatics*. 2008;9:559. [全文与DOI](https://link.springer.com/article/10.1186/1471-2105-9-559)。
2. Ghazalpour A, et al. Integrating Genetic and Network Analysis to Characterize Genes Related to Mouse Weight. *PLoS Genetics*. 2006;2(8):e130. [全文与DOI](https://journals.plos.org/plosgenetics/article?id=10.1371/journal.pgen.0020130)。
3. Langfelder P, Horvath S. WGCNA教程I：[数据清理](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-01-dataInput.pdf)、[建网与模块](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-02-networkConstr-auto.pdf)、[性状关联](https://edo98811.github.io/WGCNA_official_documentation/FemaleLiver-03-relateModsToExt.pdf)。2014年版；链接为作者文档的公开镜像。
4. [WGCNA FAQ](https://edo98811.github.io/WGCNA_official_documentation/faq.html)，更新于2020年；访问日期：2026年11月10日。

感谢方法作者及原始研究团队公开论文、教程和数据。图1为共表达概念插画，图2—6、8为本篇制作的解释图，图7按原文汇总值重绘；均未直接复制论文图片。
