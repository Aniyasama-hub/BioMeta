tb_sc_advanced_tools <- c("sc_lisi", "sc_feature_corr", "sc_tf_regulon", "sc_metabolism", "sc_external_val")

tb_sc_advanced_defaults <- function() list(target_genes = "", sc_lisi_k = 30L, sc_asw_max = 3000L,
  sc_score_input = "counts", sc_min_cells = 1L, sc_min_overlap = 3L, sc_top = 12L,
  sc_score_method = "rank_auc", sc_roc_direction = "higher")

tb_sc_advanced_parameters <- function(tool) switch(tool,
  sc_lisi = c("sc_lisi_k", "sc_asw_max", "sc_n_pcs"),
  sc_feature_corr = c("target_genes", "sc_score_input", "sc_min_cells", "sc_top"),
  sc_tf_regulon = c("sc_score_input", "sc_min_cells", "sc_min_overlap", "control", "treatment", "sc_top"),
  sc_metabolism = c("reference_offline", "sc_score_method", "sc_min_cells", "sc_min_overlap", "control", "treatment", "sc_top"),
  sc_external_val = c("target_genes", "sc_score_method", "sc_min_overlap", "control", "treatment", "sc_roc_direction", "sc_top"))

tb_sc_validate_parameters <- function(spec) {
  p <- spec$params
  minima <- c(sc_lisi_k = 2L, sc_asw_max = 3L, sc_n_pcs = 2L, sc_min_cells = 1L,
    sc_min_overlap = 1L, sc_top = 1L)
  for (key in intersect(names(minima), tb_sc_advanced_parameters(spec$tool))) {
    value <- p[[key]]
    if (length(value) != 1L || !is.numeric(value) || !is.finite(value) || value != floor(value) || value < minima[[key]])
      stop("无效的单细胞参数：", key)
  }
  if (!p$sc_score_input %in% c("counts", "normalized") || !p$sc_score_method %in% c("rank_auc", "ssgsea") ||
      !p$sc_roc_direction %in% c("higher", "lower")) stop("请选择有效的输入尺度、评分方法和 ROC 方向。")
}

tb_sc_is_rds <- function(path) grepl("[.]rds$", path, ignore.case = TRUE)

tb_sc_matrix_input <- function(path, groups = "", minimum = 2L) tb_with_input(path, {
  embedded <- NULL
  parsed <- list(annotations = NULL, genes = NULL)
  if (tb_sc_is_rds(path)) {
    x <- readRDS(path)
    if (inherits(x, "Seurat")) {
      if (!requireNamespace("SeuratObject", quietly = TRUE)) stop("读取 Seurat RDS 需要 SeuratObject。")
      embedded <- x[[]]
      if (!"cluster" %in% names(embedded) && "seurat_clusters" %in% names(embedded))
        embedded$cluster <- embedded$seurat_clusters
      assay <- if ("RNA" %in% names(x@assays)) "RNA" else SeuratObject::DefaultAssay(x)
      if (inherits(x[[assay]], "Assay5")) {
        layers <- SeuratObject::Layers(x[[assay]], search = "^counts($|[.])")
        if (!length(layers)) stop("Seurat 对象缺少 counts 层。")
        if (length(layers) > 1L)
          x <- SeuratObject::JoinLayers(x, assay = assay, layers = "counts", new = "counts")
        x <- SeuratObject::LayerData(x, assay = assay, layer = if (length(layers) > 1L) "counts" else layers[1L])
      } else if (utils::packageVersion("SeuratObject") >= "5.0.0") {
        x <- SeuratObject::GetAssayData(x, assay = assay, layer = "counts")
      } else x <- SeuratObject::GetAssayData(x, assay = assay, slot = "counts")
    }
    if (!is.matrix(x) && !inherits(x, "dgCMatrix")) stop("RDS 须包含 matrix、dgCMatrix 或 Seurat 对象。")
  } else {
    table <- tb_read_preview(path, n = -1L, colClasses = "character")
    ids <- if (nzchar(groups)) tb_matrix_group_ids(tb_read_preview(groups, n = -1L, colClasses = "character"), path)
    parsed <- tb_split_matrix_table(table, ids, min_numeric = minimum)
    x <- parsed$x
  }
  values <- if (inherits(x, "dgCMatrix")) x@x else x
  ids <- dimnames(x)
  if (!nrow(x) || ncol(x) < minimum || !is.numeric(values) || any(!is.finite(values)) ||
      length(ids) != 2L || any(vapply(ids, function(id) is.null(id) || anyNA(id) ||
        any(!nzchar(trimws(id))) || anyDuplicated(id) > 0L, logical(1L))))
    stop("矩阵须含唯一且非空的基因和细胞 ID、有限数值及至少 ", minimum, " 列。")
  list(x = x, meta = tb_sc_aligned_meta(colnames(x), groups, embedded),
    annotations = parsed$annotations, genes = parsed$genes)
})

tb_sc_aligned_meta <- function(ids, path, embedded = NULL) {
  if (!nzchar(path)) {
    meta <- if (is.null(embedded)) data.frame(row.names = ids) else embedded[ids, , drop = FALSE]
  } else {
    meta <- tb_read_preview(path, n = -1L, colClasses = "character")
    key <- tb_infer_group_schema(meta, ids)$id
    if (is.na(key) || !all(ids %in% trimws(meta[[key]])))
      stop("分组与注释表格需要唯一 ID，并覆盖矩阵或降维坐标中的所有对象。")
    meta <- meta[match(ids, trimws(meta[[key]])), , drop = FALSE]
  }
  # Keep the canonical ID first for existing downstream readers.
  meta$cell_id <- NULL
  data.frame(cell_id = ids, meta, row.names = NULL, check.names = FALSE)
}

