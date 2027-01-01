# Run with Rscript --vanilla app/tools/generate_previews.R.
# Append --check to verify coverage, or --metabolomics-only / --single-cell-only to refresh a subset.
script_location <- grep("^--file=", commandArgs(), value = TRUE)
app_root <- dirname(dirname(normalizePath(sub("^--file=", "", script_location[1L]),
  winslash = "/", mustWork = TRUE)))
source(file.path(app_root, "R", "toolbox.R"), encoding = "UTF-8")

menu_preview_paths <- function(root) {
  # Read the catalog expression without loading the Shiny app or opening a session.
  app <- parse(file.path(root, "app.R"), encoding = "UTF-8")
  assignment <- function(name) {
    entry <- vapply(app, function(expr) is.call(expr) && identical(expr[[1L]], as.name("<-")) &&
      identical(expr[[2L]], as.name(name)), logical(1))
    stopifnot(sum(entry) == 1L)
    app[[which(entry)]]
  }
  catalog <- eval(assignment("catalog"))
  menu <- eval(assignment("menu_catalog"), list(catalog = catalog))
  ids <- union(menu$id, intersect(catalog$id, "manual_heatmap"))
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

metab_preview_inputs <- function(stage) {
  set.seed(1229)
  compounds <- c(
    Glucose = "C00031", "Glucose 6-phosphate" = "C00092", "Fructose 6-phosphate" = "C00085",
    "Fructose 1,6-bisphosphate" = "C00354", "Glyceraldehyde 3-phosphate" = "C00118",
    "Phosphoenolpyruvate" = "C00074", Pyruvate = "C00022", Lactate = "C00186",
    Citrate = "C00158", Isocitrate = "C00311", "2-Oxoglutarate" = "C00026",
    Succinate = "C00042", Fumarate = "C00122", Malate = "C00149", Oxaloacetate = "C00036",
    Glutamate = "C00025", Aspartate = "C00049", Glycine = "C00037",
    Serine = "C00065", Alanine = "C00041", Valine = "C00183", Leucine = "C00123",
    Palmitate = "C00249", Ribose = "C00121")
  groups <- rep(c("Control", "Treatment"), each = 5L)
  samples <- paste0(rep(c("C", "T"), each = 5L), 1:5)
  baseline <- seq(6, 10, length.out = length(compounds))
  effect <- c(2, 2.2, 1.5, 1.8, -1.8, -2.1, -2, 1.8, 1.3, 1.3, 1.2, -1.4, -1.2, -1.3, rep(0, 10))
  log_values <- outer(baseline, rep(1, length(samples))) + outer(effect, groups == "Treatment") +
    matrix(stats::rnorm(length(compounds) * length(samples), sd = .18), nrow = length(compounds))
  dimnames(log_values) <- list(NULL, samples)
  matrix_file <- file.path(stage, "metab_quant.csv")
  groups_file <- file.path(stage, "metab_groups.csv")
  utils::write.csv(data.frame(feature_id = paste0("M", seq_along(compounds)), standard_name = names(compounds),
    kegg_compound_id = unname(compounds), round(2^log_values, 2), check.names = FALSE), matrix_file, row.names = FALSE)
  utils::write.csv(data.frame(sample_id = samples, condition = groups), groups_file, row.names = FALSE)
  list(matrix = matrix_file, groups = groups_file)
}

advanced_cell_inputs <- function(stage) {
  set.seed(381)
  genes <- unique(c(unlist(tb_sc_core_metabolic_sets(), use.names = FALSE), tb_sc_tf_network("")$target,
    "CD3D", "CD3E", "TRAC", "CD247", "MS4A1", "CD79A", "CD79B", "CD19"))
  ids <- paste0("Cell", seq_len(144L))
  unit <- rep(seq_len(12L), each = 12L)
  group <- rep(c("Reference", "Case"), each = 72L)
  cell_type <- rep(rep(c("T cell", "B cell"), each = 6L), 12L)
  clinical <- data.frame(sample_id = paste0("Patient", seq_len(16L)),
    condition = rep(c("Reference", "Case"), each = 8L), time = c(18:25, 2:9), status = rep(c(1, 1, 0, 1), 4))
  meta <- data.frame(cell_id = ids, donor_id = paste0("Donor", unit), condition = group,
    batch = rep(c("Batch 1", "Batch 2"), each = 3L, length.out = length(ids)),
    cluster = ifelse(cell_type == "T cell", "T", "B"), cell_type = cell_type)
  x <- matrix(rpois(length(genes) * length(ids), 3), length(genes), dimnames = list(genes, ids))
  x[unlist(tb_sc_core_metabolic_sets()["Glycolysis"]), group == "Case"] <-
    x[unlist(tb_sc_core_metabolic_sets()["Glycolysis"]), group == "Case"] + 10L
  for (type in c("T cell", "B cell")) {
    g <- if (type == "T cell") c("CD3D", "CD3E", "TRAC", "CD247") else c("MS4A1", "CD79A", "CD79B", "CD19")
    x[g, cell_type == type] <- x[g, cell_type == type] + 13L
  }
  ext <- matrix(rnorm(length(genes) * nrow(clinical), 3, 1), length(genes),
    dimnames = list(genes, clinical$sample_id))
  hit <- c("PKM", "LDHA", "HK2", "VEGFA")
  ext[hit, 9:16] <- ext[hit, 9:16] + 1.7
  cells <- list(matrix = write_matrix(x, file.path(stage, "cell-advanced.csv")),
    groups = file.path(stage, "cell-advanced-meta.csv"))
  external <- list(matrix = write_matrix(ext, file.path(stage, "clinical-expression.csv")),
    groups = file.path(stage, "clinical-meta.csv"))
  utils::write.csv(meta, cells$groups, row.names = FALSE)
  utils::write.csv(clinical, external$groups, row.names = FALSE)
  list(cells = cells, external = external, counts = x, meta = meta, targets = hit)
}

advanced_previews <- function(stage, run) {
  data <- advanced_cell_inputs(stage)
  targets <- list(target_genes = paste(data$targets, collapse = ","), sc_top = 4L)
  annotation <- run("sc_annotate", data$cells)
  lisi <- run("sc_lisi", data$cells, list(sc_lisi_k = 14L))
  corr <- run("sc_feature_corr", data$cells, targets)
  tf <- run("sc_tf_regulon", data$cells, list(sc_top = 5L))
  metabolism <- run("sc_metabolism", data$cells, list(reference_offline = TRUE, sc_top = 6L))
  external <- run("sc_external_val", data$external,
    c(targets, list(control = "Reference", treatment = "Case")), list(width = 6))
  survival <- run("survival", data$external, list(target_gene = "LDHA"))
  c(sc_annotate = file.path(annotation, "sc_marker_dotplot.png"),
    sc_lisi = file.path(lisi, "integration_metrics.png"),
    sc_feature_corr = file.path(corr, "sc_feature_scatter.png"),
    sc_tf_regulon = file.path(tf, "sc_tf_heatmap.png"),
    sc_metabolism = file.path(metabolism, "sc_metabolism_dotplot.png"),
    sc_external_val = file.path(external, "sc_external_roc.png"),
    survival = file.path(survival, "survival_km.png"))
}

generate_previews <- function(root, destinations, metabolomics_only = FALSE, single_cell_only = FALSE) {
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

  # Isolate the public reference cache from the workstation's configured cache.
  reference_dir <- Sys.getenv("BIOMETA_REFERENCE_DIR", unset = NA_character_)
  Sys.setenv(BIOMETA_REFERENCE_DIR = file.path(stage, "references"))
  on.exit(if (is.na(reference_dir)) Sys.unsetenv("BIOMETA_REFERENCE_DIR")
    else Sys.setenv(BIOMETA_REFERENCE_DIR = reference_dir), add = TRUE)

  if (single_cell_only) {
    previews <- advanced_previews(stage, run)
  } else {
    previews <- metabolomics_previews(stage, run, compose)
    if (!metabolomics_only)
      previews <- c(previews, existing_previews(stage, run, compose), advanced_previews(stage, run))
  }
  invalid <- is.na(file.size(previews)) | file.size(previews) <= 0L
  if (any(invalid)) stop("Worker did not render: ", paste(previews[invalid], collapse = ", "))
  output <- destinations[names(previews)]
  stopifnot(!anyNA(output), all(file.copy(previews, output, overwrite = TRUE)))
}

metabolomics_previews <- function(stage, run, compose) {
  metab <- metab_preview_inputs(stage)
  annotated <- run("metab_annotate", metab["matrix"], list(reference_offline = TRUE))
  dem <- run("metab_diff", list(matrix = file.path(annotated, "metabolites_annotated.csv"),
    groups = metab$groups), list(metab_norm = "none", vip_cutoff = .6))
  deg_file <- file.path(dem, "metab_deg_all.csv")
  pathways <- list(target_pathways = "map00010,map00020", pathway_top = 2L)
  kegg <- run("metab_kegg", list(deg = deg_file), pathways, list(width = 6))
  map <- run("metab_pathway_map", list(deg = deg_file, matrix = file.path(dem, "metab_normalized.csv"),
    groups = metab$groups), pathways, list(width = 8, height = 5))
  kegg_metrics <- jsonlite::read_json(file.path(kegg, "metrics.json"))
  map_metrics <- jsonlite::read_json(file.path(map, "metrics.json"))
  if (kegg_metrics$impact_computed < 1L || map_metrics$edges < 1L)
    stop("KEGG reference data did not yield enrichment topology and a reaction network.")
  metab_panels <- c(
    metab_annotate = file.path(annotated, "metab_annotation_coverage.png"),
    metab_diff = file.path(dem, "metab_volcano.png"),
    metab_kegg = file.path(kegg, "metab_kegg_impact.png"),
    metab_pathway_map = file.path(map, "metab_pathway_map.png"))
  c(metab_panels, metabolomics = compose(metab_panels, 2L, 9, 7))
}

existing_previews <- function(stage, run, compose) {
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
  c(
    pls = file.path(pls, "pls_scores.png"),
    oplsda = compose(file.path(oplsda, c("oplsda_scores.png", "oplsda_splot/oplsda_splot.png")), 2L, 8.4, 4),
    wgcna = file.path(wgcna, "wgcna_modules.png"),
    single_cell_panels,
    sc_cellcomm = file.path(communication, "cellcomm_dotplot.png"),
    sc_workflow = compose(single_cell_panels, 2L, 8.4, 6.5)
  )
}

destinations <- menu_preview_paths(app_root)
flags <- commandArgs(trailingOnly = TRUE)
if (!"--check" %in% flags) generate_previews(app_root, destinations,
  metabolomics_only = "--metabolomics-only" %in% flags, single_cell_only = "--single-cell-only" %in% flags)
check_previews(destinations)
