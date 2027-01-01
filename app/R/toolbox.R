tb_species_choices <- c("人" = "human", "小鼠" = "mouse")
tb_pathway_tools <- c("go", "kegg", "gsea", "gsva")
tb_pathway_sources <- function(tool) {
  public <- switch(tool, go = c("Gene Ontology" = "go"),
    kegg = c("KEGG PATHWAY（学术使用）" = "kegg"),
    c("Reactome" = "reactome", "Gene Ontology" = "go", "KEGG PATHWAY（学术使用）" = "kegg"))
  c(public, "上传自建 GMT" = "custom")
}
toolbox_source <- Filter(Negate(is.null), lapply(sys.frames(), function(frame) frame$ofile))
if (length(toolbox_source)) source(file.path(dirname(tail(toolbox_source, 1L)[[1L]]),
  "style_schema.R"), encoding = "UTF-8")
if (length(toolbox_source)) for (module in c("rust_bridge.R", "interface_languages.R", "gene_mapping.R", "job_diagnostics.R", "pathway_options.R", "annotated_heatmap.R", "portable_export.R", "network_analysis.R", "reference_cache.R", "sc_advanced.R", "clinical_sc_ext.R", "metabolomics.R"))
  source(file.path(dirname(tail(toolbox_source, 1L)[[1L]]), module), encoding = "UTF-8")
# 本地工具箱公共接口；加载本文件不会拟合模型、联网或生成科研图片。
`%||%` <- function(x, y) if (is.null(x)) y else x
if (!exists(".tb_jobs", inherits = FALSE)) .tb_jobs <- new.env(parent = emptyenv())

tb_sc_tools <- c("sc_qc", "sc_filter", "sc_umap", "sc_trajectory")
tb_general_tools <- c("sankey", "venn", "kmeans", "beeswarm", "radar")
tb_general_titles <- c("桑基图", "韦恩图", "K-means 聚类图", "蜜蜂图", "雷达图")
tb_general_help <- c("输入 source、target、value，展示两阶段流量。", "输入 set、item，统计两个或三个集合的交集。",
  "首列为行标识，以其余数值列聚类，并用 PCA 展示。", "输入 group、value，绘制分组样本分布。",
  "首列为对象标识，其余至少三列为数值指标。")

tb_tool_catalog <- function(include_extensions = TRUE) {
  tools <- data.frame(
    id = c("pca", "pls", "oplsda", "deg", "volcano", "heatmap", "custom_heatmap", "manual_heatmap",
           "go", "kegg", "gsea", "gsva", "network", "matrix_pca", "matrix_heatmap", "circos", "immune"),
    title = c("PCA", "PLS", "OPLS-DA", "差异表达分析", "差异表达火山图", "差异或高变基因表达热图",
              "目标基因表达热图", "通路注释差异表达热图", "GO 富集分析", "KEGG 富集分析",
              "GSEA 富集曲线", "GSVA 通路评分", "蛋白质相互作用网络（PPI）", "数值矩阵主成分分析",
              "数值矩阵热图", "基因组环形图（Circos）", "免疫浸润评分"),
    category = c(rep("表达与差异", 5), rep("热图与注释", 3), rep("通路与网络", 5), rep("通用绘图", 3), "通路与网络"),
    description = c(
      "Count → VST → 高变基因 PCA；导出坐标与负荷。",
      "Count → VST → PLS-DA 有监督判别；导出潜变量得分、VIP 与 R²/Q²。",
      "Count → VST → OPLS-DA 正交判别；分离预测/正交成分并导出 S-plot 与 VIP。",
      "DESeq2 模型、完整结果及上调/下调筛选。",
      "由差异分析输出的完整结果表生成火山图。",
      "读取 VST 等处理后表达矩阵，可按差异结果或高变基因绘制。 ",
      "从处理后表达矩阵按目标基因列表绘制。 ",
      "自动匹配目的通路，或上传 CSV / Excel 注释；支持一基因多通路布局。",
      "本地人或小鼠 GO 注释或用户提供的 GO GMT；记录来源。",
      "使用有明确来源和版本的本地 KEGG GMT。",
      "完整有效 Wald stat 排序；在整份 GMT 范围检验。",
      "使用已有 VST 或归一化表达矩阵计算 GSVA，再用 limma 比较。 ",
      "Node + Edge 分开导入，支持蛋白或基因 ID；导出交互网络和矩阵。",
      "已处理矩阵，首列为行 ID，数值列为样本；不拟合 DESeq2。",
      "已处理矩阵的变换、行标准化、距离与聚类。",
      "染色体长度、基因区域及区域连线的可复现圈图。", "使用本地免疫标志基因集对各样本计算 ssGSEA 分数。"),
    kind = c(rep("rnaseq", 6), "legacy", "legacy", rep("pathway", 5), rep("matrix", 2), "genome", "matrix"),
    stringsAsFactors = FALSE
  )
  rbind(tools,
    data.frame(id = c(tb_sc_tools, "sc_cellcomm"),
      title = c("GSE 数据 QC（单队列 / 多队列）", "异常细胞剔除（双细胞与死细胞过滤）",
        "多级 UMAP 降维", "拟时序轨迹分析", "细胞通讯分析"),
      category = "单细胞组学",
      description = c("按细胞与队列汇总单细胞质控指标。", "按质量阈值或 MAD 过滤低质量细胞，并可检测双细胞。",
        "全局聚类和逐级亚群分析，导出分组图与计数表。", "细胞轨迹与基因趋势",
        "通过配体和受体表达及置换检验估计细胞群间通讯。"), kind = "matrix"),
    data.frame(id = "wgcna", title = "WGCNA 共表达网络分析", category = "通路与网络",
      description = "识别共表达模块并计算模块与样本性状的相关性。", kind = "matrix"),
    data.frame(id = "figure_layout", title = "科研图片排版", category = "通用绘图",
    description = "裁切外缘留白，按阅读顺序组合不同大小的面板，可在浏览器中微调。", kind = "image"),
    data.frame(id = tb_general_tools, title = tb_general_titles,
    category = "通用绘图", description = tb_general_help, kind = "matrix"),
    if (include_extensions) data.frame(id = tb_sc_advanced_tools,
      title = c("批次整合评估（LISI）", "特征基因表达与相关性", "转录因子活性", "单细胞代谢评分", "外部临床队列验证"),
      category = c(rep("单细胞组学", 4L), "临床分析"),
      description = c("比较局部批次混合和细胞类型分离。", "比较供体平均表达并检验 Spearman 相关性。",
        "根据调控靶基因估计 TF 活性。", "评估细胞和供体的代谢通路活性。", "验证基因签名或 Hub 基因的分组差异与判别能力。"),
      kind = "matrix"),
    if (include_extensions) data.frame(id = setdiff(tb_extension_tools, tb_sc_advanced_tools),
      title = c("单细胞 Marker 与群注释", "临床生存分析", "化合物注释", "代谢差异分析",
        "代谢通路富集与 Impact", "代谢通路网络"),
      category = c("单细胞组学", "临床分析", rep("代谢组学", 4L)),
      description = c("群间 Marker 检验与细胞类型评分。", "Kaplan–Meier、Log-rank 与单因素 Cox。",
        "化合物查找、质量匹配与注释覆盖率。", "预处理、PCA、OPLS-DA VIP 与差异代谢物。",
        "KEGG 化合物富集及度中心性 Impact。", "串联 KEGG 反应并展示组别定量。"),
      kind = "matrix"))
}

tb_palette_style <- function(preset) {
  if (!is.character(preset) || length(preset) != 1L || is.na(preset) || preset == "default")
    return(NULL)
  palette <- tb_palettes()[[preset]]
  if (is.null(palette)) return(NULL)
  palette$gradient <- paste(palette$colors %||% unlist(palette[c("low", "mid", "high")]), collapse = ";")
  palette
}

