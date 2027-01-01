#!/usr/bin/env Rscript

cli_load <- function(root) {
  modules <- c("toolbox", "toolbox_analysis", "workbench_settings", "bulk_workflow",
    "group_comparisons", "network_import", "string_reference", "immune", "public_pathways",
    "toolbox_render", "general_plots", "general_plot_render", "figure_layout")
  for (module in modules) source(file.path(root, "R", paste0(module, ".R")), encoding = "UTF-8")
  # A CLI job has an explicit destination independent of the Shiny export preference.
  assign("tb_save_result_copy", function(root, directory) invisible(NULL), envir = globalenv())
}

cli_options <- function(args, required, optional = character(), flags = character()) {
  result <- list()
  while (length(args)) {
    key <- substring(args[1L], 3L)
    if (!startsWith(args[1L], "--") || !key %in% c(required, optional, flags) || key %in% names(result))
      stop("Invalid or duplicate option: ", args[1L])
    if (key %in% flags) {
      result[[key]] <- TRUE
      args <- args[-1L]
      next
    }
    if (length(args) < 2L || startsWith(args[2L], "--") || !nzchar(args[2L]))
      stop("Missing value for option: ", args[1L])
    result[[key]] <- args[2L]
    args <- args[-c(1L, 2L)]
  }
  missing <- setdiff(required, names(result))
  if (length(missing)) stop("Missing option: ", paste0("--", missing, collapse = ", "))
  result
}

cli_object <- function(value) {
  if (!is.list(value) || (length(value) && (is.null(names(value)) ||
      any(!nzchar(names(value))) || anyDuplicated(names(value)))))
    stop("Expected a JSON object with unique field names.")
  value
}

cli_read_params <- function(value) {
  if (is.null(value)) return(list())
  tryCatch({
    if (startsWith(trimws(value), "{")) jsonlite::fromJSON(value, simplifyVector = FALSE)
    else jsonlite::read_json(value)
  }, error = function(e) stop("Could not read --params as a JSON object or file: ", conditionMessage(e)))
}

cli_params <- function(value) {
  payload <- cli_object(value)
  sections <- c("inputs", "params", "style")
  flat <- payload[setdiff(names(payload), sections)]
  nested <- if ("params" %in% names(payload)) cli_object(payload$params) else list()
  if (length(intersect(names(flat), names(nested)))) stop("Analysis parameters are specified twice.")
  list(inputs = if ("inputs" %in% names(payload)) cli_object(payload$inputs) else list(),
    params = c(flat, nested),
    style = if ("style" %in% names(payload)) cli_object(payload$style) else list())
}

cli_fields <- function(values, defaults, section, arrays = character()) {
  unknown <- setdiff(names(values), names(defaults))
  if (length(unknown)) stop("Unknown ", section, " field: ", paste(unknown, collapse = ", "))
  for (name in names(values)) {
    value <- values[[name]]
    default <- defaults[[name]]
    if (name == "marker_dict" && section == "params" && is.list(value)) {
      cli_object(value)
      next
    }
    is_array <- name %in% arrays
    if (is_array && is.list(value) && is.null(names(value)) &&
        all(vapply(value, function(x) is.character(x) && length(x) == 1L, logical(1))))
      value <- as.character(unlist(value, use.names = FALSE))
    valid <- switch(typeof(default), logical = is.logical(value),
      integer = is.numeric(value) && all(is.finite(value)) && all(value == floor(value)),
      double = is.numeric(value) && all(is.finite(value)), character = is.character(value))
    if (!isTRUE(valid) || anyNA(value) || (!is_array && length(value) != 1L))
      stop("Invalid ", section, " value: ", name)
    values[[name]] <- value
  }
  values
}

cli_defaults <- function(tool, root) {
  defaults <- tb_default_settings(dirname(root))
  defaults$tool <- tool
  if (tool %in% c("sc_tf_regulon", "sc_metabolism", "sc_external_val"))
    defaults$params[c("control", "treatment")] <- list("", "")
  defaults$params$downstream_input <- tool %in% c("volcano", "go", "kegg", "gsea")
  if (tool == "go") defaults$params$pathway_top <- 5L
  defaults
}

cli_primary_input <- function(spec) {
  switch(spec$tool,
    metab_kegg = if (nzchar(spec$inputs$deg)) "deg" else "matrix",
    metab_pathway_map = "matrix",
    figure_layout = "panel_01",
    circos = "chromosomes",
    network = switch(spec$params$network_mode, files = "nodes", results = "deg", "counts"),
    volcano =, go =, kegg =, gsea = if (tb_use_processed(spec) || nzchar(spec$inputs$deg)) "deg" else "counts",
    heatmap =, custom_heatmap =, manual_heatmap =, gsva =
      if (tb_use_processed(spec) || tb_selected_matrix(spec) ||
          (tb_annotated_mode(spec) && spec$params$heatmap_input_mode != "standard")) "matrix" else "counts",
    if (spec$tool %in% c(tb_sc_tools, tb_general_tools, "matrix_pca", "matrix_heatmap",
        "immune", "wgcna", "sc_cellcomm", tb_extension_tools)) "matrix" else "counts")
}

