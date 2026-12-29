tb_sc_steps <- c("sc_qc", "sc_filter", "sc_umap", "deg", "volcano", "custom_heatmap",
  "go", "kegg", "gsea", "gsva", "wgcna", "network", "sc_cellcomm", "immune")
tb_bulk_steps <- c(pca = "样本质控与 PCA", deg = "归一化、批次建模与差异表达", volcano = "火山图",
  go = "GO", kegg = "KEGG", gsea = "GSEA", gsva = "GSVA", heatmap = "热图", network = "PPI", figure_layout = "组图")

tb_bulk_default_nodes <- function(flow) {
  if (isTRUE(flow$single_group)) tb_flow_nodes_from_tools(c("pca", "figure_layout"))
  else tb_flow_nodes()
}

tb_bulk_source <- function(ids, custom = FALSE) {
  if (custom) return("custom")
  if (length(ids) && all(startsWith(ids, "GO:"))) return("go")
  if (length(ids) && all(grepl("^(hsa|mmu)[0-9]{5}$", ids))) return("kegg")
  "reactome"
}

tb_bulk_spec <- function(flow, tool, defaults, style = list()) {
  p <- utils::modifyList(defaults$params, flow$params)
  key <- tb_flow_nodes(flow)[[flow$step]]$id
  if (identical(flow$kind, "sc_workflow")) {
    base_style <- tb_flow_style(defaults$style, flow)
    if (tool == "sc_umap") base_style$formats <- c("png", "svg", "tiff", "pdf")
    request <- list(tool = tool, inputs = utils::modifyList(defaults$inputs, flow$inputs), params = p,
      style = utils::modifyList(utils::modifyList(base_style, flow$stage_styles[[key]] %||% list()), style),
      project_name = flow$project_name)
    return(tb_sc_stage_spec(flow, request, key))
  }
  if (tool == "pca") {
    p$bulk_qc_pca <- TRUE
    if (p$group_mode != "pair") p$group_mode <- "joint"
  }
  if (tool == "network" && is.null(flow$stage_params[[key]]$network_mode))
    p$network_mode <- if (nzchar(flow$inputs$counts %||% "")) "deg" else if (nzchar(flow$inputs$deg %||% "")) "results" else "files"
  if (tool %in% c(tb_processed_tools, "volcano") && !nzchar(flow$inputs$counts %||% "")) p$downstream_input <- TRUE
  p$ppi_require_edges <- TRUE
  p$ppi_reference <- TRUE
  if (tool %in% tb_pathway_tools) {
    terms <- flow$terms[[tool]]
    p$pathway_terms <- if (tool != "gsea") terms else ""
    p$pathway_id <- if (tool == "gsea") terms else ""
    p$pathway_source <- if (flow$synthetic || (tool %in% c("gsea", "gsva") && flow$custom)) "custom"
      else if (tool %in% c("go", "kegg")) tool else tb_bulk_source(tb_parse_terms(terms))
  }
  p <- utils::modifyList(p, flow$stage_params[[key]] %||% list())
  request <- list(tool = tool, inputs = utils::modifyList(utils::modifyList(defaults$inputs, flow$inputs), flow$stage_inputs[[key]] %||% list()), params = p,
    style = utils::modifyList(utils::modifyList(tb_flow_style(defaults$style, flow), flow$stage_styles[[key]] %||% list()), style),
    project_name = flow$project_name)
  nodes <- tb_flow_nodes(flow)
  previous <- rev(seq_len(max(0L, flow$step - 1L)))
  deg_keys <- vapply(nodes[previous], function(x) if (x$tool == "deg") x$id else "", character(1))
  source <- NULL
  for (id in deg_keys[nzchar(deg_keys)]) if (!is.null(flow$approved[[id]])) { source <- flow$approved[[id]]; break }
  if (!is.null(source) && tool %in% c("volcano", "heatmap", tb_pathway_tools, "network") &&
      !(tool == "heatmap" && identical(p$heatmap_input_mode, "prefiltered"))) {
    if (p$group_mode == "pair") request <- tb_link_deg_outputs(request, file.path(source, "outputs"))
    else request$upstream_deg <- source
  }
  request
}