tb_default_settings <- function(project_root, preferences = list()) {
  project_root <- normalizePath(project_root, winslash = "/", mustWork = TRUE)
  result <- list(
    inputs = c(list(
      counts = "",
      groups = "",
      targets = "",
      annotation = "", volcano_targets = "", pathway_names = "",
      deg = "",
      gmt = "", nodes = "", edges = "", matrix = "", lr_table = "", tf_network = "", embedding_before = "", embedding_after = "", chromosomes = "", features = "", links = ""), stats::setNames(rep(list(""), 12), tb_panel_fields(12))),
    params = list(min_genes = 10, min_umi = 20, max_mt_pct = 20, max_genes = 0, sc_qc_method = "threshold",
      sc_cohort_mode = "single", sc_doublet_method = "none", sc_doublet_rate = 0.05,
      sc_norm_method = "LogNormalize", sc_batch_method = "none", sc_dimred_method = "UMAP",
      sc_cluster_method = "Louvain", sc_n_pcs = 20, sc_resolution = 1, sc_n_neighbors = 15,
      sc_umap_levels = 2, sc_level2_cluster = "", sc_level3_cluster = "",
      sc_trajectory_method = "MST_Diffusion", sc_root_cluster = "",
      wgcna_top_genes = 1000L, wgcna_network_type = "signed", wgcna_min_module_size = 20L,
      cellcomm_expression_type = "auto", cellcomm_permutations = 100L, cellcomm_min_cells = 3L,
      cellcomm_top_pairs = 20L, cellcomm_group_by = "auto",
      downstream_input = FALSE, bulk_qc_pca = FALSE, panel_count = 4, panel_columns = 0, panel_trim = 3, immune_source = "auto",
      immune_terms = character(), species = "mouse", pathway_source = "auto", immune_min_genes = 5, sankey_gap = .1, kmeans_k = 3, kmeans_seed = 1,
      kmeans_scale = TRUE, beeswarm_log = FALSE, beeswarm_box = TRUE, radar_normalize = TRUE,
      control = "Control", treatment = "Treatment", group_mode = "pair", group_subset = character(), model_groups = character(), min_count = 10, min_samples = 3,
      sc_deg_method = "wilcoxon", sc_deg_group_by = "auto",
      alpha = 0.05, ora_fdr = 0.05, padj = 0.05, log2fc = 1, pca_top = 500, pca_scale = FALSE,
      pls_ncomp = 2L, opls_ortho = 1L,
      heatmap_top = 50, heatmap_mode = "deg", heatmap_input_mode = "standard", heatmap_filtered_deg = FALSE, heatmap_kind = "expression", row_scale = TRUE,
      target_text = "", target_pathways = "", target_pathway_input = "auto", annotation_input = "auto",
      ora_filter_mode = "auto", ora_p_column = "", ora_effect_column = "", ora_result_metric = "padj",
      go_output_scope = "both", kegg_maps = "displayed", annotation_mode = "manual", annotation_source = "go", annotation_terms = "", pathway_cluster = TRUE,
      cluster_rows = TRUE, cluster_columns = FALSE, column_cluster_mode = "within", distance = "pearson", linkage = "complete",
      gene_id_column = "", gene_name_column = "", labels = FALSE, direction = "all", gmt_id_type = "SYMBOL", database_version = "",
      go_ontology = "BP", ppi_score = 0.7, ppi_require_edges = FALSE, ppi_reference = FALSE, matrix_transform = "none", custom_transform = "log2",
      matrix_use_groups = FALSE, network_mode = "files", network_layout = "fr", network_score_scale = "auto",
      log_pseudocount = 1, use_batch = FALSE, covariates = "", min_set_size = 10,
      max_set_size = 500, pathway_top = 15, gsea_sort = "padj", gsea_order = "asc", pathway_id = "", pathway_terms = "", fit_type = "parametric"),
    style = list(width = 10, height = 8, dpi = 300, base_size = 16, point_size = 3,
                 point_alpha = 0.8, label_size = 4, legend_position = "right",
                 low = "#3E6AAE", mid = "#E5DEDE", high = "#DFB1BB", up = "#D99A9F",
                 down = "#7897B8", neutral = "#BEBBBA", z_limit = 2,
                 formats = c("png", "svg", "tiff", "pdf")))
  result$params <- c(result$params, tb_extension_defaults())
  result$style <- utils::modifyList(result$style, tb_style_defaults())
  parameter_names <- intersect(names(preferences), c("species", "padj", "log2fc", "heatmap_top",
    "row_scale", "distance", "linkage", "parallel_workers", "direction", "fit_type",
    "min_count", "min_samples", "pca_top", "pca_scale", "sc_norm_method", "sc_dimred_method",
    "sc_cluster_method", "sc_doublet_method", "sc_trajectory_method", "sc_deg_method"))
  result$params <- utils::modifyList(result$params, preferences[parameter_names])
  style_names <- intersect(names(preferences), c("plot_theme", "font_family", "legend_position", "legend_direction"))
  result$style <- utils::modifyList(result$style, preferences[style_names])
  palette <- tb_palette_style(preferences$palette_preset)
  if (!is.null(palette)) result$style <- utils::modifyList(result$style, palette)
  result$style$dpi <- preferences$dpi %||% result$style$dpi
  result$style$formats <- preferences$export_format %||% result$style$formats
  result
}

tb_dependency_report <- function() {
  packages <- c("shiny", "processx", "jsonlite", "digest", "zip", "rlang", "markdown", "DESeq2",
                "SummarizedExperiment", "ggplot2", "ggrepel", "scatterplot3d",
                "ComplexHeatmap", "circlize", "svglite", "readxl", "clusterProfiler",
                "org.Hs.eg.db", "org.Mm.eg.db", "GO.db", "AnnotationDbi", "fgsea", "BiocParallel",
                "GSVA", "limma", "igraph", "patchwork", "ggbeeswarm", "magick", "png",
                "Matrix", "edgeR", "uwot", "RANN", "cluster", "msigdbr", "Rtsne", "Seurat", "harmony", "slingshot", "monocle3")
  # 某些受限 Windows 会话可读取具体包却不能枚举整个库；按包读取 DESCRIPTION。
  version <- vapply(packages, function(package) {
    path <- find.package(package, quiet = TRUE)
    if (!length(path)) return(NA_character_)
    tryCatch(unname(read.dcf(file.path(path, "DESCRIPTION"), fields = "Version")[1, 1]),
               error = function(e) NA_character_)
  }, character(1))
  data.frame(package = packages, installed = !is.na(version), version = version,
             required = !packages %in% c("msigdbr", "Rtsne", "Seurat", "harmony", "slingshot", "monocle3"),
             role = c(rep("界面 / 知识 / 任务 / 输出", 7), rep("按所选分析功能加载", length(packages) - 7)),
             stringsAsFactors = FALSE)
}

tb_fail <- function(code, message, files = character(), hint = NULL, parent = NULL) {
  rlang::abort(message, class = "bioworkbench_error", code = code, files = files,
    hint = hint, parent = parent, call = NULL)
}

tb_with_input <- function(files, expr, code = "BW-I03") {
  tryCatch(expr, error = function(e) {
    if (inherits(e, "bioworkbench_error")) stop(e)
    hint <- if (code == "BW-I05") "请确认文件能正常打开，且为不超过 1 亿像素的单帧 PNG、JPEG 或 TIFF。"
      else "请按上传项的说明核对表头、数值、分隔符或样本 ID。"
    tb_fail(code, conditionMessage(e), files, hint, parent = e)
  })
}

tb_error_text <- function(e, spec = NULL, fallback = "BW-S01") {
  files <- e$files %||% character()
  for (i in seq_along(files)) {
    field <- match(files[i], unlist(spec$inputs))
    if (!is.na(field)) {
      key <- names(unlist(spec$inputs))[field]
      files[i] <- (spec$input_names[[key]] %||% basename(spec$origin_inputs[[key]] %||% files[i]))
    } else files[i] <- basename(files[i])
  }
  message <- if (inherits(e, "bioworkbench_error")) e$message else conditionMessage(e)
  paste0("[", e$code %||% fallback, "] ", message,
    if (length(files)) paste0("\n文件：", paste(unique(files), collapse = "、")),
    if (!is.null(e$hint)) paste0("\n处理方法：", e$hint))
}

tb_leading_comments <- function(path) {
  con <- file(path, open = "rt", encoding = "UTF-8-BOM")
  on.exit(close(con))
  count <- 0L
  repeat {
    line <- readLines(con, n = 1L, warn = FALSE)
    if (!length(line) || !grepl("^\\s*(#|$)", line)) break
    count <- count + 1L
  }
  count
}

tb_read_preview <- function(path, n = 200, colClasses = NA) tb_with_input(path, {
  if (!file.exists(path)) stop("文件不存在：", path)
  separator <- if (tolower(tools::file_ext(sub("(?i)[.]gz$", "", path, perl = TRUE))) %in% c("tsv", "txt")) "\t" else ","
  utils::read.table(path, header = TRUE, sep = separator, nrows = n,
                    check.names = FALSE, stringsAsFactors = FALSE, colClasses = colClasses,
                    quote = "\"", comment.char = "", skip = tb_leading_comments(path), fileEncoding = "UTF-8-BOM")
}, code = "BW-I02")

