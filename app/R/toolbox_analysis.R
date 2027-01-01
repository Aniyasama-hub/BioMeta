# 计算层仅由独立 worker 调用；重用项目模块，不在界面线程执行分析。
tb_engine <- function(root) {
  environment <- new.env(parent = globalenv())
  for (file in c("core.R", "rust_bridge.R", "gene_mapping.R", "pathway_options.R", "analysis.R", "prepare.R", "pathways.R", "ppi_prepare.R", "plots.R", "multivariate.R")) {
    sys.source(file.path(root, "R", file), envir = environment)
  }
  require_packages <- environment$require_packages
  environment$require_packages <- function(packages) tryCatch(require_packages(packages), error = function(e)
    tb_fail("BW-R03", conditionMessage(e), hint = "在设置中检查当前 R 环境及所需 R 包。", parent = e))
  import <- environment$import_dataset
  environment$import_dataset <- function(cfg, samples) {
    if (cfg$input$mode != "counts") return(import(cfg, samples))
    tb_with_input(c(cfg$input$counts, cfg$input$original_groups), import(cfg, samples), "BW-I04")
  }
  read_gmt <- environment$.read_local_gmt
  environment$.read_local_gmt <- function(path) tb_with_input(path, read_gmt(path))
  environment
}

tb_samples <- function(path, parameters, matrix_path = NULL) {
  samples <- tb_with_input(path, tb_read_groups(path, tb_matrix_sample_ids(matrix_path), parameters$sc_deg_group_by))
  levels <- parameters$model_groups
  if (!length(levels)) levels <- c(parameters$control, parameters$treatment)
  samples <- samples[samples$condition %in% levels, , drop = FALSE]
  if (!all(levels %in% samples$condition)) tb_fail("BW-I03", "部分分析组未匹配分组表。", path,
    "请核对分组表的组名与当前选择的对照、处理组。")
  samples
}

tb_config <- function(spec, root, directory, engine, with_samples = TRUE) {
  cfg <- engine$load_config(file.path(root, "config", "project.R"))
  p <- spec$params
  cfg$project$species <- c(human = "Homo_sapiens", mouse = "Mus_musculus")[[p$species]]
  if (with_samples) {
    samples <- tb_samples(spec$inputs$groups, p, if (nzchar(spec$inputs$matrix %||% "")) spec$inputs$matrix else spec$inputs$counts)
    sample_path <- file.path(directory, "inputs", "sample_mapping.csv")
    engine$write_table(samples, sample_path)
    cfg$input$mode <- "counts"
    cfg$input$counts <- spec$inputs$counts
    cfg$input$samples <- sample_path
    cfg$input$original_groups <- spec$inputs$groups
    cfg$input$genes <- NULL
    cfg$project$max_samples <- nrow(samples)
  }
  cfg$project$output <- file.path(directory, "outputs")
  if (nzchar(p$gene_id_column %||% "")) cfg$input$gene_id_col <- p$gene_id_column
  if (nzchar(p$gene_name_column %||% "")) cfg$input$gene_name_col <- p$gene_name_column
  cfg$analysis$condition_levels <- if (length(p$model_groups)) p$model_groups else c(p$control, p$treatment)
  cfg$contrast <- list(numerator = p$treatment, denominator = p$control)
  cfg$analysis$min_count <- as.integer(p$min_count)
  cfg$analysis$min_samples <- as.integer(p$min_samples)
  cfg$analysis$alpha <- p$alpha
  cfg$analysis$fit_type <- p$fit_type
  cfg$analysis$use_batch <- isTRUE(p$use_batch)
  covariates <- trimws(unlist(strsplit(p$covariates, ",", fixed = TRUE)))
  cfg$analysis$covariates <- covariates[nzchar(covariates)]
  cfg$selection$padj_cutoff <- p$padj
  cfg$selection$log2fc_cutoff <- p$log2fc
  cfg$selection$direction <- p$direction
  cfg$selection$pca_top_genes <- as.integer(p$pca_top)
  cfg$selection$pca_scale <- isTRUE(p$pca_scale)
  cfg$selection$heatmap_top_n <- as.integer(p$heatmap_top)
  cfg$selection$heatmap_mode <- p$heatmap_mode
  cfg$selection$row_zscore <- isTRUE(p$row_scale)
  cfg$selection$cluster_rows <- isTRUE(p$cluster_rows)
  cfg$selection$cluster_columns <- isTRUE(p$cluster_columns)
  cfg$selection$column_cluster_mode <- p$column_cluster_mode
  cfg$selection$distance <- p$distance
  cfg$selection$linkage <- p$linkage
  cfg$selection$pathway_top_n <- as.integer(p$pathway_top)
  cfg$selection$ora_filter_mode <- p$ora_filter_mode
  cfg$selection$ora_p_column <- p$ora_p_column
  cfg$selection$ora_effect_column <- p$ora_effect_column
  cfg$selection$go_output_scope <- p$go_output_scope
  cfg$selection$go_ontology <- p$go_ontology
  cfg$selection$gsea_sort <- p$gsea_sort
  cfg$selection$gsea_order <- p$gsea_order
  cfg$selection$pathway_terms <- tb_parse_terms(p$pathway_terms)
  cfg$selection$pathway_id <- if (nzchar(p$pathway_id)) p$pathway_id else NULL
  cfg$selection$label_top_n <- if (isTRUE(p$labels)) 8L else 0L
  cfg$pathways$min_size <- as.integer(p$min_set_size)
  cfg$pathways$max_size <- as.integer(p$max_set_size)
  cfg$pathways$gmt_id_type <- p$gmt_id_type
  cfg$pathways$gmt <- if (nzchar(spec$inputs$gmt)) spec$inputs$gmt else NULL
  cfg$pathways$database_label <- if (spec$tool == "go") paste0("GO_", paste(p$go_ontology, collapse = "+")) else if (spec$tool == "kegg") "KEGG" else "user_GMT"
  cfg$pathways$database_version <- p$database_version
  cfg$pathways$ora_padj <- p$ora_fdr
  cfg$pathways$ora_metric <- p$ora_result_metric
  cfg$pathways$gsea_padj <- p$padj
  cfg$pathways$parallel_workers <- p$parallel_workers
  cfg$pathways$ppi_edges <- spec$inputs$edges
  cfg$pathways$ppi_score <- p$ppi_score
  cfg$pathways$ppi_score_scale <- p$network_score_scale
  cfg$pathways$ppi_layout <- p$network_layout
  cfg$pathways$ppi_require_edges <- p$ppi_require_edges
  cfg$style <- utils::modifyList(cfg$style, spec$style)
  cfg$style$colors <- c(Up = spec$style$up, Down = spec$style$down,
                         Not_significant = spec$style$neutral)
  cfg$style$show_sample_labels <- isTRUE(p$labels)
  cfg$style$group_colors <- stats::setNames(c(spec$style$down, spec$style$up), c(p$control, p$treatment))
  cfg$style$formats <- spec$style$formats
  cfg
}

tb_processed_expression <- function(spec, cfg, engine) {
  samples <- tb_with_input(spec$inputs$groups, engine$read_samples(cfg))
  source <- tb_read_preview(spec$inputs$matrix, n = -1)
  mapping_params <- spec$params
  if (!nzchar(mapping_params$gene_id_column %||% "")) {
    id <- tb_match_column(names(source), c("gene_id", "ensembl_id", "symbol", "gene_name", "gene_symbol"))
    mapping_params$gene_id_column <- if (is.na(id)) names(source)[1L] else id
  }
  raw <- tb_resolve_gene_columns(source, mapping_params)
  columns <- intersect(c(samples$sample_id, samples$source_sample_id), names(raw))
  adapter <- tempfile(fileext = ".csv")
  on.exit(unlink(adapter), add = TRUE)
  utils::write.csv(data.frame(gene_id = raw$gene_id, raw[, columns, drop = FALSE], check.names = FALSE), adapter, row.names = FALSE)
  values <- tb_read_matrix(adapter, list(matrix_transform = "none"), sample_ids = columns)
  columns <- match(samples$sample_id, colnames(values))
  missing <- is.na(columns)
  columns[missing] <- match(samples$source_sample_id[missing], colnames(values))
  if (anyNA(columns) || anyDuplicated(columns)) tb_fail("BW-I04", "表达矩阵样本列须唯一对应分组表中的 sample_id 或原始样本名。",
    c(spec$inputs$matrix, spec$inputs$groups), "核对两张表的样本 ID、空格和重复列。")
  values <- values[, columns, drop = FALSE]
  colnames(values) <- samples$sample_id
  deg <- if (nzchar(spec$inputs$deg)) tb_with_input(spec$inputs$deg, tb_prepare_deg(spec$inputs$deg, mapping = if (spec$tool == "gsva") list() else spec$params))
  ids <- rownames(values)
  gene_names <- raw$gene_name[match(ids, raw$gene_id)]
  if (!is.null(deg)) {
    fallback <- is.na(gene_names) | !nzchar(gene_names) | gene_names == ids
    gene_names[fallback] <- as.character(deg$gene_name[match(ids[fallback], deg$gene_id)])
  }
  missing <- is.na(gene_names) | !nzchar(gene_names)
  gene_names[missing] <- ids[missing]
  list(vst = values, counts = values, samples = samples, deg = deg,
    genes = data.frame(gene_id = ids, gene_name = gene_names, row.names = ids))
}

