tb_validate_network_parameters <- function(spec) {
  p <- spec$params
  bounds <- if (spec$tool == "wgcna") list(wgcna_top_genes = c(4, 5000), wgcna_min_module_size = c(2, 5000))
    else list(cellcomm_permutations = c(10, 10000), cellcomm_min_cells = c(2, Inf), cellcomm_top_pairs = c(1, 100))
  for (key in names(bounds)) {
    x <- p[[key]]
    limit <- bounds[[key]]
    if (length(x) != 1L || !is.numeric(x) || !is.finite(x) || x != floor(x) || x < limit[1L] || x > limit[2L])
      stop("参数超出范围：", key)
  }
  choices <- if (spec$tool == "wgcna") list(wgcna_network_type = c("signed", "unsigned"))
    else list(cellcomm_expression_type = c("auto", "counts", "normalized"),
      cellcomm_group_by = c("auto", "cluster", "group", "condition", "cohort"))
  for (key in names(choices)) if (length(p[[key]]) != 1L || !p[[key]] %in% choices[[key]])
    stop("参数选项无效：", key)
}

tb_network_metadata <- function(path, ids, id_fields, engine) tb_with_input(path, {
  metadata <- engine$read_table(path)
  key <- tb_infer_group_schema(metadata, ids)$id
  if (is.na(key)) stop("元数据缺少唯一的样本或细胞 ID。")
  key <- match(key, names(metadata))
  observed <- trimws(metadata[[key]])
  index <- match(ids, observed)
  if (anyNA(observed) || any(!nzchar(observed)) || anyDuplicated(observed) || anyNA(index))
    stop("元数据须包含唯一且覆盖矩阵各列的样本或细胞 ID。")
  metadata[index, -key, drop = FALSE]
})

# Estimate the scale-free topology fit over occupied connectivity bins.
tb_wgcna_fit <- function(connectivity) {
  if (diff(range(connectivity)) <= .Machine$double.eps) return(c(r2 = NA_real_, slope = NA_real_))
  bins <- cut(connectivity, breaks = 10L, include.lowest = TRUE)
  means <- tapply(connectivity, bins, mean)
  frequencies <- as.numeric(table(bins)) / length(connectivity)
  keep <- is.finite(means) & means > 0 & frequencies > 0
  if (sum(keep) < 3L || length(unique(frequencies[keep])) < 2L)
    return(c(r2 = NA_real_, slope = NA_real_))
  fit <- stats::lm(log10(frequencies[keep]) ~ log10(means[keep]))
  c(r2 = summary(fit)$r.squared, slope = unname(stats::coef(fit)[2L]))
}

tb_wgcna_cut <- function(tree, minimum) {
  sizes <- rep(1L, length(tree$order) - 1L)
  supported <- integer(length(sizes))
  active <- if (minimum == 1L) length(tree$order) else 0L
  for (i in seq_along(sizes)) {
    branches <- tree$merge[i, ]
    size <- ifelse(branches < 0, 1L, sizes[pmax(branches, 1L)])
    sizes[i] <- sum(size)
    active <- active - sum(size >= minimum) + (sizes[i] >= minimum)
    supported[i] <- active
  }
  gaps <- diff(tree$height)
  choices <- which(head(supported, -1L) >= 2L & gaps > 0)
  cut <- if (length(choices)) length(tree$order) - choices[which.max(gaps[choices])] else 1L
  assignment <- stats::cutree(tree, k = cut)
  kept <- names(which(table(assignment) >= minimum))
  retained <- unique(assignment[tree$order])
  retained <- retained[retained %in% kept]
  module <- match(assignment, retained, nomatch = 0L)
  stats::setNames(ifelse(module > 0, sprintf("M%02d", module), "Unassigned"), names(assignment))
}