tb_normalize_spec <- function(spec, root) {
  defaults <- tb_default_settings(dirname(root))
  if (!is.list(spec) || !spec$tool %in% tb_tool_catalog()$id) stop("请选择有效工具。")
  if (spec$tool %in% c("sc_tf_regulon", "sc_metabolism", "sc_external_val"))
    defaults$params[c("control", "treatment")] <- list("", "")
  if (spec$tool == "go" && is.null(spec$params$pathway_top)) spec$params$pathway_top <- 5L
  spec$inputs <- utils::modifyList(lapply(defaults$inputs, function(x) ""), spec$inputs %||% list())
  for (field in c("params", "style")) {
    spec[[field]] <- utils::modifyList(defaults[[field]], spec[[field]] %||% list())
  }
  if (spec$tool %in% tb_pathway_tools) {
    source <- spec$params$pathway_source
    choices <- unname(tb_pathway_sources(spec$tool))
    if (identical(source, "auto")) source <- if (nzchar(spec$inputs$gmt)) "custom" else choices[1]
    if (!source %in% choices) stop("参考注释库不适用于此工具。")
    spec$params$pathway_source <- source
    if (source != "custom") spec$inputs$gmt <- ""
  }
  if (spec$tool == "go" && spec$params$go_output_scope %in% c("both", "combined"))
    spec$params$go_ontology <- c("BP", "CC", "MF")
  if (spec$tool %in% tb_pathway_tools && spec$params$pathway_source == "go")
    spec$params$go_ontology <- tb_go_ontologies(spec$params$go_ontology)
  if (spec$tool %in% c("pls", "oplsda")) spec$inputs$matrix <- spec$inputs$deg <- ""
  if (spec$tool == "figure_layout") spec$style <- tb_figure_paper(spec$style)
  if (spec$tool == "immune") {
    source <- spec$params$immune_source
    if (identical(source, "auto")) source <- if (nzchar(spec$inputs$gmt)) "custom" else "cell"
    if (!source %in% c("cell", "state", "disease", "go", "kegg", "custom")) stop("请选择有效的免疫基因集。")
    spec$params$immune_source <- source
    if (source != "custom") spec$inputs$gmt <- ""
  }
  spec$schema_version <- "1.0"
  spec
}

tb_annotation_inputs <- function(params) {
  if (identical(params$annotation_mode, "auto")) c("pathway_names", if (identical(params$annotation_source, "custom")) "gmt") else "annotation"
}

tb_heatmap_tools <- c("heatmap", "custom_heatmap", "manual_heatmap", "matrix_heatmap")

tb_annotated_mode <- function(spec) spec$tool == "manual_heatmap" ||
  (spec$tool == "heatmap" && identical(spec$params$heatmap_kind, "annotated"))

tb_selected_matrix <- function(spec) spec$tool %in% tb_heatmap_tools &&
  !tb_annotated_mode(spec) && !identical(spec$params$heatmap_input_mode, "standard")

tb_file_extension <- function(path) {
  compressed <- grepl("[.]gz$", path, ignore.case = TRUE)
  extension <- tools::file_ext(sub("[.]gz$", "", path, ignore.case = TRUE))
  ifelse(compressed, paste0(extension, ".gz"), extension)
}

tb_table_extensions <- ".csv,.tsv,.txt,.csv.gz,.tsv.gz,.txt.gz"

tb_processed_tools <- c("heatmap", "custom_heatmap", "manual_heatmap", "go", "kegg", "gsea", "gsva")

tb_use_processed <- function(spec) isTRUE(spec$params$downstream_input) || nzchar(spec$inputs$matrix %||% "") ||
  (spec$tool %in% c("go", "kegg", "gsea") && nzchar(spec$inputs$deg %||% ""))

tb_active_inputs <- function(spec) {
  if (spec$tool %in% tb_sc_tools) return(c("matrix", "groups"))
  if (spec$tool == "deg" && isTRUE(spec$params$sc_workflow_deg)) return(c("counts", "groups"))
  if (spec$tool %in% tb_general_tools) return("matrix")
  if (tb_annotated_mode(spec) && !identical(spec$params$heatmap_input_mode, "standard"))
    return(c("matrix", "groups", "deg", tb_annotation_inputs(spec$params)))
  if (tb_selected_matrix(spec)) return(c("matrix", if (isTRUE(spec$params$matrix_use_groups)) "groups",
    if (spec$params$heatmap_input_mode == "targets") c("deg", "targets") else if (isTRUE(spec$params$heatmap_filtered_deg)) "deg"))
  switch(spec$tool,
    pls =, oplsda = c("counts", "groups"),
    matrix_pca = c("matrix", if (isTRUE(spec$params$matrix_use_groups)) "groups"),
    matrix_heatmap = c("matrix", if (isTRUE(spec$params$matrix_use_groups)) "groups"),
    figure_layout = tb_panel_fields(spec$params$panel_count),
    immune = c("matrix", if (spec$params$immune_source == "custom") "gmt"),
    wgcna = c("matrix", "groups"),
    sc_cellcomm = c("matrix", "groups", "lr_table"),
    sc_annotate = c("matrix", "groups", "targets"),
    sc_lisi = c("matrix", "groups", "embedding_before", "embedding_after"),
    sc_feature_corr =, sc_external_val = c("matrix", "groups", "targets"),
    sc_tf_regulon = c("matrix", "groups", "tf_network"),
    sc_metabolism = c("matrix", "groups", "gmt"),
    survival = c("matrix", "groups"),
    metab_annotate = "matrix",
    metab_diff = c("matrix", "groups"),
    metab_kegg = c("matrix", "deg"),
    metab_pathway_map = c("matrix", "deg", "groups", "pathway_names"),
    circos = c("chromosomes", "features", "links"),
    volcano = c(if (tb_use_processed(spec) || nzchar(spec$inputs$deg)) "deg" else c("counts", "groups"), "volcano_targets"),
    heatmap = c(if (tb_use_processed(spec)) c("matrix", "groups", if (spec$params$heatmap_mode == "deg" || spec$params$heatmap_kind == "annotated") "deg") else c("counts", "groups"),
      if (spec$params$heatmap_kind == "annotated") tb_annotation_inputs(spec$params)),
    custom_heatmap = c(if (tb_use_processed(spec)) "matrix" else "counts", "groups", "targets"),
    manual_heatmap = c(if (tb_use_processed(spec)) c("matrix", "deg") else "counts", "groups", tb_annotation_inputs(spec$params)),
    go =, kegg = c(if (tb_use_processed(spec)) "deg" else c("counts", "groups"), "gmt", "pathway_names"),
    gsea = c(if (tb_use_processed(spec)) "deg" else c("counts", "groups"), "gmt"),
    gsva = c(if (tb_use_processed(spec)) "matrix" else "counts", "groups", "gmt", "pathway_names"),
    network = switch(spec$params$network_mode, files = c("nodes", "edges"), results = c("deg", "edges"),
      c("counts", "groups", "edges")), c("counts", "groups"))
}