tb_sc_meta_column <- function(meta, candidates, label, optional = FALSE) {
  key <- tb_match_column(names(meta), candidates)
  if (is.na(key) && any(candidates %in% c("donor_id", "sample_id", "sample")))
    key <- tb_match_column(names(meta), c("patient_id", "subject_id", "sample_title", "sample_name", "source_sample_id"))
  if (is.na(key) && any(candidates %in% c("condition", "group", "Group")))
    key <- tb_infer_group_schema(meta)$group
  if (is.na(key)) {
    if (optional) return(rep("All", nrow(meta)))
    stop("分组与注释表格缺少 ", label, " 列。可用列名为 ", paste(candidates, collapse = ", "), "。")
  }
  values <- trimws(as.character(meta[[key]]))
  if (anyNA(values) || any(!nzchar(values))) stop("请补齐分组与注释表格的 ", key, " 列。")
  values
}

tb_sc_log_input <- function(x, p) {
  if (p$sc_score_input == "normalized") return(x)
  sums <- Matrix::colSums(x)
  if (any(x < 0) || any(sums == 0)) stop("原始计数必须非负，且每列总计数须大于 0。")
  if (inherits(x, "dgCMatrix")) {
    x@x <- log1p(x@x * rep(1e4 / sums, diff(x@p)))
    return(x)
  }
  log1p(sweep(x, 2L, sums / 1e4, "/"))
}

tb_sc_target_table <- function(spec) {
  path <- spec$inputs$targets
  if (!nzchar(path)) {
    genes <- unlist(strsplit(as.character(unlist(spec$params$target_genes)), "[,;[:space:]]+"))
    return(data.frame(gene = unique(genes[nzchar(genes)])))
  }
  tab <- tb_read_preview(path, n = -1L, colClasses = "character")
  names(tab) <- tolower(names(tab))
  key <- intersect(c("gene", "genekey", "gene_id", "symbol", "gene_symbol"), names(tab))[1L]
  if (is.na(key)) {
    if (ncol(tab) != 1L) stop("目标表需要 gene 或 GeneKey 列。")
    key <- names(tab)[1L]
  }
  if ("use" %in% names(tab)) tab <- tab[!tolower(trimws(tab$use)) %in% c("false", "0", "no"), , drop = FALSE]
  tab$gene <- trimws(tab[[key]])
  unique(tab[!is.na(tab$gene) & nzchar(tab$gene), , drop = FALSE])
}

tb_sc_gene_index <- function(genes, ids, symbols = NULL) {
  index <- match(genes, ids)
  folded <- toupper(ids)
  ambiguous <- folded[duplicated(folded)]
  lookup <- match(toupper(genes), folded)
  lookup[toupper(genes) %in% ambiguous] <- NA_integer_
  index[is.na(index)] <- lookup[is.na(index)]
  if (length(symbols) == length(ids)) {
    symbols <- toupper(trimws(symbols))
    ambiguous <- symbols[duplicated(symbols) | duplicated(symbols, fromLast = TRUE)]
    lookup <- match(toupper(genes), symbols)
    lookup[is.na(genes) | !nzchar(genes) | toupper(genes) %in% ambiguous] <- NA_integer_
    index[is.na(index)] <- lookup[is.na(index)]
  }
  index
}

tb_sc_donor_scores <- function(scores, meta, minimum, stratify = TRUE, require_group = TRUE, group_by = "auto") {
  donor <- tb_sc_meta_column(meta, c("donor_id", "sample_id", "sample"), "供体 ID")
  group <- if (require_group) tb_sc_group_values(meta, group_by) else rep("All", length(donor))
  subtype <- if (stratify) tb_sc_meta_column(meta, c("cell_type", "lineage", "cluster"), "细胞群", TRUE) else rep("All", length(donor))
  if (anyDuplicated(unique(data.frame(donor, group))$donor))
    stop("每位供体只能对应一个分组。当前模型适用于独立供体设计。")
  # Use integer keys so dots in user identifiers cannot merge pairs.
  unit <- (match(donor, unique(donor)) - 1L) * length(unique(subtype)) + match(subtype, unique(subtype))
  units <- Filter(function(i) length(i) >= minimum, split(seq_along(unit), unit))
  if (!length(units)) stop("没有供体细胞群达到最低细胞数量。")
  first <- vapply(units, "[", 0L, 1L)
  info <- data.frame(unit_id = paste0("unit_", seq_along(units)), donor_id = donor[first],
    condition = group[first], cell_type = subtype[first], n_cells = as.integer(lengths(units)))
  values <- do.call(cbind, lapply(units, function(i) Matrix::rowMeans(scores[, i, drop = FALSE])))
  dimnames(values) <- list(rownames(scores), info$unit_id)
  list(scores = values, info = info)
}

