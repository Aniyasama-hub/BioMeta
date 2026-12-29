# Optional native Rust acceleration bridge (biometa-core.exe) with pure-R fallback.

.tb_rust_env <- new.env(parent = emptyenv())

tb_rust_binary <- function(root = NULL) {
  if (identical(Sys.getenv("BIOMETA_NO_RUST"), "1")) return(NULL)
  candidates <- character()
  if (!is.null(root) && nzchar(root)) {
    candidates <- c(candidates,
      file.path(root, "bin", "biometa-core.exe"),
      file.path(root, "app", "bin", "biometa-core.exe"))
  }
  frames <- Filter(Negate(is.null), lapply(sys.frames(), function(f) f$ofile))
  if (length(frames)) {
    r_dir <- dirname(normalizePath(tail(frames, 1L)[[1L]], winslash = "/", mustWork = FALSE))
    candidates <- c(candidates, file.path(dirname(r_dir), "bin", "biometa-core.exe"))
  }
  if (!is.null(.tb_rust_env$root) && nzchar(.tb_rust_env$root)) {
    candidates <- c(candidates, file.path(.tb_rust_env$root, "bin", "biometa-core.exe"))
  }
  candidates <- c(candidates,
    file.path(getwd(), "bin", "biometa-core.exe"),
    file.path(getwd(), "app", "bin", "biometa-core.exe"))
  hits <- unique(candidates[file.exists(candidates)])
  if (!length(hits)) return(NULL)
  normalizePath(hits[1L], winslash = "/", mustWork = FALSE)
}

tb_rust_available <- function(root = NULL) {
  !is.null(tb_rust_binary(root))
}

.tb_rust_run <- function(args, root = NULL) {
  exe <- tb_rust_binary(root)
  if (is.null(exe)) return(NULL)
  res <- tryCatch(
    suppressWarnings(system2(exe, args = args, stdout = TRUE, stderr = TRUE)),
    error = function(e) NULL
  )
  status <- attr(res, "status")
  if (is.null(res) || (!is.null(status) && !identical(as.integer(status), 0L))) return(NULL)
  res
}

.tb_rust_write_matrix <- function(x, path) {
  df <- data.frame(gene_id = rownames(x) %||% as.character(seq_len(nrow(x))), x, check.names = FALSE)
  utils::write.csv(df, path, row.names = FALSE, na = "")
  path
}