tb_validate_inputs <- function(spec, root) {
  spec <- tb_normalize_spec(spec, root)
  needed <- tb_active_inputs(spec)
  needed <- setdiff(needed, c("volcano_targets", "pathway_names"))
  if (!is.null(spec$upstream_deg)) needed <- setdiff(needed, c("counts", "matrix", "deg"))
  if (spec$tool %in% c("sc_annotate", tb_sc_advanced_tools)) {
    optional <- c("targets", "embedding_before", "embedding_after", "tf_network",
      if (spec$tool == "sc_metabolism") "gmt",
      if (spec$tool == "sc_lisi" && nzchar(spec$inputs$embedding_after)) "matrix",
      if (!spec$tool %in% "sc_external_val" && tb_sc_is_rds(spec$inputs$matrix) &&
          !nzchar(spec$inputs$embedding_after)) "groups")
    needed <- setdiff(needed, optional[!nzchar(unlist(spec$inputs[optional])) |
      (optional == "matrix" & nzchar(spec$inputs$embedding_after))])
    if (spec$tool %in% c("sc_feature_corr", "sc_external_val") && !nzchar(spec$inputs$targets) &&
        !any(nzchar(as.character(unlist(spec$params$target_genes)))))
      stop("请上传目标基因表或填写目标基因。")
    if (spec$tool %in% tb_sc_advanced_tools) tb_sc_validate_parameters(spec)
  }
  if (spec$tool %in% c("metab_kegg", "metab_pathway_map")) {
    if (!nzchar(spec$inputs$deg)) needed <- setdiff(needed, "deg")
    else if (!nzchar(spec$inputs$matrix)) needed <- setdiff(needed, "matrix")
  }
  if (spec$tool %in% c(tb_sc_tools, "wgcna") && !nzchar(spec$inputs$groups)) needed <- setdiff(needed, "groups")
  if (spec$tool == "sc_cellcomm" && !nzchar(spec$inputs$lr_table)) needed <- setdiff(needed, "lr_table")
  if (isTRUE(spec$params$sc_workflow_deg) &&
      (!spec$params$sc_deg_method %in% c("wilcoxon", "pseudobulk") ||
       length(spec$params$sc_deg_group_by) != 1L || is.na(spec$params$sc_deg_group_by)))
    stop("请选择有效的单细胞差异分析方法与比较分组列。")
  if (spec$tool == "circos") needed <- "chromosomes"
  if (spec$tool %in% tb_pathway_tools && spec$params$pathway_source != "custom") needed <- setdiff(needed, "gmt")
  if (spec$tool == "network" && spec$params$network_mode %in% c("deg", "results") &&
      isTRUE(spec$params$ppi_reference) && !nzchar(spec$inputs$edges)) needed <- setdiff(needed, "edges")
  species <- spec$params$species
  if (!species %in% unname(tb_species_choices)) stop("请选择人或小鼠。")
  if (spec$tool %in% c("wgcna", "sc_cellcomm")) tb_validate_network_parameters(spec)
  if (spec$tool %in% tb_sc_tools) {
    p <- spec$params
    numeric_fields <- c("min_genes", "min_umi", "max_mt_pct", "max_genes", "sc_doublet_rate",
      "sc_n_pcs", "sc_resolution", "sc_n_neighbors", "sc_umap_levels")
    for (key in numeric_fields)
      if (length(p[[key]]) != 1L || !is.numeric(p[[key]]) || !is.finite(p[[key]]))
        stop("无效的单细胞参数：", key)
    integers <- unlist(p[c("min_genes", "max_genes", "sc_n_pcs", "sc_n_neighbors", "sc_umap_levels")])
    if (any(integers != floor(integers)) || p$min_genes < 0 || p$min_umi < 0 || p$max_genes < 0 ||
        (p$max_genes > 0 && p$max_genes < p$min_genes) || p$max_mt_pct < 0 || p$max_mt_pct > 100 ||
        p$sc_doublet_rate < 0 || p$sc_doublet_rate >= 1 || !p$sc_umap_levels %in% 1:3 ||
        p$sc_n_pcs < 2 || p$sc_n_neighbors < 2 || p$sc_resolution <= 0)
      stop("单细胞参数超出允许范围。")
    choices <- list(sc_cohort_mode = c("single", "multi"), sc_qc_method = c("threshold", "MAD"),
      sc_doublet_method = c("none", "pANN_kNN", "scDblFinder"), sc_norm_method = c("LogNormalize", "edgeR_TMM", "SCTransform"),
      sc_batch_method = c("none", "limma", "Harmony"), sc_dimred_method = c("UMAP", "tSNE", "PCA"),
      sc_cluster_method = c("Louvain", "Leiden", "Walktrap"), sc_trajectory_method = c("MST_Diffusion", "Slingshot", "Monocle3"))
    for (key in names(choices))
      if (length(p[[key]]) != 1L || !p[[key]] %in% choices[[key]]) stop("无效的单细胞算法：", key)
    for (key in c("sc_root_cluster", "sc_level2_cluster", "sc_level3_cluster"))
      if (!is.character(p[[key]]) || length(p[[key]]) != 1L || is.na(p[[key]])) stop("无效的细胞群 ID：", key)
  }
  if (spec$tool == "immune" && spec$params$immune_source == "custom" && !nzchar(trimws(spec$params$database_version))) stop("请填写免疫标志基因集来源与版本。")
  for (field in needed) {
    value <- spec$inputs[[field]]
    if (length(value) != 1L || is.na(value) || !nzchar(value) || !file.exists(value) || dir.exists(value)) {
      tb_fail("BW-I01", paste0("未找到可读取的输入文件（", field, "）。"),
        if (length(value) == 1L && !is.na(value) && nzchar(value)) value, "请重新上传，或检查本机文件路径。")
    }
  }
  for (field in intersect(needed, c("counts", "groups", "matrix", "deg", "targets", "chromosomes"))) {
    if (field %in% c("matrix", "counts") && tb_sc_is_rds(spec$inputs[[field]]) &&
        (spec$tool %in% c(tb_sc_tools, "sc_annotate", tb_sc_advanced_tools) || isTRUE(spec$params$sc_workflow_deg))) next
    if (spec$tool == "sc_annotate" && field == "targets" &&
        tolower(tools::file_ext(spec$inputs$targets)) == "json") next
    tb_read_preview(spec$inputs[[field]], n = 0L)
  }
  if (spec$tool == "volcano") tb_read_items(spec$params$target_text, spec$inputs$volcano_targets)
  if (spec$tool %in% c("go", "kegg", "gsva")) tb_pathway_input(spec)
  annotated <- spec$tool == "manual_heatmap" || (spec$tool == "heatmap" && spec$params$heatmap_kind == "annotated")
  if (annotated) {
    if (!spec$params$annotation_mode %in% c("auto", "manual")) stop("请选择自动或手动注释。")
    if (spec$params$annotation_mode == "auto") {
      if (!spec$params$annotation_source %in% c("go", "kegg", "reactome", "custom")) stop("请选择有效的通路注释库。")
      if (!length(tb_pathway_input(spec, TRUE)))
        stop("请输入或上传目的通路名称 / ID，每行一项。")
    }
  }
  if ("annotation" %in% needed) tb_with_input(spec$inputs$annotation, tb_read_annotation(spec$inputs$annotation))
  if ("nodes" %in% needed) {
    header <- tolower(names(tb_read_preview(spec$inputs$nodes, n = 0)))
    if (!any(c("id", "string_id", "gene_id", "name", "node", "protein_id") %in% header)) tb_fail("BW-I03", "Node 表需有 id / STRING_id / gene_id 等唯一标识列。", spec$inputs$nodes)
  }
  if ("edges" %in% needed) {
    header <- tolower(names(tb_read_preview(spec$inputs$edges, n = 0)))
    if (!any(c("from", "source", "source_id", "node1", "protein1") %in% header) ||
        !any(c("to", "target", "target_id", "node2", "protein2") %in% header)) tb_fail("BW-I03", "Edge 表需有 from/to 或 source/target；请确认没有将节点表放入 Edge 上传位。", spec$inputs$edges)
  }
  p <- spec$params
  heatmap <- spec$tool %in% c(tb_heatmap_tools, "gsva")
  if (spec$tool %in% tb_heatmap_tools && !p$heatmap_input_mode %in% c("standard", "targets", "prefiltered"))
    stop("请选择有效的热图数据选择方式。")
  model <- "counts" %in% needed && spec$tool != "custom_heatmap"
  if (model && (p$min_samples < 1 || p$min_count < 0 || p$alpha <= 0 || p$alpha > 1)) stop("模型 Count、样本数和 alpha 范围不合法。")
  if (spec$tool %in% c("deg", "volcano", "heatmap", "manual_heatmap", "go", "kegg") || (spec$tool == "network" && p$network_mode %in% c("deg", "results"))) {
    if (!is.finite(p$padj) || p$padj <= 0 || p$padj > 1 || !is.finite(p$log2fc) || p$log2fc < 0) stop("FDR 必须在 (0,1]，log2FC 幅度不能为负。")
  }
  if (spec$tool %in% c("go", "kegg") && (!is.finite(p$pathway_top) || p$pathway_top < 1 || p$pathway_top != floor(p$pathway_top)))
    stop("出图条目数须为正整数。")
  if (spec$tool %in% c("go", "kegg") && (!is.finite(p$ora_fdr) || p$ora_fdr <= 0 || p$ora_fdr > 1))
    stop("通路 FDR 阈值须在 (0, 1]。")
  if (spec$tool == "gsea" && (!p$gsea_sort %in% c("padj", "pval", "pvalue", "FDR") || !p$gsea_order %in% c("asc", "desc") ||
      !is.finite(p$pathway_top) || p$pathway_top != floor(p$pathway_top) || p$pathway_top < 1 || p$pathway_top > 100))
    stop("请设置有效的 GSEA 排序和 1–100 张曲线。")
  if (spec$tool == "go" && !p$go_output_scope %in% c("both", "combined", "single")) stop("请选择有效的 GO 出图内容。")
  if (spec$tool == "kegg" && !p$kegg_maps %in% c("off", "displayed", "significant")) stop("请选择有效的机制图导出方式。")
  if (spec$tool %in% c("go", "kegg") && !p$ora_result_metric %in% c("padj", "FDR", "pvalue")) stop("请选择富集结果保留指标。")
  if (spec$tool %in% tb_pathway_tools && !p$gsea_order %in% c("asc", "desc")) stop("请选择通路排序方向。")
  if (spec$tool %in% tb_pathway_tools) {
    metrics <- c("pvalue", "pval", "padj", "FDR",
      if (spec$tool %in% c("go", "kegg")) c("gene_ratio", "count"), if (spec$tool == "gsva") "logFC")
    if (!p$gsea_sort %in% metrics) stop("所选通路排序指标不适用于当前工具。")
  }
  if (heatmap && !p$column_cluster_mode %in% c("within", "global")) stop("无效的列聚类范围。")
  if (heatmap && p$linkage == "ward.D2" && p$distance != "euclidean") stop("Ward.D2 必须搭配欧氏距离。")
  min_integer <- function(value, minimum) {
    length(value) == 1L && is.numeric(value) && is.finite(value) &&
      value >= minimum && value <= .Machine$integer.max && value == floor(value)
  }
  if (spec$tool %in% c("pca", "matrix_pca", "pls", "oplsda") && !min_integer(p$pca_top, 2L))
    stop("特征数须为大于或等于 2 的整数。")
  if (spec$tool == "pls" && !min_integer(p$pls_ncomp, 2L)) stop("PLS 成分数须为大于或等于 2 的整数。")
  if (spec$tool == "oplsda" && !min_integer(p$opls_ortho, 1L)) stop("OPLS-DA 正交成分数须为正整数。")
  if (heatmap && p$heatmap_top < 1) stop("热图 Top N 至少为 1。")
  if (spec$tool %in% c("go", "kegg", "gsea", "gsva")) {
    if (p$min_set_size < 1 || p$max_set_size < p$min_set_size) stop("基因集大小范围不合法。")
    if (p$pathway_source == "custom" && !nzchar(trimws(p$database_version))) stop("请填写 GMT 的实际来源和版本。")
  }
  if (spec$tool == "network" && (!is.finite(p$ppi_score) || p$ppi_score < 0 || p$ppi_score > 1)) stop("PPI 筛选分数须位于 [0,1]。")
  if (spec$params$group_mode != "pair") tb_group_plan(spec)
  tryCatch(tb_validate_style(spec), error = function(e)
    tb_fail("BW-S02", conditionMessage(e), hint = "请调整绘图样式或导出设置。", parent = e))
  data.frame(check = c(paste0("输入：", needed), "参数范围"), status = "通过", stringsAsFactors = FALSE)
}