tb_sc_contrast <- function(group, p) {
  groups <- sort(unique(group))
  if ((!nzchar(p$control) || !nzchar(p$treatment)) && length(groups) != 2L)
    stop("存在多个分组时，请指定对照组和实验组。")
  chosen <- c(if (nzchar(p$control)) p$control else setdiff(groups, p$treatment)[1L],
    if (nzchar(p$treatment)) p$treatment else setdiff(groups, p$control)[if (nzchar(p$control)) 1L else 2L])
  if (anyNA(chosen) || anyDuplicated(chosen) || !all(chosen %in% groups))
    stop("对照组和实验组须为两个不同的实际分组。")
  chosen
}

tb_sc_differential <- function(scores, info, contrast, allow_empty = FALSE) {
  tables <- lapply(split(seq_len(nrow(info)), info$cell_type), function(i) {
    group <- factor(info$condition[i], levels = contrast)
    i <- i[!is.na(group)]
    group <- group[!is.na(group)]
    n <- table(group)
    if (any(n < 2L)) return(NULL)
    design <- stats::model.matrix(~ group)
    fit <- limma::eBayes(limma::lmFit(scores[, i, drop = FALSE], design))
    data.frame(feature = rownames(scores), cell_type = info$cell_type[i[1L]],
      difference = unname(fit$coefficients[, 2L]), p_value = unname(fit$p.value[, 2L]),
      control = contrast[1L], treatment = contrast[2L], n_control = unname(n[1L]), n_treatment = unname(n[2L]))
  })
  skipped <- names(tables)[vapply(tables, is.null, logical(1L))]
  table <- do.call(rbind, tables)
  if (is.null(table)) {
    if (!allow_empty) stop("每组至少需要两位独立受试者。")
    table <- data.frame(feature = character(), cell_type = character(), difference = numeric(),
      p_value = numeric(), control = character(), treatment = character(), n_control = integer(), n_treatment = integer())
  }
  table$fdr <- stats::p.adjust(table$p_value, "BH")
  list(table = table[order(table$fdr, -abs(table$difference)), ], skipped = skipped)
}

tb_sc_lisi <- function(spec, output) {
  p <- spec$params
  input <- spec$inputs
  read_embedding <- function(path) {
    tab <- tb_read_preview(path, n = -1L, colClasses = "character")
    ids <- tab[[1L]]
    xy <- as.matrix(tab[-1L])
    suppressWarnings(storage.mode(xy) <- "double")
    if (nrow(xy) < 3L || ncol(xy) < 2L || any(!is.finite(xy)) || anyNA(ids) ||
        any(!nzchar(ids)) || anyDuplicated(ids)) stop("降维表需要唯一细胞 ID、至少三行和两列有限坐标。")
    rownames(xy) <- ids
    xy
  }
  if (nzchar(input$embedding_after)) {
    xy <- read_embedding(input$embedding_after)
    meta <- tb_sc_aligned_meta(rownames(xy), input$groups)
  } else {
    data <- tb_sc_matrix_input(input$matrix, input$groups, 3L)
    x <- tb_sc_log_input(data$x, list(sc_score_input = if (any(data$x < 0)) "normalized" else "counts"))
    variable <- tb_sc_variable_genes(as.matrix(x))
    if (!length(variable)) stop("PCA 需要至少一个有变异的基因。")
    xy <- stats::prcomp(t(as.matrix(x[variable, , drop = FALSE])), rank. = p$sc_n_pcs)$x
    meta <- data$meta
  }
  xy <- xy[, seq_len(min(ncol(xy), p$sc_n_pcs)), drop = FALSE]
  embeddings <- list(Current = xy)
  if (nzchar(input$embedding_before)) {
    before <- read_embedding(input$embedding_before)
    if (!setequal(rownames(before), rownames(xy))) stop("校正前后降维表须包含相同的细胞。")
    dimensions <- seq_len(min(ncol(before), ncol(xy), p$sc_n_pcs))
    embeddings <- list(Before = before[rownames(xy), dimensions, drop = FALSE],
      After = xy[, dimensions, drop = FALSE])
  }
  batch <- tb_sc_meta_column(meta, "batch", "批次")
  cell_type <- tb_sc_meta_column(meta, c("cell_type", "lineage", "cluster"), "细胞类型或聚类")
  k <- min(p$sc_lisi_k, nrow(meta) - 1L)
  set.seed(10429)
  asw <- sort(if (nrow(meta) > p$sc_asw_max) sample.int(nrow(meta), p$sc_asw_max) else seq_len(nrow(meta)))
  metrics <- c("iLISI", "cLISI", "ASW_batch", "ASW_celltype")
  scores <- do.call(rbind, lapply(names(embeddings), function(stage) {
    xy <- embeddings[[stage]]
    idx <- RANN::nn2(xy, k = k + 1L)$nn.idx
    inverse <- function(labels) vapply(seq_len(nrow(idx)), function(i) {
      next_cells <- head(idx[i, idx[i, ] != i], k)
      1 / sum((table(labels[next_cells]) / k)^2)
    }, numeric(1L))
    distance <- stats::dist(xy[asw, , drop = FALSE])
    width <- function(labels, mixing = FALSE) {
      group <- as.integer(factor(labels[asw]))
      n <- length(unique(group))
      if (n < 2L || n == length(asw)) return(rep(NA_real_, nrow(meta)))
      values <- cluster::silhouette(group, distance)[, "sil_width"]
      replace(rep(NA_real_, nrow(meta)), asw, if (mixing) 1 - abs(values) else values)
    }
    data.frame(cell_id = meta$cell_id, batch, cell_type, stage, iLISI = inverse(batch),
      cLISI = inverse(cell_type), ASW_batch = width(batch, TRUE), ASW_celltype = width(cell_type))
  }))
  long <- do.call(rbind, lapply(metrics, function(metric)
    data.frame(stage = scores$stage, metric = metric, value = scores[[metric]])))
  long$stage <- factor(long$stage, levels = names(embeddings))
  summary <- do.call(rbind, lapply(split(long, list(long$stage, long$metric), drop = TRUE), function(d)
    data.frame(stage = d$stage[1L], metric = d$metric[1L], n = sum(is.finite(d$value)),
      mean = if (any(is.finite(d$value))) mean(d$value, na.rm = TRUE) else NA_real_,
      median = if (any(is.finite(d$value))) stats::median(d$value, na.rm = TRUE) else NA_real_, k = k)))
  tb_extension_csv(scores, output, "integration_cell_metrics.csv")
  tb_extension_csv(summary, output, "integration_metric_summary.csv")
  plot <- ggplot2::ggplot(long, ggplot2::aes(stage, value, fill = stage)) +
    ggplot2::geom_boxplot(na.rm = TRUE) + ggplot2::facet_wrap(~ metric, scales = "free_y") +
    tb_extension_theme() + ggplot2::guides(fill = "none") + ggplot2::labs(x = NULL, y = "Metric value")
  tb_extension_bundle(list(integration_metrics = plot),
    list(cell_count = nrow(meta), stage_count = length(embeddings), k = k, asw_cells = length(asw),
      integration = lapply(split(summary, summary$stage), function(d) as.list(setNames(d$mean, d$metric)))))
}