cli_parameter_schema <- function(spec) {
  tool <- spec$tool
  model <- c("control", "treatment", "group_mode", "group_subset", "min_count", "min_samples",
    "alpha", "fit_type", "use_batch", "covariates")
  selection <- c("padj", "log2fc", "direction", "gene_id_column", "gene_name_column")
  clustering <- c("heatmap_top", "row_scale", "cluster_rows", "cluster_columns", "column_cluster_mode",
    "distance", "linkage")
  heatmap <- c("downstream_input", "heatmap_input_mode", "heatmap_filtered_deg", "matrix_use_groups",
    "matrix_transform", "log_pseudocount", clustering, selection)
  annotation <- c("annotation_mode", "annotation_source", "annotation_input", "annotation_terms", "pathway_cluster")
  pathways <- c("downstream_input", "pathway_source", "database_version", "gmt_id_type", "min_set_size",
    "max_set_size", "pathway_top", "gsea_sort", "gsea_order", "go_ontology")
  ora <- c("ora_fdr", "ora_filter_mode", "ora_p_column", "ora_effect_column", "ora_result_metric")
  targets <- c("target_pathway_input", "target_pathways", "pathway_terms")
  qc <- c("min_genes", "min_umi", "max_mt_pct", "max_genes", "sc_qc_method", "sc_cohort_mode")
  fields <- switch(tool,
    pca = c(model, "pca_top", "pca_scale", "labels"),
    pls = c(model, "pca_top", "pca_scale", "pls_ncomp", "labels"),
    oplsda = c(model, "pca_top", "pca_scale", "opls_ortho", "labels"),
    deg = c(model, selection),
    volcano = c(model, selection, "downstream_input", "labels", "target_text"),
    heatmap = c(model, heatmap, annotation, "heatmap_kind", "heatmap_mode"),
    custom_heatmap = c(model, heatmap, "custom_transform"),
    manual_heatmap = c(model, heatmap, annotation),
    go = c(model, selection, pathways, ora, targets, "go_output_scope"),
    kegg = c(model, selection, pathways, ora, targets, "kegg_maps"),
    gsea = c(model, selection, pathways, "pathway_id"),
    gsva = c(model, selection, pathways, targets, clustering),
    network = c(model, selection, "network_mode", "network_layout", "network_score_scale", "ppi_score",
      "ppi_require_edges", "ppi_reference"),
    matrix_pca = c("matrix_use_groups", "matrix_transform", "log_pseudocount", "pca_scale", "labels"),
    matrix_heatmap = setdiff(heatmap, c("downstream_input", selection)),
    immune = c(clustering, "immune_source", "immune_terms", "immune_min_genes", "database_version", "gmt_id_type"),
    sc_qc = qc,
    sc_filter = c(qc, "sc_doublet_method", "sc_doublet_rate"),
    sc_umap = c("sc_norm_method", "sc_batch_method", "sc_dimred_method", "sc_cluster_method",
      "sc_n_pcs", "sc_resolution", "sc_n_neighbors", "sc_umap_levels", "sc_level2_cluster", "sc_level3_cluster"),
    sc_trajectory = c("sc_norm_method", "sc_trajectory_method", "sc_root_cluster"),
    sc_cellcomm = c("cellcomm_expression_type", "cellcomm_permutations", "cellcomm_min_cells",
      "cellcomm_top_pairs", "cellcomm_group_by"),
    wgcna = c("wgcna_top_genes", "wgcna_network_type", "wgcna_min_module_size"),
    figure_layout = c("panel_count", "panel_columns", "panel_trim"),
    sankey = "sankey_gap",
    kmeans = c("kmeans_k", "kmeans_seed", "kmeans_scale"),
    beeswarm = c("beeswarm_log", "beeswarm_box"),
    radar = "radar_normalize",
    character())
  if (tool %in% tb_extension_tools) fields <- tb_extension_parameters(tool)
  choices <- list(species = unname(tb_species_choices), direction = c("all", "up", "down"),
    fit_type = c("parametric", "local", "mean"),
    group_mode = c("pair", if (tool %in% c("pca", "pls", "heatmap", "custom_heatmap")) "joint"
      else if (tool != "manual_heatmap") c("reference", "all_pairs")),
    heatmap_kind = c("expression", "annotated"), heatmap_mode = c("deg", "variable"),
    heatmap_input_mode = c("standard", "targets", "prefiltered"),
    matrix_transform = c("none", "log2"), custom_transform = c("none", "log2", "log_cpm", "vst"),
    column_cluster_mode = c("within", "global"), distance = c("pearson", "spearman", "euclidean", "manhattan"),
    linkage = c("complete", "average", "single", "ward.D2"),
    annotation_mode = c("manual", "auto"), annotation_source = c("go", "kegg", "reactome", "custom"),
    annotation_input = c("auto", "text", "table"), target_pathway_input = c("auto", "text", "table"),
    pathway_source = c("auto", unname(tb_pathway_sources(tool))), gmt_id_type = c("SYMBOL", "gene_id"),
    go_ontology = c("BP", "CC", "MF", "ALL"), go_output_scope = c("both", "combined", "single"),
    kegg_maps = c("off", "displayed", "significant"), ora_result_metric = c("padj", "FDR", "pvalue"),
    ora_filter_mode = c("auto", "both", "probability", "effect"),
    gsea_sort = c("padj", "FDR", "pvalue", "pval",
      if (tool %in% c("go", "kegg")) c("gene_ratio", "count"), if (tool == "gsva") "logFC"),
    gsea_order = c("asc", "desc"), immune_source = c("auto", "cell", "state", "disease", "go", "kegg", "custom"),
    network_mode = c("files", "results", "deg"), network_layout = c("fr", "kk", "circle", "grid"),
    network_score_scale = c("auto", "unit", "thousand"),
    sc_cohort_mode = c("single", "multi"), sc_qc_method = c("threshold", "MAD"),
    sc_doublet_method = c("none", "pANN_kNN", "scDblFinder"),
    sc_norm_method = c("LogNormalize", "edgeR_TMM", "SCTransform"),
    sc_batch_method = c("none", "limma", "Harmony"), sc_dimred_method = c("UMAP", "tSNE", "PCA"),
    sc_cluster_method = c("Louvain", "Leiden", "Walktrap"),
    sc_trajectory_method = c("MST_Diffusion", "Slingshot", "Monocle3"),
    wgcna_network_type = c("signed", "unsigned"),
    cellcomm_expression_type = c("auto", "counts", "normalized"),
    cellcomm_group_by = c("auto", "cluster", "group", "condition", "cohort"),
    sc_expression_scale = c("linear", "log1p", "log2p1"),
    sc_score_input = c("counts", "normalized"), sc_score_method = c("rank_auc", "ssgsea"),
    sc_roc_direction = c("higher", "lower"),
    sc_marker_test = c("wilcoxon", "welch"), survival_cutoff = c("median", "best"),
    ion_mode = c("positive", "negative", "none"), metab_norm = c("tic", "median", "none"),
    metab_scaling = c("pareto", "auto", "none"), metab_test = c("welch", "wilcoxon"),
    metab_p_metric = c("FDR", "pvalue"))
  arrays <- c("group_subset", "model_groups", "go_ontology", "immune_terms", "target_genes")
  values <- spec$params[intersect(c("species", fields), names(spec$params))]
  definitions <- lapply(names(values), function(key) {
    value <- values[[key]]
    type <- if (key %in% arrays) "string_or_array" else switch(typeof(value),
      logical = "boolean", integer = "integer", double = "number", character = "string")
    if (key == "marker_dict") type <- "string_or_object"
    definition <- list(type = type, default = value)
    if (!is.null(choices[[key]])) definition$choices <- as.list(choices[[key]])
    definition
  })
  if (!length(definitions)) return(structure(list(), names = character()))
  stats::setNames(definitions, names(values))
}

