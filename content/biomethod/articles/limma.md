## 定义解释

limma 本质上是用线性模型（linear model）做基因表达差异分析的工具。你可以把它理解成：先算清楚处理组和对照组之间平均差了多少，再结合组内生物学重复的波动大小，判断这个差异到底靠不靠谱。

它最核心的本事，是在样本量通常不大（比如每组只有 3 个重复）的组学实验里，把所有基因的方差信息“借”过来，帮单个基因稳住方差估计——这一步就是经验贝叶斯（Empirical Bayes, eBayes）。

## 分析原理

### 先把“比较什么”写清楚

举个最直观的例子：某基因在 3 个对照样本里的 log2 表达量是 4.0、4.2、3.8，在 3 个处理样本里是 5.0、5.2、4.8。对照组均值是 4，处理组均值是 5，处理减去对照等于 1。在 log2 尺度上，差值为 1 就对应 2 倍变化（fold change = 2）。

在实际分析里，**设计矩阵（design matrix）**负责告诉模型每个样本属于哪一组、有没有批次或配对关系；**对比矩阵（contrast matrix）**则明确指出你要算哪两个系数的差（比如 `Treatment - Control`）。把这两步写清楚，模型才知道你要比谁、扣掉谁的效应。

<figure class="bm-process"><figcaption>例子：把组间差异与重复的波动分开看</figcaption><ol><li><strong>读入连续表达</strong><span>某基因对照为 4.0、4.2、3.8，处理为 5.0、5.2、4.8。</span></li><li><strong>拟合组均值</strong><span>在线性模型里估计对照均值 4、处理均值 5。</span></li><li><strong>提取对比</strong><span>在 log2 尺度上，处理 − 对照 = 1。</span></li><li><strong>借助整体信息</strong><span>经验贝叶斯结合全体基因的方差，稳定各基因的标准误。</span></li><li><strong>整理统计表</strong><span>导出 logFC、检验统计量、P 值与 BH 调整值。</span></li></ol></figure>

### 讲透“经验贝叶斯收缩”：为什么要借其他基因的方差？

假设两个基因的组间均值差都是 1。基因 A 的 3 个重复几乎一模一样（比如 4.00、4.01、3.99），基因 B 的重复波动很大（3.2、4.0、4.8），直觉上基因 A 的证据更硬。

但问题在于，生信实验往往每组只有 3 到 5 个样本，单独靠 3 个数去估计方差，非常容易“抽风”：
- **假阳性陷阱**：某个基因纯属运气好，3 个重复凑巧测得特别接近，算出来的标准误极小，普通 t 检验就会给出一个极小的 P 值，把它误判成显著差异基因。
- **假阴性陷阱**：反过来，某个基因恰好有一个样本波动偏大，单独算方差会虚高，导致真实差异被埋没。

经验贝叶斯收缩（Empirical Bayes shrinkage）的做法很聪明：它先统计全基因组几万个基因的方差分布，算出一个“先验方差”（可以理解为整批数据的平均波动水平），然后把每个基因自己的样本方差往这个先验方差方向“拉一把”。
- 样本量越少，单个基因自己的方差越不可信，往整体先验方向拉的力度就越大；
- 样本量越大，基因自己的数据越扎实，收缩的力度就越小，基本尊重它自己的方差。

正如 Ritchie 等人在 2015 年的 limma 方法论文（*Nucleic Acids Research*, DOI: `10.1093/nar/gkv007`）中所展示的，这种基于线性模型与经验贝叶斯信息共享的框架，在微阵列（microarray）和经过适当转换的 RNA-seq 数据上都能显著提升小样本检验的稳定性，同时通过设计矩阵灵活处理配对、时间序列和多因素实验。

## 分析操作

### 先确认输入来源：别把 Count 直接硬塞给标准 limma

