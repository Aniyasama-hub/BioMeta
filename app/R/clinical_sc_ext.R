if (!exists("tb_sc_advanced_tools", inherits = TRUE)) {
  (function(env) {
    ofile <- Filter(Negate(is.null), lapply(sys.frames(), function(frame) frame$ofile))
    candidates <- c(
      if (length(ofile)) file.path(dirname(ofile[[length(ofile)]]), "sc_advanced.R") else character(),
      file.path("R", "sc_advanced.R"),
      "sc_advanced.R",
      file.path("app", "R", "sc_advanced.R")
    )
    hit <- candidates[file.exists(candidates)]
    if (length(hit)) source(hit[1L], local = env, encoding = "UTF-8")
  })(environment())
}

tb_extension_tools <- c("sc_annotate", "survival", "metab_annotate", "metab_diff", "metab_kegg", "metab_pathway_map",
  tb_sc_advanced_tools)

tb_extension_defaults <- function() c(tb_sc_advanced_defaults(), list(
  marker_dict = "", sc_expression_scale = "linear", sc_marker_test = "wilcoxon",
  target_gene = "", survival_cutoff = "median", survival_min_fraction = 0.2,
  ion_mode = "positive", mass_tolerance_ppm = 10, reference_offline = FALSE,
  max_missing_rate = 0.2, metab_norm = "median", metab_scaling = "pareto",
  metab_test = "welch", vip_cutoff = 1, metab_p_metric = "FDR", metab_p_cutoff = 0.05))

tb_extension_parameters <- function(tool) switch(tool,
  sc_annotate = c("marker_dict", "sc_expression_scale", "sc_marker_test"),
  survival = c("target_gene", "survival_cutoff", "survival_min_fraction"),
  metab_annotate = c("ion_mode", "mass_tolerance_ppm", "reference_offline"),
  metab_diff = c("max_missing_rate", "metab_norm", "metab_scaling", "metab_test",
    "vip_cutoff", "metab_p_metric", "metab_p_cutoff", "log2fc", "opls_ortho", "heatmap_top", "control", "treatment"),
  metab_kegg = c("reference_offline", "pathway_top", "metab_p_cutoff", "target_pathways"),
  metab_pathway_map = c("reference_offline", "target_pathways", "control", "treatment", "pathway_top"),
  tb_sc_advanced_parameters(tool))

tb_extension_theme <- function() ggplot2::theme_minimal(base_size = 12) +
  ggplot2::theme(panel.grid.minor = ggplot2::element_blank(), legend.position = "right")

tb_extension_note <- function(title, message) ggplot2::ggplot() +
  ggplot2::annotate("text", x = 0, y = 0, label = message) + ggplot2::theme_void() +
  ggplot2::labs(title = title)

tb_extension_bundle <- function(plots, metrics) list(type = "extension_plots", plots = plots, metrics = metrics)