tb_sc_stage_spec <- function(flow, request, key) {
  tool <- request$tool
  p <- request$params
  inputs <- request$inputs
  if (!tool %in% c(tb_sc_tools, "deg", "custom_heatmap", "matrix_heatmap", "sc_cellcomm", "wgcna", "immune"))
    inputs$matrix <- ""
  previous <- rev(tb_flow_nodes(flow)[seq_len(flow$step - 1L)])
  upstream <- function(tools, names) {
    for (node in previous) {
      directory <- flow$approved[[node$id]]
      if (!node$tool %in% tools || is.null(directory)) next
      paths <- file.path(directory, "outputs", names)
      if (all(file.exists(paths))) return(paths)
    }
    NULL
  }
  cells <- upstream(tb_sc_tools, c("sc_counts.csv", "sc_cells.csv"))
  expression <- upstream(tb_sc_tools, c("sc_expression.csv", "sc_cells.csv"))
  deg <- upstream("deg", c("deg_all.csv", "vst.csv", "sample_mapping.csv"))
  if (tool %in% c(tb_sc_tools, "deg", "custom_heatmap", "matrix_heatmap", "sc_cellcomm", "wgcna", "immune")) {
    use_expression <- tool %in% c("custom_heatmap", "matrix_heatmap", "wgcna", "immune")
    paths <- if (use_expression) expression %||% cells else cells
    if (length(paths)) {
      inputs$matrix <- paths[1L]
      inputs$groups <- paths[2L]
    }
  }
  if (tool == "deg") {
    inputs$counts <- inputs$matrix
    inputs$matrix <- ""
    p$sc_workflow_deg <- TRUE
    p$min_count <- flow$params$min_count %||% 1L
  }
  if (tool %in% c("wgcna", "gsva") && length(deg)) {
    inputs$matrix <- deg[2L]
    inputs$groups <- deg[3L]
  }
  if (tool %in% c("volcano", "custom_heatmap", "go", "kegg", "gsea", "network") && length(deg))
    inputs$deg <- deg[1L]
  if (tool %in% c(tb_pathway_tools, "custom_heatmap", "volcano")) p$downstream_input <- TRUE
  if (tool %in% tb_pathway_tools) {
    terms <- flow$terms[[tool]] %||% ""
    p$pathway_terms <- if (tool != "gsea") terms else ""
    p$pathway_id <- if (tool == "gsea") terms else ""
    p$pathway_source <- if (isTRUE(flow$synthetic) || (nzchar(inputs$gmt) && isTRUE(flow$custom))) "custom"
      else if (tool %in% c("go", "kegg")) tool else tb_bulk_source(tb_parse_terms(terms))
  }
  if (tool == "kegg") p$kegg_maps <- "displayed"
  if (tool == "network") {
    p$network_mode <- "results"
    p$ppi_require_edges <- TRUE
    p$ppi_reference <- TRUE
  }
  if (tool == "custom_heatmap") p$heatmap_input_mode <- "targets"
  if (tool == "sc_cellcomm") p$cellcomm_expression_type <- "counts"
  if (tool %in% c("custom_heatmap", "matrix_heatmap")) p$matrix_use_groups <- TRUE
  request$params <- utils::modifyList(p, flow$stage_params[[key]] %||% list())
  request$inputs <- utils::modifyList(inputs, flow$stage_inputs[[key]] %||% list())
  request
}

# Complete task directories, including inputs/logs/reproduction records, grouped by step.
tb_bulk_archive <- function(flow, jobs, figures, file, include_reproduce = TRUE) {
  stage <- tempfile("bulk-export-")
  dir.create(stage)
  on.exit(unlink(stage, recursive = TRUE), add = TRUE)
  nodes <- tb_flow_nodes(flow)
  for (i in seq_along(nodes)) {
    id <- nodes[[i]]$id
    run <- jobs[[id]]
    if (is.null(run)) next
    target <- file.path(stage, sprintf("%02d_%s", i, id))
    dir.create(target)
    files <- list.files(run$directory, full.names = TRUE, all.files = TRUE, no.. = TRUE)
    if (!isTRUE(include_reproduce)) files <- files[!basename(files) %in% c("reproduce.R", "data")]
    if (length(files) && !all(file.copy(files, target, recursive = TRUE)))
      stop("全流程打包失败。")
  }
  edits <- Filter(function(x) startsWith(x$id, "ppi-"), figures)
  if (length(edits)) {
    keys <- vapply(nodes, `[[`, character(1), "id")
    for (x in edits) {
      index <- match(x$step %||% "network", keys)
      if (is.na(index)) next
      target <- file.path(stage, sprintf("%02d_%s", index, nodes[[index]]$id), "edited")
      dir.create(target, recursive = TRUE, showWarnings = FALSE)
      if (!file.copy(x$path, file.path(target, basename(x$path)))) stop("精细编辑图片打包失败。")
    }
  }
  manifest <- list(skipped = flow$skipped, project = flow$project_name,
    figures = lapply(figures, function(x) x[c("id", "tool", "step", "name", "favorite", "size")]))
  jsonlite::write_json(manifest, file.path(stage, "workflow.json"), auto_unbox = TRUE, pretty = TRUE)
  zip::zipr(file, list.files(stage, full.names = TRUE), root = stage)
}

