# Isolated selected-R process. Latest means compatible with this R/Bioconductor release.
args <- commandArgs(trailingOnly = TRUE)
mode <- args[1]; report <- args[2]; lib <- args[3]
preferred_type <- if (.Platform$OS.type == "windows") "win.binary" else getOption("pkgType")
options(timeout = 180, repos = c(CRAN = "https://cloud.r-project.org"),
  pkgType = preferred_type, install.packages.check.source = "no")
if (nzchar(lib)) { dir.create(lib, recursive = TRUE, showWarnings = FALSE); .libPaths(c(lib, .libPaths())) }
if (!requireNamespace("BiocManager", quietly = TRUE)) stop("请先为所选 R 安装 BiocManager。")
repos <- BiocManager::repositories()
script_file <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])
app_root <- dirname(dirname(normalizePath(script_file, winslash = "/", mustWork = TRUE)))
source(file.path(app_root, "R", "toolbox.R"), encoding = "UTF-8")
dependencies <- tb_dependency_report()
required <- dependencies$package[dependencies$required]
events_path <- paste0(report, ".events.jsonl")

emit_event <- function(payload) {
  line <- jsonlite::toJSON(payload, auto_unbox = TRUE)
  cat(line, "\n", file = events_path, append = TRUE, sep = "")
}

index_available <- function(repos, type) {
  bin <- available.packages(repos = repos, type = type)
  src <- if (identical(type, "source")) bin else tryCatch(available.packages(repos = repos, type = "source"), error = function(e) bin)
  only_src <- setdiff(rownames(src), rownames(bin))
  merged <- if (length(only_src)) rbind(bin, src[only_src, , drop = FALSE]) else bin
  list(merged = merged, bin_names = rownames(bin))
}

idx_before <- index_available(repos, preferred_type)
available_before <- idx_before$merged
if (!nrow(available_before)) stop("未能读取仓库索引，请检查网络和仓库地址后重试。")

if (mode == "update") {
  unlink(events_path)
  wanted <- args[-(1:3)]
  if (identical(wanted, "__all__")) {
    current_before <- installed.packages()
    current_before <- current_before[!duplicated(current_before[, "Package"]) &
      (is.na(current_before[, "Priority"]) | current_before[, "Priority"] != "base"), , drop = FALSE]
    wanted <- current_before[, "Package"][vapply(seq_len(nrow(current_before)), function(i) {
      name <- current_before[i, "Package"]
      name %in% rownames(available_before) && utils::compareVersion(current_before[i, "Version"], available_before[name, "Version"]) < 0L
    }, logical(1))]
    wanted <- union(wanted, intersect(setdiff(required, current_before[, "Package"]), rownames(available_before)))
  }
  installed_ver <- function(pkg) {
    p <- installed.packages()
    hit <- which(p[, "Package"] == pkg)
    if (!length(hit)) return("未安装")
    as.character(p[hit[1L], "Version"])
  }
  updated_count <- 0L
  failed_pkgs <- character()
  for (pkg in wanted) {
    before_ver <- installed_ver(pkg)
    target_ver <- if (pkg %in% rownames(available_before)) available_before[pkg, "Version"] else NA_character_
    pkg_type <- if (pkg %in% idx_before$bin_names) preferred_type else "source"
    err_msg <- ""
    ok <- tryCatch({
      withCallingHandlers({
        utils::install.packages(pkg, lib = lib, repos = repos, type = pkg_type,
          dependencies = c("Depends", "Imports", "LinkingTo"), quiet = TRUE)
      }, warning = function(w) {
        msg <- conditionMessage(w)
        if (grepl("non-zero exit status|not available|unable to access", msg, ignore.case = TRUE)) {
          err_msg <<- msg
        }
        invokeRestart("muffleWarning")
      })
      TRUE
    }, error = function(e) {
      err_msg <<- conditionMessage(e)
      FALSE
    })
    after_ver <- installed_ver(pkg)
    reached <- ok && !identical(after_ver, "未安装") &&
      (is.na(target_ver) || utils::compareVersion(after_ver, target_ver) >= 0L || !identical(after_ver, before_ver))
    if (reached) {
      updated_count <- updated_count + 1L
      emit_event(list(event = "pkg_done", package = pkg, from = before_ver, to = after_ver, status = "ok"))
    } else {
      failed_pkgs <- c(failed_pkgs, pkg)
      if (!nzchar(err_msg)) err_msg <- paste0("未能升级至 ", target_ver %||% "最新版本")
      emit_event(list(event = "pkg_done", package = pkg, from = before_ver, to = after_ver,
        status = "error", error = substr(err_msg, 1L, 140L)))
    }
  }
  emit_event(list(event = "all_done", updated = updated_count, failed = length(failed_pkgs),
    total = length(wanted), failed_packages = as.list(failed_pkgs)))
}

idx_after <- index_available(repos, preferred_type)
available <- idx_after$merged
installed <- installed.packages()
installed <- installed[!duplicated(installed[, "Package"]), , drop = FALSE]
installed <- installed[is.na(installed[, "Priority"]) | installed[, "Priority"] != "base", , drop = FALSE]
rows <- lapply(seq_len(nrow(installed)), function(i) {
  name <- installed[i, "Package"]
  latest <- if (name %in% rownames(available)) available[name, "Version"] else NA_character_
  desc <- packageDescription(name, lib.loc = installed[i, "LibPath"])
  url <- if (name %in% rownames(available)) paste0(available[name, "Repository"], "/", name, "_", latest, ".tar.gz") else ""
  if (!is.null(desc$URL)) url <- trimws(strsplit(desc$URL, "[,\n]")[[1]][1])
  data.frame(package = name, current = installed[i, "Version"], latest = latest,
    description = if (is.null(desc$Title)) name else desc$Title, url = url,
    outdated = !is.na(latest) && utils::compareVersion(installed[i, "Version"], latest) < 0L)
})
# Base packages are managed by the R installation; recommended packages are checked too.
result <- do.call(rbind, rows)
missing <- setdiff(dependencies$package, result$package)
if (length(missing)) for (name in missing) {
  latest <- if (name %in% rownames(available)) available[name, "Version"] else NA_character_
  result <- rbind(result, data.frame(package = name, current = "未安装", latest = latest,
    description = "工作站功能依赖", url = paste0("https://bioconductor.org/packages/", name), outdated = !is.na(latest)))
}
attr(result, "R_version") <- as.character(getRversion())
if (mode == "update") attr(result, "update_summary") <- list(updated = updated_count, failed = failed_pkgs)
saveRDS(result, report)
if (mode == "update" && length(failed_pkgs) && updated_count == 0L) stop("部分包仍未达到仓库版本，请查看安装日志。")