cli_schema <- function(tool, catalog, root) {
  spec <- cli_defaults(tool, root)
  primary <- cli_primary_input(spec)
  resolved <- tb_normalize_spec(spec, root)
  active <- tb_active_inputs(resolved)
  optional <- intersect(active, c("volcano_targets", "pathway_names",
    if (tool %in% c(tb_sc_tools, "wgcna")) "groups", if (tool == "sc_cellcomm") "lr_table",
    if (tool %in% tb_pathway_tools && resolved$params$pathway_source != "custom") "gmt",
    if (tool == "circos") c("features", "links"),
    if (tool %in% c("sc_annotate", tb_sc_advanced_tools)) c("targets", "embedding_before", "embedding_after", "tf_network"),
    if (tool == "sc_metabolism") "gmt", if (tool %in% c("metab_kegg", "metab_pathway_map")) "deg"))
  style <- lapply(tb_style_schema(tool), function(section) {
    for (key in names(section)) {
      section[[key]]$default <- spec$style[[key]]
      if (!is.null(section[[key]]$choices))
        section[[key]]$choices <- as.list(unname(section[[key]]$choices))
    }
    section
  })
  style[["formats"]] <- list(type = "string_or_array", default = spec$style$formats,
    choices = as.list(c("png", "svg", "tiff", "pdf")))
  list(status = "ok", tool = tool, metadata = as.list(catalog[catalog$id == tool, , drop = FALSE]),
    inputs = list(primary = primary, required_with_defaults = as.list(setdiff(active, c(primary, optional))),
      optional_with_defaults = as.list(optional)),
    params = cli_parameter_schema(spec), style = style, palettes = as.list(c("default", names(tb_palettes()))),
    error_code = NULL)
}

cli_input_path <- function(path) {
  if (!file.exists(path) || dir.exists(path))
    tb_fail("BW-I01", "Input file was not found.", path)
  normalizePath(path, winslash = "/", mustWork = TRUE)
}

cli_config_spec <- function(tool, config, root) {
  defaults <- cli_defaults(tool, root)
  params <- cli_fields(config$params, defaults$params, "params",
    arrays = c("group_subset", "model_groups", "go_ontology", "immune_terms", "target_genes"))
  inputs <- cli_fields(config$inputs, defaults$inputs, "inputs")
  style <- cli_fields(config$style, defaults$style, "style", arrays = "formats")
  # Preserve engine defaults for all settings except CLI input routing and GO top N.
  list(tool = tool, inputs = utils::modifyList(defaults$inputs, inputs),
    params = utils::modifyList(defaults$params, params), style = style)
}

cli_validate_spec <- function(spec, root, supplied = character()) {
  spec <- tb_normalize_spec(spec, root)
  active <- tb_active_inputs(spec)
  unused <- setdiff(supplied, intersect(active, names(Filter(nzchar, spec$inputs))))
  if (length(unused)) stop("Input is not used in this mode: ", paste(unused, collapse = ", "))
  spec$inputs[setdiff(names(spec$inputs), active)] <- ""
  spec$inputs <- lapply(spec$inputs, function(path) if (nzchar(path)) cli_input_path(path) else "")
  tb_validate_inputs(spec, root)
  spec
}

cli_run_spec <- function(tool, options, root) {
  config <- cli_params(cli_read_params(options$params))
  spec <- cli_config_spec(tool, config, root)
  primary <- if (tool == "sc_lisi" && (nzchar(spec$inputs$matrix) ||
      (nzchar(spec$inputs$embedding_before) && !nzchar(spec$inputs$embedding_after)))) "embedding_after"
    else if (tool == "metab_pathway_map" && nzchar(spec$inputs$matrix)) "deg"
    else if (tool %in% c("metab_kegg", "metab_pathway_map")) "matrix" else cli_primary_input(spec)
  if (nzchar(spec$inputs[[primary]])) stop("Use --input for the ", primary, " file.")
  spec$inputs[[primary]] <- options$input
  spec <- cli_validate_spec(spec, root, c(primary, names(Filter(nzchar, config$inputs))))
  if (tool == "metab_pathway_map" && !nzchar(spec$inputs$deg)) {
    sibling <- file.path(dirname(spec$inputs$matrix), "metab_normalized.csv")
    if (sibling != spec$inputs$matrix && file.exists(sibling)) {
      samples <- tb_metab_groups(spec$inputs$groups, spec$params)
      columns <- tb_metab_sample_columns(tb_metab_table(spec$inputs$matrix), samples)
      if (anyNA(columns) || anyDuplicated(columns)) {
        spec$inputs$deg <- spec$inputs$matrix
        spec$inputs$matrix <- cli_input_path(sibling)
      }
    }
  }
  spec
}

cli_out_dir <- function(path) {
  path <- cli_open_output(path)
  if (length(list.files(path, all.files = TRUE, no.. = TRUE))) stop("--out must be an empty directory.")
  path
}

cli_open_output <- function(path) {
  if (!dir.exists(path) && !dir.create(path, recursive = TRUE, showWarnings = FALSE))
    stop("Could not create --out: ", path)
  normalizePath(path, winslash = "/", mustWork = TRUE)
}

cli_read_job <- function(path) {
  if (!dir.exists(path) || !file.exists(file.path(path, "request.rds")))
    tb_fail("BW-I01", "Expected a BioWorkbench job containing request.rds.", path)
  directory <- normalizePath(path, winslash = "/", mustWork = TRUE)
  if (!identical(tb_read_status(directory)$status, "completed"))
    stop("Expected a completed BioWorkbench job.")
  list(directory = directory, spec = readRDS(file.path(directory, "request.rds")))
}

cli_redraw_spec <- function(job, options, root) {
  spec <- tb_normalize_spec(job$spec, root)
  if (!any(file.exists(file.path(job$directory, c("render.rds", "batch.rds")))))
    stop("This job has no saved render.rds or batch.rds for redraw.")
  if (!is.null(options$palette)) {
    names <- names(tb_palettes())
    name <- options$palette
    if (!name %in% c("default", names)) {
      aliases <- sub("（.*$", "", sub("^.* · ", "", names))
      match <- match(tolower(name), tolower(aliases))
      if (is.na(match)) stop("Unknown palette. See the palettes in biometa schema.")
      name <- names[match]
    }
    palette <- if (name == "default") {
      defaults <- cli_defaults(spec$tool, root)$style
      defaults[intersect(names(defaults), unique(c("gradient", names(tb_palettes()[[1L]]))))]
    } else tb_palette_style(name)
    spec$style <- utils::modifyList(spec$style, palette)
  }
  dimensions <- intersect(c("width", "height", "dpi"), names(options))
  if (spec$tool == "figure_layout" && any(dimensions %in% c("width", "height")))
    spec$style$panel_paper <- "custom"
  for (key in dimensions) {
    value <- suppressWarnings(as.numeric(options[[key]]))
    if (!is.finite(value)) stop("Invalid numeric option: --", key)
    spec$style[[key]] <- value
  }
  tb_validate_style(spec)
  spec$redraw_from <- job$directory
  spec
}