tb_extension_render <- function(bundle, output, style, engine) {
  for (name in names(bundle$plots)) {
    plot <- bundle$plots[[name]] + ggplot2::theme(text = ggplot2::element_text(
      size = style$base_size, family = style$font_family %||% ""))
    if (startsWith(name, "metab_") && nzchar(style$gradient %||% "")) {
      low <- style$palette[1L]
      high <- tail(style$palette, 1L)
      mid <- grDevices::colorRampPalette(style$palette)(3L)[2L]
      plot <- suppressMessages(switch(name,
        metab_annotation_coverage = {
          layer <- plot$layers[[1L]]
          plot$layers[[1L]] <- ggplot2::ggproto(NULL, layer,
            aes_params = utils::modifyList(layer$aes_params, list(fill = low)))
          plot
        },
        metab_pca = plot + ggplot2::scale_colour_manual(values = c(low, high)),
        metab_volcano = plot + ggplot2::scale_colour_manual(values = c(Up = high, Down = low, Other = mid)),
        metab_heatmap = plot + ggplot2::scale_fill_gradient2(low = low, mid = mid, high = high),
        metab_kegg_impact = plot + ggplot2::scale_colour_gradient(low = high, high = low),
        metab_pathway_map = plot + ggplot2::scale_fill_gradient2(low = low, mid = mid, high = high,
          na.value = "#E6E6E6", limits = c(-2, 2), oob = scales::squish,
          breaks = c(-2, 2), labels = c("Low", "High"),
          guide = ggplot2::guide_colorbar(title.position = "top", title.hjust = 0.5, order = 3)),
        plot))
    }
    if (bundle$type %in% c("sc_annotate", tb_sc_advanced_tools, "survival")) {
      colours <- style$palette %||% c(style$low, style$high)
      discrete <- function(n) grDevices::colorRampPalette(colours)(n)
      low <- colours[1L]
      high <- tail(colours, 1L)
      plot <- suppressMessages(switch(name,
        integration_metrics =, sc_external_boxplot =, sc_cluster_annotation =
          plot + ggplot2::discrete_scale("fill", palette = discrete),
        sc_external_roc =, survival_km = plot + ggplot2::discrete_scale("colour", palette = discrete),
        sc_tf_heatmap =, sc_metabolism_heatmap =
          plot + ggplot2::scale_fill_gradient2(low = low, mid = style$mid, high = high),
        sc_metabolism_dotplot = plot + ggplot2::scale_colour_gradient2(low = low, mid = style$mid, high = high),
        sc_marker_dotplot = plot + ggplot2::scale_colour_gradient(low = low, high = high),
        sc_tf_differential = if (!is.null(plot$mapping$x))
          plot + ggplot2::scale_fill_manual(values = c(low, high), guide = "none") else plot,
        plot))
    }
    engine$.save_ggplot_bundle(plot, output, style, stem = name)
  }
}

tb_extension_csv <- function(data, output, file) {
  utils::write.csv(data, file.path(output, file), row.names = FALSE, na = "", fileEncoding = "UTF-8")
}