tb_sc_feature_corr <- function(spec, output) {
  p <- spec$params
  data <- tb_sc_matrix_input(spec$inputs$matrix, spec$inputs$groups, 3L)
  targets <- tb_sc_target_table(spec)$gene
  matches <- tb_sc_gene_index(targets, rownames(data$x), data$genes$gene_name)
  chosen <- unique(stats::na.omit(matches))
  if (length(chosen) < 2L) stop("至少两个目标基因须匹配表达矩阵。")
  x <- tb_sc_log_input(data$x, p)[chosen, , drop = FALSE]
  donor <- tb_sc_donor_scores(x, data$meta, p$sc_min_cells, stratify = FALSE, require_group = FALSE)
  scores <- donor$scores
  if (ncol(scores) < 3L) stop("Spearman 相关性至少需要三位供体。")
  pairs <- utils::combn(nrow(scores), 2L, simplify = FALSE)
  result <- do.call(rbind, lapply(pairs, function(i) {
    a <- scores[i[1L], ]
    b <- scores[i[2L], ]
    fit <- if (stats::sd(a) > 0 && stats::sd(b) > 0)
      stats::cor.test(a, b, method = "spearman", exact = FALSE) else NULL
    data.frame(gene_a = rownames(scores)[i[1L]], gene_b = rownames(scores)[i[2L]],
      rho = if (is.null(fit)) NA_real_ else unname(fit$estimate),
      p_value = if (is.null(fit)) NA_real_ else fit$p.value, n_donors = ncol(scores))
  }))
  result$fdr <- stats::p.adjust(result$p_value, "BH")
  result <- result[order(result$fdr, -abs(result$rho)), ]
  tb_extension_csv(data.frame(donor_id = donor$info$donor_id, n_cells = donor$info$n_cells,
    t(scores), check.names = FALSE), output, "donor_expression.csv")
  tb_extension_csv(result, output, "spearman.csv")
  top <- head(result, p$sc_top)
  scatter <- do.call(rbind, lapply(seq_len(nrow(top)), function(i) data.frame(
    pair = paste(top$gene_a[i], "×", top$gene_b[i]), x = scores[top$gene_a[i], ], y = scores[top$gene_b[i], ])))
  long <- tb_sc_score_long(scores[head(seq_len(nrow(scores)), p$sc_top), , drop = FALSE], donor$info)
  dots <- ggplot2::ggplot(scatter, ggplot2::aes(x, y)) + ggplot2::geom_point() +
    ggplot2::facet_wrap(~ pair, scales = "free") + tb_extension_theme() +
    ggplot2::labs(x = "First gene", y = "Second gene")
  expression <- ggplot2::ggplot(long, ggplot2::aes(feature, score)) + ggplot2::geom_boxplot(outlier.shape = NA) +
    ggplot2::geom_jitter(width = .12, height = 0) + ggplot2::coord_flip() + tb_extension_theme() +
    ggplot2::labs(x = NULL, y = "Mean expression per donor")
  tb_extension_bundle(list(sc_feature_expression = expression, sc_feature_scatter = dots),
    list(donor_count = ncol(scores), gene_count = nrow(scores), pair_count = nrow(result),
      missing_genes = as.list(targets[is.na(matches)]), significant_pairs = sum(result$fdr < .05, na.rm = TRUE)))
}


tb_sc_score_long <- function(scores, info) {
  data.frame(feature = rep(rownames(scores), times = ncol(scores)),
    info[rep(seq_len(ncol(scores)), each = nrow(scores)), , drop = FALSE],
    score = as.vector(scores), row.names = NULL)
}