cli_write_request <- function(spec, directory) {
  if (is.null(spec$redraw_from)) {
    spec$origin_inputs <- spec$inputs
    for (key in names(Filter(nzchar, spec$inputs))) {
      input <- spec$inputs[[key]]
      target <- file.path(directory, "inputs", paste0(key, ".", tb_file_extension(input)))
      if (!file.copy(input, target)) stop("Could not snapshot input: ", key)
      spec$inputs[[key]] <- target
    }
  }
  saveRDS(spec, file.path(directory, "request.rds"))
  jsonlite::write_json(spec, file.path(directory, "parameters.json"), auto_unbox = TRUE, pretty = TRUE)
  spec
}

cli_result <- function(context, paths, metrics, summary = NULL) {
  list(status = "ok", tool = context$tool, job_id = context$job_id,
    outputs = paths, metrics = metrics, error_code = NULL, summary = summary)
}

cli_read_csv <- function(path, nrows = -1L, colClasses = NA) {
  if (!file.exists(path)) return(NULL)
  tryCatch(utils::read.csv(path, nrows = nrows, check.names = FALSE,
    colClasses = colClasses, fileEncoding = "UTF-8"), error = function(e) NULL)
}

cli_read_json <- function(path) {
  if (!file.exists(path)) return(NULL)
  tryCatch(cli_object(jsonlite::read_json(path)), error = function(e) NULL)
}

cli_metric_numbers <- function(table, column) {
  suppressWarnings(as.numeric(table[[column]]))
}

cli_pathway_metrics <- function(tool, csv, params) {
  columns <- switch(tool,
    go =, kegg = c("ora_results.csv", "ID", "Description", "p.adjust"),
    gsea = c("gsea_results.csv", "pathway", "description", "padj"),
    gsva = c("gsva_limma_results.csv", "term_id", "description", "adj.P.Val"))
  table <- csv(columns[1L], colClasses = "character")
  if (is.null(table)) return(list())
  result <- list(pathway_count = nrow(table))
  adjusted <- cli_metric_numbers(table, columns[4L])
  if (columns[4L] %in% names(table)) {
    valid <- adjusted[is.finite(adjusted)]
    if (length(valid)) result$min_adjusted_p <- min(valid)
  }
  hit <- if ("significant" %in% names(table)) which(as.logical(table$significant)) else {
    metric <- if (tool %in% c("go", "kegg") && identical(params$ora_result_metric, "pvalue"))
      "pvalue" else columns[4L]
    values <- cli_metric_numbers(table, metric)
    threshold <- if (tool %in% c("go", "kegg")) params$ora_fdr else params$padj
    if (metric %in% names(table) && is.numeric(threshold) && length(threshold) == 1L)
      which(is.finite(values) & values <= threshold) else NULL
  }
  if (!nrow(table) || !is.null(hit)) result$significant_pathways <- length(hit)
  if (all(columns[2:3] %in% names(table))) {
    nes <- cli_metric_numbers(table, "NES")
    top <- if (any(is.finite(adjusted))) {
      valid <- which(is.finite(adjusted))
      valid[order(adjusted[valid])]
    } else {
      valid <- which(is.finite(nes))
      valid[order(abs(nes[valid]), decreasing = TRUE)]
    }
    top <- head(top, 3L)
    result$top_pathways <- lapply(top, function(i) {
      item <- list(id = table[[columns[2L]]][i], name = table[[columns[3L]]][i])
      if (columns[4L] %in% names(table)) item$adjusted_p <- adjusted[i]
      if ("NES" %in% names(table)) item$NES <- nes[i]
      item
    })
  }
  result
}

cli_output_metrics <- function(tool, output, params) {
  if (tool %in% tb_extension_tools) return(cli_read_json(file.path(output, "metrics.json")) %||% list())
  csv <- function(name, ...) cli_read_csv(file.path(output, name), ...)
  result <- list()
  counts <- csv("deg_summary.csv", nrows = 1L)
  if (isTRUE(nrow(counts) == 1L))
    result <- as.list(counts[intersect(c("tested", "up", "down", "not_significant"), names(counts))])
  quality <- cli_read_json(file.path(output, "mapping_quality.json"))
  for (key in intersect(c("mapped_genes", "mapped_fraction", "unmapped_genes", "annotated_genes"), names(quality))) {
    if (is.numeric(quality[[key]]) && length(quality[[key]]) == 1L) result[[key]] <- quality[[key]]
  }
  if (tool %in% c("pca", "matrix_pca")) {
    coordinates <- csv(paste0(tool, "_plot_data.csv"))
    if ("sample_id" %in% names(coordinates)) result$sample_count <- nrow(coordinates)
    variance <- csv("variance.csv")
    for (pc in c("PC1", "PC2")) {
      value <- cli_metric_numbers(variance, "variance_percent")[match(pc, variance$PC)]
      if (length(value) && is.finite(value)) result[[paste0(tolower(pc), "_variance_percent")]] <- value
    }
  } else if (tool %in% c("pls", "oplsda")) {
    model <- csv("model_metrics.csv")
    for (key in c("R2X", "R2Y", "Q2")) {
      column <- if (key == "Q2") {
        if (tool == "pls") "Q2_cum" else "Q2Y"
      } else if (key == "R2X" || tool == "pls") paste0(key, "_cum") else key
      values <- cli_metric_numbers(model, column)
      if (length(values)) {
        value <- if (tool == "oplsda" && key != "R2X") values[1L] else tail(values, 1L)
        if (is.finite(value)) result[[key]] <- value
      }
    }
    vip <- csv("vip_scores.csv")
    if ("VIP" %in% names(vip)) result$vip_gt_1 <- sum(cli_metric_numbers(vip, "VIP") > 1, na.rm = TRUE)
  } else if (tool %in% tb_pathway_tools) {
    result <- c(result, cli_pathway_metrics(tool, csv, params))
  } else if (tool == "wgcna") {
    modules <- csv("wgcna_module_genes.csv", colClasses = "character")
    if ("module" %in% names(modules))
      result$module_count <- length(setdiff(unique(modules$module), c(NA, "", "Unassigned")))
  } else if (tool == "network") {
    result$node_count <- nrow(csv("ppi_nodes.csv"))
    result$edge_count <- nrow(csv("ppi_edges.csv"))
  } else if (tool == "immune") {
    scores <- csv("immune_scores.csv", nrows = 0L)
    if ("signature" %in% names(scores)) result$sample_count <- ncol(scores) - 1L
    coverage <- csv("immune_marker_coverage.csv")
    if ("used" %in% names(coverage)) result$gene_set_count <- sum(as.logical(coverage$used), na.rm = TRUE)
  } else if (tool %in% tb_sc_tools) {
    if (tool == "sc_filter") {
      total <- csv("sc_filter_summary.csv", nrows = 1L)
      if ("original_cells" %in% names(total)) result$cell_count <- total$original_cells[1L]
      if ("retained_cells" %in% names(total)) result$retained_cells <- total$retained_cells[1L]
      retained_pct <- cli_metric_numbers(total, "retained_pct")
      if (length(retained_pct) && is.finite(retained_pct[1L])) result$retained_fraction <- retained_pct[1L] / 100
    } else {
      cells <- csv("sc_cells.csv", colClasses = "character")
      if ("cell_id" %in% names(cells)) result$cell_count <- nrow(cells)
      if ("cluster" %in% names(cells) && tool %in% c("sc_umap", "sc_trajectory"))
        result$cluster_count <- length(unique(cells$cluster[!is.na(cells$cluster) & nzchar(cells$cluster)]))
      time <- cli_metric_numbers(cells, "pseudotime")
      if (tool == "sc_trajectory" && any(is.finite(time))) {
        result$pseudotime_min <- min(time[is.finite(time)])
        result$pseudotime_max <- max(time[is.finite(time)])
      }
    }
  } else if (tool == "sc_cellcomm") {
    method <- cli_read_json(file.path(output, "cellcomm_method.json"))
    if (is.numeric(method$input_cells)) result$cell_count <- method$input_cells
    interactions <- csv("cellcomm_interactions.csv")
    if ("padj" %in% names(interactions)) {
      hit <- which(cli_metric_numbers(interactions, "padj") <= 0.05)
      result$significant_interactions <- length(hit)
      ids <- c("ligand_gene_id", "receptor_gene_id")
      if (all(ids %in% names(interactions)))
        result$significant_lr_pairs <- nrow(unique(interactions[hit, ids, drop = FALSE]))
    }
  }
  result
}