tb_validate_style <- function(spec) {
  if (spec$tool == "figure_layout") {
    spec$style <- tb_figure_paper(spec$style)
    pixels <- c(spec$style$width, spec$style$height) * spec$style$dpi
    if (any(pixels > 16384) || prod(round(pixels)) > 1e8) stop("排版画布最多 1 亿像素且单边不超过 16384 像素。请降低画布尺寸或 dpi。")
  }
  if (spec$tool == "figure_layout") tb_figure_layout_options(spec$style, spec$params$panel_count)
  tb_gradient_colors(spec$style, character())
  schema <- do.call(c, unname(tb_style_schema(spec$tool)))
  if (spec$tool %in% c("go", "kegg") && spec$style$enrichment_kind == "bar") schema[c("enrichment_size_min", "enrichment_size_max")] <- NULL
  if (spec$tool == "network" && !isTRUE(spec$style$network_labels)) schema[c("network_label_top", "label_size")] <- NULL
  if (spec$tool == "network" && !spec$style$network_color_by %in% c("auto", "log2FC")) schema[c("network_low", "network_mid", "network_high")] <- NULL
  if (spec$tool == "network" && spec$style$network_color_by == "log2FC") schema$network_node_color <- NULL
  for (name in names(schema)) {
    definition <- schema[[name]]
    value <- spec$style[[name]]
    if (definition$type == "number" && (length(value) != 1L || !is.finite(value) || value < definition$min || value > definition$max)) stop("样式参数范围不合法：", definition$label)
    if (name %in% c("pathway_target_color", "pathway_target_fill") &&
        !grepl("^#[0-9A-Fa-f]{6}$", value) && !(name == "pathway_target_fill" && value == "transparent"))
      stop("目的通路颜色请填 # 加 6 位十六进制颜色；背景也可填 transparent。")
    if (definition$type == "color") tryCatch(grDevices::col2rgb(value), error = function(e) stop("无效颜色：", definition$label))
    if (definition$type == "select" && !as.character(value) %in% unname(definition$choices)) stop("无效选项：", definition$label)
  }
  if (spec$tool != "deg") {
    if (!length(spec$style$formats) || !all(spec$style$formats %in% c("png", "svg", "tiff", "pdf"))) stop("至少选择一种输出格式。")
    if (spec$style$width * spec$style$height * spec$style$dpi^2 > 1e8) stop("位图超过一亿像素，请减小尺寸或 DPI。")
  }
  if (spec$tool == "network" && spec$style$node_size_min > spec$style$node_size_max) stop("最小节点不能大于最大节点。")
  if (spec$tool %in% c("go", "kegg") && spec$style$enrichment_kind %in% c("dot", "both") && spec$style$enrichment_size_min > spec$style$enrichment_size_max) stop("最小气泡不能大于最大气泡。")
  invisible(TRUE)
}

