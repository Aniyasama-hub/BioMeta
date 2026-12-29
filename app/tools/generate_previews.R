# Run with Rscript --vanilla app/tools/generate_previews.R.
# Append --check to verify preview coverage without generating images.
script_location <- grep("^--file=", commandArgs(), value = TRUE)
app_root <- dirname(dirname(normalizePath(sub("^--file=", "", script_location[1L]),
  winslash = "/", mustWork = TRUE)))
source(file.path(app_root, "R", "toolbox.R"), encoding = "UTF-8")

menu_preview_paths <- function(root) {
  # Read the catalog expression without loading the Shiny app or opening a session.
  app <- parse(file.path(root, "app.R"), encoding = "UTF-8")
  entry <- vapply(app, function(expr)
    is.call(expr) && identical(expr[[1L]], as.name("<-")) &&
      identical(expr[[2L]], as.name("menu_catalog")), logical(1))
  stopifnot(sum(entry) == 1L)
  catalog <- tb_tool_catalog()
  menu <- eval(app[[which(entry)]], list(catalog = catalog))
  ids <- union(menu$id, catalog$id)
  previews <- ifelse(ids == "manual_heatmap", "custom_heatmap", ids)
  stats::setNames(file.path(root, "www", "catalog-previews", paste0(previews, ".png")), ids)
}

check_previews <- function(paths) {
  sizes <- file.size(paths)
  missing <- names(paths)[is.na(sizes) | sizes <= 0L]
  if (length(missing)) stop("Missing or empty previews: ", paste(missing, collapse = ", "))
  message(length(unique(paths)), " PNGs cover ", length(paths),
    " menu/tool IDs, with a shared custom/manual heatmap preview.")
}

write_matrix <- function(x, path) {
  utils::write.csv(data.frame(gene_id = rownames(x), x, check.names = FALSE),
    path, row.names = FALSE)
  path
}

bulk_inputs <- function(directory) {
  set.seed(137L)
  condition <- rep(c("Control", "Treatment"), each = 16L)
  samples <- paste0("S", seq_along(condition))
  genes <- paste0("Gene", seq_len(144L))
  baseline <- runif(length(genes), 35, 220)
  discriminant <- c(rep(-.55, 18L), rep(.55, 18L), rep(0, 108L))
  independent <- c(rep(0, 36L), rep(.36, 24L), rep(0, 84L))
  group_effect <- ifelse(condition == "Control", -1, 1) + rnorm(length(samples), sd = .29)
  mean_counts <- baseline * exp(outer(discriminant, group_effect) +
    outer(independent, rnorm(length(samples))))
  counts <- matrix(rnbinom(length(mean_counts), size = 38, mu = mean_counts),
    nrow = length(genes), dimnames = list(genes, samples))
  groups <- file.path(directory, "bulk-groups.csv")
  utils::write.csv(data.frame(Sample = samples, Group = condition), groups, row.names = FALSE)
  list(counts = write_matrix(counts, file.path(directory, "bulk-counts.csv")), groups = groups)
}

wgcna_inputs <- function(directory) {
  set.seed(221L)
  samples <- paste0("S", seq_len(30L))
  signal <- matrix(rnorm(length(samples) * 4L), ncol = 4L)
  module <- rep(1:4, each = 16L)
  genes <- paste0("Gene", seq_along(module))
  expression <- 7 + t(signal[, module]) + matrix(rnorm(length(genes) * length(samples),
    sd = .3), nrow = length(genes), dimnames = list(genes, samples))
  groups <- file.path(directory, "wgcna-traits.csv")
  utils::write.csv(data.frame(sample_id = samples, TraitA = signal[, 1L] - .8 * signal[, 4L],
    TraitB = signal[, 2L] + .3 * signal[, 4L], TraitC = signal[, 3L] - .5 * signal[, 1L]),
    groups, row.names = FALSE)
  list(matrix = write_matrix(expression, file.path(directory, "wgcna-expression.csv")), groups = groups)
}

single_cell_inputs <- function(directory) {
  set.seed(863L)
  population <- rep(seq_len(3L), each = 64L)
  cells <- paste0("Cell", seq_along(population))
  pairs <- c("CXCL12", "CXCR4", "CCL2", "CCR2", "VEGFA", "KDR", "MIF", "CD74")
  genes <- c(paste0("MT-", 1:4), pairs, paste0("Gene", 13:84))
  cohort <- sample(rep(c("A", "B"), each = length(cells) / 2L))
  capture <- ifelse(cohort == "A", 1, 1.25) * rgamma(length(cells), 10, 10)
  means <- outer(c(rep(.8, 4L), runif(length(genes) - 4L, .25, 2.4)), capture)
  for (i in seq_len(3L)) {
    features <- 12L + 15L * (i - 1L) + seq_len(15L)
    selected <- population == i
    means[features, selected] <- means[features, selected] + runif(sum(selected), 3, 7)
  }
  for (i in seq_along(pairs)) {
    selected <- population == c(1L, 2L, 3L, 1L, 2L, 3L, 1L, 3L)[i]
    means[4L + i, selected] <- means[4L + i, selected] + 8
  }
  low_quality <- sample(seq_along(cells), 39L)
  means[, low_quality] <- means[, low_quality] * .31
  means[1:4, low_quality] <- means[1:4, low_quality] + 4
  counts <- matrix(rpois(length(means), means), nrow = length(genes), dimnames = list(genes, cells))
  groups <- file.path(directory, "sc-cells.csv")
  utils::write.csv(data.frame(cell_id = cells, cohort = cohort, batch = rep(1:2, length.out = length(cells))),
    groups, row.names = FALSE)
  list(matrix = write_matrix(counts, file.path(directory, "sc-counts.csv")), groups = groups)
}

