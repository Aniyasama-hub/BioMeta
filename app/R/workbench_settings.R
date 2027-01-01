# Settings can be read independently of the toolbox, including during startup.
if (!exists("tb_palettes", mode = "function")) {
  settings_sources <- Filter(Negate(is.null), lapply(sys.frames(), function(frame) frame$ofile))
  if (length(settings_sources)) source(file.path(dirname(tail(settings_sources, 1L)[[1L]]),
    "style_schema.R"), local = TRUE, encoding = "UTF-8")
  rm(settings_sources)
}

tb_settings_file <- function(root) file.path(root, "results", "toolbox", "settings.json")

tb_settings_defaults <- function() list(
  project_folder = "", project_auto = FALSE, species = "mouse",
  language = "zh-CN", theme = "night", motion = "standard", density = "comfortable",
  tooltip = "hover", collapse_advanced = TRUE,
  padj = 0.05, log2fc = 1, heatmap_top = 50L, row_scale = TRUE,
  distance = "pearson", linkage = "complete",
  palette_preset = "default", direction = "all", fit_type = "parametric",
  min_count = 10L, min_samples = 3L, pca_top = 500L, pca_scale = FALSE,
  sc_norm_method = "LogNormalize", sc_dimred_method = "UMAP", sc_cluster_method = "Louvain",
  sc_doublet_method = "none", sc_trajectory_method = "MST_Diffusion", sc_deg_method = "wilcoxon",
  plot_theme = "classic", font_family = "sans", legend_position = "right", legend_direction = "auto",
  dpi = 300L, export_format = "png",
  export_folder = "", workflow_autosave = TRUE, include_reproduce = TRUE,
  example_dataset = "synthetic",
  rscript = "", python = "", rstudio = "", bioconductor = "https://bioconductor.org",
  parallel_workers = 1L, package_library = "", library_r = "", retain = 0L,
  github_token = ""
)

tb_normalize_settings <- function(saved, strict = FALSE) {
  defaults <- tb_settings_defaults()
  if (!is.list(saved)) saved <- list()
  cfg <- utils::modifyList(defaults, saved)
  if (identical(cfg$theme, "verdant")) cfg$theme <- "night"
  choices <- list(species = c("human", "mouse"), language = c("zh-CN", "zh-TW", "en", "fr"),
    theme = c("night", "classic", "eyecare"), motion = c("standard", "reduced"),
    density = c("comfortable", "compact"), tooltip = c("hover", "off"),
    distance = c("pearson", "spearman", "euclidean", "manhattan"),
    linkage = c("complete", "average", "single", "ward.D2"),
    palette_preset = c("default", names(tb_palettes())),
    direction = c("all", "up", "down"), fit_type = c("parametric", "local", "mean"),
    sc_norm_method = c("LogNormalize", "edgeR_TMM", "SCTransform"),
    sc_dimred_method = c("UMAP", "tSNE", "PCA"),
    sc_cluster_method = c("Louvain", "Leiden", "Walktrap"),
    sc_doublet_method = c("none", "pANN_kNN", "scDblFinder"),
    sc_trajectory_method = c("MST_Diffusion", "Slingshot", "Monocle3"),
    sc_deg_method = c("wilcoxon", "pseudobulk"),
    plot_theme = c("classic", "minimal", "bw"), font_family = c("sans", "serif", "mono"),
    legend_position = c("right", "bottom", "left", "top", "none"),
    legend_direction = c("auto", "horizontal", "vertical"), dpi = c(300L, 600L),
    export_format = c("png", "pdf", "svg", "tiff"))
  for (key in names(defaults)) {
    value <- cfg[[key]]
    default <- defaults[[key]]
    valid <- length(value) == 1L && is.atomic(value) && !is.na(value) &&
      switch(typeof(default), logical = is.logical(value), character = is.character(value),
        double = is.numeric(value) && is.finite(value),
        integer = is.numeric(value) && is.finite(value) && value == floor(value) &&
          abs(value) <= .Machine$integer.max)
    valid <- valid && (is.null(choices[[key]]) || value %in% choices[[key]]) &&
      switch(key, padj = value > 0 && value <= 1, log2fc = value >= 0,
        heatmap_top = value >= 1, min_count = value >= 0, min_samples = value >= 1,
        pca_top = value >= 2, parallel_workers = value >= 1 && value <= 8,
        retain = value >= 0 && value <= 10000,
        github_token = !grepl("[[:cntrl:]]", value), TRUE)
    if (strict && !valid) stop("设置值无效：", key)
    cfg[[key]] <- if (!valid) default else if (is.integer(default)) as.integer(value) else value
  }
  if (identical(cfg$linkage, "ward.D2") && !identical(cfg$distance, "euclidean")) {
    if (strict) stop("Ward.D2 须搭配欧氏距离。")
    cfg$linkage <- defaults$linkage
  }
  cfg
}