拿到表达矩阵时，先看清楚手里的数据是什么尺度：
- **芯片数据（Microarray）或已经算好的连续值（如 log2 CPM、GSVA 通路评分）**：本身就是近似正态分布的连续数值，可以直接走标准的 `lmFit` → `contrasts.fit` → `eBayes` 流程。
- **原始 RNA-seq Count（整数计数）**：不能直接用标准 limma。原始 Count 的方差和均值高度相关（高表达基因波动大，低表达基因波动小），必须先经过 `voom` 转换——把 Count 转成 log2 CPM 的同时，算出每个观测值的精度权重（precision weights），再交给线性模型拟合。

### 与 DESeq2 的适用边界怎么选？

很多同学会纠结到底用 limma 还是 DESeq2（Love et al., 2014, *Genome Biology*, DOI: `10.1186/s13059-014-0550-8`）：
- **手里只有整数 Count 矩阵**：两者都能做。DESeq2 直接用负二项分布（Negative Binomial）对原始 Count 建模，同样通过跨基因信息共享来收缩离散度（dispersion），对低表达基因的 Count 计数特性刻画得更原生；而 `limma-voom` 把它转成连续值加权重，在大样本（比如每组十几个以上样本）或复杂实验设计（多批次、连续协变量、重复测量）时速度更快、模型更灵活。
- **手里只有芯片数据、log2 CPM、TPM/FPKM 取 log 后的连续矩阵，或者 GSVA 评分**：只能用 limma。DESeq2 严格要求非负整数 Count，把小数矩阵四舍五入硬塞给 DESeq2 是常见错误，会直接破坏它的离散度估计假设。

### 工作站中哪里用到了它

在当前工作站中，limma 主要用于两类场景：
1. 两套仅提供 log2 CPM 的内置 GEO 示例数据集，使用 limma 预制差异表，工作站直接读取这些结果供后续富集和可视化分析。
2. GSVA 的通路评分比较也使用 limma。注意此时结果表里的 `logFC` 描述的是**通路评分的组间差值**，而不是基因表达的倍比变化。

### 常见误区与排查

1. **混用尺度或方向看反**：做完差异分析先核对 `logFC` 的正负号是否对应“处理减对照”，再看 `P.Value` 和多重校正后的 `adj.P.Val`（通常是 BH 法）。
2. **设计与批次完全重合（confounding）**：如果所有处理样本都在 Batch 1，所有对照样本都在 Batch 2，任何线性模型都救不了——模型分不清差异是处理引起的还是批次引起的。遇到这种情况，只能回到实验记录评估是否还能做可靠比较。
3. **拿 `adj.P.Val` 当唯一门槛，忽略生物学意义**：统计显著不等于变化幅度够大，结合 `logFC` 和基因本身的表达水平一起看，比单纯卡 `adj.P.Val < 0.05` 更稳妥。

[limma 逐行代码教程](/biomethod/articles/limma-code) · [DEG 介绍](/biomethod/articles/deg) · [标准化](/biomethod/articles/normalization)

## 适用范围

适合已经完成对应预处理、符合连续表达（或经 `voom` 加权转换）假设的差异比较。除了常规的双组对照，只要设计矩阵写得出来，多因素交互、配对样本、时间序列以及通路评分（如 GSVA）的组间检验都能用同一套框架解决。但前提是输入数据的尺度、归一化方式与模型假设一致，且实验设计本身没有把处理效应和批次效应完全缠死。

## 参考与致谢

- Ritchie, M. E., Phipson, B., Wu, D., Hu, Y., Law, C. W., Shi, W., & Smyth, G. K. (2015). limma powers differential expression analyses for RNA-sequencing and microarray studies. *Nucleic Acids Research*, 43(7), e47. DOI: `10.1093/nar/gkv007`
- Love, M. I., Huber, W., & Anders, S. (2014). Moderated estimation of fold change and dispersion for RNA-seq data with DESeq2. *Genome Biology*, 15(12), 550. DOI: `10.1186/s13059-014-0550-8`

感谢 limma 与 DESeq2 的作者、维护者以及内置示例数据的原研究团队。