tb_rust_qc_matrix_file <- function(path, mt_prefix = "MT-", min_genes = 0L, min_umi = 0, max_mt = 100, root = NULL) {
  if (!file.exists(path) || is.null(tb_rust_binary(root))) return(NULL)
  tmp <- tempfile("bm-rust-qc-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  out_sample <- file.path(tmp, "samples.csv")
  out_summary <- file.path(tmp, "summary.json")
  ok <- .tb_rust_run(c(
    "qc-matrix",
    "--input", normalizePath(path, winslash = "/", mustWork = TRUE),
    "--output-sample", out_sample,
    "--output-summary", out_summary,
    "--mt-prefix", as.character(mt_prefix),
    "--min-genes", as.character(as.integer(min_genes)),
    "--min-umi", as.character(as.numeric(min_umi)),
    "--max-mt", as.character(as.numeric(max_mt))
  ), root = root)
  if (is.null(ok) || !file.exists(out_sample) || !file.exists(out_summary)) return(NULL)
  list(
    samples = utils::read.csv(out_sample, stringsAsFactors = FALSE, check.names = FALSE),
    summary = jsonlite::read_json(out_summary, simplifyVector = TRUE)
  )
}

tb_rust_qc_matrix_counts <- function(x, mt_prefix = "MT-", min_genes = 0L, min_umi = 0, max_mt = 100,
                                     root = NULL, force = FALSE) {
  if (!is.matrix(x) || (!force && length(x) < 10000L) || is.null(tb_rust_binary(root))) return(NULL)
  tmp <- tempfile("bm-rust-qcc-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  in_path <- .tb_rust_write_matrix(x, file.path(tmp, "counts.csv"))
  tb_rust_qc_matrix_file(in_path, mt_prefix = mt_prefix, min_genes = min_genes,
    min_umi = min_umi, max_mt = max_mt, root = root)
}

tb_rust_var_scale <- function(x, top_n = nrow(x), log2_pseudo = NULL, row_zscore = FALSE,
                              root = NULL, force = FALSE) {
  if (!is.matrix(x) || nrow(x) < 2L || ncol(x) < 2L || (!force && length(x) < 10000L)) return(NULL)
  if (is.null(tb_rust_binary(root))) return(NULL)
  tmp <- tempfile("bm-rust-var-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  in_path <- .tb_rust_write_matrix(x, file.path(tmp, "matrix.csv"))
  out_path <- file.path(tmp, "scaled.csv")
  args <- c(
    "matrix-algo", "--mode", "var-scale",
    "--input", in_path,
    "--top-n", as.character(as.integer(min(top_n, nrow(x)))),
    "--output", out_path
  )
  if (!is.null(log2_pseudo)) args <- c(args, "--log2", as.character(as.numeric(log2_pseudo)))
  if (isTRUE(row_zscore)) args <- c(args, "--row-zscore")
  ok <- .tb_rust_run(args, root = root)
  if (is.null(ok) || !file.exists(out_path)) return(NULL)
  df <- utils::read.csv(out_path, row.names = 1L, check.names = FALSE, stringsAsFactors = FALSE)
  mat <- as.matrix(df)
  storage.mode(mat) <- "double"
  mat
}

tb_rust_dist <- function(x, metric = "euclidean", axis = "rows", root = NULL, force = FALSE) {
  if (!is.matrix(x) || !metric %in% c("pearson", "spearman", "euclidean", "manhattan")) return(NULL)
  if (!force && length(x) < 10000L) return(NULL)
  if (any(!is.finite(x)) || is.null(tb_rust_binary(root))) return(NULL)
  tmp <- tempfile("bm-rust-dist-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  in_path <- .tb_rust_write_matrix(x, file.path(tmp, "matrix.csv"))
  out_path <- file.path(tmp, "dist.csv")
  ok <- .tb_rust_run(c(
    "matrix-algo", "--mode", "dist",
    "--metric", metric,
    "--axis", axis,
    "--input", in_path,
    "--output", out_path
  ), root = root)
  if (is.null(ok) || !file.exists(out_path)) return(NULL)
  df <- utils::read.csv(out_path, row.names = 1L, check.names = FALSE, stringsAsFactors = FALSE)
  mat <- as.matrix(df)
  storage.mode(mat) <- "double"
  if (any(!is.finite(mat))) return(NULL)
  stats::as.dist(mat)
}

tb_rust_kmeans <- function(x, k, max_iter = 100L, seed = 10429L, root = NULL, force = FALSE) {
  if (!is.matrix(x) || (!force && length(x) < 10000L) || is.null(tb_rust_binary(root))) return(NULL)
  tmp <- tempfile("bm-rust-km-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  in_path <- .tb_rust_write_matrix(x, file.path(tmp, "matrix.csv"))
  out_csv <- file.path(tmp, "clusters.csv")
  out_json <- file.path(tmp, "summary.json")
  ok <- .tb_rust_run(c(
    "matrix-algo", "--mode", "kmeans",
    "--k", as.character(as.integer(k)),
    "--max-iter", as.character(as.integer(max_iter)),
    "--seed", as.character(as.integer(seed)),
    "--input", in_path,
    "--output", out_csv,
    "--summary", out_json
  ), root = root)
  if (is.null(ok) || !file.exists(out_csv) || !file.exists(out_json)) return(NULL)
  list(
    clusters = utils::read.csv(out_csv, stringsAsFactors = FALSE, check.names = FALSE),
    summary = jsonlite::read_json(out_json, simplifyVector = TRUE)
  )
}

tb_rust_ppi_filter <- function(edges_path, nodes = NULL, min_score = 0.7, scale = "auto",
                               root = NULL, force = FALSE) {
  if (!file.exists(edges_path) || is.null(tb_rust_binary(root))) return(NULL)
  if (!force && isTRUE(file.info(edges_path)$size < 100000L)) return(NULL)
  tmp <- tempfile("bm-rust-ppi-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  out_csv <- file.path(tmp, "edges.csv")
  out_json <- file.path(tmp, "summary.json")
  args <- c(
    "ppi-filter",
    "--edges", normalizePath(edges_path, winslash = "/", mustWork = TRUE),
    "--min-score", as.character(as.numeric(min_score)),
    "--scale", as.character(scale),
    "--output", out_csv,
    "--summary", out_json
  )
  if (!is.null(nodes) && length(nodes)) {
    nodes_path <- file.path(tmp, "nodes.txt")
    writeLines(unique(as.character(nodes)), nodes_path)
    args <- c(args, "--nodes", nodes_path)
  }
  ok <- .tb_rust_run(args, root = root)
  if (is.null(ok) || !file.exists(out_csv)) return(NULL)
  list(
    edges = utils::read.csv(out_csv, stringsAsFactors = FALSE, check.names = FALSE),
    summary = if (file.exists(out_json)) jsonlite::read_json(out_json, simplifyVector = TRUE) else NULL
  )
}

tb_rust_gmt_filter <- function(gmt_path, genes, min_size = 5L, max_size = 500L, root = NULL, force = FALSE) {
  if (!file.exists(gmt_path) || !length(genes) || (!force && length(genes) < 500L) || is.null(tb_rust_binary(root)))
    return(NULL)
  tmp <- tempfile("bm-rust-gmt-")
  dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  genes_path <- file.path(tmp, "genes.txt")
  writeLines(unique(as.character(genes)), genes_path)
  out_json <- file.path(tmp, "sets.json")
  ok <- .tb_rust_run(c(
    "gmt-filter",
    "--gmt", normalizePath(gmt_path, winslash = "/", mustWork = TRUE),
    "--genes", genes_path,
    "--min-size", as.character(as.integer(min_size)),
    "--max-size", as.character(as.integer(max_size)),
    "--output", out_json
  ), root = root)
  if (is.null(ok) || !file.exists(out_json)) return(NULL)
  jsonlite::read_json(out_json, simplifyVector = FALSE)
}