# Presets are stored with settings, separately from disposable flow images.
tb_flow_nodes <- function(flow = NULL) {
  if (!is.null(flow$nodes)) return(flow$nodes)
  if (identical(flow$kind, "sc_workflow")) return(tb_flow_nodes_from_tools(tb_sc_steps))
  lapply(names(tb_bulk_steps), function(id) list(id = id, tool = id))
}
tb_flow_nodes_from_tools <- function(tools) {
  seen <- list()
  lapply(tools, function(tool) {
    n <- (seen[[tool]] %||% 0L) + 1L
    seen[[tool]] <<- n
    list(id = if (n == 1L) tool else paste0(tool, "_", n), tool = tool)
  })
}
tb_flow_validate <- function(nodes, allowed) {
  if (!length(nodes) || length(nodes) > 40L) stop("请选择 1–40 个分析步骤。")
  tools <- vapply(nodes, `[[`, character(1), "tool")
  if (!all(tools %in% allowed)) stop("流程含有未注册的工具。")
  ids <- vapply(nodes, `[[`, character(1), "id")
  if (anyDuplicated(ids) || any(!grepl("^[a-z0-9_]+$", ids))) stop("步骤 ID 必须唯一。")
  if (any(tools == "figure_layout") && tail(tools, 1) != "figure_layout") stop("组图应放在流程最后。")
  if (sum(tools == "figure_layout") > 1L) stop("流程只保留一个最终组图步骤。")
  invisible(TRUE)
}

tb_flow_style <- function(defaults, flow) utils::modifyList(defaults, flow$style %||% list())

tb_flow_checkpoint <- function(root) file.path(root, "results", "toolbox", "workflow", "current.rds")

tb_flow_forget <- function(root) {
  path <- tb_flow_checkpoint(root)
  saved <- tb_flow_load(root)
  if (!is.null(saved)) {
    id <- saved$flow$id
    if (is.character(id) && length(id) == 1L && grepl("^flow-[a-zA-Z0-9]+$", id)) {
      target <- file.path(dirname(path), id)
      if (dir.exists(target) && identical(dirname(normalizePath(target, winslash = "/")),
          normalizePath(dirname(path), winslash = "/"))) unlink(target, recursive = TRUE)
    }
    unlink(c(path, paste0(path, ".previous")))
  }
}