tb_sc_match_sets <- function(sets, x, minimum, symbols = NULL) {
  matched <- lapply(sets, function(genes) unique(as.integer(stats::na.omit(tb_sc_gene_index(unique(genes), rownames(x), symbols)))))
  used <- lengths(matched) >= minimum & lengths(matched) < nrow(x)
  list(sets = matched[used], coverage = data.frame(feature = names(sets), input_genes = lengths(lapply(sets, unique)),
    matched_genes = lengths(matched), used = used))
}

tb_sc_set_scores <- function(x, sets, method) {
  if (!length(sets)) stop("没有达到最低匹配基因数且小于表达背景的基因集。")
  blocks <- split(seq_len(ncol(x)), ceiling(seq_len(ncol(x)) / 128L))
  result <- do.call(cbind, lapply(blocks, function(i) {
    block <- as.matrix(x[, i, drop = FALSE])
    if (method == "ssgsea" && requireNamespace("GSVA", quietly = TRUE)) {
      genes <- lapply(sets, function(j) rownames(block)[j])
      param <- GSVA::ssgseaParam(block, genes, minSize = 1L, normalize = FALSE)
      values <- GSVA::gsva(param, verbose = FALSE)
      return(values[names(sets), , drop = FALSE])
    }
    cutoff <- max(2, ceiling(.2 * nrow(block)))
    values <- vapply(seq_len(ncol(block)), function(j) {
      ranks <- rank(-block[, j], ties.method = "average")
      vapply(sets, function(ids) {
        maximum <- sum(pmax(cutoff + 1 - seq_along(ids), 0))
        sum(pmax(cutoff + 1 - ranks[ids], 0)) / maximum
      }, numeric(1L))
    }, numeric(length(sets)))
    matrix(values, nrow = length(sets), dimnames = list(names(sets), colnames(block)))
  }))
  if (any(!is.finite(result))) stop("通路评分出现非有限值，请检查输入矩阵。")
  result
}

tb_sc_core_metabolic_sets <- function() list(
  Glycolysis = c("HK1", "HK2", "GPI", "PFKL", "PFKM", "ALDOA", "TPI1", "GAPDH", "PGK1", "PGAM1", "ENO1", "PKM", "LDHA"),
  Pentose_phosphate = c("G6PD", "PGLS", "PGD", "RPIA", "RPE", "TKT", "TALDO1"),
  TCA_cycle = c("CS", "ACO2", "IDH3A", "IDH2", "OGDH", "DLST", "SUCLG1", "SDHA", "SDHB", "FH", "MDH2"),
  Oxidative_phosphorylation = c("NDUFS1", "NDUFS2", "NDUFV1", "SDHA", "UQCRC1", "COX4I1", "COX5A", "ATP5F1A", "ATP5F1B"),
  Fatty_acid_oxidation = c("CPT1A", "CPT2", "ACADM", "ACADVL", "HADHA", "HADHB", "ACAA2", "ETFA"),
  Fatty_acid_synthesis = c("ACLY", "ACACA", "FASN", "SCD", "ELOVL6", "ACSS2"),
  Glutathione_metabolism = c("GCLC", "GCLM", "GSS", "GSR", "GPX1", "GPX4", "GSTM1", "GSTP1"),
  Purine_metabolism = c("PPAT", "GART", "PFAS", "PAICS", "ATIC", "IMPDH1", "GMPS", "ADSS2", "HPRT1"))

tb_sc_metabolic_sets <- function(spec, x, symbols = NULL) {
  minimum <- spec$params$sc_min_overlap
  if (nzchar(spec$inputs$gmt)) {
    lines <- strsplit(readLines(spec$inputs$gmt, warn = FALSE, encoding = "UTF-8"), "\t", fixed = TRUE)
    if (!length(lines) || any(lengths(lines) < 3L)) stop("GMT 每行需要通路名、描述和基因。")
    names <- vapply(lines, "[", "", 1L)
    if (any(!nzchar(names)) || anyDuplicated(names)) stop("GMT 通路名须非空且唯一。")
    sets <- stats::setNames(lapply(lines, function(row) row[-(1:2)]), names)
    return(c(tb_sc_match_sets(sets, x, minimum, symbols), list(source = "user_GMT")))
  }
  if (!isTRUE(spec$params$reference_offline) && requireNamespace("msigdbr", quietly = TRUE)) {
    sets <- tryCatch({
      species <- if (spec$params$species == "mouse") "Mus musculus" else "Homo sapiens"
      catalogue <- suppressMessages(msigdbr::msigdbr(species = species, collection = "C2"))
      metabolic <- grepl("METABOL|GLYCOLY|GLUCONEOGEN|OXIDATIVE_PHOS|CITRATE_CYCLE|TCA_CYCLE|PENTOSE_PHOS|FATTY_ACID|RESPIRATORY_ELECTRON",
        catalogue$gs_name, ignore.case = TRUE)
      rows <- grepl("^CP:(KEGG|REACTOME)", catalogue$gs_subcollection) & metabolic
      picked <- unique(catalogue[rows, c("gs_name", "gene_symbol", "db_version")])
      sets <- split(picked$gene_symbol, picked$gs_name)
      c(tb_sc_match_sets(sets, x, minimum, symbols), list(source = paste("MSigDB C2", paste(unique(picked$db_version), collapse = ", "))))
    }, error = function(e) NULL)
    if (length(sets$sets)) return(sets)
  }
  c(tb_sc_match_sets(tb_sc_core_metabolic_sets(), x, minimum, symbols), list(source = "built-in core metabolic gene sets"))
}