tb_wgcna_traits <- function(metadata) {
  traits <- list()
  for (name in names(metadata)) {
    x <- trimws(metadata[[name]])
    x[x == ""] <- NA_character_
    if (length(unique(stats::na.omit(x))) < 2L) next
    number <- suppressWarnings(as.numeric(x))
    grouping_column <- tolower(name) %in% c("condition", "group", "cohort", "cluster", "batch", "treatment")
    if (!grouping_column && all(is.na(x) | is.finite(number))) {
      traits[[name]] <- number
    } else {
      levels <- sort(unique(stats::na.omit(x)))
      if (length(levels) == sum(!is.na(x))) next
      selected <- if (length(levels) == 2L) levels[2L] else levels
      for (level in selected) traits[[paste0(name, "=", level)]] <- as.numeric(x == level)
    }
  }
  traits
}

tb_wgcna_bundle <- function(spec, engine, output) {
  p <- spec$params
  ids <- if (nzchar(spec$inputs$groups %||% "")) tb_matrix_group_ids(tb_read_preview(spec$inputs$groups, n = -1L, colClasses = "character"), spec$inputs$matrix)
  x <- tb_read_matrix(spec$inputs$matrix, p, sample_ids = ids)
  if (ncol(x) < 4L || anyDuplicated(colnames(x))) stop("WGCNA 需要至少四个具有唯一 ID 的样本。")
  variance <- apply(x, 1L, stats::var)
  valid <- order(variance, decreasing = TRUE)
  valid <- head(valid[is.finite(variance[valid]) & variance[valid] > 0], p$wgcna_top_genes)
  if (length(valid) < 4L) stop("WGCNA 需要至少四个方差大于零的基因。")
  x <- x[valid, , drop = FALSE]
  similarity <- stats::cor(t(x))
  similarity <- if (p$wgcna_network_type == "signed") (1 + similarity) / 2 else abs(similarity)
  diag(similarity) <- 0
  powers <- seq_len(20L)
  fits <- do.call(rbind, lapply(powers, function(power) {
    connectivity <- rowSums(similarity^power)
    c(tb_wgcna_fit(connectivity), mean_connectivity = mean(connectivity))
  }))
  negative <- which(is.finite(fits[, "r2"]) & fits[, "slope"] < 0)
  qualifying <- negative[fits[negative, "r2"] >= .85]
  rule <- if (length(qualifying)) "first_r2_ge_0.85" else if (length(negative)) "best_negative_slope_fit" else "default_no_valid_fit"
  power <- if (length(qualifying)) qualifying[1L] else if (length(negative))
    negative[which.max(fits[negative, "r2"])] else if (p$wgcna_network_type == "signed") 12L else 6L
  fit_table <- data.frame(power = powers, fits, network_type = p$wgcna_network_type,
    selected = powers == power, selection_rule = rule)

  adjacency <- similarity^power
  connectivity <- rowSums(adjacency)
  denominator <- outer(connectivity, connectivity, pmin) + 1 - adjacency
  tom <- (tcrossprod(adjacency) + adjacency) / denominator
  diag(tom) <- 1
  tree <- stats::hclust(stats::as.dist(1 - tom), method = "average")
  minimum <- min(p$wgcna_min_module_size, nrow(x))
  module <- tb_wgcna_cut(tree, minimum)
  assignments <- data.frame(gene_id = rownames(x), module = unname(module), variance = variance[valid])
  modules <- setdiff(unique(module[tree$order]), "Unassigned")
  eigengenes <- vapply(modules, function(label) {
    z <- scale(t(x[module == label, , drop = FALSE]))
    pc <- stats::prcomp(z, center = FALSE, scale. = FALSE, rank. = 1)$x[, 1L]
    if (sum(pc * rowMeans(z)) < 0) pc <- -pc
    unname(pc)
  }, numeric(ncol(x)))
  colnames(eigengenes) <- paste0("ME_", modules)

  metadata <- if (nzchar(spec$inputs$groups))
    tb_network_metadata(spec$inputs$groups, colnames(x), c("sample_id", "sample", "cell_id", "id"), engine)
  traits <- if (is.null(metadata)) list() else tb_wgcna_traits(metadata)
  correlations <- expand.grid(module = modules, trait = names(traits) %||% character(), stringsAsFactors = FALSE)
  correlations$samples <- integer(nrow(correlations))
  correlations$correlation <- correlations$pvalue <- rep(NA_real_, nrow(correlations))
  for (i in seq_len(nrow(correlations))) {
    a <- eigengenes[, paste0("ME_", correlations$module[i])]
    b <- traits[[correlations$trait[i]]]
    keep <- is.finite(b)
    correlations$samples[i] <- sum(keep)
    if (sum(keep) < 3L || stats::sd(a[keep]) == 0 || stats::sd(b[keep]) == 0) next
    test <- stats::cor.test(a[keep], b[keep], method = "pearson")
    correlations$correlation[i] <- unname(test$estimate)
    correlations$pvalue[i] <- test$p.value
  }
  correlations$padj <- stats::p.adjust(correlations$pvalue, "BH")
  engine$write_table(assignments, file.path(output, "wgcna_module_genes.csv"))
  engine$write_table(fit_table, file.path(output, "wgcna_soft_power.csv"))
  engine$write_table(correlations, file.path(output, "wgcna_module_trait.csv"))
  engine$write_table(data.frame(sample_id = colnames(x), eigengenes, check.names = FALSE),
    file.path(output, "wgcna_eigengenes.csv"))
  list(type = "wgcna", data = assignments,
    extras = list(tree = tree, fit = fit_table, power = power, correlations = correlations))
}