tb_extension_json <- function(data, output, file) {
  jsonlite::write_json(data, file.path(output, file), auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null")
}

tb_numeric <- function(x) suppressWarnings(as.numeric(as.character(x)))

tb_extension_test <- function(a, b, method) {
  if (length(a) < 2L || length(b) < 2L) return(NA_real_)
  if (length(unique(c(a, b))) == 1L) return(1)
  if (method == "wilcoxon") {
    value <- tryCatch(suppressWarnings(stats::wilcox.test(a, b, exact = FALSE)$p.value),
      error = function(e) NA_real_)
    if (is.finite(value)) return(value)
  }
  tryCatch(stats::t.test(a, b)$p.value, error = function(e) NA_real_)
}

tb_sc_marker_dictionary <- function(spec) {
  builtin <- list(
    "T cell" = c("CD3D", "CD3E", "TRAC", "CD247"),
    "CD4 T cell" = c("CD4", "IL7R", "CCR7", "LTB"),
    "Cytotoxic T cell" = c("CD8A", "CD8B", "GZMK", "TRBC1"),
    "B cell" = c("MS4A1", "CD79A", "CD79B", "CD19"),
    "Plasma cell" = c("MZB1", "JCHAIN", "SDC1", "XBP1"),
    "NK cell" = c("NKG7", "GNLY", "NCR1", "KLRD1", "PRF1"),
    "Monocyte" = c("LYZ", "LYZ2", "FCN1", "LY6C2", "CCR2", "S100A8"),
    "Macrophage" = c("C1QA", "C1QB", "APOE", "CD68", "ADGRE1", "MERTK"),
    "Dendritic cell" = c("CD1C", "FCER1A", "CLEC9A", "XCR1", "FLT3"),
    "Neutrophil" = c("CSF3R", "FCGR3B", "LY6G", "S100A9", "MPO"),
    "Mast cell" = c("KIT", "TPSAB1", "TPSB2", "CPA3", "MCPT4"),
    "Epithelial cell" = c("EPCAM", "KRT8", "KRT18", "KRT19"),
    "Endothelial cell" = c("PECAM1", "VWF", "KDR", "CLDN5"),
    "Fibroblast" = c("COL1A1", "COL1A2", "DCN", "LUM", "PDGFRA"),
    "Pericyte" = c("RGS5", "PDGFRB", "CSPG4", "MCAM"))
  path <- spec$inputs$targets %||% ""
  custom <- spec$params$marker_dict
  if (nzchar(path)) custom <- path
  if (is.character(custom) && length(custom) == 1L) {
    if (!nzchar(trimws(custom))) return(builtin)
    if (startsWith(trimws(custom), "{")) custom <- jsonlite::fromJSON(custom, simplifyVector = FALSE)
    else if (tolower(tools::file_ext(custom)) == "json") custom <- jsonlite::read_json(custom)
    else {
      tab <- tb_read_preview(custom, -1)
      if (!all(c("cell_type", "gene") %in% names(tab))) stop("Marker CSV requires cell_type and gene.")
      custom <- split(tab$gene, tab$cell_type)
    }
  }
  if (!is.list(custom) || !length(custom) || is.null(names(custom)) || any(!nzchar(names(custom))))
    stop("Marker dictionary requires named cell types and gene arrays.")
  lapply(custom, function(genes) {
    genes <- unique(toupper(trimws(as.character(unlist(genes)))))
    genes[!is.na(genes) & nzchar(genes)]
  })
}

tb_sc_annotate <- function(spec, output) {
  p <- spec$params
  stopifnot(p$sc_expression_scale %in% c("linear", "log1p", "log2p1"),
    p$sc_marker_test %in% c("wilcoxon", "welch"))
  data <- tb_sc_matrix_input(spec$inputs$matrix, spec$inputs$groups, 4L)
  x <- as.matrix(data$x)
  meta <- data$meta
  if (!"cluster" %in% names(meta)) stop("细胞元数据需要 cluster 列。")
  cluster <- trimws(as.character(meta$cluster))
  if (anyNA(cluster) || any(!nzchar(cluster)) || length(unique(cluster)) < 2L || any(table(cluster) < 2L))
    stop("Marker testing requires at least two clusters with at least two cells each.")
  linear <- switch(p$sc_expression_scale, linear = x, log1p = expm1(x), log2p1 = 2^x - 1)
  if (any(!is.finite(linear) | linear < 0)) stop("Expression must be finite and nonnegative on the selected scale.")
  dict <- tb_sc_marker_dictionary(spec)
  summary <- lapply(unique(cluster), function(key) {
    inside <- cluster == key
    a <- linear[, inside, drop = FALSE]
    b <- linear[, !inside, drop = FALSE]
    avg <- rowMeans(a)
    pval <- vapply(seq_len(nrow(x)), function(i) tb_extension_test(x[i, inside], x[i, !inside], p$sc_marker_test), numeric(1L))
    rows <- data.frame(cluster = key, gene = rownames(x), log2FC = log2((avg + 1e-6) / (rowMeans(b) + 1e-6)),
      pct.1 = rowMeans(a > 0), pct.2 = rowMeans(b > 0), mean_expression = rowMeans(x[, inside, drop = FALSE]),
      pvalue = pval, FDR = stats::p.adjust(pval, "BH"), row.names = NULL)
    support <- pmax(rows$pct.1 - rows$pct.2, 0) * pmin(pmax(rows$log2FC, 0), 5)
    scores <- vapply(dict, function(genes) {
      matched <- match(genes, toupper(rows$gene))
      if (!length(matched)) return(0)
      sum(support[matched], na.rm = TRUE) / length(matched)
    }, numeric(1L))
    best <- max(scores)
    type <- if (best > 0) paste(names(scores)[scores == best], collapse = " / ") else "Unassigned"
    list(rows = rows[order(rows$FDR, -rows$log2FC), ], type = type, score = best)
  })
  markers <- do.call(rbind, lapply(summary, "[[", "rows"))
  lookup <- data.frame(cluster = unique(cluster), cell_type = vapply(summary, "[[", "", "type"),
    score = vapply(summary, "[[", 0, "score"), cells = as.integer(table(factor(cluster, levels = unique(cluster)))))
  if ("cell_type" %in% names(meta) && !"reference_cell_type" %in% names(meta))
    meta$reference_cell_type <- meta$cell_type
  meta$cell_type <- lookup$cell_type[match(cluster, lookup$cluster)]
  meta$annotation_score <- lookup$score[match(cluster, lookup$cluster)]
  top <- unique(unlist(lapply(summary, function(x) head(x$rows$gene[x$rows$log2FC > 0], 4))))
  dots <- markers[markers$gene %in% top, ]
  dot <- if (nrow(dots)) ggplot2::ggplot(dots, ggplot2::aes(gene, cluster, size = pct.1, colour = mean_expression)) +
    ggplot2::geom_point() + ggplot2::scale_colour_viridis_c() + tb_extension_theme() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 55, hjust = 1)) +
    ggplot2::labs(x = NULL, y = "Cluster", size = "Expressing fraction", colour = "Mean expression")
  else tb_extension_note("Top markers", "No positive cluster markers")
  annotation <- ggplot2::ggplot(lookup, ggplot2::aes(cluster, cells, fill = cell_type)) +
    ggplot2::geom_col() + tb_extension_theme() + ggplot2::labs(x = "Cluster", y = "Cells", fill = "Cell type")
  tb_extension_csv(markers, output, "sc_markers.csv")
  tb_extension_csv(meta, output, "sc_annotated_cells.csv")
  tb_extension_csv(lookup, output, "sc_cluster_annotations.csv")
  tb_extension_bundle(list(sc_marker_dotplot = dot, sc_cluster_annotation = annotation),
    list(cluster_count = nrow(lookup), cell_count = nrow(meta), top_markers = as.list(top)))
}