tb_sc_tf_network <- function(path) {
  if (nzchar(path)) {
    network <- tb_read_preview(path, n = -1L, colClasses = "character")
    names(network) <- tolower(names(network))
    keys <- c(intersect(c("tf", "source"), names(network))[1L], intersect(c("target", "gene"), names(network))[1L])
    if (anyNA(keys)) stop("TF 网络需要 tf、target 列，可选 weight（有符号）或 mor 列。")
    key <- intersect(c("weight", "mor"), names(network))[1L]
    network <- data.frame(tf = trimws(network[[keys[1L]]]), target = trimws(network[[keys[2L]]]),
      weight = if (is.na(key)) rep(1, nrow(network)) else tb_numeric(network[[key]]))
    if (!nrow(network) || anyNA(network$tf) || anyNA(network$target) ||
        any(!nzchar(network$tf) | !nzchar(network$target) | !is.finite(network$weight) | network$weight == 0))
      stop("TF 和靶基因必须非空，调控权重必须是有限非零值。")
    return(network)
  }
  core <- list(HIF1A = c("VEGFA", "SLC2A1", "CA9", "LDHA", "PDK1", "BNIP3", "EGLN3"),
    NFKB1 = c("NFKBIA", "TNFAIP3", "ICAM1", "RELB", "BIRC3", "NFKB2"),
    STAT1 = c("IRF1", "GBP1", "CXCL10", "TAP1", "PSMB9", "SOCS1"),
    STAT3 = c("SOCS3", "BCL3", "BCL2L1", "CEBPD", "JUNB", "PIM1"),
    NFE2L2 = c("NQO1", "HMOX1", "GCLC", "GCLM", "TXNRD1", "SRXN1"),
    TP53 = c("CDKN1A", "MDM2", "BBC3", "BAX", "GADD45A", "RRM2B"),
    XBP1 = c("DNAJB9", "EDEM1", "HERPUD1", "SEC61A1", "MANF"),
    SREBF1 = c("FASN", "ACACA", "SCD", "ACLY", "ELOVL6"),
    PPARG = c("FABP4", "CD36", "LPL", "PLIN2", "ANGPTL4"))
  data.frame(tf = rep(names(core), lengths(core)), target = unlist(core, use.names = FALSE), weight = 1)
}

tb_sc_tf_scores <- function(x, network, minimum, symbols = NULL) {
  network$row <- tb_sc_gene_index(network$target, rownames(x), symbols)
  coverage <- tb_sc_match_sets(split(network$target, network$tf), x, minimum, symbols)$coverage
  covered <- network[!is.na(network$row) & network$tf %in% coverage$feature[coverage$used], , drop = FALSE]
  by_tf <- split(covered, covered$tf)
  if (!length(by_tf) || nrow(x) < 3L) stop("没有 TF 达到最低匹配靶基因数。")
  if (anyDuplicated(covered[c("tf", "row")])) stop("TF 网络中存在重复的 TF–靶基因组合。")
  blocks <- split(seq_len(ncol(x)), ceiling(seq_len(ncol(x)) / 128L))
  fit <- function(i) {
    expr <- as.matrix(x[, i, drop = FALSE])
    centered <- sweep(expr, 2L, colMeans(expr))
    total <- sqrt(colSums(centered^2))
    scores <- vapply(by_tf, function(d) {
      weights <- numeric(nrow(expr))
      weights[d$row] <- d$weight
      weights <- weights - mean(weights)
      r <- as.numeric(crossprod(weights, centered)) / (sqrt(sum(weights^2)) * total)
      r[total == 0] <- 0
      r <- pmax(-1, pmin(1, r))
      r * sqrt((nrow(expr) - 2L) / pmax(1 - r^2, .Machine$double.eps))
    }, numeric(length(i)))
    values <- t(matrix(scores, nrow = length(i), dimnames = list(colnames(expr), names(by_tf))))
    if (requireNamespace("decoupleR", quietly = TRUE) && all(total > 0)) {
      optional <- tryCatch(suppressMessages(decoupleR::run_ulm(expr, covered,
        .source = "tf", .target = "target", .mor = "weight", minsize = minimum)), error = function(e) NULL)
      if (is.data.frame(optional)) {
        j <- match(optional$condition, colnames(expr))
        k <- match(optional$source, rownames(values))
        ok <- !is.na(j) & !is.na(k) & is.finite(optional$score)
        values[cbind(k[ok], j[ok])] <- optional$score[ok]
      }
    }
    values
  }
  covered$target <- rownames(x)[covered$row]
  list(scores = do.call(cbind, lapply(blocks, fit)), coverage = coverage)
}