tb_cellcomm_builtin <- function(species) {
  # Compact single-gene panel. Multi-subunit complexes require their own model.
  # Sources: KEGG cytokine–receptor interactions, Reactome signaling, and PMC2193907 (MIF–CD74).
  data <- data.frame(
    pathway = c("CXCL", "CXCL", "CCL", "CCL", "CCL", "CX3C", "TNF", "TNF", "IL1", "IL6", "IFN-II", "TGF-beta",
      "CSF", "CSF", "CD40", "PD-1", "VEGF", "VEGF", "VEGF", "VEGF", "MIF", "EGF", "HGF", "KIT", "PDGF"),
    ligand = c("CXCL12", "CXCL9", "CCL2", "CCL5", "CCL19", "CX3CL1", "TNF", "TNF", "IL1B", "IL6", "IFNG", "TGFB1",
      "CSF1", "IL34", "CD40LG", "CD274", "VEGFA", "VEGFA", "VEGFB", "VEGFC", "MIF", "EGF", "HGF", "KITLG", "PDGFB"),
    receptor = c("CXCR4", "CXCR3", "CCR2", "CCR5", "CCR7", "CX3CR1", "TNFRSF1A", "TNFRSF1B", "IL1R1", "IL6R", "IFNGR1", "TGFBR1",
      "CSF1R", "CSF1R", "CD40", "PDCD1", "KDR", "FLT1", "FLT1", "FLT4", "CD74", "EGFR", "MET", "KIT", "PDGFRB"))
  if (species == "mouse") {
    mouse <- function(symbol) paste0(substr(symbol, 1L, 1L), tolower(substring(symbol, 2L)))
    data$ligand <- mouse(data$ligand)
    data$receptor <- mouse(data$receptor)
  }
  data
}

tb_cellcomm_match <- function(genes, requested, species) {
  stable <- sub("[.][0-9]+$", "", genes)
  ens <- grepl(if (species == "human") "^ENSG[0-9]+$" else "^ENSMUSG[0-9]+$", stable)
  entrez <- grepl("^[0-9]+$", genes)
  package <- if (species == "human") "org.Hs.eg.db" else "org.Mm.eg.db"
  annotation <- data.frame()
  if (any(ens | entrez) && requireNamespace(package, quietly = TRUE) && requireNamespace("AnnotationDbi", quietly = TRUE)) {
    database <- getExportedValue(package, package)
    symbols <- intersect(requested, AnnotationDbi::keys(database, keytype = "SYMBOL"))
    if (length(symbols)) annotation <- suppressMessages(AnnotationDbi::select(database, symbols,
      c("ENSEMBL", "ENTREZID"), keytype = "SYMBOL"))
  }
  result <- lapply(requested, function(name) {
    hits <- which(genes == name)
    if (!length(hits)) hits <- which(toupper(genes) == toupper(name))
    if (!length(hits) && grepl("^ENS[A-Z]*G[0-9]+([.][0-9]+)?$", name))
      hits <- which(stable == sub("[.][0-9]+$", "", name))
    if (!length(hits) && nrow(annotation)) {
      ref <- annotation[annotation$SYMBOL == name, , drop = FALSE]
      hits <- which((ens & stable %in% stats::na.omit(ref$ENSEMBL)) |
        (entrez & genes %in% stats::na.omit(ref$ENTREZID)))
    }
    c(gene_id = if (length(hits) == 1L) genes[hits] else NA_character_,
      status = if (length(hits) == 1L) "matched" else if (length(hits)) "ambiguous" else "missing")
  })
  as.data.frame(do.call(rbind, result), row.names = requested, stringsAsFactors = FALSE)
}

