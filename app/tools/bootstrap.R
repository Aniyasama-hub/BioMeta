#!/usr/bin/env Rscript
# Check by default. Package installation happens only with an explicit --install.
args <- commandArgs(trailingOnly = TRUE)
optional_args <- grep("^--optional=", args, value = TRUE)
if (!all(setdiff(args, optional_args) %in% c("--check", "--install", "--with-optional")))
  stop("Use --check or --install [--with-optional | --optional=PACKAGE].")
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])
root <- normalizePath(file.path(dirname(script), ".."), winslash = "/", mustWork = TRUE)
settings_file <- file.path(root, "results/toolbox/settings.json")
if (file.exists(settings_file) && requireNamespace("jsonlite", quietly = TRUE)) {
  settings <- jsonlite::fromJSON(paste(readLines(settings_file, encoding = "UTF-8", warn = FALSE), collapse = "\n"))
  if (identical(settings$library_r, as.character(getRversion())) &&
      length(settings$package_library) == 1L && dir.exists(settings$package_library))
    .libPaths(c(settings$package_library, .libPaths()))
}
options(repos = c(CRAN = "https://mirrors.tuna.tsinghua.edu.cn/CRAN/"),
        BioC_mirror = "https://mirrors.tuna.tsinghua.edu.cn/bioconductor",
        pkgType = if (.Platform$OS.type == "windows") "win.binary" else getOption("pkgType"),
        install.packages.check.source = "no")
source(file.path(root, "R/toolbox.R"), encoding = "UTF-8")
report <- tb_dependency_report()
optional <- report$package[!report$required]
selected <- sub("^--optional=", "", optional_args)
if (!all(selected %in% optional)) stop("Unknown optional package. Choose from: ", paste(optional, collapse = ", "))
if ("--with-optional" %in% args) selected <- optional

install_attempt <- function(expr) {
  tryCatch(force(expr), error = function(e) message("Installation attempt failed: ", conditionMessage(e)))
}
if ("--install" %in% args) {
  wanted <- report$package[!report$installed & (report$required | report$package %in% selected)]
  if (length(wanted)) {
    if (file.access(.libPaths()[1L], 2L) != 0L) {
      library <- file.path(root, "results/toolbox/libraries", paste0("R-", getRversion()))
      dir.create(library, recursive = TRUE, showWarnings = FALSE)
      if (file.access(library, 2L) != 0L) stop("No writable R library. Run Setup.cmd.")
      .libPaths(c(library, .libPaths()))
    }
    if (!requireNamespace("BiocManager", quietly = TRUE))
      install_attempt(install.packages("BiocManager"))
    core <- intersect(wanted, report$package[report$required])
    if (length(core)) BiocManager::install(core, ask = FALSE, update = FALSE)
    for (package in intersect(wanted, selected)) {
      if (length(find.package(package, quiet = TRUE))) next
      install_attempt(BiocManager::install(package, ask = FALSE, update = FALSE))
      if (package == "monocle3" && !requireNamespace(package, quietly = TRUE)) {
        install_attempt(install.packages(package, repos = c(
          "https://cole-trapnell-lab.r-universe.dev", BiocManager::repositories())))
        if (!requireNamespace(package, quietly = TRUE)) {
          install_attempt({
            if (!requireNamespace("remotes", quietly = TRUE)) install.packages("remotes")
            remotes::install_github("cole-trapnell-lab/monocle3", upgrade = "never")
          })
        }
      }
      if (!requireNamespace(package, quietly = TRUE))
        message("Optional package ", package, " could not be installed. Check the installation log and retry with --optional=", package, ".")
    }
  }
  report <- tb_dependency_report()
}
cat("R", as.character(getRversion()), "\n")
print(report[c("package", "required", "installed", "version")], row.names = FALSE)
missing_optional <- report$package[!report$required & !report$installed]
if (length(missing_optional))
  cat("Optional packages missing (startup allowed):", paste(missing_optional, collapse = ", "), "\n")
quit(status = if (all(report$installed[report$required])) 0L else 2L)