tb_sc_score_plots <- function(result, donor, top, metabolism) {
  tab <- head(result, top)
  picked <- if (nrow(tab)) unique(tab$feature) else head(rownames(donor$scores), top)
  heat <- tb_sc_score_long(donor$scores[picked, , drop = FALSE], donor$info)
  heat$feature <- factor(heat$feature, levels = rev(picked))
  heat$unit_id <- factor(heat$unit_id, levels = donor$info$unit_id[order(donor$info$condition, donor$info$donor_id)])
  matrix_plot <- ggplot2::ggplot(heat, ggplot2::aes(unit_id, feature, fill = score)) +
    ggplot2::geom_tile() + ggplot2::facet_grid(~ cell_type + condition, scales = "free_x", space = "free_x") +
    ggplot2::scale_fill_gradient2(low = "#3E6AAE", mid = "#F6F5F4", high = "#A83B62") + tb_extension_theme() +
    ggplot2::theme(axis.text.x = ggplot2::element_blank(), axis.ticks.x = ggplot2::element_blank()) +
    ggplot2::labs(x = "Donor", y = NULL, fill = "Activity")
  if (!nrow(tab)) {
    difference <- tb_extension_note("Differential activity", "At least two independent donors per group are required within a cell type")
  } else {
    tab$feature <- factor(tab$feature, levels = rev(picked))
    tab$significance <- -log10(pmax(tab$fdr, .Machine$double.xmin))
    difference <- ggplot2::ggplot(tab, ggplot2::aes(difference, feature)) + tb_extension_theme() +
      ggplot2::facet_wrap(~ cell_type, scales = "free_y") +
      ggplot2::geom_vline(xintercept = 0, colour = "grey70") +
      ggplot2::labs(x = "Activity difference (treatment − control)", y = NULL)
    difference <- if (metabolism) difference +
      ggplot2::geom_point(ggplot2::aes(size = significance, colour = difference)) +
      ggplot2::scale_colour_gradient2(low = "#3E6AAE", mid = "#AA9FA2", high = "#A83B62") +
      ggplot2::labs(size = "−log10(FDR)", colour = "Difference") else
      difference + ggplot2::geom_col(ggplot2::aes(fill = difference >= 0)) +
      ggplot2::scale_fill_manual(values = c("#3E6AAE", "#A83B62"), guide = "none")
  }
  if (metabolism) list(sc_metabolism_dotplot = difference, sc_metabolism_heatmap = matrix_plot) else
    list(sc_tf_heatmap = matrix_plot, sc_tf_differential = difference)
}

tb_sc_activity <- function(spec, output) {
  p <- spec$params
  metabolism <- spec$tool == "sc_metabolism"
  data <- tb_sc_matrix_input(spec$inputs$matrix, spec$inputs$groups, 3L)
  if (metabolism) {
    match <- tb_sc_metabolic_sets(spec, data$x, data$genes$gene_name)
    method <- if (p$sc_score_method == "ssgsea" && requireNamespace("GSVA", quietly = TRUE)) "ssgsea" else "rank_auc"
    scores <- tb_sc_set_scores(data$x, match$sets, method)
    source <- match$source
    coverage <- match$coverage
  } else {
    match <- tb_sc_tf_scores(tb_sc_log_input(data$x, p), tb_sc_tf_network(spec$inputs$tf_network), p$sc_min_overlap, data$genes$gene_name)
    scores <- match$scores
    method <- "ULM"
    source <- if (nzchar(spec$inputs$tf_network)) "user_TF_network" else "built-in core TF targets"
    coverage <- match$coverage
  }
  donor <- tb_sc_donor_scores(scores, data$meta, p$sc_min_cells, group_by = p$sc_deg_group_by)
  contrast <- tb_sc_contrast(unique(tb_sc_group_values(data$meta, p$sc_deg_group_by)), p)
  keep <- donor$info$condition %in% contrast
  donor$info <- donor$info[keep, , drop = FALSE]
  donor$scores <- donor$scores[, keep, drop = FALSE]
  if (!ncol(donor$scores)) stop("所选分组没有达到最低细胞数量的供体细胞群。")
  diff <- tb_sc_differential(donor$scores, donor$info, contrast, allow_empty = TRUE)
  output_names <- if (metabolism) c("cell_metabolic_scores.csv", "donor_metabolic_scores.csv",
    "differential_metabolic_pathways.csv", "metabolic_pathway_coverage.csv") else c("tf_activity_matrix.csv",
    "donor_tf_activity.csv", "differential_tf.csv", "tf_regulon_coverage.csv")
  tb_extension_csv(data.frame(feature = rownames(scores), scores, check.names = FALSE), output, output_names[1L])
  tb_extension_csv(data.frame(donor$info, t(donor$scores), check.names = FALSE), output, output_names[2L])
  tb_extension_csv(diff$table, output, output_names[3L])
  tb_extension_csv(transform(coverage, source = source, method = method), output, output_names[4L])
  tb_extension_bundle(tb_sc_score_plots(diff$table, donor, p$sc_top, metabolism),
    list(cell_count = ncol(scores), donor_count = length(unique(donor$info$donor_id)), feature_count = nrow(scores),
      tested = nrow(diff$table), significant = sum(diff$table$fdr < .05, na.rm = TRUE),
      untested_cell_types = as.list(diff$skipped), source = source, method = method,
      control = contrast[1L], treatment = contrast[2L]))
}

tb_sc_roc <- function(score, positive) {
  a <- sort(score[positive])
  b <- sort(score[!positive])
  # DeLong placement values, computed with binary searches so ties count one half.
  placements <- function(q, reference) (findInterval(q, reference) + findInterval(q, reference, left.open = TRUE)) /
    (2 * length(reference))
  v <- placements(a, b)
  w <- 1 - placements(b, a)
  auc <- mean(v)
  delta <- stats::qnorm(.975) * sqrt(stats::var(v) / length(v) + stats::var(w) / length(w))
  thresholds <- sort(unique(score))
  list(auc = auc, low = max(0, auc - delta), high = min(1, auc + delta),
    points = data.frame(fpr = c(0, rev(1 - findInterval(thresholds, b, left.open = TRUE) / length(b))),
      tpr = c(0, rev(1 - findInterval(thresholds, a, left.open = TRUE) / length(a)))))
}