tb_cellcomm_bundle <- function(spec, engine, output) {
  p <- spec$params
  ids <- tb_matrix_group_ids(tb_read_preview(spec$inputs$groups, n = -1L, colClasses = "character"), spec$inputs$matrix)
  x <- tb_read_matrix(spec$inputs$matrix, list(matrix_transform = "none"), min_rows = 1L, sample_ids = ids)
  if (any(x < 0) || anyDuplicated(colnames(x))) stop("细胞通讯使用非负表达量和唯一细胞 ID。")
  metadata <- tb_network_metadata(spec$inputs$groups, colnames(x), c("cell_id", "cell", "id"), engine)
  columns <- tolower(names(metadata))
  field <- if (p$cellcomm_group_by == "auto") intersect(c("cluster", "group", "condition", "cohort"), columns)[1L]
    else p$cellcomm_group_by
  if (is.na(field) || !field %in% columns) stop("细胞元数据须包含所选 cluster、group、condition 或 cohort 列。")
  labels <- trimws(metadata[[match(field, columns)]])
  frequencies <- table(labels[nzchar(labels) & !is.na(labels)])
  eligible <- names(frequencies[frequencies >= p$cellcomm_min_cells])
  if (!length(eligible)) stop("所选分组中没有达到最少细胞数的组。")
  keep <- labels %in% eligible
  groups <- factor(labels[keep], levels = eligible)
  x <- x[, keep, drop = FALSE]

  builtin <- !nzchar(spec$inputs$lr_table)
  pairs <- if (builtin) tb_cellcomm_builtin(p$species) else tb_with_input(spec$inputs$lr_table, {
    data <- engine$read_table(spec$inputs$lr_table)
    names(data) <- tolower(names(data))
    if (!all(c("ligand", "receptor") %in% names(data)) || !nrow(data))
      stop("配体–受体表须包含 ligand 和 receptor 列。")
    if (!"pathway" %in% names(data)) data$pathway <- data$pathway_name %||% "Custom"
    data <- as.data.frame(lapply(data[c("pathway", "ligand", "receptor")], trimws), stringsAsFactors = FALSE)
    if (anyNA(data[c("ligand", "receptor")]) || any(!nzchar(data$ligand) | !nzchar(data$receptor)))
      stop("配体和受体 ID 须填写完整。")
    data$pathway[is.na(data$pathway) | !nzchar(data$pathway)] <- "Custom"
    unique(data)
  })
  matches <- tb_cellcomm_match(rownames(x), unique(c(pairs$ligand, pairs$receptor)), p$species)
  for (role in c("ligand", "receptor")) {
    pairs[[paste0(role, "_gene_id")]] <- matches[pairs[[role]], "gene_id"]
    pairs[[paste0(role, "_status")]] <- matches[pairs[[role]], "status"]
  }
  engine$write_table(pairs, file.path(output, "cellcomm_gene_matching.csv"))
  pairs <- pairs[complete.cases(pairs[c("ligand_gene_id", "receptor_gene_id")]), , drop = FALSE]
  pair_fields <- c("ligand", "receptor", "pathway", "ligand_gene_id", "receptor_gene_id")
  if (!nrow(pairs)) {
    engine$write_table(data.frame(pairs[pair_fields], sender = character(), receiver = character(),
      ligand_mean = numeric(), receptor_mean = numeric(), score = numeric(), pvalue = numeric(),
      padj = numeric(), sender_cells = integer(), receiver_cells = integer()),
      file.path(output, "cellcomm_interactions.csv"))
    engine$write_table(data.frame(pathway = character(), sender = character(), receiver = character(),
      pairs_tested = integer(), pairs_significant = integer(), total_score = numeric()),
      file.path(output, "cellcomm_pathway_summary.csv"))
    engine$write_manifest(list(status = "completed", note = "配体–受体表与表达矩阵无成对匹配。",
      matching_report = "cellcomm_gene_matching.csv"), file.path(output, "result_note.json"))
    return(NULL)
  }

  normalize <- p$cellcomm_expression_type == "counts" ||
    (p$cellcomm_expression_type == "auto" && all(x == round(x)))
  available <- unique(c(pairs$ligand_gene_id, pairs$receptor_gene_id))
  sizes <- if (normalize) pmax(colSums(x), 1) else NULL
  x <- x[available, , drop = FALSE]
  if (normalize) x <- log1p(sweep(x, 2L, sizes / 1e4, "/"))
  x <- t(x)
  index <- expand.grid(pair = seq_len(nrow(pairs)), sender = eligible, receiver = eligible, stringsAsFactors = FALSE)
  ligand <- cbind(match(index$sender, eligible), match(pairs$ligand_gene_id[index$pair], colnames(x)))
  receptor <- cbind(match(index$receiver, eligible), match(pairs$receptor_gene_id[index$pair], colnames(x)))
  group_n <- as.numeric(frequencies[eligible])
  get_means <- function(labels) {
    sums <- rowsum(x, as.integer(labels), reorder = TRUE)
    sums / group_n
  }
  means <- get_means(groups)
  scores <- means[ligand] * means[receptor]
  comparison <- scores * (1 - 8 * .Machine$double.eps)
  exceed <- integer(length(scores))
  set.seed(10429L)
  for (i in seq_len(p$cellcomm_permutations)) {
    permuted <- get_means(sample(groups))
    exceed <- exceed + (permuted[ligand] * permuted[receptor] >= comparison)
  }
  pvalue <- (exceed + 1) / (p$cellcomm_permutations + 1)
  interactions <- data.frame(pairs[index$pair, pair_fields],
    sender = index$sender, receiver = index$receiver, ligand_mean = means[ligand], receptor_mean = means[receptor],
    score = scores, pvalue = pvalue, padj = stats::p.adjust(pvalue, "BH"),
    sender_cells = group_n[ligand[, 1L]], receiver_cells = group_n[receptor[, 1L]])
  interactions <- interactions[order(interactions$pvalue, -interactions$score), , drop = FALSE]
  summary <- stats::aggregate(list(pairs_tested = rep(1L, nrow(interactions)),
    pairs_significant = as.integer(interactions$padj <= .05), total_score = interactions$score),
    interactions[c("pathway", "sender", "receiver")], sum)
  engine$write_table(interactions, file.path(output, "cellcomm_interactions.csv"))
  engine$write_table(summary, file.path(output, "cellcomm_pathway_summary.csv"))
  engine$write_manifest(list(species = p$species, reference = if (builtin) "biometa single-gene panel v1" else "uploaded table",
    citation_urls = if (builtin) c("https://www.kegg.jp/pathway/hsa04060", "https://www.kegg.jp/pathway/mmu04060",
      "https://reactome.org/content/detail/R-HSA-9936162", "https://pmc.ncbi.nlm.nih.gov/articles/PMC2193907/"),
    grouping = field, tested_cells = nrow(x), input_cells = length(labels), method = "cell_label_permutation",
    permutations = p$cellcomm_permutations, seed = 10429L, permutation_unit = "cell",
    adjustment = "BH across tested LR × sender × receiver",
    expression_scale = if (normalize) "log1p(counts per 10000)" else "provided expression"),
    file.path(output, "cellcomm_method.json"))
  list(type = "sc_cellcomm", data = interactions,
    extras = list(groups = eligible, top = p$cellcomm_top_pairs))
}