tb_survival <- function(spec, output) {
  p <- spec$params
  stopifnot(p$survival_cutoff %in% c("median", "best"), p$survival_min_fraction > 0,
    p$survival_min_fraction < 0.5)
  clinical <- tb_read_preview(spec$inputs$groups, -1)
  x <- tb_read_preview(spec$inputs$matrix, -1)
  if (!all(c("sample_id", "time", "status") %in% names(clinical)) ||
      anyNA(clinical$sample_id) || anyDuplicated(clinical$sample_id))
    stop("Clinical input requires unique sample_id, time and status (0/1).")
  target <- p$target_gene
  if ("sample_id" %in% names(x)) {
    if (anyDuplicated(x$sample_id)) stop("Feature table sample_id must be unique.")
    if (!nzchar(target) && ncol(x) == 2L) target <- setdiff(names(x), "sample_id")
    if (!target %in% setdiff(names(x), "sample_id")) stop("Select a feature column with target_gene.")
    value <- x[[target]][match(clinical$sample_id, x$sample_id)]
  } else {
    if (!nzchar(target) && nrow(x) == 1L) target <- as.character(x[[1L]][1L])
    hits <- which(as.character(x[[1L]]) == target)
    if (length(hits) != 1L) stop("target_gene must identify one matrix row.")
    index <- match(clinical$sample_id, names(x)[-1L])
    value <- unlist(x[hits, -1L, drop = FALSE], use.names = FALSE)[index]
  }
  time <- tb_numeric(clinical$time)
  status <- tb_numeric(clinical$status)
  if (any(!is.na(clinical$status) & (is.na(status) | !status %in% 0:1)) ||
      any(is.finite(time) & time < 0)) stop("Survival time must be nonnegative and status must be 0 or 1.")
  raw <- as.character(value)
  feature <- tb_numeric(value)
  if (any(is.na(feature) & !is.na(raw) & nzchar(raw))) {
    stage <- toupper(sub("^STAGE[[:space:]]*", "", trimws(raw), ignore.case = TRUE))
    feature <- match(sub("^((IV|III|II|I))[ABC]$", "\\1", stage), c("I", "II", "III", "IV"))
    if (any(is.na(feature) & !is.na(raw) & nzchar(raw))) stop("Use a numeric feature or ordered clinical stages I–IV.")
  }
  d <- data.frame(sample_id = clinical$sample_id, time = time, status = status, value = feature)
  d <- d[stats::complete.cases(d) & is.finite(d$time) & is.finite(d$value), , drop = FALSE]
  if (nrow(d) < 4L || sum(d$status) < 1L || length(unique(d$value)) < 2L)
    stop("Survival analysis requires at least four complete samples, an event and variable feature values.")
  score <- function(cutoff) {
    d$group <- factor(ifelse(d$value > cutoff, "High", "Low"), levels = c("Low", "High"))
    result <- survival::survdiff(survival::Surv(time, status) ~ group, data = d)
    unname(result$chisq)
  }
  cutoff <- stats::median(d$value)
  candidates <- 1L
  if (p$survival_cutoff == "best") {
    values <- head(sort(unique(d$value)), -1)
    minimum <- max(2L, ceiling(nrow(d) * p$survival_min_fraction))
    sizes <- vapply(values, function(x) sum(d$value <= x), integer(1L))
    values <- values[sizes >= minimum & nrow(d) - sizes >= minimum]
    if (!length(values)) stop("No candidate cutpoint meets survival_min_fraction.")
    cutoff <- values[which.max(vapply(values, score, numeric(1L)))]
    candidates <- length(values)
  }
  d$group <- factor(ifelse(d$value > cutoff, "High", "Low"), levels = c("Low", "High"))
  if (any(table(d$group) < 2L)) stop("The cutpoint must leave at least two patients in each group.")
  fit <- survival::survfit(survival::Surv(time, status) ~ group, data = d)
  lr <- stats::pchisq(score(cutoff), 1, lower.tail = FALSE)
  cox_warning <- NULL
  cox <- withCallingHandlers(survival::coxph(survival::Surv(time, status) ~ group, data = d),
    warning = function(w) {
      cox_warning <<- conditionMessage(w)
      invokeRestart("muffleWarning")
    })
  hr <- if (is.null(cox_warning)) unname(summary(cox)$conf.int[1L, c(1L, 3L, 4L)]) else rep(NA_real_, 3L)
  if (any(!is.finite(hr))) hr[] <- NA_real_
  med <- unname(summary(fit)$table[, "median"])
  result <- list(target = target, sample_count = nrow(d), omitted_samples = nrow(clinical) - nrow(d),
    event_count = sum(d$status), cutoff_method = p$survival_cutoff, cutoff = cutoff, cutoff_candidates = candidates,
    logrank_pvalue = lr, logrank_bonferroni = min(1, lr * candidates),
    cox_hr = hr[1L], cox_ci_lower = hr[2L], cox_ci_upper = hr[3L],
    cox_status = if (all(is.finite(hr))) "estimated" else "unstable",
    median_low = med[1L], median_high = med[2L])
  series <- data.frame(time = fit$time, survival = fit$surv, group = sub("^group=", "", rep(names(fit$strata), fit$strata)),
    censored = fit$n.censor)
  series <- rbind(data.frame(time = 0, survival = 1, group = levels(d$group), censored = 0), series)
  median_label <- function(x) ifelse(is.finite(x), format(signif(x, 3)), "not reached")
  hr_label <- if (all(is.finite(hr))) sprintf("HR %.2f (95%% CI %.2f–%.2f)", hr[1L], hr[2L], hr[3L]) else "HR not estimable"
  p_label <- if (p$survival_cutoff == "best")
    sprintf("nominal log-rank p = %.3g  |  Bonferroni p = %.3g", lr, result$logrank_bonferroni)
  else sprintf("log-rank p = %.3g", lr)
  plot <- ggplot2::ggplot(series, ggplot2::aes(time, survival, colour = group)) +
    ggplot2::geom_step(linewidth = 0.8) + ggplot2::geom_point(data = series[series$censored > 0, ], shape = 3) +
    ggplot2::geom_hline(yintercept = 0.5, linetype = 3, colour = "grey60") +
    ggplot2::scale_colour_manual(values = c(Low = "#4575B4", High = "#D73027")) +
    tb_extension_theme() + ggplot2::labs(x = "Time", y = "Survival probability", colour = NULL, title = target,
      subtitle = paste(hr_label, p_label, sep = "  |  "),
      caption = paste("Median survival   Low", median_label(med[1L]), "  |  High", median_label(med[2L])))
  tb_extension_csv(as.data.frame(result), output, "survival_summary.csv")
  tb_extension_csv(d, output, "survival_groups.csv")
  tb_extension_bundle(list(survival_km = plot), result)
}