tb_sc_external_val <- function(spec, output) {
  p <- spec$params
  data <- tb_sc_matrix_input(spec$inputs$matrix, spec$inputs$groups)
  group <- tb_sc_group_values(data$meta, p$sc_deg_group_by)
  contrast <- tb_sc_contrast(group, p)
  keep <- group %in% contrast
  group <- group[keep]
  x <- data$x[, keep, drop = FALSE]
  if (any(table(factor(group, levels = contrast)) < 2L)) stop("外部队列每组至少需要两位独立受试者。")
  tab <- tb_sc_target_table(spec)
  assigned <- if ("set" %in% names(tab)) trimws(tab$set) else rep("Signature", nrow(tab))
  hub <- if ("set" %in% names(tab)) is.na(assigned) | !nzchar(assigned) else rep(TRUE, nrow(tab))
  if ("role" %in% names(tab)) {
    hub <- hub | tolower(tab$role) %in% c("hub", "both")
    assigned[tolower(tab$role) %in% "hub"] <- NA_character_
  }
  assigned[!nzchar(assigned)] <- NA_character_
  sets <- split(tab$gene, assigned)
  match <- if (length(sets)) tb_sc_match_sets(sets, x, p$sc_min_overlap, data$genes$gene_name) else list(sets = list())
  method <- if (p$sc_score_method == "ssgsea" && requireNamespace("GSVA", quietly = TRUE)) "ssgsea" else "rank_auc"
  scores <- matrix(numeric(), nrow = 0L, ncol = ncol(x), dimnames = list(NULL, colnames(x)))
  if (length(match$sets)) {
    scores <- tb_sc_set_scores(x, match$sets, method)
    rownames(scores) <- paste0("Signature: ", rownames(scores))
  }
  ids <- unique(as.integer(stats::na.omit(tb_sc_gene_index(tab$gene[hub], rownames(x), data$genes$gene_name))))
  if (length(ids)) {
    hub_expression <- as.matrix(x[ids, , drop = FALSE])
    rownames(hub_expression) <- paste0("Hub: ", rownames(hub_expression))
    scores <- rbind(scores, hub_expression)
  }
  if (!nrow(scores)) stop("签名或 Hub 基因未达到表达矩阵的最低匹配要求。")
  info <- data.frame(sample_id = colnames(x), condition = factor(group, levels = contrast), cell_type = "All")
  report <- tb_sc_differential(scores, info, contrast)$table
  models <- lapply(report$feature, function(feature) {
    values <- scores[feature, ] * if (p$sc_roc_direction == "lower") -1 else 1
    tb_sc_roc(values, group == contrast[2L])
  })
  report$auc <- vapply(models, "[[", 0, "auc")
  report$auc_ci_low <- vapply(models, "[[", 0, "low")
  report$auc_ci_high <- vapply(models, "[[", 0, "high")
  report$roc_direction <- p$sc_roc_direction
  report$roc_ci_method <- "DeLong"
  report$score_method <- ifelse(startsWith(report$feature, "Hub: "), "expression", method)
  plot_index <- head(seq_len(nrow(report)), p$sc_top)
  curves <- do.call(rbind, lapply(plot_index, function(i) transform(models[[i]]$points,
    feature = report$feature[i], label = sprintf("%s (AUC %.2f)", report$feature[i], report$auc[i]))))
  long <- tb_sc_score_long(scores[report$feature[plot_index], , drop = FALSE], info)
  roc <- ggplot2::ggplot(curves, ggplot2::aes(fpr, tpr, colour = label)) + ggplot2::geom_path() +
    ggplot2::geom_abline(linetype = "dashed", colour = "grey60") + ggplot2::coord_equal() +
    tb_extension_theme() + ggplot2::labs(x = "False positive rate", y = "True positive rate", colour = NULL)
  box <- ggplot2::ggplot(long, ggplot2::aes(condition, score, fill = condition)) + ggplot2::geom_boxplot(outlier.shape = NA) +
    ggplot2::geom_jitter(width = .12, height = 0) + ggplot2::facet_wrap(~ feature, scales = "free_y") +
    tb_extension_theme() + ggplot2::guides(fill = "none") + ggplot2::labs(x = NULL, y = "Score")
  tb_extension_csv(report, output, "external_validation_statistics.csv")
  tb_extension_csv(tb_sc_score_long(scores, info), output, "external_validation_scores.csv")
  tb_extension_csv(do.call(rbind, lapply(seq_along(models), function(i)
    transform(models[[i]]$points, feature = report$feature[i]))), output, "external_validation_roc.csv")
  if (!is.null(match$coverage)) tb_extension_csv(match$coverage, output, "external_signature_coverage.csv")
  tb_extension_bundle(list(sc_external_roc = roc, sc_external_boxplot = box),
    list(sample_count = ncol(scores), feature_count = nrow(scores), best_auc = max(report$auc),
      control = contrast[1L], treatment = contrast[2L], roc_direction = p$sc_roc_direction))
}