tb_read_settings <- function(root) {
  path <- tb_settings_file(root)
  saved <- if (file.exists(path)) tryCatch(jsonlite::read_json(path, simplifyVector = FALSE), error = function(e) NULL)
  tb_normalize_settings(saved)
}

tb_save_settings <- function(root, settings) {
  has_github_token <- "github_token" %in% names(settings)
  settings <- tb_normalize_settings(settings, strict = TRUE)
  path <- tb_settings_file(root)
  if (!has_github_token && file.exists(path)) settings$github_token <- tb_read_settings(root)$github_token
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  temp <- tempfile(tmpdir = dirname(path))
  on.exit(unlink(temp), add = TRUE)
  jsonlite::write_json(settings, temp, auto_unbox = TRUE, pretty = TRUE)
  if (!suppressWarnings(file.rename(temp, path))) {
    backup <- tempfile(tmpdir = dirname(path))
    if (!file.rename(path, backup)) stop("无法替换设置文件。")
    if (!file.rename(temp, path)) {
      file.rename(backup, path)
      stop("无法保存设置文件。")
    }
    unlink(backup)
  }
  invisible(settings)
}

tb_runtime_version <- function(path, kind) {
  path <- trimws(path)
  if (!nzchar(path)) return("")
  expected <- if (kind == "R") "^Rscript([.]exe)?$" else "^python(w|[0-9.]*)?([.]exe)?$"
  if (!grepl(expected, basename(path), ignore.case = TRUE) || !file.exists(path))
    stop("请选择有效的 ", kind, " 可执行文件。")
  args <- if (kind == "R") c("--vanilla", "-e", "cat(as.character(getRversion())); ok <- all(vapply(c('shiny','jsonlite','processx'),requireNamespace,logical(1),quietly=TRUE)); quit(status=if(ok) 0 else 2)") else "--version"
  version <- processx::run(normalizePath(path, winslash = "/"), args,
    timeout = 10000, error_on_status = FALSE, stderr_to_stdout = TRUE, env = tb_runtime_env(), windows_hide_window = TRUE)
  if (version$status == 2L && kind == "R") stop("已识别 R ", trimws(version$stdout), "，但缺少启动依赖。请先在该版本安装 shiny、jsonlite 和 processx。")
  if (version$status != 0L) stop(kind, " 无法正常运行。")
  trimws(version$stdout)
}

.tb_task_views <- new.env(parent = emptyenv())
.tb_package_update <- new.env(parent = emptyenv())

tb_pinned_runs <- function(root = NULL) {
  saved <- if (!is.null(root)) Filter(function(record) !identical(record$active, FALSE), tb_flow_records(root))
  unique(c(unlist(as.list(.tb_task_views), use.names = FALSE),
    unlist(lapply(saved, function(record) vapply(record$jobs, function(x) x$id, character(1))), use.names = FALSE)))
}
tb_package_updating <- function() isTRUE(.tb_package_update$busy)

tb_jobs_running <- function() {
  jobs <- Filter(Negate(is.null), as.list(.tb_jobs))
  any(vapply(jobs, function(job) job$process$is_alive(), logical(1)))
}