tb_wgcna_plots <- function(bundle, style, engine) {
  engine$require_packages(c("ggplot2", "patchwork"))
  fit <- bundle$extras$fit
  fit$signed_r2 <- -sign(fit$slope) * fit$r2
  theme <- engine$.plot_theme(style)
  make_fit_plot <- function(field, label) {
    plot <- ggplot2::ggplot(fit, ggplot2::aes(x = power, y = .data[[field]])) +
      ggplot2::geom_line(color = style$palette[1L], na.rm = TRUE) +
      ggplot2::geom_point(size = style$point_size, color = style$palette[1L], na.rm = TRUE) +
      ggplot2::geom_vline(xintercept = bundle$extras$power, linetype = "dashed", color = style$threshold_color) +
      ggplot2::scale_x_continuous(breaks = c(1, 5, 10, 15, 20)) +
      ggplot2::labs(x = "Soft-threshold power", y = label) + theme
    if (field == "signed_r2") plot <- plot +
      ggplot2::geom_hline(yintercept = .85, linetype = "dotted", color = style$threshold_color) +
      ggplot2::scale_y_continuous(limits = c(-1, 1))
    plot
  }
  power <- patchwork::wrap_plots(make_fit_plot("signed_r2", "Signed scale-free fit (R²)"),
    make_fit_plot("mean_connectivity", "Mean connectivity"), ncol = 2)

  tree <- bundle$extras$tree
  pos <- order(tree$order)
  centers <- numeric(nrow(tree$merge))
  segments <- lapply(seq_along(centers), function(i) {
    children <- tree$merge[i, ]
    x <- ifelse(children < 0L, pos[pmax(-children, 1L)], centers[pmax(children, 1L)])
    y <- ifelse(children < 0L, 0, tree$height[pmax(children, 1L)])
    centers[i] <<- mean(x)
    data.frame(x = c(x, x[1L]), xend = c(x, x[2L]), y = c(y, tree$height[i]), yend = tree$height[i])
  })
  strip <- data.frame(x = seq_along(pos), module = bundle$data$module[tree$order])
  strip_height <- max(tree$height, .05) * .035
  colors <- engine$.group_palette(unique(strip$module), c(Unassigned = style$na_color), palette = style$palette)
  dendrogram <- ggplot2::ggplot(do.call(rbind, segments), ggplot2::aes(x = x, y = y)) +
    ggplot2::geom_segment(ggplot2::aes(xend = xend, yend = yend), linewidth = .32) +
    ggplot2::geom_tile(data = strip, ggplot2::aes(x = x, y = -1.2 * strip_height, fill = module),
      inherit.aes = FALSE, height = strip_height, width = 1) +
    ggplot2::scale_fill_manual(values = colors) + ggplot2::scale_x_continuous(breaks = NULL) +
    ggplot2::labs(x = NULL, y = "TOM dissimilarity", fill = "Module") + theme
  correlations <- bundle$extras$correlations
  modules <- dendrogram
  if (nrow(correlations)) {
    heatmap <- ggplot2::ggplot(correlations, ggplot2::aes(trait, module, fill = correlation)) +
      ggplot2::geom_tile() +
      ggplot2::scale_fill_gradient2(low = style$low, mid = style$mid, high = style$high,
        limits = c(-1, 1), na.value = style$na_color) +
      ggplot2::labs(x = NULL, y = NULL, fill = "Pearson r") + theme +
      ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 35, hjust = 1))
    if (nrow(correlations) <= 60L) heatmap <- heatmap + ggplot2::geom_text(size = style$label_size,
      ggplot2::aes(label = ifelse(is.finite(correlation), sprintf("%.2f", correlation), "")))
    modules <- patchwork::wrap_plots(dendrogram, heatmap, ncol = 1, heights = c(1.2, 1))
  }
  list(wgcna_soft_threshold = power, wgcna_modules = modules)
}