cli_analysis_result <- function(context) {
  directory <- context$directory
  status <- tb_read_status(directory)
  if (!identical(status$status, "completed")) stop("The analysis did not report completion.")
  output <- file.path(directory, "outputs")
  files <- list.files(output, recursive = TRUE)
  paths <- list(directory = directory, request = file.path(directory, "request.rds"),
    status = file.path(directory, "status.json"), files = as.list(file.path(output, files)))
  for (name in c("render.rds", "batch.rds", "reproduce.R", "parameters.json")) {
    path <- file.path(directory, name)
    if (file.exists(path)) paths[[name]] <- path
  }
  metrics <- c(list(output_files = length(files)), cli_output_metrics(context$tool, output, context$spec$params))
  comparisons <- cli_read_csv(file.path(output, "comparisons.csv"))
  if (all(c("id", "status") %in% names(comparisons))) {
    ids <- comparisons$id[which(comparisons$status == "completed" & grepl("^comparison-[0-9]+$", comparisons$id))]
    if (length(ids)) metrics$comparisons <- stats::setNames(lapply(ids, function(id)
      cli_output_metrics(context$tool, file.path(output, id), context$spec$params)), ids)
  }
  cli_result(context, paths, metrics, status$summary)
}

cli_run_job <- function(context, root, directory, command = "run") {
  devices <- grDevices::dev.list()
  on.exit(for (device in setdiff(grDevices::dev.list(), devices)) grDevices::dev.off(device), add = TRUE)
  context$code <- "BW-O01"
  context$directory <- directory
  context$job_id <- basename(directory)
  if (!dir.create(file.path(directory, "inputs"), showWarnings = FALSE)) stop("Could not create job inputs.")
  context$spec <- cli_write_request(context$spec, directory)
  tb_status_write(directory, "queued", summary = "CLI request saved.")
  tb_capture_runtime(directory)
  context$code <- if (command == "redraw") "BW-O01" else "BW-A01"
  if (command == "redraw") tb_redraw_request(context$spec, root, directory)
  else tb_run_request(context$spec, root, directory)
  context$code <- "BW-O01"
  tb_capture_runtime(directory)
  cli_analysis_result(context)
}

cli_empty_object <- function() structure(list(), names = character())

cli_workflow_response <- function(workflow) {
  list(status = "ok", workflow = workflow, steps_completed = list(), steps_skipped = list(),
    outputs = cli_empty_object(), metrics = cli_empty_object(), error_code = NULL)
}

cli_overlay_fields <- function(base, overrides) {
  base[names(overrides)] <- overrides
  base
}

cli_workflow_plan <- function(workflow, options, catalog) {
  preset <- if (workflow %in% c("bulk", "sc_workflow", "metabolomics")) list(kind = workflow) else {
    path <- cli_input_path(workflow)
    value <- cli_read_json(path)
    if (is.null(value) || is.null(value$steps)) stop("A workflow preset must be a JSON object with a steps list.")
    value
  }
  kind <- preset$kind %||% "bulk"
  if (!is.character(kind) || length(kind) != 1L || !kind %in% c("bulk", "sc_workflow", "metabolomics"))
    stop("Preset kind must be bulk, sc_workflow or metabolomics.")
  payload <- cli_object(cli_read_params(options$params))
  steps <- if (!is.null(options$steps)) as.list(trimws(strsplit(options$steps, ",", fixed = TRUE)[[1L]]))
    else payload$steps %||% preset$steps %||% as.list(switch(kind, bulk = names(tb_bulk_steps), sc_workflow = tb_sc_steps,
      metabolomics = tb_metabolomics_steps))
  if (!is.list(steps) || !is.null(names(steps)) || !length(steps))
    stop("Workflow steps must be a nonempty JSON array or a comma-separated --steps value.")
  stage_params <- cli_object(preset$stage_params %||% list())
  supplied <- cli_object(payload$stage_params %||% list())
  for (key in names(supplied)) {
    stage_params[[key]] <- cli_overlay_fields(cli_object(stage_params[[key]] %||% list()),
      cli_object(supplied[[key]]))
  }
  config <- function(value) {
    fields <- setdiff(names(value), c("kind", "steps", "stage_params", "groups"))
    config <- cli_params(value[fields])
    if (!is.null(value$groups)) config$inputs["groups"] <- list(value$groups)
    config
  }
  common <- Map(cli_overlay_fields, config(preset), config(payload))
  nodes <- lapply(steps, function(step) {
    if (is.character(step)) step <- list(tool = step)
    step <- cli_object(step)
    tool <- step[["tool"]]
    if (!is.character(tool) || length(tool) != 1L || !tool %in% catalog$id)
      stop("Each workflow step must specify a tool from biometa list.")
    id <- step[["id"]] %||% tool
    if (!is.character(id) || length(id) != 1L || !grepl("^[A-Za-z0-9][A-Za-z0-9_-]*$", id))
      stop("Workflow step IDs must use letters, numbers, underscores or hyphens.")
    config <- cli_params(step[setdiff(names(step), c("tool", "id"))])
    overrides <- cli_overlay_fields(cli_object(stage_params[[tool]] %||% list()),
      cli_object(stage_params[[id]] %||% list()))
    config$params <- cli_overlay_fields(config$params, overrides)
    list(id = id, tool = tool, config = config)
  })
  if (anyDuplicated(tolower(vapply(nodes, `[[`, character(1), "id"))))
    stop("Workflow step IDs must be unique. Set an explicit id when repeating a tool.")
  list(kind = kind, input = cli_input_path(options$input), common = common, steps = nodes)
}