tb_status_write <- function(directory, status, progress = 0, summary = "", error = NULL) {
  value <- list(status = status, progress = progress, summary = summary, error = error,
                updated = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
  path <- file.path(directory, "status.json")
  temporary <- paste0(path, ".tmp")
  jsonlite::write_json(value, temporary, auto_unbox = TRUE, pretty = TRUE, null = "null")
  # Windows 不支持 rename 覆盖现有文件；读者对短暂缺失只显示等待。
  if (file.exists(path)) unlink(path)
  if (!file.rename(temporary, path)) stop("无法写入任务状态。")
  invisible(value)
}

tb_launch_job <- function(spec, root, redraw_from = NULL) {
  for (package in c("processx", "jsonlite")) {
    if (!requireNamespace(package, quietly = TRUE)) stop("缺少界面依赖：", package)
  }
  if (is.null(redraw_from)) {
    spec <- tb_normalize_spec(spec, root)
    tb_validate_inputs(spec, root)
  } else {
    saved <- readRDS(file.path(redraw_from, "request.rds"))
    if (saved$tool != spec$tool || tb_read_job(redraw_from)$status != "completed" ||
        !any(file.exists(file.path(redraw_from, c("render.rds", "batch.rds"))))) stop("当前工具没有可重新绘图的已完成结果。")
    saved$style <- spec$style
    spec <- tb_normalize_spec(saved, root)
    tb_validate_style(spec)
    spec$redraw_from <- normalizePath(redraw_from, winslash = "/")
  }
  id <- paste0(format(Sys.time(), "%Y%m%d-%H%M%S"), "-", substr(basename(tempfile()), 1, 12))
  directory <- file.path(root, "results", "toolbox", "jobs", id)
  dir.create(file.path(directory, "inputs"), recursive = TRUE)
  spec$origin_inputs <- spec$inputs
  spec$inputs[setdiff(names(spec$inputs), tb_active_inputs(spec))] <- ""
  # 快照保证浏览器上传临时文件在会话结束后仍可用于复现。
  for (field in if (is.null(redraw_from)) names(spec$inputs) else character()) {
    source <- spec$inputs[[field]]
    if (nzchar(source) && file.exists(source)) {
      target <- file.path(directory, "inputs", paste0(field, ".", tb_file_extension(source)))
      if (!file.copy(source, target)) stop("无法保存输入快照：", field)
      spec$inputs[[field]] <- normalizePath(target, winslash = "/")
    }
  }
  if (is.null(redraw_from) && !is.null(spec$upstream_deg)) {
    source <- file.path(spec$upstream_deg, "outputs")
    target <- file.path(directory, "inputs", "upstream", "outputs")
    dir.create(target, recursive = TRUE)
    files <- list.files(source, recursive = TRUE, pattern = "^(comparisons|deg_all|vst|sample_mapping)[.]csv$")
    for (name in files) {
      copy <- file.path(target, name)
      dir.create(dirname(copy), recursive = TRUE, showWarnings = FALSE)
      if (!file.copy(file.path(source, name), copy)) stop("无法保存上游差异结果：", name)
    }
    spec$upstream_deg <- dirname(target)
    for (id in names(spec$comparison_inputs)) {
      stopifnot(grepl("^comparison-[0-9]+$", id))
      for (field in names(spec$comparison_inputs[[id]])) {
        stopifnot(field %in% c("matrix", "deg", "groups"))
        source <- spec$comparison_inputs[[id]][[field]]
        if (!nzchar(source)) next
        folder <- file.path(directory, "inputs", "overrides", id)
        dir.create(folder, recursive = TRUE, showWarnings = FALSE)
        target <- file.path(folder, paste0(field, ".", tb_file_extension(source)))
        if (!file.copy(source, target)) stop("无法保存比较输入：", id, " / ", field)
        spec$comparison_inputs[[id]][[field]] <- normalizePath(target, winslash = "/")
      }
    }
  }
  saveRDS(spec, file.path(directory, "request.rds"))
  jsonlite::write_json(spec, file.path(directory, "parameters.json"), pretty = TRUE, auto_unbox = TRUE)
  tb_capture_job_source(root, directory)
  tb_status_write(directory, "queued", summary = "已保存输入与参数，等待 R 后台进程。")
  executable <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  log <- file.path(directory, "job.log")
  process <- tryCatch(processx::process$new(
    executable, c("--vanilla", file.path(root, "toolbox_worker.R"), directory, root),
    stdout = log, stderr = "2>&1", wd = root, windows_hide_window = TRUE,
    cleanup = TRUE, cleanup_tree = TRUE
  ), error = function(error) {
    tb_status_write(directory, "failed", error = tb_error_text(error, spec, "BW-R01"))
    stop(error)
  })
  job <- list(process = process, directory = directory, id = id, tool = spec$tool)
  # 服务级引用让浏览器会话释放后仍保留任务；关闭 R 服务则由 processx 清理子进程。
  .tb_jobs[[id]] <- job
  job
}

tb_lookup_job <- function(directory) .tb_jobs[[basename(directory)]]

tb_read_status <- function(directory) {
  path <- file.path(directory, "status.json")
  result <- if (file.exists(path)) tryCatch(
    jsonlite::read_json(path, simplifyVector = TRUE), error = function(e) NULL) else NULL
  result %||% list(status = "queued", progress = 0, summary = "等待任务状态。", error = NULL)
}

tb_read_job <- function(directory) {
  result <- tb_read_status(directory)
  log <- file.path(directory, "job.log")
  result$log <- if (file.exists(log)) paste(tail(readLines(log, warn = FALSE, encoding = "UTF-8"), 160), collapse = "\n") else ""
  result$files <- list.files(file.path(directory, "outputs"), recursive = TRUE, full.names = TRUE)
  result
}

tb_stop_job <- function(job) {
  if (job$process$is_alive()) job$process$kill_tree()
  tb_status_write(job$directory, "cancelled", summary = "任务已停止；未完成输出不视为有效结果。")
  invisible(NULL)
}

tb_list_runs <- function(root) {
  directory <- file.path(root, "results", "toolbox", "jobs")
  paths <- list.dirs(directory, full.names = TRUE, recursive = FALSE)
  records <- lapply(rev(sort(paths)), function(path) {
    request <- file.path(path, "request.rds")
    if (!file.exists(request)) return(NULL)
    spec <- tryCatch(readRDS(request), error = function(e) NULL)
    if (is.null(spec)) return(NULL)
    state <- tb_read_status(path)
    data.frame(id = basename(path), tool = spec$tool, status = state$status, directory = path,
                created = format(file.info(request)$mtime, "%Y-%m-%d %H:%M:%S"), stringsAsFactors = FALSE)
  })
  records <- Filter(Negate(is.null), records)
  if (!length(records)) return(data.frame(id = character(), tool = character(), status = character(),
                                         directory = character(), created = character()))
  do.call(rbind, records)
}

tb_write_reproduce <- function(spec, path, root, portable = identical(basename(path), "reproduce.R")) {
  tb_portable_write(spec, path, root, portable)
}

tb_output_name <- function(path, tool) {
  name <- basename(path)
  if (tool %in% tb_extension_tools) return(name)
  stems <- c(pca = "pca", pls = "pls_scores", oplsda = "oplsda_scores",
    volcano = "volcano_map", heatmap = "heatmap",
    custom_heatmap = "target_gene_heatmap", manual_heatmap = "annotated_heatmap",
    matrix_heatmap = "matrix_heatmap", matrix_pca = "matrix_pca", go = "go_enrichment",
    kegg = "kegg_enrichment", gsva = "gsva_heatmap", gsea = "gsea_enrichment",
    network = "ppi_network", immune = "immune_scores", figure_layout = "figure_layout")
  stem <- unname(stems[tool])
  if (is.na(stem)) stem <- tool
  if (tool %in% tb_sc_tools && basename(dirname(path)) %in% c("qc","embedding","annotation","markers_dot","markers_heatmap")) stem <- paste(tool, basename(dirname(path)), sep="_")
  if (tool == "pca" && basename(dirname(path)) == "pca_loadings") stem <- "pca_loadings"
  if (tool %in% c("pls", "oplsda")) {
    panel <- basename(dirname(path))
    if (panel == paste0(tool, "_vip") || (tool == "oplsda" && panel == "oplsda_splot")) stem <- panel
  }
  if (tool == "volcano" && basename(dirname(path)) %in% c("horizontal", "vertical"))
    stem <- paste0("volcano_", basename(dirname(path)))
  if (tool == "gsea" && grepl("^gsea-[0-9]+$", basename(dirname(path))))
    stem <- paste0(stem, "_", sub("^gsea-", "", basename(dirname(path))))
  if (grepl("^figure[.](png|svg|tiff|pdf)$", name, ignore.case = TRUE))
    return(paste0(stem, ".", tools::file_ext(name)))
  if (identical(name, "plot_data.csv")) return(paste0(stem, "_plot_data.csv"))
  # 旧任务和历史下载也经过同一命名入口；保留比较子目录，避免多组覆盖。
  if (grepl("_Heatmap[.](png|svg|tiff|pdf)$", name, ignore.case = TRUE))
    return(paste0(stem, ".", tools::file_ext(name)))
  if (grepl("_PlotData[.]csv$", name, ignore.case = TRUE)) return(paste0(stem, "_plot_data.csv"))
  if (grepl("_PlotMatrix[.]csv$", name, ignore.case = TRUE)) return(paste0(stem, "_expression_matrix.csv"))
  name
}

tb_job_request <- function(directory) {
  tryCatch(readRDS(file.path(directory, "request.rds")), error = function(e) list())
}

tb_archive_name <- function(directory, project = "biometa") {
  project <- tb_job_request(directory)$project_name %||% project
  project <- gsub('[<>:"/|?*]|[[:cntrl:]]', "_", gsub(intToUtf8(92), "_", project, fixed = TRUE))
  timestamp <- format(Sys.time(), "%Y%m%d%H%M%S", tz = "Asia/Shanghai")
  paste0(project, "_", timestamp, ".zip")
}

tb_name_outputs <- function(directory, tool) {
  files <- list.files(directory, recursive = TRUE, full.names = TRUE)
  for (file in files) {
    name <- tb_output_name(file, tool)
    target <- file.path(dirname(file), name)
    if (identical(name, basename(file))) next
    if (!file.copy(file, target, overwrite = TRUE)) stop("无法命名输出文件：", name)
    unlink(file)
  }
  invisible(NULL)
}

tb_export_target <- function(name, tool) {
  renamed <- tb_output_name(name, tool)
  if (dirname(name) == ".") renamed else file.path(dirname(name), renamed)
}

tb_zip_results <- function(directory, file, include_reproduce = TRUE) {
  if (!requireNamespace("zip", quietly = TRUE)) stop("下载结果包需要 zip 包。")
  if (tb_read_job(directory)$status != "completed") stop("只能打包成功完成的任务。")
  stage <- tempfile()
  dir.create(stage)
  on.exit(unlink(stage, recursive = TRUE), add = TRUE)
  main <- "01_图与作图数据"
  extra <- "02_分析与注释"
  for (folder in c(main, extra)) dir.create(file.path(stage, folder))
  output <- file.path(directory, "outputs")
  files <- list.files(output, recursive = TRUE)
  tool <- tb_job_request(directory)$tool %||% "analysis"
  for (name in files) {
    target <- file.path(stage, if (tb_plot_file(name)) main else extra, tb_export_target(name, tool))
    dir.create(dirname(target), recursive = TRUE, showWarnings = FALSE)
    if (!file.copy(file.path(output, name), target)) stop("结果打包失败：", name)
  }
  folders <- c(main, extra)
  if (isTRUE(include_reproduce)) {
    reproduction <- "03_独立R脚本与输入"
    root <- dirname(dirname(dirname(dirname(directory))))
    tb_write_reproduce(tb_job_request(directory), file.path(stage, reproduction, "reproduce.R"), root, portable = TRUE)
    folders <- c(folders, reproduction)
  }
  extras <- file.path(directory, c("parameters.json", "job.log"))
  file.copy(extras[file.exists(extras)], file.path(stage, extra))
  zip::zipr(file, folders, root = stage, include_directories = TRUE)
  invisible(file)
}

tb_plot_file <- function(path) {
  name <- basename(path)
  grepl("[.](png|svg|tiff|pdf|html|js)$", name, ignore.case = TRUE) ||
    grepl("(^plot_data|_plot_data|_PlotData|_PlotMatrix|^loading_plot_data)[.]csv$", name, ignore.case = TRUE) ||
    name %in% c("CYTOSCAPE-LICENSE.txt", "ppi_nodes.csv", "ppi_edges.csv", "features.csv", "links.csv", "venn_regions.csv", "figure_panels.csv", "gsea_plot_index.csv")
}

tb_project_inputs <- function(path) {
  files <- list.files(path, full.names = TRUE, recursive = FALSE)
  files <- files[file.exists(files) & !dir.exists(files)]
  stems <- tolower(tools::file_path_sans_ext(basename(files)))
  extensions <- tolower(tools::file_ext(files))
  use <- !grepl("normalized|normalised|vst|tpm|fpkm|filtered|output|result|plot", stems)
  patterns <- c(counts = "count", groups = "group|sample[_ -]?metadata", annotation = "annotation|注释")
  if (!length(files)) return(character())
  matches <- vapply(patterns, function(pattern) grepl(pattern, stems), logical(length(files)))
  unambiguous <- rowSums(matrix(matches, ncol = length(patterns))) == 1L
  found <- lapply(names(patterns), function(name) {
    allowed <- if (name == "annotation") "xlsx" else c("csv", "tsv", "txt")
    hits <- files[use & unambiguous & extensions %in% allowed & grepl(patterns[[name]], stems)]
    if (length(hits) == 1L) normalizePath(hits, winslash = "/") else ""
  })
  values <- stats::setNames(unlist(found), names(patterns))
  values[nzchar(values)]
}

tb_panel_fields <- function(count) {
  if (length(count) != 1L || !is.finite(count) || count != floor(count) || count < 1L || count > 12L)
    stop("图片数量须为 1–12 的整数。")
  sprintf("panel_%02d", seq_len(count))
}

tb_parse_terms <- function(text) {
  terms <- trimws(strsplit(text, "[,;，；[:space:]]+")[[1L]])
  unique(terms[nzchar(terms)])
}

tb_normalize_column <- function(x) tolower(gsub("[[:space:]_-]+", "", x))

tb_match_column <- function(columns, aliases) {
  for (alias in aliases) {
    if (alias %in% columns) return(alias)
    hit <- match(tb_normalize_column(alias), tb_normalize_column(columns))
    if (!is.na(hit)) return(columns[hit])
  }
  NA_character_
}

tb_id_aliases <- c("cell_id", "barcode", "sample_id", "sample_title", "sample_name",
  "source_sample_id", "sample", "gsm_id", "donor_id", "patient_id", "subject_id", "id")
tb_group_aliases <- c("condition", "group", "treatment", "case_control", "phenotype",
  "disease_state", "diagnosis", "status", "cohort", "cluster", "cell_type", "arm", "tissue", "分组", "组别")

tb_infer_group_schema <- function(meta, sample_ids = NULL, preferred_group = NULL) {
  if (anyDuplicated(names(meta))) stop("分组表列名须唯一。")
  columns <- names(meta)
  keys <- tb_normalize_column(columns)
  values <- lapply(meta, function(x) trimws(as.character(x)))
  complete <- vapply(values, function(x) !anyNA(x) && all(nzchar(x)), logical(1))
  unique_id <- complete & vapply(values, function(x) !anyDuplicated(x), logical(1))
  id_rank <- match(keys, tb_normalize_column(tb_id_aliases))
  overlap <- vapply(values, function(x) sum(unique(sample_ids) %in% x), integer(1))
  plausible_id <- vapply(values, function(x) {
    number <- suppressWarnings(as.numeric(x))
    !any(nchar(x) > 100L, na.rm = TRUE) &&
      !(all(is.finite(number)) && any(number != floor(number)))
  }, logical(1))
  eligible <- which(unique_id & (overlap > 0L | !is.na(id_rank) | plausible_id))
  id <- if (length(eligible)) columns[eligible[order(-overlap[eligible], id_rank[eligible], eligible)][1L]] else NA_character_
  ranks <- match(keys, tb_normalize_column(tb_group_aliases))
  score <- vapply(seq_along(values), function(i) {
    x <- values[[i]]
    if (identical(columns[i], id) || keys[i] %in% c("include", "outlierflag")) return(-Inf)
    x <- x[!is.na(x) & nzchar(x)]
    k <- length(unique(x))
    n <- length(x)
    numeric <- suppressWarnings(as.numeric(x))
    named <- !is.na(ranks[i])
    if (k < 1L || (!named && (k < 2L || k >= n))) return(-Inf)
    numeric_group <- all(is.finite(numeric))
    metric <- grepl("^(raw|ncell|ngene|umi|count|score|percent|pct|library|age|weight)", keys[i])
    if (numeric_group && (any(numeric != floor(numeric)) || (!named && (k != 2L || metric)))) return(-Inf)
    if (!named && any(nchar(x) > 100L)) return(-Inf)
    if (k >= n && !named) return(-Inf)
    (if (named) 100 - ranks[i] else 0) + 20 * (1 - k / n) -
      ifelse(k == 1L, 110, 0) -
      mean(nchar(x)) / 10 - 20 * (1 - n / nrow(meta)) - ifelse(numeric_group && !named, 10, 0) -
      ifelse(keys[i] %in% tb_normalize_column(tb_id_aliases), 35, 0)
  }, numeric(1))
  candidates <- columns[order(score, decreasing = TRUE)]
  candidates <- candidates[is.finite(score[match(candidates, columns)])]
  group <- if (length(candidates)) candidates[1L] else NA_character_
  if (length(preferred_group) && !is.na(preferred_group) && !preferred_group %in% c("", "auto")) {
    group <- tb_match_column(columns, preferred_group)
    if (is.na(group) || identical(group, id) || !any(!is.na(values[[group]]) & nzchar(values[[group]])))
      stop("分组表缺少有效的比较分组列：", preferred_group)
    candidates <- unique(c(candidates, group))
  }
  list(id = id, group = group, candidates = candidates)
}

tb_matrix_sample_ids <- function(path) {
  if (!length(path) || is.na(path) || !nzchar(path) || !file.exists(path) || grepl("[.]rds$", path, ignore.case = TRUE)) return(NULL)
  if (grepl("[.]xlsx?$", path, ignore.case = TRUE))
    return(names(readxl::read_excel(path, n_max = 0L, .name_repair = "minimal")))
  names(tb_read_preview(path, n = 0L))
}

tb_split_matrix_table <- function(table, sample_ids = NULL, min_numeric = 2L, min_rows = 1L) {
  if (anyDuplicated(names(table)) || any(!nzchar(names(table)))) stop("矩阵列名必须非空且唯一。")
  keys <- tb_normalize_column(names(table))
  aliases <- c("gene_id", "ensembl_id", "symbol", "gene_name", "gene_symbol", "entrezid",
    "transcript_id", "gene_biotype", "biotype", "description", "alias", "chr", "chromosome",
    "length", "feature_id", "id", "name", "start", "end", "strand")
  known <- names(table) %in% sample_ids
  named <- keys %in% tb_normalize_column(aliases) & !known
  numeric <- lapply(table, function(x) suppressWarnings(as.numeric(as.character(x))))
  text <- vapply(seq_along(table), function(i) {
    x <- as.character(table[[i]])
    present <- !is.na(x) & nzchar(trimws(x))
    textual <- present & is.na(numeric[[i]]) &
      !toupper(trimws(x)) %in% c("NA", "NAN", "INF", "-INF", "+INF")
    any(textual) && (all(textual[present]) ||
      (sum(present) >= 5L && mean(textual[present]) >= .8 && length(unique(x[textual])) >= 3L))
  }, logical(1))
  numeric_only <- vapply(numeric, function(x) length(x) && all(is.finite(x)), logical(1))
  stem <- sub("[0-9]+.*$", "", names(table))
  sample_like <- nzchar(stem) & stem %in% stem[numeric_only & !named & grepl("[0-9]", names(table))] &
    grepl("[0-9]", names(table))
  annotation <- (named | (text & !sample_like)) & !known
  # Legacy tables may use an arbitrary numeric identifier in the first column.
  if (!any(annotation) && !known[1L]) annotation[1L] <- TRUE
  annotations <- as.data.frame(lapply(table[annotation], as.character), check.names = FALSE)
  valid <- vapply(annotations, function(x) !anyNA(x) && all(nzchar(trimws(x))) && !anyDuplicated(x), logical(1))
  stable <- tb_match_column(names(annotations), c("gene_id", "ensembl_id"))
  if (!is.na(stable) && !valid[[stable]]) stop("基因 ID 必须非空且唯一。")
  id <- tb_match_column(names(annotations)[valid], c("gene_id", "ensembl_id", "symbol", "gene_name", "gene_symbol",
    "feature_id", "entrezid", "transcript_id", "id", "name"))
  if (is.na(id) && any(valid)) id <- names(annotations)[valid][1L]
  if (is.na(id) || sum(!annotation) < min_numeric || nrow(table) < min_rows)
    stop("矩阵需要唯一非空 ID、至少 ", min_numeric, " 个数值列和 ", min_rows, " 行。")
  x <- do.call(cbind, numeric[!annotation])
  colnames(x) <- names(table)[!annotation]
  if (any(!is.finite(x))) stop("矩阵样本列必须全部为有限数值。")
  rownames(x) <- annotations[[id]]
  rownames(annotations) <- rownames(x)
  symbol <- tb_match_column(names(annotations), c("gene_name", "gene_symbol", "symbol"))
  genes <- annotations
  genes$gene_id <- rownames(x)
  genes$gene_name <- if (is.na(symbol)) rownames(x) else annotations[[symbol]]
  missing <- is.na(genes$gene_name) | !nzchar(trimws(genes$gene_name))
  genes$gene_name[missing] <- rownames(x)[missing]
  list(x = x, annotations = annotations, genes = genes)
}

tb_matrix_group_ids <- function(meta, path) {
  columns <- tb_matrix_sample_ids(path)
  if (!length(columns)) return(NULL)
  schema <- tb_infer_group_schema(meta, columns)
  if (is.na(schema$id)) return(NULL)
  intersect(columns, trimws(as.character(meta[[schema$id]])))
}

tb_read_groups <- function(path, sample_ids = NULL, preferred_group = NULL) {
  samples <- tb_read_preview(path, n = -1L, colClasses = "character")
  schema <- tb_infer_group_schema(samples, sample_ids, preferred_group)
  if (is.na(schema$id) || is.na(schema$group)) stop("分组表需含唯一的样本 ID 和有效分组列。")
  source <- trimws(as.character(samples[[schema$id]]))
  # Preserve established explicit safe/source ID pairs.
  safe_col <- tb_match_column(names(samples), "sample_id")
  source_col <- tb_match_column(names(samples), "source_sample_id")
  if (!is.na(safe_col) && !is.na(source_col) && schema$id %in% c(safe_col, source_col)) {
    source <- trimws(samples[[source_col]])
    safe <- trimws(samples[[safe_col]])
  } else {
    safe <- gsub("[^A-Za-z0-9_.-]", "_", source)
    safe <- ifelse(grepl("^[A-Za-z0-9]", safe), safe, paste0("S", safe))
  }
  samples$condition <- trimws(as.character(samples[[schema$group]]))
  samples$source_sample_id <- source
  samples$sample_id <- safe
  if (anyNA(safe) || any(!nzchar(safe)) || anyDuplicated(safe) || anyDuplicated(source))
    stop("安全样本 ID 重名，请在分组表显式提供唯一 sample_id 和 source_sample_id。")
  batch_col <- tb_match_column(names(samples), "batch")
  include_col <- tb_match_column(names(samples), "include")
  if (!"batch" %in% names(samples)) samples$batch <- if (is.na(batch_col)) "single_batch" else samples[[batch_col]]
  if (!"include" %in% names(samples)) samples$include <- if (is.na(include_col)) TRUE else samples[[include_col]]
  include <- toupper(as.character(samples$include))
  if (anyNA(include) || any(!include %in% c("TRUE", "FALSE"))) stop("include 只能为 TRUE/FALSE。")
  samples <- samples[include == "TRUE", , drop = FALSE]
  if (!nrow(samples) || anyNA(samples$condition) || any(!nzchar(samples$condition)))
    stop("纳入的样本必须有非空分组。")
  samples
}

tb_sc_group_values <- function(meta, field = "auto", sample_ids = NULL) {
  schema <- tb_infer_group_schema(meta, sample_ids, field)
  if (is.na(schema$group)) stop("细胞分组与注释表格需提供有效的比较分组。")
  values <- trimws(as.character(meta[[schema$group]]))
  if (anyNA(values) || any(!nzchar(values))) stop("细胞分组与注释表格需提供完整的比较分组。")
  values
}

tb_joint_tool <- function(tool, params) tool %in% c("pca", "pls", "custom_heatmap") ||
  (tool == "heatmap" && identical(params$heatmap_mode, "variable"))

tb_group_plan <- function(spec) {
  p <- spec$params
  mode <- p$group_mode
  if (mode == "pair" || spec$tool %in% tb_sc_tools) return(NULL)
  if (isTRUE(p$sc_workflow_deg)) stop("单细胞差异分析需要指定两组。")
  supported <- c("pca", "pls", "oplsda", "deg", "volcano", "heatmap", "custom_heatmap",
    "manual_heatmap", tb_pathway_tools, "network")
  if (!spec$tool %in% supported || (spec$tool == "network" && p$network_mode != "deg") ||
      (nzchar(spec$inputs$deg) && spec$tool != "gsva")) stop("此输入模式不支持按分组批量比较。")
  if (spec$tool %in% c("pca", "pls", "custom_heatmap") && mode != "joint")
    stop("此工具支持指定两组或多组联合展示。")
  if (mode == "joint" && !tb_joint_tool(spec$tool, p)) stop("此工具需要明确的比较方向，请选择对照比较或两两比较。")
  samples <- tb_with_input(spec$inputs$groups, tb_read_groups(spec$inputs$groups, tb_matrix_sample_ids(if (nzchar(spec$inputs$counts %||% "")) spec$inputs$counts else spec$inputs$matrix), p$sc_deg_group_by))
  groups <- unique(as.character(samples$condition))
  if (length(p$group_subset)) {
    if (!all(p$group_subset %in% groups)) stop("部分所选组在分组表中不存在或未纳入。")
    groups <- groups[groups %in% p$group_subset]
  }
  if (length(groups) < 2L) stop("至少纳入两个组。")
  if (mode == "joint") return(list(groups = groups, pairs = NULL))
  if (mode == "reference" && !p$control %in% groups) stop("请选择纳入分析的对照组。")
  pairs <- if (mode == "reference") data.frame(control = p$control, treatment = setdiff(groups, p$control))
    else if (mode == "all_pairs") {
      combinations <- utils::combn(groups, 2L)
      data.frame(control = combinations[1L, ], treatment = combinations[2L, ])
    } else stop("请选择有效的分组分析模式。")
  list(groups = groups, pairs = pairs)
}

tb_link_deg_outputs <- function(spec, directory) {
  tool <- spec$tool
  if (tool == "network") spec$params$network_mode <- "results"
  spec$params$downstream_input <- tool %in% tb_processed_tools
  spec$inputs$counts <- ""
  if (tool %in% c("heatmap", "gsva")) {
    spec$inputs$matrix <- file.path(directory, "vst.csv")
    spec$inputs$groups <- file.path(directory, "sample_mapping.csv")
  }
  if (tool != "gsva") spec$inputs$deg <- file.path(directory, "deg_all.csv")
  spec
}

tb_gsea_image_labels <- function(files) {
  labels <- basename(files)
  for (folder in unique(dirname(dirname(files)))) {
    index <- file.path(folder, "gsea_plot_index.csv")
    if (!file.exists(index)) next
    rows <- utils::read.csv(index, stringsAsFactors = FALSE, fileEncoding = "UTF-8")
    at <- which(dirname(dirname(files)) == folder)
    item <- match(basename(dirname(files[at])), rows$folder)
    valid <- !is.na(item)
    labels[at[valid]] <- paste0(item[valid], ". ", rows$pathway_name[item[valid]],
      " [", rows$pathway_id[item[valid]], "]")
  }
  labels
}

tb_go_ontologies <- function(value) {
  supported <- c("BP", "CC", "MF")
  if ("ALL" %in% value) return(supported)
  if (!length(value) || !all(value %in% supported)) stop("请至少选择一个 GO 分类（BP、CC 或 MF）。")
  supported[supported %in% value]
}

# Explicit selections override defaults. Never silently guess an arbitrary column.
tb_resolve_gene_columns <- function(data, params = list()) {
  id <- params$gene_id_column %||% ""
  name <- params$gene_name_column %||% ""
  if (!nzchar(id)) id <- tb_match_column(names(data), c("gene_id", "rank_id", "ENSEMBL", "ensembl_id", "ENTREZID", "GeneID", "ID"))
  else id <- tb_match_column(names(data), id)
  if (is.na(id) || !id %in% names(data)) stop("未找到基因编号列，请在参数中明确选择。")
  if (identical(name, "__id_only__")) name <- NA_character_
  else if (!nzchar(name)) name <- tb_match_column(names(data), c("gene_name", "symbol", "gene_symbol"))
  else {
    selected <- tb_match_column(names(data), name)
    if (is.na(selected)) stop("所选基因名称映射列不存在。")
    name <- selected
  }
  if (!is.na(name) && !name %in% names(data)) stop("所选基因名称映射列不存在。")
  data$gene_id <- trimws(as.character(data[[id]]))
  data$gene_name <- if (is.na(name)) data$gene_id else trimws(as.character(data[[name]]))
  missing <- is.na(data$gene_name) | !nzchar(data$gene_name)
  data$gene_name[missing] <- data$gene_id[missing]
  if (anyNA(data$gene_id) || any(!nzchar(data$gene_id)) || anyDuplicated(data$gene_id)) stop("编号列必须非空且唯一；请先处理重复编号与歧义映射。")
  data
}

tb_ui_ids <- function(node) {
  if (inherits(node, "shiny.tag")) return(c(node$attribs$id, unlist(lapply(node$children, tb_ui_ids), use.names = FALSE)))
  if (is.list(node)) return(unlist(lapply(node, tb_ui_ids), use.names = FALSE))
  character()
}