tb_cellcomm_plots <- function(bundle, style, engine) {
  engine$require_packages("ggplot2")
  theme <- engine$.plot_theme(style)
  data <- bundle$data
  data$pair <- paste(data$ligand, data$receptor, sep = " / ")
  data$direction <- paste(data$sender, data$receiver, sep = " -> ")
  best <- head(unique(data$pair), bundle$extras$top)
  directions <- head(unique(data$direction[data$pair %in% best]), 20L)
  shown <- data[data$pair %in% best & data$direction %in% directions, , drop = FALSE]
  shown <- shown[!duplicated(shown[c("pair", "direction")]), , drop = FALSE]
  shown$pair <- factor(shown$pair, levels = rev(best))
  shown$direction <- factor(shown$direction, levels = directions)
  dot <- ggplot2::ggplot(shown, ggplot2::aes(direction, pair, size = score, color = -log10(pvalue))) +
    ggplot2::geom_point(alpha = style$point_alpha) +
    ggplot2::scale_color_gradient(low = style$low, high = style$high) +
    ggplot2::labs(x = "Sender -> receiver", y = "Ligand / receptor", size = "Score", color = "-log10(p)") +
    theme + ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 40, hjust = 1))

  eligible <- bundle$extras$groups
  theta <- seq(0, 2 * pi, length.out = length(eligible) + 1L)[-1L] + pi / 2
  vertices <- data.frame(group = eligible, x = cos(theta), y = sin(theta))
  shown <- shown[shown$score > 0, , drop = FALSE]
  edges <- if (nrow(shown)) stats::aggregate(score ~ sender + receiver, shown, sum) else NULL
  paths <- if (!is.null(edges)) do.call(rbind, lapply(seq_len(nrow(edges)), function(i) {
    a <- as.numeric(vertices[match(edges$sender[i], vertices$group), c("x", "y")])
    b <- as.numeric(vertices[match(edges$receiver[i], vertices$group), c("x", "y")])
    t <- seq(0, 1, length.out = 30L)
    if (edges$sender[i] == edges$receiver[i]) {
      tangential <- c(-a[2L], a[1L])
      start <- .98 * a - .035 * tangential
      control <- .62 * a + .35 * tangential
      end <- .93 * a + .035 * tangential
    } else {
      start <- .94 * a
      end <- .91 * b
      control <- (a + b) / 4 + .13 * c(b[2L] - a[2L], a[1L] - b[1L])
    }
    xy <- outer((1 - t)^2, start) + outer(2 * t * (1 - t), control) + outer(t^2, end)
    data.frame(x = xy[, 1L], y = xy[, 2L], edge = i, sender = edges$sender[i], score = edges$score[i])
  })) else NULL
  chord <- ggplot2::ggplot(vertices, ggplot2::aes(x = x, y = y))
  if (!is.null(paths)) chord <- chord + ggplot2::geom_path(data = paths,
    ggplot2::aes(group = edge, color = sender, linewidth = score), alpha = style$point_alpha,
    arrow = grid::arrow(length = grid::unit(2.2, "mm"), type = "closed")) +
    ggplot2::scale_linewidth_continuous(range = c(.25, 2))
  chord <- chord + ggplot2::geom_point(ggplot2::aes(color = group), size = style$point_size + 1) +
    ggplot2::geom_text(ggplot2::aes(x = 1.14 * x, y = 1.14 * y, label = group), size = style$label_size) +
    ggplot2::coord_equal(xlim = c(-1.32, 1.32), ylim = c(-1.26, 1.26), clip = "off") +
    ggplot2::scale_color_manual(values = engine$.group_palette(eligible, palette = style$palette)) +
    ggplot2::labs(color = "Sender", linewidth = "Total score") + engine$.plot_theme(style, void = TRUE)
  list(cellcomm_chord = chord, cellcomm_dotplot = dot)
}

tb_render_network_plots <- function(plots, style, output, engine) {
  # Stage conventional figure filenames, then promote to stable result names.
  staging <- tempfile("network_plot_", tmpdir = output)
  dir.create(staging)
  on.exit(unlink(staging, recursive = TRUE), add = TRUE)
  for (name in names(plots)) {
    paths <- engine$.save_ggplot_bundle(plots[[name]], staging, style)
    targets <- file.path(output, paste0(name, ".", tools::file_ext(paths)))
    if (!all(file.copy(paths, targets, overwrite = TRUE))) stop("无法保存图形：", name)
  }
}