# Save an atomic manifest; only session-uploaded inputs are copied here. Job
# outputs retain their original task paths and are protected from cache pruning.
tb_flow_save <- function(root, flow, jobs, gallery) {
  if (is.null(flow) || !isTRUE(tb_read_settings(root)$workflow_autosave)) return(invisible(NULL))
  path <- tb_flow_checkpoint(root)
  current <- tb_flow_load(root)
  if (!is.null(current) && !identical(current$flow$id, flow$id)) return(invisible(NULL))
  assets <- file.path(dirname(path), flow$id, "inputs")
  dir.create(assets, recursive = TRUE, showWarnings = FALSE)
  snapshot <- function(inputs, prefix) {
    for (key in names(inputs)) {
      source <- inputs[[key]]
      if (is.character(source) && length(source) == 1L && nzchar(source) && !file.exists(source)) {
        existing <- file.path(assets, paste0(prefix, "-", key, ".", tb_file_extension(source)))
        if (file.exists(existing)) inputs[[key]] <- normalizePath(existing, winslash = "/")
      }
      if (is.character(source) && length(source) == 1L && nzchar(source) && file.exists(source)) {
        target <- file.path(assets, paste0(prefix, "-", key, ".", tb_file_extension(source)))
        if (!identical(normalizePath(source, winslash = "/"), normalizePath(target, winslash = "/", mustWork = FALSE)) &&
            !file.copy(source, target, overwrite = TRUE)) stop("无法保存流程输入：", key)
        inputs[[key]] <- normalizePath(target, winslash = "/")
      }
    }
    inputs
  }
  flow$inputs <- snapshot(flow$inputs, "shared")
  for (key in names(flow$stage_inputs)) flow$stage_inputs[[key]] <- snapshot(flow$stage_inputs[[key]], key)
  images <- file.path(dirname(path), flow$id, "images")
  dir.create(images, recursive = TRUE, showWarnings = FALSE)
  for (key in names(gallery)) {
    target <- file.path(images, paste0(key, ".png"))
    if (!file.copy(gallery[[key]]$path, target, overwrite = TRUE)) stop("无法保存流程选图。")
    gallery[[key]]$path <- target
  }
  records <- lapply(jobs, function(x) x[c("directory", "id", "tool")])
  temp <- tempfile(tmpdir = dirname(path))
  saveRDS(list(flow = flow, jobs = records, gallery = gallery, saved = Sys.time()), temp)
  previous <- paste0(path, ".previous")
  if (file.exists(path) && !file.rename(path, previous)) stop("无法替换流程进度。")
  if (!file.rename(temp, path)) {
    if (file.exists(previous)) file.rename(previous, path)
    stop("无法保存流程进度。")
  }
  if (file.exists(previous)) unlink(previous)
  invisible(path)
}

tb_flow_load <- function(root) {
  path <- tb_flow_checkpoint(root)
  if (!file.exists(path) && file.exists(paste0(path, ".previous"))) path <- paste0(path, ".previous")
  if (!file.exists(path)) return(NULL)
  saved <- readRDS(path)
  # An older single-cell checkpoint may include a retired step. Replace its
  # node in place and restart that step when it was the current destination.
  if (identical(saved$flow$kind, "sc_workflow")) {
    nodes <- tb_flow_nodes(saved$flow)
    retired <- which(!vapply(nodes, function(node) node$tool %in% tb_tool_catalog()$id, logical(1)))
    for (i in retired) {
      key <- nodes[[i]]$id
      nodes[[i]] <- list(id = "matrix_heatmap", tool = "matrix_heatmap")
      saved$jobs[[key]] <- NULL
      saved$gallery <- Filter(function(item) !identical(item$step, key), saved$gallery)
      for (field in c("approved", "skipped", "stage_params", "stage_inputs", "stage_styles"))
        saved$flow[[field]][[key]] <- NULL
    }
    saved$flow$nodes <- nodes
  }
  saved
}

tb_restored_job <- function(record) {
  active <- tb_lookup_job(record$directory)
  if (!is.null(active)) return(active)
  record$process <- list(is_alive = function() FALSE)
  if (tb_read_status(record$directory)$status %in% c("queued", "running"))
    tb_status_write(record$directory, "failed", summary = "上次服务已停止，请重新运行当前步骤；已完成步骤仍可查看。")
  record
}

tb_save_result_copy <- function(root, directory) {
  settings <- tb_read_settings(root)
  destination <- settings$export_folder
  if (!nzchar(destination %||% "")) return(invisible(NULL))
  destination <- normalizePath(destination, winslash = "/", mustWork = TRUE)
  target <- file.path(destination, paste0("biometa-", basename(directory)))
  if (identical(normalizePath(directory, winslash = "/"), target)) return(invisible(NULL))
  dir.create(target, showWarnings = FALSE)
  files <- list.files(directory, full.names = TRUE, all.files = TRUE, no.. = TRUE)
  files <- files[basename(files) != "working"]
  if (identical(settings$include_reproduce, FALSE)) files <- files[!basename(files) %in% c("reproduce.R", "data")]
  if (!all(file.copy(files, target, recursive = TRUE, overwrite = TRUE))) stop("结果保存地址写入失败：", target)
  invisible(target)
}