cli_workflow_upstream <- function(previous, tools, filenames) {
  for (step in rev(previous)) {
    if (!step$tool %in% tools) next
    paths <- file.path(step$directory, "outputs", filenames)
    if (all(file.exists(paths))) return(paths)
  }
  NULL
}

cli_workflow_figures <- function(previous) {
  unlist(lapply(previous, function(step) {
    images <- unlist(step$files, use.names = FALSE)
    images <- images[grepl("[.]png$", images, ignore.case = TRUE)]
    images <- images[order(nchar(dirname(images)), images)]
    preferred <- c(tb_output_name("figure.png", step$tool),
      paste0(step$tool, c("_embedding.png", "_qc.png")),
      if (step$tool == "deg") "deg_proportions.png",
      if (step$tool == "volcano") c("volcano_vertical.png", "volcano_horizontal.png"))
    order <- match(preferred, basename(images), nomatch = 0L)
    head(images[c(order[order > 0L], seq_along(images))], 1L)
  }), use.names = FALSE)
}

cli_workflow_spec <- function(node, plan, previous, root) {
  tool <- node$tool
  common <- plan$common
  config <- node$config
  spec <- cli_config_spec(tool, common, root)
  requested <- cli_overlay_fields(common$params, config$params)
  if (tool == "pca" && plan$kind == "bulk") spec$params$bulk_qc_pca <- TRUE
  if (tool == "network") {
    spec$params$network_mode <- "deg"
    spec$params$ppi_reference <- requested$ppi_reference %||% TRUE
  }
  sc <- cli_workflow_upstream(previous, tb_sc_tools, c("sc_counts.csv", "sc_cells.csv"))
  expr <- cli_workflow_upstream(previous, "sc_umap", c("sc_expression.csv", "sc_cells.csv"))
  if (tool == "deg" && (plan$kind == "sc_workflow" || length(sc))) {
    spec$params$sc_workflow_deg <- TRUE
    if (length(sc)) spec$inputs[c("counts", "groups")] <- as.list(sc)
  }
  if (tool %in% c(tb_sc_tools, "sc_cellcomm", "wgcna", "immune", "matrix_pca",
      "matrix_heatmap", "custom_heatmap", "heatmap")) {
    inputs <- if (tool %in% c(tb_sc_tools, "sc_cellcomm")) sc else expr %||% sc
    if (length(inputs)) {
      spec$inputs[c("matrix", "groups")] <- as.list(inputs)
      if (tool %in% c("matrix_pca", "matrix_heatmap", "custom_heatmap")) spec$params$matrix_use_groups <- TRUE
    }
  }
  if (nzchar(spec$inputs$groups) && tool %in% c("matrix_pca", "matrix_heatmap") &&
      is.null(common$params$matrix_use_groups))
    spec$params$matrix_use_groups <- TRUE

  sc_targets <- tool == "custom_heatmap" && length(sc) &&
    identical(requested$heatmap_input_mode %||% "targets", "targets")
  if (sc_targets) spec$params$heatmap_input_mode <- "targets"
  link_deg <- if (tool == "network") is.null(requested$network_mode) || identical(requested$network_mode, "results")
    else tool %in% c("volcano", "heatmap", tb_pathway_tools) && !identical(requested$downstream_input, FALSE)
  if (link_deg || sc_targets) {
    source <- Find(function(stage) stage$tool == "deg", rev(previous))
    if (!is.null(source)) {
      upstream <- file.path(source$directory, "outputs")
      if (!file.exists(file.path(upstream, "deg_all.csv"))) {
        index <- cli_read_csv(file.path(upstream, "comparisons.csv"), colClasses = "character")
        group <- cli_overlay_fields(spec$params, config$params)
        if (all(c("id", "control", "treatment", "status") %in% names(index))) {
          match <- which(index$status == "completed" & index$control == group$control &
            index$treatment == group$treatment & grepl("^comparison-[0-9]+$", index$id))
          if (length(match) == 1L) upstream <- file.path(upstream, index$id[match])
        }
      }
      if (!file.exists(file.path(upstream, "deg_all.csv")))
        stop("The preceding deg step has no completed result for this control and treatment.")
      if (sc_targets) spec$inputs$deg <- file.path(upstream, "deg_all.csv")
      else spec <- tb_link_deg_outputs(spec, upstream)
    }
  }
  if (tool == "figure_layout") {
    images <- cli_workflow_figures(previous)
    if (length(images)) {
      images <- head(images, length(tb_panel_fields(12)))
      spec$inputs[tb_panel_fields(length(images))] <- as.list(images)
      spec$params$panel_count <- length(images)
    } else spec$params$panel_count <- 1L
    if (!is.null(common$params$panel_count)) spec$params$panel_count <- common$params$panel_count
  }
  if (tool %in% tb_metabolomics_steps) {
    annotated <- cli_workflow_upstream(previous, "metab_annotate", "metabolites_annotated.csv")
    deg <- cli_workflow_upstream(previous, "metab_diff", "metab_deg_all.csv")
    if (tool == "metab_diff" && length(annotated)) spec$inputs$matrix <- annotated
    if (tool %in% c("metab_kegg", "metab_pathway_map") && length(deg)) spec$inputs$deg <- deg
    if (tool == "metab_pathway_map") {
      normalized <- cli_workflow_upstream(previous, "metab_diff", "metab_normalized.csv")
      if (length(normalized)) spec$inputs$matrix <- normalized
      if (!nzchar(requested$target_pathways %||% "") && !nzchar(config$inputs$pathway_names %||% "") &&
          !nzchar(spec$inputs$pathway_names)) {
        enriched <- cli_workflow_upstream(previous, "metab_kegg", "metab_kegg_enrichment.csv")
        if (length(enriched)) {
          pathways <- cli_read_csv(enriched)
          if (!is.null(pathways)) {
            eligible <- pathways$hits > 0L & pathways$topology_status == "computed"
            ranked <- if (any(eligible)) eligible else pathways$hits > 0L
            spec$params$target_pathways <- paste(head(pathways$pathway_id[ranked],
              min(5L, spec$params$pathway_top)), collapse = ",")
          }
        }
      }
    }
    if (!tool %in% c("metab_diff", "metab_pathway_map")) spec$inputs$groups <- ""
  }
  if (plan$kind == "sc_workflow" || length(sc)) {
    upstream <- function(tools, files) cli_workflow_upstream(previous, tools, files)
    if (tool == "sc_annotate") spec$inputs$targets <- ""
    if (tool == "sc_external_val") spec$inputs[c("matrix", "groups")] <- list("", "")
    spec <- tb_sc_link_stages(spec, upstream)
  }
  if (tool == "network" && !is.null(common$params$network_mode))
    spec$params$network_mode <- common$params$network_mode
  overrides <- cli_config_spec(tool, config, root)
  for (section in c("inputs", "params", "style")) {
    keys <- names(config[[section]])
    spec[[section]][keys] <- overrides[[section]][keys]
  }
  primary <- cli_primary_input(spec)
  if (tool == "sc_external_val" && plan$kind == "sc_workflow" &&
      (!nzchar(spec$inputs$matrix) || !nzchar(spec$inputs$groups)))
    stop("sc_external_val requires independent cohort matrix and groups in the step inputs.")
  if (tool == "deg" && isTRUE(spec$params$sc_workflow_deg) && nzchar(spec$inputs$groups) &&
      (is.null(requested$control) || is.null(requested$treatment))) {
    group <- tb_sc_group_values(tb_read_preview(spec$inputs$groups, n = -1L), spec$params$sc_deg_group_by)
    pick <- tb_sc_contrast(group, list(control = requested$control %||% "", treatment = requested$treatment %||% ""))
    spec$params$control <- pick[1L]
    spec$params$treatment <- pick[2L]
  }
  if (!nzchar(spec$inputs[[primary]]) && !(tool == "sc_lisi" && nzchar(spec$inputs$embedding_after))) {
    if (tool == "figure_layout" && length(previous))
      stop("figure_layout needs a PNG from a previous step or an explicit panel_01 input.")
    spec$inputs[[primary]] <- plan$input
  }
  cli_validate_spec(spec, root, c(if (nzchar(spec$inputs[[primary]])) primary, names(Filter(nzchar, config$inputs))))
}