tb_model <- function(cfg, engine, root, directory) {
  engine$require_packages(c("DESeq2", "SummarizedExperiment", "digest", "jsonlite"))
  samples <- tb_with_input(cfg$input$original_groups, engine$read_samples(cfg))
  tb_with_input(cfg$input$original_groups, engine$make_design(samples, cfg))
  fingerprint <- list(counts = digest::digest(file = cfg$input$counts, algo = "sha256"),
                       species = cfg$project$species, samples = samples, analysis = cfg$analysis,
                       gene_id_col = cfg$input$gene_id_col, gene_name_col = cfg$input$gene_name_col,
                       R = as.character(getRversion()),
                       packages = engine$package_versions(c("DESeq2", "SummarizedExperiment")),
                       code = engine$file_fingerprint(file.path(root, "R", c("core.R", "analysis.R"))))
  key <- digest::digest(fingerprint, algo = "sha256")
  cache <- file.path(root, "results", "toolbox", "cache")
  dir.create(cache, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(cache, paste0(key, ".rds"))
  if (file.exists(path)) {
    message("复用基础模型：", substr(key, 1, 16))
    analysis <- readRDS(path)
    if (!identical(analysis$config$contrast, cfg$contrast))
      analysis$deg <- engine$extract_degs(analysis$dds, analysis$genes, cfg)
  } else {
    tb_status_write(directory, "running", 25, "正在拟合 DESeq2 模型与 VST；日志显示实际进展。")
    working <- file.path(directory, "working", "model")
    analysis <- engine$analyze_dataset(cfg, samples, working, fingerprint)
    temporary <- file.path(cache, paste0(key, "-", basename(directory), ".tmp"))
    saveRDS(analysis, temporary)
    # 完整写入后才发布缓存；并发重复计算不让其他任务读到半写入 RDS。
    if (file.exists(path)) unlink(temporary) else if (!file.rename(temporary, path)) {
      stop("无法发布完整模型缓存：", path)
    }
  }
  analysis$config <- cfg
  engine$write_table(analysis$samples, file.path(directory, "outputs", "sample_mapping.csv"))
  analysis
}


tb_prepare_deg <- function(path, cfg = NULL, ranked = FALSE, mapping = list(), ora = FALSE) {
  data <- tb_resolve_gene_columns(tb_read_preview(path, n = -1), mapping)
  if (!"log2FoldChange" %in% names(data) && "log2FC" %in% names(data)) data$log2FoldChange <- data$log2FC
  if (ranked && !"stat" %in% names(data)) {
    score <- intersect(c("score", "rank_score"), names(data))
    if (length(score)) data$stat <- data[[score[1L]]]
  }
  needed <- if (ranked) "stat" else "log2FoldChange"
  if (ora) {
    tb_ora_selection(data, mapping)
    return(data)
  }
  if (!all(needed %in% names(data))) stop("缺少 ", needed, if (ranked) "（或 score / rank_score）" else "（或 log2FC）")
  if (!ranked && !any(c("padj", "pvalue") %in% names(data))) stop("差异表需含 padj 或完整表的 pvalue。")
  for (column in intersect(c("log2FoldChange", "padj", "pvalue", "stat"), names(data))) {
    converted <- suppressWarnings(as.numeric(data[[column]]))
    bad <- is.na(converted) & !is.na(data[[column]]) & nzchar(as.character(data[[column]]))
    if (any(bad)) stop("差异表数值列含非数值：", column)
    data[[column]] <- converted
    if (any(is.infinite(converted))) stop("差异表数值不能为 Inf：", column)
  }
  for (column in intersect(c("pvalue", "padj"), names(data))) {
    if (any(data[[column]] < 0 | data[[column]] > 1, na.rm = TRUE)) stop(column, " 须位于 [0,1] 或为 NA。")
  }
  if (!ranked && !"padj" %in% names(data) && "pvalue" %in% names(data)) data$padj <- stats::p.adjust(data$pvalue, method = "BH")
  if (ranked && sum(is.finite(data$stat)) < 2L) stop("排序表至少需要两个有限的有符号统计量。")
  data
}

tb_selection_output <- function(analysis, cfg, directory, engine, make_pie = FALSE, style = list(formats = "png", dpi = 300)) {
  selected <- analysis$deg[engine$selection_mask(analysis$deg, cfg$selection), , drop = FALSE]
  selected <- selected[order(selected$padj, -abs(selected$log2FoldChange)), , drop = FALSE]
  engine$write_table(analysis$deg, file.path(directory, "outputs", "deg_all.csv"))
  engine$write_table(selected, file.path(directory, "outputs", "deg_selected.csv"))
  deg <- analysis$deg
  significant <- is.finite(deg$padj) & is.finite(deg$log2FoldChange) &
    deg$padj <= cfg$selection$padj_cutoff & abs(deg$log2FoldChange) >= cfg$selection$log2fc_cutoff
  up <- sum(significant & deg$log2FoldChange > 0)
  down <- sum(significant & deg$log2FoldChange < 0)
  summary <- data.frame(detected_before_filter = if (is.null(analysis$counts)) nrow(deg) else nrow(analysis$counts), tested = nrow(deg),
    up = up, down = down, not_significant = nrow(deg) - up - down)
  engine$write_table(summary, file.path(directory, "outputs", "deg_summary.csv"))
  if (make_pie && nrow(deg) > 0) {
    pie_data <- data.frame(category = c("Up", "Down", "Not significant"), count = c(up, down, nrow(deg) - up - down))
    engine$write_table(pie_data, file.path(directory, "outputs", "deg_proportions_plot_data.csv"))
    pie_data$label <- ifelse(pie_data$count > 0, paste0(round(pie_data$count / sum(pie_data$count) * 100, 1), "%"), "")
    plot <- ggplot2::ggplot(pie_data, ggplot2::aes(x = "", y = count, fill = category)) +
      ggplot2::geom_col(width = 1) + ggplot2::coord_polar(theta = "y") +
      ggplot2::geom_text(ggplot2::aes(label = label), position = ggplot2::position_stack(vjust = 0.5), size = 4) +
      ggplot2::scale_fill_manual(values = c("Up" = cfg$style$colors[["Up"]], "Down" = cfg$style$colors[["Down"]],
        "Not significant" = cfg$style$colors[["Not_significant"]])) + ggplot2::theme_void() + ggplot2::labs(fill = NULL)
    for (format in style$formats) ggplot2::ggsave(file.path(directory, "outputs", paste0("deg_proportions.", format)),
      plot, width = 6, height = 5, dpi = style$dpi)
  }
  summary
}

tb_run_legacy <- function(script, overrides, normalize_counts = FALSE) {
  # 只替换已知配置赋值；保留源脚本的算法和布局，绝不以正则改写 R 代码。
  expressions <- parse(file = script, encoding = "UTF-8")
  environment <- new.env(parent = globalenv())
  list2env(overrides, envir = environment)
  previous <- getwd()
  on.exit(setwd(previous), add = TRUE)
  for (index in seq_along(expressions)) {
    expression <- expressions[[index]]
    assignment <- is.call(expression) && identical(expression[[1]], as.name("<-")) && is.symbol(expression[[2]])
    name <- if (assignment) as.character(expression[[2]]) else ""
    boundary <- if (normalize_counts) "group_values" else "auto_process_colors"
    if (name == boundary) {
      return(list(type = "legacy_heatmap", context = environment, expressions = expressions[index:length(expressions)]))
    }
    condition <- if (is.call(expression) && identical(expression[[1]], as.name("if"))) expression[[2]] else NULL
    is_normalization <- is.call(condition) && identical(condition[[1]], as.name("==")) &&
      identical(condition[[2]], as.name("normalization_method"))
    if (normalize_counts && is_normalization) {
      # 原脚本在选择目标基因后计算 CPM/VST；工作台改为完整文库转换后再取目标基因。
      environment$norm <- tb_custom_normalization(environment)
    } else if (name %in% names(overrides)) {
      value <- overrides[[name]]
      if (is.function(value)) environment(value) <- environment
      assign(name, value, envir = environment)
    } else eval(expression, environment)
  }
  stop("找不到旧版热图的绘图边界。")
}

tb_custom_normalization <- function(context) {
  method <- context$normalization_method
  selected <- context$mat
  if (any(!is.finite(selected)) || any(selected < 0)) stop("Count 必须为非负有限数值。")
  if (method == "none") return(selected)
  if (method == "log2") return(log2(selected + context$pseudo_count))
  full <- as.matrix(context$counts_df[, context$samples, drop = FALSE])
  storage.mode(full) <- "numeric"
  if (any(!is.finite(full)) || any(full < 0)) stop("Count 必须为非负有限数值。")
  if (method == "log_cpm") {
    library <- colSums(full)
    if (any(library <= 0)) stop("CPM 需要非零完整文库。")
    return(log2(sweep(selected, 2, library, "/") * 1e6 + context$pseudo_count))
  }
  if (method != "vst") stop("Count 热图仅支持 log2/log_cpm/vst/none。")
  if (any(full != round(full))) stop("VST 只接受原始整数 Count。")
  if (!requireNamespace("DESeq2", quietly = TRUE)) stop("VST 需要 DESeq2。")
  ids <- if (!is.na(context$gene_id_col)) as.character(context$counts_df[[context$gene_id_col]]) else as.character(seq_len(nrow(full)))
  if (anyDuplicated(ids)) stop("完整矩阵 gene_id 重复，不能拟合 VST。")
  rownames(full) <- ids
  nonzero <- rowSums(full) > 0
  column_data <- data.frame(Group = context$meta[[context$group_col]], row.names = context$samples)
  dds <- DESeq2::DESeqDataSetFromMatrix(full[nonzero, , drop = FALSE], column_data, design = ~Group)
  transformed <- SummarizedExperiment::assay(DESeq2::varianceStabilizingTransformation(dds, blind = context$vst_blind))
  # 原脚本 max_mean/mean/sum 处理可能合并 Symbol；VST 不对不同稳定 ID 默合并。
  chosen <- context$selected
  if (context$duplicate_gene_method == "max_mean") chosen <- chosen[context$ord, , drop = FALSE]
  selected_ids <- if (!is.na(context$gene_id_col)) as.character(chosen[[context$gene_id_col]]) else NULL
  if (is.null(selected_ids) || nrow(selected) != length(selected_ids) ||
      !all(selected_ids %in% rownames(transformed))) stop("VST 需要可唯一映射的 gene_id；合并 Symbol 请使用 log2/log-CPM。")
  result <- transformed[selected_ids, , drop = FALSE]
  rownames(result) <- rownames(selected)
  result
}

tb_legacy_heatmap <- function(spec, cfg, analysis, root, directory, engine) {
  output <- file.path(directory, "outputs")
  samples <- tb_samples(spec$inputs$groups, spec$params, spec$inputs$counts)
  metadata <- data.frame(Sample = samples$source_sample_id, Group = samples$condition)
  group_path <- file.path(directory, "inputs", "legacy_groups.csv")
  engine$write_table(metadata, group_path)
  overrides <- list(work_dir = dirname(root), output_dir = output,
    group_file = group_path, metadata_file = group_path,
    selected_groups = if (spec$tool == "custom_heatmap") unique(samples$condition)
      else c(spec$params$control, spec$params$treatment),
    cluster_rows = spec$params$cluster_rows, cluster_columns = spec$params$cluster_columns,
    heatmap_scale = if (spec$params$row_scale) "row" else "none",
    cluster_within_process = spec$params$cluster_rows,
    pseudo_count = spec$params$log_pseudocount, min_total_count = spec$params$min_count)
  if (spec$tool == "custom_heatmap") {
    targets <- tb_read_preview(spec$inputs$targets, n = -1)
    column <- intersect(c("GeneKey", "gene_name", "GeneSymbol", names(targets)[1]), names(targets))[1]
    if ("Use" %in% names(targets)) targets <- targets[toupper(targets$Use) != "FALSE", , drop = FALSE]
    overrides$count_file <- spec$inputs$counts
    overrides$target_genes <- unique(trimws(as.character(targets[[column]])))
    overrides$normalization_method <- spec$params$custom_transform
    script <- "04.4_custom_gene_count_heatmap.R"
  } else {
    deg <- analysis$deg
    excluded <- engine$heatmap_gene_exclusions(deg$gene_id, deg$gene_name)
    engine$write_table(excluded, file.path(output, "excluded_genes.csv"))
    deg <- deg[!deg$gene_id %in% excluded$gene_id, , drop = FALSE]
    overrides$distance_rows <- overrides$distance_columns <- spec$params$distance
    overrides$group_mean_distance <- spec$params$distance
    overrides$clustering_method <- spec$params$linkage
    if (nzchar(spec$inputs$matrix)) deg <- deg[deg$gene_id %in% rownames(analysis$counts), , drop = FALSE]
    raw <- analysis$counts[deg$gene_id, , drop = FALSE]
    source_names <- analysis$samples$source_sample_id[match(colnames(raw), analysis$samples$sample_id)]
    colnames(raw) <- source_names
    deg$log2FC <- deg$log2FoldChange
    table <- cbind(deg, as.data.frame(raw, check.names = FALSE))
    expression_path <- file.path(directory, "inputs", "manual_expression.csv")
    engine$write_table(table, expression_path)
    if (nzchar(spec$inputs$matrix) && tb_use_processed(spec)) {
      overrides$normalization_method <- "none"
      overrides$min_total_count <- -Inf
    }
    overrides$expression_file <- expression_path
    overrides$manual_annotation_file <- spec$inputs$annotation
    overrides$padj_cutoff <- spec$params$padj
    overrides$log2fc_cutoff <- spec$params$log2fc
    overrides$top_n_genes <- as.integer(spec$params$heatmap_top)
    script <- "04.3_manual_pathway_heatmap.R"
  }
  engine$require_packages(c("ComplexHeatmap", "circlize", "svglite"))
  source <- file.path(dirname(root), "legacy", script)
  # 当前脚本身份写入结果，便于区分后续用户修改版本。
  engine$write_manifest(list(source = source, sha256 = digest::digest(file = source, algo = "sha256"),
                              overrides = overrides[!vapply(overrides, is.function, logical(1))]), file.path(output, "source_adapter.json"))
  tb_run_legacy(source, overrides, normalize_counts = spec$tool == "custom_heatmap")
}

tb_read_matrix <- function(path, parameters, min_rows = 2L, sample_ids = NULL) tb_with_input(path, {
  parsed <- tb_split_matrix_table(tb_read_preview(path, n = -1L, colClasses = "character"),
    sample_ids, min_rows = min_rows)
  matrix <- parsed$x
  if (parameters$matrix_transform == "log2") {
    if (parameters$log_pseudocount <= 0 || any(matrix < 0)) stop("log2 要求非负输入和正伪计数。")
    matrix <- log2(matrix + parameters$log_pseudocount)
  } else if (parameters$matrix_transform != "none") stop("通用矩阵只支持 none/log2。")
  attr(matrix, "genes") <- parsed$genes
  attr(matrix, "annotations") <- parsed$annotations
  matrix
})

tb_matrix_bundle <- function(spec, engine) {
  selected <- tb_selected_matrix(spec)
  groups <- if (isTRUE(spec$params$matrix_use_groups) && nzchar(spec$inputs$groups))
    tb_read_preview(spec$inputs$groups, n = -1L, colClasses = "character")
  matrix <- tb_read_matrix(spec$inputs$matrix, spec$params, min_rows = if (selected) 1L else 2L,
    sample_ids = if (!is.null(groups)) tb_matrix_group_ids(groups, spec$inputs$matrix))
  metadata <- data.frame(sample_id = colnames(matrix), condition = "Samples", batch = "not_applicable",
                         row.names = colnames(matrix))
  if (isTRUE(spec$params$matrix_use_groups) && nzchar(spec$inputs$groups)) {
    schema <- tb_infer_group_schema(groups, colnames(matrix), spec$params$sc_deg_group_by)
    id_column <- schema$id
    group_column <- schema$group
    if (is.na(group_column) && !is.na(id_column) && tb_normalize_column(id_column) == "cellid") {
      groups$Group <- "Cells"
      group_column <- "Group"
    }
    if (is.na(id_column) || is.na(group_column)) tb_fail("BW-I03", "分组表需含 Sample/Group 或 sample_id/condition。", spec$inputs$groups)
    groups[[id_column]] <- trimws(as.character(groups[[id_column]]))
    if (anyDuplicated(groups[[id_column]]) || !all(colnames(matrix) %in% groups[[id_column]])) tb_fail("BW-I04", "分组表必须唯一覆盖全部矩阵样本。",
      c(spec$inputs$groups, spec$inputs$matrix), "核对两张表的样本名称及分组表中的重复记录。")
    metadata$condition <- groups[[group_column]][match(colnames(matrix), groups[[id_column]])]
  }
  genes <- attr(matrix, "genes")
  if (selected && "deg" %in% tb_active_inputs(spec)) {
    raw <- tb_read_preview(spec$inputs$deg, n = -1)
    deg <- tb_resolve_gene_columns(raw, spec$params)
    idx <- match(rownames(matrix), deg$gene_id)
    if (spec$params$heatmap_input_mode == "prefiltered") {
      ids <- deg$gene_id
      if (!all(ids %in% rownames(matrix))) stop("筛选后 DEG 的部分基因在矩阵中不存在。")
    } else ids <- rownames(matrix)[!is.na(idx)]
    matched <- !is.na(idx) & !is.na(deg$gene_name[idx]) & nzchar(deg$gene_name[idx])
    genes$gene_name[matched] <- deg$gene_name[idx[matched]]
    matrix <- matrix[ids, , drop = FALSE]
    genes <- genes[ids, , drop = FALSE]
  }
  analysis <- list(vst = matrix, genes = genes, samples = metadata)
  selection <- list(use_batch_visualization = FALSE, pca_top_genes = nrow(matrix),
                      pca_scale = spec$params$pca_scale, heatmap_mode = "variable",
                      heatmap_top_n = min(nrow(matrix), spec$params$heatmap_top), row_zscore = spec$params$row_scale,
                      cluster_rows = spec$params$cluster_rows, cluster_columns = spec$params$cluster_columns,
                      distance = spec$params$distance, linkage = spec$params$linkage,
                      column_cluster_mode = spec$params$column_cluster_mode, sanitize_genes = FALSE)
  if (selected) {
    selection$heatmap_mode <- if (spec$params$heatmap_input_mode == "targets") "custom" else "all"
    selection$target_genes <- spec$inputs$targets
    selection$prefer_target_id <- TRUE
  }
  bundle <- engine$prepare_bundle(analysis, list(selection = selection),
                                   if (spec$tool == "matrix_pca") "pca" else "heatmap")
  if (spec$tool == "matrix_heatmap" || selected) {
    bundle$extras$matrix_units <- if (spec$params$row_scale) "row_zscore" else spec$params$matrix_transform
    if (!isTRUE(spec$params$matrix_use_groups)) bundle$extras$sample_annotation <- NULL
  }
  bundle
}

tb_prepare_circos <- function(spec, output, engine) {
  chromosomes <- tb_read_preview(spec$inputs$chromosomes, n = -1)
  if (!all(c("chr", "length") %in% names(chromosomes))) tb_fail("BW-I03", "染色体 CSV/TSV 需含表头 chr,length。", spec$inputs$chromosomes)
  if (anyDuplicated(chromosomes$chr) || any(!nzchar(chromosomes$chr)) ||
      any(!is.finite(chromosomes$length)) || any(chromosomes$length <= 0)) tb_fail("BW-I03", "染色体名称必须唯一，长度必须为正数。", spec$inputs$chromosomes)
  regions <- function(path, required) {
    if (!nzchar(path)) return(NULL)
    data <- tb_read_preview(path, n = -1)
    if (!all(required %in% names(data))) tb_fail("BW-I03", paste("区域文件缺少列：", paste(setdiff(required, names(data)), collapse = ", ")), path)
    data
  }
  features <- regions(spec$inputs$features, c("chr", "start", "end", "label"))
  links <- regions(spec$inputs$links, c("chr1", "start1", "end1", "chr2", "start2", "end2"))
  check_regions <- function(chr, start, end, path) {
    max_length <- chromosomes$length[match(chr, chromosomes$chr)]
    if (anyNA(max_length) || any(!is.finite(start)) || any(!is.finite(end)) ||
        any(start < 0 | end <= start | end > max_length)) tb_fail("BW-I04", "区域须匹配染色体，且满足 0 <= start < end <= length。", c(path, spec$inputs$chromosomes))
  }
  if (!is.null(features)) check_regions(features$chr, features$start, features$end, spec$inputs$features)
  if (!is.null(links)) {
    check_regions(links$chr1, links$start1, links$end1, spec$inputs$links)
    check_regions(links$chr2, links$start2, links$end2, spec$inputs$links)
  }
  engine$write_table(chromosomes, file.path(output, "plot_data.csv"))
  if (!is.null(features)) engine$write_table(features, file.path(output, "features.csv"))
  if (!is.null(links)) engine$write_table(links, file.path(output, "links.csv"))
  list(type = "circos", data = chromosomes, extras = list(features = features, links = links))
}

tb_network_matrices <- function(analysis, pathways, output, engine, dense_node_limit = 2000L) {
  nodes <- pathways$ppi$nodes
  edges <- pathways$ppi$edges
  if (!nrow(nodes)) return(invisible(NULL))
  ids <- nodes$gene_id
  if (!is.null(analysis$counts)) {
    count <- analysis$counts[ids, , drop = FALSE]
    engine$write_table(data.frame(gene_id = ids, count, check.names = FALSE), file.path(output, "ppi_node_counts.csv"))
  }
  # 大网络使用稀疏矩阵，避免选中大量孤立节点时构建两个 N² 稠密矩阵。
  if (length(ids) > dense_node_limit) {
    engine$require_packages("Matrix")
    from <- match(edges$from, ids)
    to <- match(edges$to, ids)
    weighted <- Matrix::sparseMatrix(i = c(from, to), j = c(to, from),
      x = rep(edges$score, 2), dims = c(length(ids), length(ids)), dimnames = list(ids, ids))
    saveRDS(list(weighted = weighted, binary = 1L * (weighted > 0)), file.path(output, "ppi_sparse_matrices.rds"))
    engine$write_manifest(list(format = "sparse", nodes = length(ids), dense_node_limit = dense_node_limit,
                                note = "完整非零元素见 ppi_edges.csv；未生成巨大稠密 CSV。"),
                           file.path(output, "ppi_matrix_note.json"))
    return(invisible(NULL))
  }
  weighted <- matrix(0, length(ids), length(ids), dimnames = list(ids, ids))
  for (i in seq_len(nrow(edges))) {
    weighted[edges$from[i], edges$to[i]] <- edges$score[i]
    weighted[edges$to[i], edges$from[i]] <- edges$score[i]
  }
  engine$write_table(data.frame(gene_id = ids, weighted, check.names = FALSE), file.path(output, "ppi_weighted_matrix.csv"))
  engine$write_table(data.frame(gene_id = ids, 1L * (weighted > 0), check.names = FALSE), file.path(output, "ppi_binary_matrix.csv"))
}

tb_bulk_qc_pca <- function(spec, cfg, engine, output) {
  samples <- tb_samples(spec$inputs$groups, spec$params, spec$inputs$counts)
  imported <- engine$import_dataset(cfg, samples)
  counts <- imported$counts
  library <- colSums(counts)
  detected <- colSums(counts > 0)
  low <- function(values) ave(values, samples$condition, FUN = function(x) {
    spread <- stats::mad(x)
    as.numeric(length(x) >= 3L & spread > 0 & x < stats::median(x) - 3 * spread)
  }) > 0
  qc <- data.frame(sample_id = samples$source_sample_id, group = samples$condition,
    library_size = library, detected_genes = detected,
    outlier_flag = library == 0 | low(library) | low(detected))
  if ("outlier_flag" %in% names(samples)) qc$source_outlier_flag <- samples$outlier_flag
  engine$write_table(qc, file.path(output, "sample_qc.csv"))
  engine$write_table(samples, file.path(output, "sample_mapping.csv"))
  if (length(library) < 2L || any(library == 0)) stop("PCA 需要至少两个非空文库；请查看样本质控表。")
  rownames(samples) <- samples$sample_id
  log_cpm <- log2(1 + sweep(counts, 2L, library, "/") * 1e6)
  cfg$selection$use_batch_visualization <- FALSE
  engine$prepare_bundle(list(vst = log_cpm, samples = samples), cfg, "pca")
}

tb_sc_deg <- function(spec, root, directory, engine) {
  p <- spec$params
  data <- tb_sc_matrix_input(spec$inputs$counts, spec$inputs$groups)
  counts <- as.matrix(data$x)
  if (any(counts < 0 | counts != floor(counts))) stop("单细胞差异分析需要非负整数计数。")
  meta <- data$meta
  groups <- tb_sc_group_values(meta, p$sc_deg_group_by, colnames(counts))
  levels <- c(p$control, p$treatment)
  if (length(unique(levels)) != 2L || !all(levels %in% groups)) stop("请选择有效的单细胞对照组与实验组。")
  keep <- groups %in% levels
  counts <- counts[, keep, drop = FALSE]
  groups <- groups[keep]
  meta <- meta[keep, , drop = FALSE]
  output <- file.path(directory, "outputs")
  if (p$sc_deg_method == "pseudobulk") {
    sample <- tb_sc_meta_column(meta, c("sample", "sample_id", "donor_id"), "生物样本 ID")
    if (is.null(sample) || anyNA(sample) || any(!nzchar(trimws(sample)))) stop("伪批量 DESeq2 需要每个细胞的生物样本 ID。")
    sample <- trimws(as.character(sample))
    replicate_groups <- unique(data.frame(sample = sample, condition = groups))
    if (anyDuplicated(replicate_groups$sample) || any(table(factor(replicate_groups$condition, levels)) < 2L))
      stop("伪批量 DESeq2 需要每组至少两个独立生物样本，每个样本只对应一个比较组。")
    pseudobulk <- t(rowsum(t(counts), sample, reorder = FALSE))
    idx <- match(colnames(pseudobulk), replicate_groups$sample)
    samples <- data.frame(sample_id = paste0("PB", seq_along(idx)), source_sample_id = colnames(pseudobulk),
      condition = replicate_groups$condition[idx])
    if ("batch" %in% names(meta)) {
      batches <- unique(data.frame(sample = sample, batch = meta$batch))
      if (isTRUE(p$use_batch) && (anyDuplicated(batches$sample) || anyNA(batches$batch) ||
          any(!nzchar(trimws(batches$batch))))) stop("批次建模需要每个生物样本对应一个有效批次。")
      if (!anyDuplicated(batches$sample) && !anyNA(batches$batch) && all(nzchar(trimws(batches$batch))))
        samples$batch <- batches$batch[match(samples$source_sample_id, batches$sample)]
    } else if (isTRUE(p$use_batch)) stop("批次建模需要细胞元数据中的 batch 列。")
    for (key in trimws(strsplit(p$covariates, ",", fixed = TRUE)[[1L]])) {
      if (!nzchar(key) || key %in% names(samples)) next
      if (!key %in% names(meta)) stop("细胞元数据缺少协变量：", key)
      covariate <- unique(data.frame(sample = sample, value = meta[[key]]))
      if (anyDuplicated(covariate$sample) || anyNA(covariate$value)) stop("每个生物样本需要唯一的协变量值：", key)
      samples[[key]] <- covariate$value[match(samples$source_sample_id, covariate$sample)]
    }
    spec$inputs$counts <- file.path(output, "sc_pseudobulk_counts.csv")
    spec$inputs$groups <- file.path(output, "sc_pseudobulk_samples.csv")
    gene_info <- if (is.null(data$genes)) data.frame(gene_id = rownames(pseudobulk)) else
      data$genes[rownames(pseudobulk), , drop = FALSE]
    gene_info <- gene_info[, unique(c("gene_id", names(gene_info))), drop = FALSE]
    engine$write_table(data.frame(gene_info, pseudobulk, check.names = FALSE), spec$inputs$counts)
    if (!p$sc_deg_group_by %in% c("auto", "condition", "sample_id", "source_sample_id"))
      samples[[p$sc_deg_group_by]] <- samples$condition
    engine$write_table(samples, spec$inputs$groups)
    dir.create(file.path(directory, "inputs"), showWarnings = FALSE)
    cfg <- tb_config(spec, root, directory, engine)
    analysis <- tb_model(cfg, engine, root, directory)
  } else {
    if (isTRUE(p$use_batch) || nzchar(trimws(p$covariates))) stop("细胞组 Wilcoxon 使用两组检验。批次建模和协变量适用于伪批量 DESeq2。")
    treated <- groups == p$treatment
    if (sum(treated) < 2L || sum(!treated) < 2L) stop("Wilcoxon 比较需要每组至少两个细胞。")
    library <- colSums(counts)
    if (any(library <= 0)) stop("请先过滤零计数细胞。")
    norm <- sweep(counts, 2L, library, "/") * 1e4
    expression <- log1p(norm)
    tested <- rowSums(counts >= p$min_count & counts > 0) >= p$min_samples
    if (!any(tested)) stop("当前计数下限与最少观测数未保留可比较的基因。")
    tests <- t(vapply(which(tested), function(i) {
      values <- expression[i, ]
      if (all(values == values[1L])) return(c(stat = 0, pvalue = 1))
      fit <- stats::wilcox.test(values[treated], values[!treated], exact = FALSE)
      direction <- sign(unname(fit$statistic) - sum(treated) * sum(!treated) / 2)
      c(stat = direction * stats::qnorm(max(fit$p.value / 2, .Machine$double.xmin), lower.tail = FALSE),
        pvalue = fit$p.value)
    }, numeric(2)))
    ids <- rownames(counts)[tested]
    deg <- data.frame(gene_id = ids, gene_name = if (is.null(data$genes)) ids else data$genes[ids, "gene_name"], baseMean = rowMeans(norm[tested, , drop = FALSE]),
      log2FoldChange = log2((rowMeans(norm[tested, treated, drop = FALSE]) + 1) /
        (rowMeans(norm[tested, !treated, drop = FALSE]) + 1)), tests,
      padj = stats::p.adjust(tests[, "pvalue"], "BH"))
    samples <- data.frame(sample_id = colnames(counts), source_sample_id = colnames(counts), condition = groups)
    extra <- setdiff(names(meta), names(samples))
    samples <- data.frame(samples, meta[extra], check.names = FALSE)
    engine$write_table(samples, file.path(output, "sample_mapping.csv"))
    cfg <- tb_config(spec, root, directory, engine, with_samples = FALSE)
    analysis <- list(deg = deg, counts = counts, vst = expression, genes = data$genes)
  }
  engine$write_table(data.frame(method = p$sc_deg_method, group_by = p$sc_deg_group_by,
    control = p$control, treatment = p$treatment, expression_transform =
      if (p$sc_deg_method == "pseudobulk") "DESeq2 VST" else "log1p(counts per 10000)"),
    file.path(output, "sc_deg_method.csv"))
  tb_selection_output(analysis, cfg, directory, engine, make_pie = TRUE, style = spec$style)
  engine$write_table(data.frame(gene_id = rownames(analysis$vst), analysis$vst, check.names = FALSE),
    file.path(output, "vst.csv"))
  cfg
}

tb_run_request <- function(spec, root, directory) {
  spec <- tb_normalize_spec(spec, root)
  tb_validate_inputs(spec, root)
  plan <- tb_group_plan(spec)
  if (!is.null(plan$pairs)) return(tb_run_comparisons(spec, plan, root, directory))
  if (!is.null(plan)) {
    spec$params$model_groups <- plan$groups
    spec$params$control <- plan$groups[1L]
    spec$params$treatment <- plan$groups[2L]
  } else if (spec$tool %in% c("pls", "oplsda")) {
    spec$params$model_groups <- character()
  }
  engine <- tb_engine(root)
  engine$require_packages(c("jsonlite", "digest"))
  output <- file.path(directory, "outputs")
  dir.create(output, showWarnings = FALSE)
  tb_status_write(directory, "running", 10, "读取参数与输入快照。")
  tb_write_reproduce(spec, file.path(directory, "reproduce.R"), root)
  bundle <- NULL
  cfg <- NULL
  map_failures <- 0L
  if (spec$tool %in% tb_extension_tools) {
    bundle <- switch(spec$tool,
      sc_annotate = tb_sc_annotate(spec, output),
      sc_lisi = tb_sc_lisi(spec, output),
      sc_feature_corr = tb_sc_feature_corr(spec, output),
      sc_tf_regulon =, sc_metabolism = tb_sc_activity(spec, output),
      sc_external_val = tb_sc_external_val(spec, output),
      survival = tb_survival(spec, output),
      metab_annotate = tb_metab_annotate(spec, root, output),
      metab_diff = tb_metab_diff(spec, engine, output),
      metab_kegg = tb_metab_kegg(spec, root, output),
      metab_pathway_map = tb_metab_pathway_map(spec, root, output))
    tb_extension_json(bundle$metrics, output, "metrics.json")
    bundle$type <- spec$tool
  } else if (spec$tool == "wgcna") {
    bundle <- tb_wgcna_bundle(spec, engine, output)
  } else if (spec$tool == "sc_cellcomm") {
    bundle <- tb_cellcomm_bundle(spec, engine, output)
  } else if (spec$tool %in% tb_sc_tools) {
    bundle <- tb_sc_bundle(spec, engine, output)
  } else if (spec$tool == "pca" && isTRUE(spec$params$bulk_qc_pca)) {
    cfg <- tb_config(spec, root, directory, engine)
    bundle <- tb_bulk_qc_pca(spec, cfg, engine, output)
  } else if (spec$tool == "deg" && isTRUE(spec$params$sc_workflow_deg)) {
    cfg <- tb_sc_deg(spec, root, directory, engine)
  } else if (spec$tool == "figure_layout") {
    bundle <- tb_prepare_figure(spec)
    if (!is.null(spec$bulk_review)) engine$write_manifest(spec$bulk_review, file.path(output, "bulk_review.json"))
  } else if (spec$tool %in% tb_general_tools) {
    bundle <- tb_with_input(spec$inputs$matrix, tb_prepare_general(spec))
  } else if (spec$tool == "immune") {
    bundle <- tb_immune_bundle(spec, engine, output, root)
  } else if (spec$tool == "circos") {
    bundle <- tb_prepare_circos(spec, output, engine)
  } else if (spec$tool %in% c("matrix_pca", "matrix_heatmap") || tb_selected_matrix(spec)) {
    bundle <- tb_matrix_bundle(spec, engine)
  } else if (spec$tool == "network" && spec$params$network_mode == "files") {
    bundle <- tb_with_input(c(spec$inputs$nodes, spec$inputs$edges), tb_import_network(spec, output), "BW-I04")
    tb_network_matrices(list(counts = NULL), list(ppi = list(nodes = bundle$data, edges = bundle$extras$edges)), output, engine)
  } else if (spec$tool == "custom_heatmap" && !nzchar(spec$inputs$matrix)) {
    bundle <- tb_legacy_heatmap(spec, NULL, NULL, root, directory, engine)
  } else {
    if (nzchar(spec$inputs$matrix)) {
      cfg <- tb_config(spec, root, directory, engine)
      analysis <- tb_processed_expression(spec, cfg, engine)
      engine$write_table(analysis$samples, file.path(output, "sample_mapping.csv"))
    } else if (nzchar(spec$inputs$deg)) {
      cfg <- tb_config(spec, root, directory, engine, with_samples = FALSE)
      deg <- tb_with_input(spec$inputs$deg, tb_prepare_deg(spec$inputs$deg, ranked = spec$tool == "gsea", mapping = spec$params, ora = spec$tool %in% c("go", "kegg")))
      analysis <- list(deg = deg, genes = deg[c("gene_id", "gene_name")])
    } else {
      cfg <- tb_config(spec, root, directory, engine)
      analysis <- tb_model(cfg, engine, root, directory)
    }
    if (spec$tool %in% tb_pathway_tools) {
      mapping <- unique(analysis$genes[c("gene_id", "gene_name")])
      mapping$status <- ifelse(mapping$gene_name == mapping$gene_id, "identifier_or_unresolved_name", "provided_name")
      engine$write_table(mapping, file.path(output, "input_gene_mapping.csv"))
    }
    tb_status_write(directory, "running", 65, "模型 / 差异数据已就绪，正在准备所选工具。")
    if (!spec$tool %in% c("go", "kegg") && !is.null(analysis$deg) && all(c("padj", "log2FoldChange") %in% names(analysis$deg)) &&
        spec$params$group_mode != "joint") tb_selection_output(analysis, cfg, directory, engine, make_pie = spec$tool == "deg", style = spec$style)
    if (spec$tool == "deg") {
      vst <- analysis$vst
      engine$write_table(data.frame(gene_id = rownames(vst), vst, check.names = FALSE), file.path(output, "vst.csv"))
    }
    if (spec$tool == "custom_heatmap") {
      cfg$selection$heatmap_mode <- "custom"
      cfg$selection$target_genes <- spec$inputs$targets
      bundle <- engine$prepare_heatmap(analysis, cfg$selection)
      if (!spec$params$row_scale) bundle$extras$matrix_units <- "Expression"
    } else if (spec$tool == "manual_heatmap" || (spec$tool == "heatmap" && spec$params$heatmap_kind == "annotated")) {
      bundle <- tb_annotated_heatmap(spec, cfg, analysis, root, directory, engine)
    } else if (spec$tool %in% c("pls", "oplsda")) {
      bundle <- engine$tb_multivariate_bundle(analysis, spec)
    } else if (spec$tool != "deg") {
      type <- switch(spec$tool, pca = "pca", volcano = "volcano", heatmap = "heatmap",
                       go = "enrichment", kegg = "enrichment", gsea = "gsea", gsva = "gsva", network = "network")
      pathways <- NULL
      if (spec$tool %in% c("go", "kegg", "gsea", "gsva", "network")) {
        if (spec$tool %in% tb_pathway_tools && spec$params$pathway_source != "custom") {
          cfg <- tryCatch(tb_public_pathways(cfg, spec, analysis$genes, root, directory, engine), error = function(e) {
            if (inherits(e, "bioworkbench_error")) {
              if (!length(e$files)) e$files <- spec$inputs$deg
              stop(e)
            }
            if (inherits(e, "bioworkbench_error")) stop(e)
            tb_fail("BW-D02", conditionMessage(e), spec$inputs$deg,
              hint = "请检查所选物种的注释包、公共注释缓存与连接。GMT 需另行核对物种及编号类型，不是身份冲突的通用修复。", parent = e)
          })
        }
        if (spec$tool == "network" && isTRUE(spec$params$ppi_reference) && !nzchar(spec$inputs$edges)) {
          cfg$pathways$ppi_edges <- tryCatch(tb_string_edges(analysis, cfg, spec, root, output, engine), error = function(e) {
            if (inherits(e, "bioworkbench_error")) stop(e)
            tb_fail("BW-D01", conditionMessage(e), hint = "请检查本机对应物种的 STRING 参考库，或上传互作 Edge 表。", parent = e)
          })
          cfg$pathways$ppi_score_scale <- "unit"
        }
        cfg$pathways$enabled <- switch(spec$tool, go = "ora", kegg = "ora", gsea = "gsea", gsva = "gsva", network = "ppi")
        pathways <- if (type == "network" && nzchar(spec$inputs$edges)) {
          tb_with_input(spec$inputs$edges, engine$analyze_pathways(analysis, cfg, output))
        } else engine$analyze_pathways(analysis, cfg, output)
        if (spec$tool %in% c("go", "kegg", "gsva"))
          pathways <- tb_mark_pathway_targets(pathways, spec, output, engine)
        engine$write_manifest(cfg$pathways, file.path(output, "annotation_source.json"))
        saveRDS(pathways, file.path(output, "pathways.rds"))
        tables_only <- type == "network" && isTRUE(spec$params$ppi_tables_only)
        if (type == "network" && !tables_only) tb_network_matrices(analysis, pathways, output, engine)
        table <- if (type == "enrichment") pathways$ora$results else if (type == "gsea") pathways$gsea$results else NULL
        empty <- (!is.null(table) && !nrow(table)) ||
          (type == "enrichment" && !any(is.finite(engine$tb_pathway_metric(table, cfg$pathways$ora_metric)) &
            engine$tb_pathway_metric(table, cfg$pathways$ora_metric) <= cfg$pathways$ora_padj)) ||
          (type == "gsva" && !nrow(pathways$gsva$results)) ||
          (type == "network" && !nrow(pathways$ppi$nodes))
        if (empty) {
          engine$write_manifest(list(status = "completed", note = "无符合当前条件的条目；已保存完整结果表。"), file.path(output, "result_note.json"))
        } else if (!tables_only) bundle <- engine$prepare_bundle(analysis, cfg, type, pathways)
      } else bundle <- engine$prepare_bundle(analysis, cfg, type)
    }
  }
  if (spec$tool %in% c("go", "kegg", "gsva")) {
    displayed <- tb_bundle_pathways(bundle)
    report <- pathways$target_report
    report$in_figure <- report$term_id %in% displayed
    engine$write_table(report, file.path(output, "target_pathway_matches.csv"))
  }
  if (spec$tool == "kegg" && spec$params$pathway_source == "kegg" &&
      !identical(spec$params$kegg_maps, "off")) {
    ids <- tb_bundle_pathways(bundle)
    if (identical(spec$params$kegg_maps, "significant")) {
      table <- pathways$ora$results
      values <- engine$tb_pathway_metric(table, cfg$pathways$ora_metric)
      ids <- table$ID[is.finite(values) & values <= cfg$pathways$ora_padj]
    }
    tb_status_write(directory, "running", 80, "正在下载对应通路的 KEGG 官网机制图。")
    maps <- tb_export_kegg_maps(ids, output, root, spec$params$species)
    map_failures <- sum(maps$status == "failed")
  }
  if (!is.null(bundle)) {
    if (bundle$type == "volcano") {
      targets <- tb_read_items(spec$params$target_text, spec$inputs$volcano_targets)
      bundle$data$target <- bundle$data$gene_id %in% targets | bundle$data$gene_name %in% targets
      matched <- targets %in% c(bundle$data$gene_id, bundle$data$gene_name)
      engine$write_table(data.frame(requested = targets, status = ifelse(matched, "matched", "unmatched")),
        file.path(output, "target_gene_match_report.csv"))
    }
    if (bundle$type == "network") bundle$extras$topology <- tb_prepare_ppi_topology(bundle, root)
    if (bundle$type == "heatmap" && nzchar(spec$inputs$matrix) && bundle$extras$matrix_units %in% "VST")
      bundle$extras$matrix_units <- "Expression"
    bundle$provenance <- list(tool = spec$tool, parameters = spec$params)
    saveRDS(bundle, file.path(directory, "render.rds"))
    tb_render_request(bundle, spec, root, directory, engine)
  }
  engine$write_manifest(list(tool = spec$tool, parameters = spec$params, style = spec$style,
                              input_sha256 = engine$file_fingerprint(unlist(spec$inputs[file.exists(unlist(spec$inputs))])),
                              R = as.character(getRversion()),
                              packages = engine$package_versions(c("DESeq2", "ggplot2", "ComplexHeatmap", "circlize"))),
                         file.path(output, "manifest.json"))
  if (!is.null(cfg)) dput(cfg, file = file.path(output, "config_resolved.txt"))
  writeLines(capture.output(utils::sessionInfo()), file.path(output, "sessionInfo.txt"))
  message("结果目录：", output)
  summary <- if (file.exists(file.path(output, "result_note.json"))) {
    "分析完成，当前条件无可绘图条目；完整结果表已保存。"
  } else if (spec$tool == "network" && isTRUE(spec$params$ppi_tables_only)) {
    "PPI 数据准备完成，节点表和边表已保存。"
  } else if (map_failures > 0L) {
    paste("富集结果已保存；", map_failures, "张 KEGG 机制图未下载，请查看下载清单及原因。")
  } else if (spec$tool == "deg") "差异分析完成，完整结果与筛选表已保存。" else {
    "所选工具已完成；结果表、参数与图形已保存。"
  }
  tb_name_outputs(output, spec$tool)
  tb_write_reproduce(spec, file.path(directory, "reproduce.R"), root)
  tb_status_write(directory, "completed", 100, summary)
  tb_save_result_copy(root, directory)
  invisible(output)
}

tb_sc_groups <- function(meta, fields) {
  columns <- unique(na.omit(vapply(fields, function(field) tb_match_column(names(meta), field), character(1))))
  if (!length(columns) && any(fields %in% tb_group_aliases)) columns <- na.omit(tb_infer_group_schema(meta)$group)
  for (field in columns) {
    value <- trimws(as.character(meta[[field]]))
    missing <- is.na(value) | !nzchar(value)
    if (!all(missing)) {
      value[missing] <- "Unassigned"
      return(list(field = field, value = value))
    }
  }
  list(field = "", value = rep("All", nrow(meta)))
}

tb_sc_qc_metrics <- function(x, meta, p, strata, symbols = NULL) {
  rqc <- if (exists("tb_rust_qc_matrix_counts", mode = "function")) tb_rust_qc_matrix_counts(x) else NULL
  if (!is.null(rqc) && nrow(rqc$samples) == ncol(x) && identical(rqc$samples$sample_id, colnames(x))) {
    meta$genes <- rqc$samples$genes_detected
    meta$umi <- rqc$samples$library_size
    meta$mt_pct <- rqc$samples$mt_pct
  } else {
    meta$genes <- colSums(x > 0)
    meta$umi <- colSums(x)
    mt <- grepl("^MT-", rownames(x), ignore.case = TRUE)
    meta$mt_pct <- 100 * colSums(x[mt, , drop = FALSE]) / pmax(meta$umi, .Machine$double.eps)
  }
  if (length(symbols) == nrow(x)) {
    mt <- grepl("^MT-", rownames(x), ignore.case = TRUE) | grepl("^MT-", symbols, ignore.case = TRUE)
    meta$mt_pct <- 100 * colSums(x[mt, , drop = FALSE]) / pmax(meta$umi, .Machine$double.eps)
  }
  meta$empty_droplet_flag <- meta$umi == 0
  meta$qc_outlier_flag <- meta$empty_droplet_flag | meta$genes < p$min_genes |
    meta$umi < p$min_umi | meta$mt_pct > p$max_mt_pct
  if (p$max_genes > 0) meta$qc_outlier_flag <- meta$qc_outlier_flag | meta$genes > p$max_genes
  if (p$sc_qc_method == "MAD") {
    outside <- function(z, lower = TRUE) {
      center <- stats::median(z)
      spread <- 3 * stats::mad(z)
      spread > 0 & (z > center + spread | (lower & z < center - spread))
    }
    for (i in split(seq_len(nrow(meta)), strata)) {
      if (length(i) < 3L) next
      meta$qc_outlier_flag[i] <- meta$qc_outlier_flag[i] |
        outside(log1p(meta$genes[i])) | outside(log1p(meta$umi[i])) | outside(meta$mt_pct[i], lower = FALSE)
    }
  }
  meta
}

tb_sc_log_normalize <- function(x) {
  log1p(sweep(x, 2, pmax(colSums(x), .Machine$double.eps), "/") * 1e4)
}

tb_sc_variable_genes <- function(x, limit = 2000L) {
  variance <- apply(x, 1L, stats::var)
  head(order(variance, decreasing = TRUE), min(limit, sum(variance > 0, na.rm = TRUE)))
}

# Estimate the proportion of artificial doublets among a cell's neighbors.
tb_sc_pann <- function(x) {
  n <- ncol(x)
  if (n < 3L) return(rep(NA_real_, n))
  n_simulated <- ceiling(n / 3)
  first <- sample.int(n, n_simulated, replace = TRUE)
  offset <- sample.int(n - 1L, n_simulated, replace = TRUE)
  second <- (first - 1L + offset) %% n + 1L
  features <- tb_sc_variable_genes(tb_sc_log_normalize(x), limit = 1000L)
  if (!length(features)) return(rep(NA_real_, n))
  selected <- x[features, , drop = FALSE]
  simulated <- selected[, first, drop = FALSE] + selected[, second, drop = FALSE]
  # Normalize retained features using the full real/simulated library size.
  library <- colSums(x)
  merged <- cbind(selected, simulated)
  scale <- 1e4 / c(library, library[first] + library[second])
  pcs <- stats::prcomp(t(log1p(sweep(merged, 2L, scale, "*"))), rank. = min(20L, length(features)))$x
  k <- min(30L, max(2L, floor(sqrt(n))))
  squared_norm <- rowSums(pcs^2)
  score <- numeric(n)
  block <- max(1L, min(512L, floor(8e5 / nrow(pcs))))
  for (start in seq.int(1L, n, by = block)) {
    index <- start:min(n, start + block - 1L)
    # Omit the query norm, a constant for all of its comparisons.
    distance <- sweep(-2 * tcrossprod(pcs[index, , drop = FALSE], pcs), 2L, squared_norm, "+")
    distance[cbind(seq_along(index), index)] <- Inf
    score[index] <- apply(distance, 1L, function(d) mean(head(order(d), k) > n))
  }
  score
}

tb_sc_qc_bundle <- function(tool, x, meta, p, write, engine, symbols = NULL) {
  cohorts <- tb_sc_groups(meta, c("cohort", "sample", "batch"))
  capture <- tb_sc_groups(meta, c("sample", "batch", "cohort"))
  cohort <- if (p$sc_cohort_mode == "multi") cohorts$value else rep("All", nrow(meta))
  if (tool == "sc_qc" && p$sc_cohort_mode == "multi" && !nzchar(cohorts$field))
    stop("多队列质控需要包含 cohort、sample 或 batch 的细胞元数据表。")
  strata <- if (tool == "sc_qc") cohort else capture$value
  qc <- tb_sc_qc_metrics(x, meta, p, strata, symbols)
  qc$qc_cohort <- strata
  if (tool == "sc_qc") {
    qc$retained <- TRUE
    summary <- do.call(rbind, lapply(split(seq_len(nrow(qc)), cohort), function(i) {
      data.frame(cohort = cohort[i[1L]], group_column = if (p$sc_cohort_mode == "multi") cohorts$field else "",
        cells = length(i), library_size = sum(qc$umi[i]), median_umi = stats::median(qc$umi[i]),
        median_detected_genes = stats::median(qc$genes[i]), median_mt_pct = stats::median(qc$mt_pct[i]),
        empty_droplet_pct = 100 * mean(qc$empty_droplet_flag[i]), low_quality_pct = 100 * mean(qc$qc_outlier_flag[i]))
    }))
    write(qc, "sc_qc_statistics")
    write(summary, "sc_cohort_summary")
    batches <- tb_sc_groups(meta, c("batch", "sample", "cohort"))
    distribution <- as.data.frame(table(cohort = cohort, batch = batches$value), responseName = "cells")
    return(list(type = tool, data = qc, extras = list(distribution = distribution)))
  }
  qc$doublet_score <- NA_real_
  qc$doublet_flag <- FALSE
  eligible <- which(!qc$qc_outlier_flag)
  if (length(eligible) < 3L) stop("低质量细胞过滤后不足三个细胞，请调整质控阈值。")
  if (p$sc_doublet_method == "pANN_kNN") {
    for (i in split(eligible, capture$value[eligible])) {
      score <- tb_sc_pann(x[, i, drop = FALSE])
      qc$doublet_score[i] <- score
      candidates <- which(is.finite(score) & score > 0)
      ranked <- candidates[order(-score[candidates], -qc$umi[i[candidates]], qc$cell_id[i[candidates]])]
      qc$doublet_flag[i[head(ranked, round(length(i) * p$sc_doublet_rate))]] <- TRUE
    }
  } else if (p$sc_doublet_method == "scDblFinder" && p$sc_doublet_rate > 0) {
    engine$require_packages(c("scDblFinder", "SingleCellExperiment"))
    sce <- SingleCellExperiment::SingleCellExperiment(assays = list(counts = x[, eligible, drop = FALSE]))
    fitted <- scDblFinder::scDblFinder(sce, samples = factor(capture$value[eligible]),
      dbr = p$sc_doublet_rate, verbose = FALSE)
    qc$doublet_score[eligible] <- fitted$scDblFinder.score
    qc$doublet_flag[eligible] <- fitted$scDblFinder.class == "doublet"
  }
  qc$retained <- !(qc$qc_outlier_flag | qc$doublet_flag)
  if (sum(qc$retained) < 3L) stop("双细胞过滤后不足三个细胞，请调整预期双细胞比例。")
  qc$filter_status <- ifelse(qc$qc_outlier_flag, "low_quality", ifelse(qc$doublet_flag, "doublet", "retained"))
  summarize <- function(i, stratum) data.frame(cohort = stratum, original_cells = length(i),
    low_quality_removed = sum(qc$qc_outlier_flag[i]), doublets_removed = sum(qc$doublet_flag[i]),
    retained_cells = sum(qc$retained[i]), retained_pct = 100 * mean(qc$retained[i]))
  summary <- summarize(seq_len(nrow(qc)), "All")
  if (nzchar(capture$field)) {
    for (stratum in unique(capture$value)) summary <- rbind(summary, summarize(which(capture$value == stratum), stratum))
  }
  write(qc, "sc_filter_statistics")
  write(summary, "sc_filter_summary")
  list(type = tool, data = qc)
}

tb_sc_normalize <- function(x, p, engine) {
  switch(p$sc_norm_method,
    LogNormalize = tb_sc_log_normalize(x),
    edgeR_TMM = {
      engine$require_packages("edgeR")
      edgeR::cpm(edgeR::calcNormFactors(edgeR::DGEList(x)), log = TRUE, prior.count = 1)
    },
    SCTransform = {
      engine$require_packages("Seurat")
      obj <- Seurat::SCTransform(Seurat::CreateSeuratObject(x, min.cells = 0, min.features = 0), verbose = FALSE)
      as.matrix(Seurat::GetAssayData(obj, assay = "SCT", layer = "data"))
    })
}

tb_sc_embedding <- function(expression, meta, p, engine, sublevel = FALSE) {
  if (nrow(meta) < 3L) stop("降维和聚类至少需要三个细胞。")
  features <- tb_sc_variable_genes(expression)
  if (length(features) < 2L) stop("降维至少需要两个有变异的基因。")
  pcs <- stats::prcomp(t(expression[features, , drop = FALSE]),
    rank. = min(p$sc_n_pcs, length(features), nrow(meta) - 1L))$x
  initial_pcs <- pcs
  if (p$sc_batch_method == "Harmony" && length(unique(meta$batch)) > 1L) {
    engine$require_packages("harmony")
    pcs <- harmony::HarmonyMatrix(pcs, meta, "batch", do_pca = FALSE)
  }
  k <- min(p$sc_n_neighbors, nrow(pcs) - 1L)
  if (sublevel) k <- min(k, max(2L, floor(sqrt(nrow(pcs)))))
  nn <- uwot::umap(pcs, n_neighbors = k, ret_nn = TRUE, n_threads = 1, init = if (nrow(pcs) < 5) "random" else "spectral", verbose = FALSE)
  idx <- nn$nn[[1]]$idx
  edges <- cbind(rep(seq_len(nrow(idx)), each = ncol(idx)), as.vector(t(idx)))
  graph <- igraph::simplify(igraph::graph_from_edgelist(edges, directed = FALSE))
  communities <- switch(p$sc_cluster_method,
    Louvain = igraph::cluster_louvain(graph, resolution = p$sc_resolution),
    Leiden = igraph::cluster_leiden(graph, objective_function = "modularity", resolution = p$sc_resolution),
    Walktrap = igraph::cluster_walktrap(graph))
  xy <- switch(p$sc_dimred_method, UMAP = nn$embedding, PCA = pcs[, 1:2, drop = FALSE], tSNE = {
    engine$require_packages("Rtsne")
    if (nrow(meta) < 5L) stop("tSNE 至少需要五个细胞，请选择更大的父群或使用 UMAP。")
    Rtsne::Rtsne(pcs, perplexity = min(30, floor((nrow(pcs) - 2L) / 3L)), check_duplicates = FALSE)$Y
  })
  list(pcs = pcs, initial_pcs = initial_pcs, graph = graph, cluster = as.character(igraph::membership(communities)), xy = xy, features = features)
}

tb_sc_level_tables <- function(level, d, x, expression, features, write) {
  umi <- colSums(x)
  detected <- colSums(x > 0)
  counts <- expand.grid(group = levels(d$split_group), cluster = unique(d$cluster), stringsAsFactors = FALSE)
  counts$Count <- counts$total_umi <- numeric(nrow(counts))
  counts$mean_detected_genes <- rep(NA_real_, nrow(counts))
  for (row in seq_len(nrow(counts))) {
    index <- d$split_group == counts$group[row] & d$cluster == counts$cluster[row]
    counts$Count[row] <- sum(index)
    counts$total_umi[row] <- sum(umi[index])
    if (any(index)) counts$mean_detected_genes[row] <- mean(detected[index])
  }
  group_total <- ave(counts$Count, counts$group, FUN = sum)
  counts$group_percent <- ifelse(group_total > 0, 100 * counts$Count / group_total, NA_real_)
  write(cbind(level = level, counts[c("group", "cluster", "Count", "group_percent", "total_umi", "mean_detected_genes")]),
    paste0("sc_umap_", level, "_counts"))
  genes <- rownames(expression)[head(features, 20L)]
  matrix_preview <- do.call(rbind, lapply(unique(d$cluster), function(cluster) {
    index <- d$cluster == cluster
    data.frame(level = level, gene_id = genes, cluster = cluster,
      raw_count = rowSums(x[genes, index, drop = FALSE]),
      mean_normalized_expression = rowMeans(expression[genes, index, drop = FALSE]))
  }))
  write(matrix_preview, paste0("sc_umap_", level, "_matrix_preview"))
}

# Single-cell counts use genes as rows and unique cell IDs as columns.
tb_sc_bundle <- function(spec, engine, output) {
  p <- spec$params
  engine$require_packages("ggplot2")
  data <- tb_sc_matrix_input(spec$inputs$matrix, spec$inputs$groups, 3L)
  x <- as.matrix(data$x)
  if (any(x < 0)) stop("单细胞质控和降维需要非负计数。")
  meta <- data$meta
  write <- function(data, name) engine$write_table(data, file.path(output, paste0(name, ".csv")))
  matrix_table <- function(x) {
    annotations <- data$annotations
    if (is.null(annotations) || ncol(annotations) == 1L)
      annotations <- data.frame(gene_id = rownames(x))
    else {
      annotations <- annotations[rownames(x), , drop = FALSE]
      id <- tb_match_column(names(annotations), c("gene_id", "ensembl_id"))
      if (!is.na(id)) names(annotations)[names(annotations) == id] <- "gene_id"
      else annotations$gene_id <- rownames(x)
      annotations <- annotations[, unique(c("gene_id", names(annotations))), drop = FALSE]
    }
    data.frame(annotations, x, check.names = FALSE)
  }
  write_counts <- function(x) write(matrix_table(x), "sc_counts")
  set.seed(10429)
  if (spec$tool %in% c("sc_qc", "sc_filter")) {
    bundle <- tb_sc_qc_bundle(spec$tool, x, meta, p, write, engine, data$genes$gene_name)
    keep <- bundle$data$retained
    write_counts(x[, keep, drop = FALSE])
    write(meta[keep, , drop = FALSE], "sc_cells")
    return(bundle)
  }
  engine$require_packages(c("Matrix", "uwot", "igraph"))
  if (any(colSums(x) == 0)) stop("存在零计数细胞，请先运行异常细胞剔除。")
  norm <- tb_sc_normalize(x, p, engine)
  corrected <- norm
  if (p$sc_batch_method != "none") {
    if (!"batch" %in% names(meta) || anyNA(meta$batch) || any(!nzchar(trimws(meta$batch))))
      stop("批次校正需要填写完整的 batch 列。")
    if (p$sc_batch_method == "limma" && length(unique(meta$batch)) > 1L) {
      engine$require_packages("limma")
      groups <- tb_sc_groups(meta, if (p$sc_deg_group_by %in% c("", "auto")) c("group", "condition") else p$sc_deg_group_by)
      design <- if (length(unique(groups$value)) > 1L) stats::model.matrix(~ factor(groups$value)) else NULL
      corrected <- limma::removeBatchEffect(norm, batch = factor(meta$batch), design = design)
    }
  }
  global <- tb_sc_embedding(corrected, meta, p, engine)
  pcs <- global$pcs
  graph <- global$graph
  xy <- global$xy
  if ("cluster" %in% names(meta)) meta$parent_cluster <- meta$cluster
  if (spec$tool != "sc_trajectory" || !"cluster" %in% names(meta)) meta$cluster <- global$cluster
  if (spec$tool == "sc_trajectory" && all(c("X", "Y") %in% names(meta))) {
    xy <- cbind(tb_numeric(meta$X), tb_numeric(meta$Y))
    if (any(!is.finite(xy))) stop("细胞元数据中的 X、Y 降维坐标须为有限数值。")
  }
  meta$X <- xy[,1]; meta$Y <- xy[,2]
  write_counts(x)
  extras <- list()
  if (spec$tool == "sc_umap") {
    write(data.frame(cell_id = meta$cell_id, pcs, check.names = FALSE), "sc_pca_after")
    if (p$sc_batch_method != "none" && length(unique(meta$batch)) > 1L) {
      before <- if (p$sc_batch_method == "Harmony") global$initial_pcs else
        stats::prcomp(t(norm[global$features, , drop = FALSE]), rank. = ncol(pcs))$x
      write(data.frame(cell_id = meta$cell_id, before, check.names = FALSE), "sc_pca_before")
    }
    write(matrix_table(norm), "sc_expression")
    if (p$sc_batch_method == "limma" && length(unique(meta$batch)) > 1L)
      write(matrix_table(corrected), "sc_batch_corrected_expression")
    grouping <- tb_sc_groups(meta, if (p$sc_deg_group_by %in% c("", "auto")) c("group", "condition", "cohort") else p$sc_deg_group_by)
    group_names <- unique(grouping$value)
    stems <- substr(gsub("[^\\p{L}\\p{N}_-]+", "_", group_names, perl = TRUE), 1L, 64L)
    unique_stems <- make.unique(tolower(stems), sep = "_")
    stems <- paste0(stems, substring(unique_stems, nchar(stems) + 1L))
    extras$groups <- data.frame(group = group_names, file_suffix = stems, group_column = grouping$field)
    extras$method <- p$sc_dimred_method
    write(extras$groups, "sc_umap_groups")
    index <- seq_len(nrow(meta))
    fit <- global
    parent <- rep("", length(index))
    for (k in seq_len(p$sc_umap_levels)) {
      level <- paste0("L", k)
      if (k > 1L) {
        selected <- trimws(p[[paste0("sc_level", k, "_cluster")]])
        if (!nzchar(selected)) selected <- names(sort(table(fit$cluster), decreasing = TRUE))[1L]
        cells <- which(fit$cluster == selected)
        if (length(cells) < 3L) stop(level, " 父群 ", selected, " 至少需要三个细胞。")
        index <- index[cells]
        parent <- rep(selected, length(index))
        fit <- tb_sc_embedding(corrected[, index, drop = FALSE], meta[index, , drop = FALSE], p, engine, sublevel = TRUE)
      }
      d <- meta[index, , drop = FALSE]
      d$parent_cluster <- if (k == 1L && "parent_cluster" %in% names(d)) d$parent_cluster else parent
      d$cluster <- fit$cluster
      d$split_group <- factor(grouping$value[index], levels = group_names)
      d$X <- fit$xy[, 1L]
      d$Y <- fit$xy[, 2L]
      extras$levels[[level]] <- d
      write(d, paste0("sc_umap_", level, "_cells"))
      tb_sc_level_tables(level, d, x[, index, drop = FALSE], norm[, index, drop = FALSE], fit$features, write)
      meta[[paste0("cluster_", level)]] <- NA_character_
      meta[[paste0("cluster_", level)]][index] <- fit$cluster
    }
  }
  if (spec$tool == "sc_trajectory") {
    cl <- as.character(meta$cluster)
    root <- if (nzchar(p$sc_root_cluster)) p$sc_root_cluster else sort(unique(cl))[1]
    if (length(unique(cl)) < 2) stop("拟时序需要至少两个细胞群。")
    if (!root %in% cl) stop("起始群不存在。")
    centers <- rowsum(pcs, cl) / as.vector(table(cl)[rownames(rowsum(pcs,cl))])
    plot_centers <- aggregate(cbind(X,Y) ~ cluster, meta, mean)
    g <- igraph::graph_from_adjacency_matrix(as.matrix(dist(centers)), mode = "undirected", weighted = TRUE)
    tree <- igraph::mst(g)
    links <- igraph::as_edgelist(tree)
    extras$links <- data.frame(X = plot_centers$X[match(links[,1], plot_centers$cluster)],
      Y = plot_centers$Y[match(links[,1], plot_centers$cluster)], Xend = plot_centers$X[match(links[,2], plot_centers$cluster)],
      Yend = plot_centers$Y[match(links[,2], plot_centers$cluster)])
    pt <- switch(p$sc_trajectory_method,
      MST_Diffusion = {
        d <- igraph::distances(tree, v = root, weights = igraph::E(tree)$weight)[1,]
        # Diffusion accessibility from root cells on the cell-neighbor graph.
        adjacency <- igraph::as_adjacency_matrix(graph, sparse = TRUE)
        transition <- adjacency %*% Matrix::Diagonal(x = 1 / pmax(Matrix::colSums(adjacency), 1))
        seed <- as.numeric(cl == root) / sum(cl == root)
        mass <- seed
        for (iteration in seq_len(50)) mass <- .15 * seed + .85 * as.vector(transition %*% mass)
        diffusion <- -log(pmax(mass, .Machine$double.eps))
        scale01 <- function(z) (z-min(z))/max(diff(range(z)), .Machine$double.eps)
        value <- scale01(unname(d[cl])) + scale01(diffusion)
        value[cl == root] <- 0
        value
      },
      Slingshot = {
        engine$require_packages("slingshot")
        fit <- slingshot::slingshot(xy, clusterLabels = cl, start.clus = root)
        curves <- slingshot::slingCurves(fit)
        extras$links <- do.call(rbind, lapply(curves, function(curve) {
          z <- curve$s[curve$ord, , drop = FALSE]
          data.frame(X = head(z[,1], -1), Y = head(z[,2], -1), Xend = tail(z[,1], -1), Yend = tail(z[,2], -1))
        }))
        slingshot::slingPseudotime(fit)[,1]
      },
      Monocle3 = {
        engine$require_packages("monocle3")
        cds <- monocle3::new_cell_data_set(x, cell_metadata = data.frame(meta, row.names = meta$cell_id),
          gene_metadata = data.frame(gene_short_name = rownames(x), row.names = rownames(x)))
        cds <- monocle3::preprocess_cds(cds, num_dim = ncol(pcs))
        cds <- monocle3::reduce_dimension(cds)
        cds <- monocle3::cluster_cells(cds)
        cds <- monocle3::learn_graph(cds)
        cds <- monocle3::order_cells(cds, root_cells = meta$cell_id[cl == root])
        embedding <- SingleCellExperiment::reducedDim(cds, "UMAP")
        meta$X <- embedding[,1]; meta$Y <- embedding[,2]
        principal <- monocle3::principal_graph(cds)[["UMAP"]]
        coordinates <- t(monocle3::principal_graph_aux(cds)[["UMAP"]]$dp_mst)
        links <- igraph::as_edgelist(principal)
        extras$links <- data.frame(X = coordinates[links[,1],1], Y = coordinates[links[,1],2],
          Xend = coordinates[links[,2],1], Yend = coordinates[links[,2],2])
        monocle3::pseudotime(cds)[meta$cell_id]
      })
    pt[!is.finite(pt)] <- NA
    meta$pseudotime <- (pt-min(pt,na.rm=TRUE))/max(diff(range(pt,na.rm=TRUE)), .Machine$double.eps)
    write(data.frame(gene = rownames(norm), spearman = apply(norm, 1, function(z)
      suppressWarnings(cor(z, meta$pseudotime, method = "spearman", use = "complete.obs")))), "sc_gene_trends")
  }
  write(meta, "sc_cells")
  list(type = spec$tool, data = meta, extras = extras)
}