tb_delete_run <- function(root, directory) {
  jobs <- file.path(root, "results", "toolbox", "jobs")
  if (!dir.exists(directory)) return(FALSE)
  normalized <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  if (!identical(dirname(normalized), normalizePath(jobs, winslash = "/", mustWork = TRUE)) ||
      !grepl("^[0-9]{8}-[0-9]{6}-[a-zA-Z0-9]+$", basename(normalized))) stop("无法确认任务目录。")
  active <- tb_lookup_job(normalized)
  if (basename(normalized) %in% tb_pinned_runs(root) || (!is.null(active) && active$process$is_alive()) ||
      tb_read_status(normalized)$status %in% c("queued", "running")) return(FALSE)
  if (unlink(normalized, recursive = TRUE) != 0L || dir.exists(normalized)) stop("无法删除任务文件。")
  id <- basename(normalized)
  if (exists(id, envir = .tb_jobs, inherits = FALSE)) rm(list = id, envir = .tb_jobs)
  TRUE
}

tb_prune_runs <- function(root, limit) {
  if (limit == 0L) return(invisible(0L))
  runs <- tb_list_runs(root)
  old <- if (nrow(runs) > limit) tail(runs$directory, nrow(runs) - limit) else character()
  sum(vapply(rev(old), function(path) tb_delete_run(root, path), logical(1)))
}

tb_clean_empty_cache <- function(root) {
  if (tb_jobs_running() || tb_package_updating()) stop("请等待分析或包管理任务完成。")
  cache_roots <- file.path(root, "results", "toolbox", c("cache", "bulk-cache"))
  candidates <- unlist(lapply(cache_roots, list.dirs, full.names = TRUE, recursive = FALSE), use.names = FALSE)
  temporary <- list.dirs(tempdir(), full.names = TRUE, recursive = FALSE)
  candidates <- c(candidates, temporary[grepl("^(bulk-export-|biometa-debug-)", basename(temporary))])
  if (!length(candidates)) return(0L)
  parents <- normalizePath(c(cache_roots[dir.exists(cache_roots)], tempdir()), winslash = "/")
  candidates <- normalizePath(candidates, winslash = "/", mustWork = FALSE)
  active <- normalizePath(unname(shiny::resourcePaths()), winslash = "/", mustWork = FALSE)
  candidates <- candidates[dirname(candidates) %in% parents & !candidates %in% active]
  candidates <- Filter(function(path) dir.exists(path) && !length(list.files(path, all.files = TRUE, no.. = TRUE)), candidates)
  if (!length(candidates)) return(0L)
  # A nonrecursive removal also protects files created after the emptiness check.
  if (.Platform$OS.type == "windows") {
    env <- Sys.getenv()
    env[["BIOMETA_EMPTY_CACHE_PATHS"]] <- jsonlite::toJSON(candidates)
    processx::run("powershell.exe", c("-NoProfile", "-Command", paste(
      "foreach ($path in (ConvertFrom-Json -InputObject $env:BIOMETA_EMPTY_CACHE_PATHS)) {",
      "try { [IO.Directory]::Delete($path, $false) } catch [IO.IOException] {} }")),
      timeout = 15000, env = env, windows_hide_window = TRUE)
  } else {
    for (path in candidates) processx::run("rmdir", path, error_on_status = FALSE)
  }
  sum(!dir.exists(candidates))
}

tb_zip_outputs <- function(directory, file, include_reproduce = TRUE) {
  root <- file.path(directory, "outputs")
  files <- list.files(root, all.files = TRUE, recursive = TRUE)
  if (!length(files)) stop("此任务暂无可导出的输出。")
  if (tb_read_status(directory)$status == "completed") return(tb_zip_results(directory, file, include_reproduce = include_reproduce))
  stage <- tempfile()
  dir.create(stage)
  on.exit(unlink(stage, recursive = TRUE), add = TRUE)
  tool <- tb_job_request(directory)$tool %||% "analysis"
  for (name in files) {
    target <- file.path(stage, tb_export_target(name, tool))
    dir.create(dirname(target), recursive = TRUE, showWarnings = FALSE)
    if (!file.copy(file.path(root, name), target)) stop("结果打包失败：", name)
  }
  zip::zipr(file, list.files(stage, recursive = TRUE, all.files = TRUE), root = stage,
    include_directories = FALSE, mode = "mirror")
}