cli_workflow_save <- function(context, status) {
  state <- context$workflow_response
  state$status <- status
  state$plan <- context$workflow_plan
  state$current_step <- context$workflow_step
  path <- state$outputs$state
  temporary <- paste0(path, ".tmp")
  jsonlite::write_json(state, temporary, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
  if (file.exists(path) && !file.remove(path)) stop("Could not replace workflow_state.json.")
  if (!file.rename(temporary, path)) stop("Could not save workflow_state.json.")
}

cli_workflow <- function(args, root, context, catalog) {
  if (!length(args) || startsWith(args[1L], "--")) stop("A workflow kind or preset file is required.")
  options <- cli_options(args[-1L], c("input", "out"), c("params", "steps"), "resume")
  workflow <- args[1L]
  if (!workflow %in% c("bulk", "sc_workflow", "metabolomics")) workflow <- cli_input_path(workflow)
  plan <- cli_workflow_plan(workflow, options, catalog)
  directory <- cli_open_output(options$out)
  claim <- file.path(directory, ".biometa-cli")
  if (!dir.create(claim, showWarnings = FALSE)) stop("Another command is using --out.")
  context$workflow_claim <- claim
  files <- setdiff(list.files(directory, all.files = TRUE, no.. = TRUE), basename(claim))
  state_path <- file.path(directory, "workflow_state.json")
  resume <- isTRUE(options$resume)
  if (length(files)) {
    if (!resume) stop("--out must be an empty directory. Use --resume for an existing workflow.")
    state <- cli_read_json(state_path) %||% cli_read_json(paste0(state_path, ".tmp"))
    if (!identical(state$workflow, workflow) || !isTRUE(all.equal(state$plan, plan, tolerance = 0)))
      stop("--resume requires the same workflow, input path, steps and parameters.")
  }
  context$workflow_response <- cli_workflow_response(workflow)
  context$workflow_response$outputs <- list(directory = directory, state = state_path, steps = cli_empty_object())
  context$workflow_plan <- plan
  cli_workflow_save(context, "running")
  previous <- list()
  for (index in seq_along(plan$steps)) {
    node <- plan$steps[[index]]
    id <- node$id
    step_dir <- file.path(directory, sprintf("%02d_%s", index, id))
    context$workflow_step <- id
    context$tool <- node$tool
    context$directory <- NULL
    context$spec <- NULL
    context$code <- "BW-S01"
    cli_workflow_save(context, "running")
    if (resume && identical(tb_read_status(step_dir)$status, "completed")) {
      result <- cli_analysis_result(list(directory = step_dir, tool = node$tool,
        spec = tb_job_request(step_dir), job_id = basename(step_dir)))
      context$workflow_response$steps_skipped <- c(context$workflow_response$steps_skipped, list(id))
    } else {
      context$spec <- cli_workflow_spec(node, plan, previous, root)
      if (dir.exists(step_dir)) {
        archive <- tempfile(paste0(".", basename(step_dir), "-attempt-"), tmpdir = directory)
        if (!file.rename(step_dir, archive)) stop("Could not preserve previous attempt for step: ", id)
      }
      context$code <- "BW-O01"
      cli_out_dir(step_dir)
      result <- cli_run_job(context, root, step_dir)
      context$workflow_response$steps_completed <- c(context$workflow_response$steps_completed, list(id))
    }
    context$workflow_response$outputs$steps[[id]] <- result$outputs
    context$workflow_response$metrics[[id]] <- result$metrics
    previous[[id]] <- list(tool = node$tool, directory = step_dir, files = result$outputs$files)
    context$directory <- NULL
    cli_workflow_save(context, "running")
  }
  context$workflow_step <- NULL
  cli_workflow_save(context, "ok")
  context$workflow_response
}

cli_main <- function(args, root, context) {
  command <- args[1L]
  args <- args[-1L]
  args <- args[args != "--json"]
  if (command %in% c("db-status", "db-sync")) {
    sync <- new.env(parent = globalenv())
    sys.source(file.path(dirname(root), "tools", "sync_references.R"), envir = sync)
    options <- if (command == "db-sync")
      cli_options(args, character(), c("sources", "species", "pathways"), "force")
      else cli_options(args, character())
    return(do.call(sync$reference_command, c(list(command = command, root = root), options)))
  }
  catalog <- tb_tool_catalog()
  if (identical(command, "workflow")) return(cli_workflow(args, root, context, catalog))
  if (identical(command, "list")) {
    if (length(args)) stop("Usage: biometa list")
    workflows <- list(list(id = "bulk", steps = as.list(names(tb_bulk_steps))),
      list(id = "sc_workflow", steps = as.list(tb_sc_steps)),
      list(id = "metabolomics", steps = as.list(tb_metabolomics_steps)))
    return(list(status = "ok", tools = catalog, workflows = workflows, error_code = NULL))
  }
  if (command %in% c("schema", "run")) {
    if (!length(args)) stop("A tool ID is required. Use biometa list.")
    context$tool <- args[1L]
    args <- args[-1L]
    if (!context$tool %in% catalog$id) stop("Unknown tool: ", context$tool)
    if (command == "schema") {
      if (length(args)) stop("Usage: biometa schema <tool_id>")
      return(cli_schema(context$tool, catalog, root))
    }
    options <- cli_options(args, c("input", "out"), "params")
    context$spec <- cli_run_spec(context$tool, options, root)
  } else if (command %in% c("redraw", "export")) {
    options <- cli_options(args, c("job", "out"),
      if (command == "redraw") c("palette", "dpi", "width", "height"))
    job <- cli_read_job(options$job)
    context$tool <- job$spec$tool
    context$job_id <- basename(job$directory)
    context$spec <- if (command == "redraw") cli_redraw_spec(job, options, root) else job$spec
  } else stop("Use biometa --help for the available commands.")

  directory <- cli_out_dir(options$out)
  claim <- file.path(directory, ".biometa-cli")
  if (!dir.create(claim, showWarnings = FALSE)) stop("Another command is using --out.")
  on.exit(unlink(claim, recursive = TRUE), add = TRUE)
  # Another command could have completed between the empty-directory check and the claim.
  if (length(setdiff(list.files(directory, all.files = TRUE, no.. = TRUE), basename(claim))))
    stop("--out must be an empty directory.")
  context$code <- "BW-O01"
  if (command == "export") {
    if (!requireNamespace("zip", quietly = TRUE)) tb_fail("BW-R03", "Export requires the R package zip.")
    script <- file.path(directory, "reproduce.R")
    tb_portable_write(context$spec, script, root, portable = TRUE)
    data <- list.files(file.path(directory, "data"), recursive = TRUE)
    archive <- file.path(directory, "reproduce.zip")
    zip::zipr(archive, c("reproduce.R", if (length(data)) "data"), root = directory)
    return(cli_result(context, list(directory = directory, script = script, archive = archive,
      data = as.list(file.path(directory, "data", data))), list(input_files = length(data))))
  }

  cli_run_job(context, root, directory, command)
}

cli_execute <- function() {
  # Keep package and analysis output separate from the one-line response.
  sink(stderr())
  # Grid and ComplexHeatmap may open a device to measure text before rendering.
  options(warn = 1, device = function(...) grDevices::pdf(file = NULL))
  context <- new.env(parent = emptyenv())
  on.exit(if (!is.null(context$workflow_claim)) unlink(context$workflow_claim, recursive = TRUE), add = TRUE)
  context$code <- "BW-S01"
  args <- commandArgs(trailingOnly = TRUE)
  workflow <- identical(args[1L], "workflow")
  if (workflow) context$workflow_response <- cli_workflow_response(if (length(args) >= 2L) args[2L] else NULL)
  status <- 0L
  if (!requireNamespace("jsonlite", quietly = TRUE)) {
    sink()
    fields <- if (workflow) '"workflow":null,"steps_completed":[],"steps_skipped":[]' else '"tool":null,"job_id":null'
    cat('{"status":"error",', fields, ',"outputs":{},"metrics":{},"error_code":"BW-R03","error":"R package jsonlite is required."}\n', sep = "")
    return(1L)
  }
  response <- tryCatch({
    script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])
    root <- dirname(normalizePath(script, winslash = "/", mustWork = TRUE))
    cli_load(root)
    cli_main(args, root, context)
  }, error = function(e) {
    status <<- 1L
    code <- if (is.null(e$code)) context$code else e$code
    if (is.null(e$code) && identical(code, "BW-A01") && !is.null(context$directory) &&
        tb_read_status(context$directory)$progress >= 85) code <- "BW-O01"
    detail <- if (exists("tb_error_text", mode = "function")) tb_error_text(e, context$spec, code) else conditionMessage(e)
    message(detail)
    if (!is.null(context$directory)) tryCatch({
      e$code <- code
      tb_capture_runtime(context$directory, e)
      tb_status_write(context$directory, "failed", error = detail, summary = "CLI job failed.")
    }, error = function(diagnostic) message(conditionMessage(diagnostic)))
    if (workflow) {
      response <- context$workflow_response
      response$status <- "error"
      response$error_code <- code
      response$error <- detail
      response$failed_step <- context$workflow_step
      context$workflow_response <- response
      if (!is.null(response$outputs$state))
        tryCatch(cli_workflow_save(context, "error"), error = function(diagnostic) message(conditionMessage(diagnostic)))
      return(response)
    }
    list(status = "error", tool = context$tool, job_id = context$job_id,
      outputs = structure(list(), names = character()), metrics = structure(list(), names = character()),
      error_code = code, error = detail)
  })
  json <- jsonlite::toJSON(response, auto_unbox = TRUE, null = "null", na = "null")
  sink()
  cat(enc2utf8(json), "\n", sep = "")
  status
}

quit(save = "no", status = cli_execute(), runLast = FALSE)