generate_previews <- function(root, destinations) {
  for (module in c("toolbox_analysis.R", "group_comparisons.R", "toolbox_render.R", "figure_layout.R")) {
    source(file.path(root, "R", module), encoding = "UTF-8")
  }
  scratch <- file.path(root, "tests", "_output")
  dir.create(scratch, recursive = TRUE, showWarnings = FALSE)
  stage <- tempfile("catalog-previews-", tmpdir = scratch)
  stopifnot(dir.create(stage))
  on.exit(unlink(stage, recursive = TRUE), add = TRUE)

  # Keep the worker's saved results and model cache outside the normal job library.
  preview_model <- function(cfg, engine, root, directory) {
    preview_engine <- list2env(as.list(engine, all.names = TRUE), parent = parent.env(engine))
    preview_engine$file_fingerprint <- function(paths)
      engine$file_fingerprint(file.path(root, "R", basename(paths)))
    tb_model(cfg, preview_engine, stage, directory)
  }
  worker <- tb_run_request
  environment(worker) <- list2env(list(tb_model = preview_model,
    tb_save_result_copy = function(...) invisible(NULL)), parent = environment(worker))

  style <- list(width = 4.8, height = 4, dpi = 100, formats = "png", background = "#FFFFFF",
    base_size = 12, legend_text_size = 9, legend_title_size = 10, legend_key_size = 3,
    point_size = 2, plot_margin = 2, group_a = "#4F7994", group_b = "#BC6656")
  run <- function(tool, inputs, params = list(), appearance = list()) {
    directory <- file.path(stage, tool)
    dir.create(file.path(directory, "inputs"), recursive = TRUE)
    worker(list(tool = tool, inputs = inputs, params = params,
      style = utils::modifyList(style, appearance)), root, directory)
  }
  compose <- function(images, columns, width, height) {
    panel_inputs <- stats::setNames(as.list(images), tb_panel_fields(length(images)))
    output <- tempfile("layout-", tmpdir = stage)
    dir.create(output)
    layout <- tb_prepare_figure(list(inputs = panel_inputs,
      params = list(panel_count = length(images), panel_columns = columns, panel_trim = 2)))
    appearance <- utils::modifyList(tb_default_settings(dirname(root))$style,
      list(width = width, height = height, dpi = style$dpi, formats = "png", panel_label_size = 14))
    tb_render_figure(layout, appearance, root, output)
    file.path(output, "figure.png")
  }

  bulk <- bulk_inputs(stage)
  ellipse <- list(pca_ellipse_2d = TRUE, pca_region_type = "prediction", pca_confidence = 85,
    pca_region_alpha = .17, legend_position = "bottom")
  multivariate <- list(pca_scale = TRUE, fit_type = "local")
  pls <- run("pls", bulk, multivariate, ellipse)
  oplsda <- run("oplsda", bulk, multivariate, ellipse)
  wgcna <- run("wgcna", wgcna_inputs(stage), list(wgcna_min_module_size = 9L),
    list(low = "#4879A5", mid = "#FAF8F5", high = "#C97060", label_size = 3))

  cells <- single_cell_inputs(stage)
  qc_style <- list(width = 5.9, legend_position = "none", gradient = "#5E849D;#D28875")
  qc <- run("sc_qc", cells, list(sc_cohort_mode = "multi"), qc_style)
  filtered <- run("sc_filter", cells, list(min_genes = 30L, min_umi = 55L, max_mt_pct = 16), qc_style)
  cell_outputs <- function(path) list(matrix = file.path(path, "sc_counts.csv"),
    groups = file.path(path, "sc_cells.csv"))
  embedding <- list(sc_n_neighbors = 16L, sc_n_pcs = 10L, sc_umap_levels = 1L)
  umap <- run("sc_umap", cell_outputs(filtered), embedding,
    list(point_size = 2.5, gradient = "#4D7F9B;#D48961;#749576;#8C6B9D"))
  trajectory <- run("sc_trajectory", cell_outputs(umap), embedding, list(point_size = 2.5))
  communication <- run("sc_cellcomm", cell_outputs(umap),
    list(species = "human", cellcomm_group_by = "cohort", cellcomm_top_pairs = 4L),
    list(width = 5.5, low = "#4F7EA7", high = "#B75242"))

  single_cell_panels <- c(
    sc_qc = file.path(qc, "sc_qc_comparison.png"),
    sc_filter = file.path(filtered, "sc_filter_qc.png"),
    sc_umap = file.path(umap, "sc_umap_L1.png"),
    sc_trajectory = file.path(trajectory, "embedding", "sc_trajectory_embedding.png")
  )
  previews <- c(
    pls = file.path(pls, "pls_scores.png"),
    oplsda = compose(file.path(oplsda, c("oplsda_scores.png", "oplsda_splot/oplsda_splot.png")), 2L, 8.4, 4),
    wgcna = file.path(wgcna, "wgcna_modules.png"),
    single_cell_panels,
    sc_cellcomm = file.path(communication, "cellcomm_dotplot.png"),
    sc_workflow = compose(single_cell_panels, 2L, 8.4, 6.5)
  )
  invalid <- is.na(file.size(previews)) | file.size(previews) <= 0L
  if (any(invalid)) stop("Worker did not render: ", paste(previews[invalid], collapse = ", "))
  output <- destinations[names(previews)]
  stopifnot(!anyNA(output), all(file.copy(previews, output, overwrite = TRUE)))
}

destinations <- menu_preview_paths(app_root)
if (!"--check" %in% commandArgs(trailingOnly = TRUE)) generate_previews(app_root, destinations)
check_previews(destinations)
