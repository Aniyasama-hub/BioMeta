tb_reference_dir <- function(root) {
  override <- Sys.getenv("BIOMETA_REFERENCE_DIR")
  if (nzchar(override)) normalizePath(override, winslash = "/", mustWork = FALSE)
  else file.path(root, "results", "toolbox", "references")
}

tb_reference_read <- function(path) {
  if (file.exists(path)) tryCatch(readRDS(path), error = function(e) NULL) else NULL
}

tb_reference_write <- function(path, writer) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  staged <- tempfile(".reference-", tmpdir = dirname(path))
  on.exit(unlink(staged))
  writer(staged)
  if (!suppressWarnings(file.rename(staged, path))) stop("Could not replace reference: ", path)
  invisible(path)
}

tb_reference_save <- function(object, path) tb_reference_write(path, function(file) saveRDS(object, file))

tb_reference_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

tb_reference_python_http <- function(python, url, user_agent, destfile, timeout) {
  script <- paste(
    "import os, shutil, sys, urllib.request, urllib.error",
    "try:",
    "    req = urllib.request.Request(sys.argv[1], headers={'User-Agent': sys.argv[2]})",
    "    with urllib.request.urlopen(req, timeout=float(sys.argv[4])) as r:",
    "        with open(sys.argv[3], 'wb') as out:",
    "            shutil.copyfileobj(r, out)",
    "        size = r.headers.get('Content-Length')",
    "        if size is not None and os.path.getsize(sys.argv[3]) != int(size):",
    "            raise OSError('Incomplete HTTP response')",
    "        print(r.status)",
    "except urllib.error.HTTPError as e:",
    "    print(e.code)",
    sep = "\n")
  response <- processx::run(python, c("-c", script, url, user_agent, destfile, timeout),
    timeout = timeout * 1000L, error_on_status = FALSE,
    encoding = "UTF-8", windows_hide_window = TRUE)
  if (response$status != 0L) stop("HTTPS fallback failed or timed out.")
  as.integer(trimws(response$stdout))
}

tb_reference_client <- function(offline = FALSE) {
  last <- -Inf
  unavailable <- character()
  python <- unname(Sys.which("python"))
  use_python <- FALSE
  user_agent <- "BioWorkbench/1.0"
  throttle <- function() {
    Sys.sleep(max(0, 0.35 - (proc.time()[["elapsed"]] - last)))
    last <<- proc.time()[["elapsed"]]
  }
  request <- function(url, path, timeout) {
    throttle()
    if (use_python) return(tb_reference_python_http(python, url, user_agent, path, timeout))
    tryCatch({
      result <- curl::curl_fetch_disk(url, path, handle = curl::new_handle(useragent = user_agent,
        connecttimeout = 4, timeout = timeout, followlocation = TRUE))
      result$status_code
    }, error = function(e) {
      if (!nzchar(python) || !grepl("schannel|SSL connect", conditionMessage(e), ignore.case = TRUE) ||
          !requireNamespace("processx", quietly = TRUE)) stop(e)
      use_python <<- TRUE
      throttle()
      tb_reference_python_http(python, url, user_agent, path, timeout)
    })
  }
  function(url, destfile = NULL, timeout = 15L) {
    host <- sub("^https://([^/]+)/.*", "\\1", url)
    if (offline || host %in% unavailable) return(NULL)
    path <- destfile
    if (is.null(path)) {
      path <- tempfile()
      on.exit(unlink(path))
    }
    for (attempt in seq_len(3L)) {
      if (attempt > 1L) Sys.sleep(attempt - 1L)
      status <- tryCatch(request(url, path, timeout), error = identity)
      if (inherits(status, "error")) {
        reason <- conditionMessage(status)
        next
      }
      if (status %in% c(400L, 404L)) return(NULL)
      if (status == 200L) {
        if (!is.null(destfile)) return(0L)
        return(readChar(path, file.info(path)$size, useBytes = TRUE))
      }
      reason <- paste("HTTP", status)
      if (!status %in% c(408L, 429L, 500:599)) break
    }
    unavailable <<- c(unavailable, host)
    warning("Reference request failed (", host, "): ", reason, call. = FALSE)
    NULL
  }
}

tb_reference_tsv <- function(body, columns) {
  if (is.null(body) || !nzchar(trimws(body)))
    return(stats::setNames(as.data.frame(matrix(character(), nrow = 0L, ncol = length(columns))), columns))
  lines <- strsplit(body, "\n", fixed = TRUE)[[1L]]
  lines <- sub("\r$", "", lines)
  lines <- lines[nzchar(lines)]
  fields <- lengths(strsplit(lines, "\t", fixed = TRUE))
  if (!length(fields) || any(fields != length(columns))) {
    warning("Reference endpoint returned an invalid tabular response.", call. = FALSE)
    return(tb_reference_tsv(NULL, columns))
  }
  utils::read.delim(text = lines, header = FALSE, col.names = columns, quote = "",
    comment.char = "", colClasses = "character", encoding = "UTF-8")
}

tb_reference_pathways <- function(value) {
  ids <- unique(trimws(unlist(strsplit(as.character(unlist(value)), "[,;[:space:]]+"))))
  ids <- ids[nzchar(ids)]
  if (any(!grepl("^(map|hsa|mmu|ko|rn)[0-9]{5}$", ids))) stop("Invalid KEGG pathway ID.")
  ids
}

tb_reference_kgml <- function(root, id, fetch, force = FALSE) {
  stopifnot(length(id) == 1L, identical(tb_reference_pathways(id), id))
  path <- file.path(tb_reference_dir(root), "kegg-kgml", paste0(id, ".xml"))
  parse <- function(x) tryCatch({
    doc <- xml2::read_xml(x, options = "NONET")
    if (xml2::xml_name(doc) == "pathway" && identical(xml2::xml_attr(doc, "number"), substring(id, nchar(id) - 4L))) doc
  }, error = function(e) NULL)
  old <- if (file.exists(path)) parse(path)
  if (is.null(old) && file.exists(sub("[.]xml$", ".kgml", path))) old <- parse(sub("[.]xml$", ".kgml", path))
  if (!is.null(old) && !force) return(old)
  url <- function(key) paste0("https://rest.kegg.jp/get/", key, "/kgml")
  body <- fetch(url(id))
  # KEGG distributes many reference KGML documents under the KO prefix.
  if (is.null(body) && startsWith(id, "map")) body <- fetch(url(sub("^map", "ko", id)))
  doc <- if (!is.null(body)) parse(body)
  if (is.null(doc)) return(if (force) NULL else old)
  tb_reference_write(path, function(file) writeLines(body, file, useBytes = TRUE))
  doc
}

tb_compound_valid <- function(value, links = FALSE) {
  is.list(value) && is.data.frame(value$table) && nrow(value$table) > 0L &&
    all(c("compound_id", if (links) "pathway_id" else "name") %in% names(value$table))
}

tb_compound_snapshot <- function(root, fetch, links = FALSE, force = FALSE) {
  file <- if (links) "kegg-cpd-pathway.rds" else "kegg-compound.rds"
  path <- file.path(tb_reference_dir(root), file)
  old <- tb_reference_read(path)
  if (!force && tb_compound_valid(old, links)) return(old)
  base <- "https://rest.kegg.jp/"
  urls <- paste0(base, if (links) c("link/pathway/cpd", "list/pathway/map", "get/br:br08901/json") else "list/compound")
  metabolic_ids <- NULL
  if (links) {
    data <- tb_reference_tsv(fetch(urls[1L]), c("compound_id", "pathway_id"))
    labels <- tb_reference_tsv(fetch(urls[2L]), c("pathway_id", "name"))
    labels$pathway_id <- sub("^path:", "", labels$pathway_id)
    data$pathway_id <- sub("^path:", "", data$pathway_id)
    data <- merge(data, labels, by = "pathway_id")
    hierarchy <- fetch(urls[3L])
    if (!is.null(hierarchy)) {
      categories <- tryCatch(jsonlite::fromJSON(hierarchy, simplifyVector = FALSE)$children,
        error = function(e) NULL)
      category <- Filter(function(x) identical(x$name, "Metabolism"), categories)
      if (length(category)) {
        entries <- unlist(lapply(category[[1L]]$children, function(section)
          lapply(section$children, function(pathway) pathway$name)), use.names = FALSE)
        ids <- sub("^([0-9]{5}).*$", "\\1", entries)
        metabolic_ids <- unique(paste0("map", ids[grepl("^[0-9]{5}$", ids)]))
      }
    }
  } else {
    data <- tb_reference_tsv(fetch(urls), c("compound_id", "name"))
  }
  data$compound_id <- sub("^cpd:", "", data$compound_id)
  data <- unique(data[grepl("^C[0-9]{5}$", data$compound_id) & nzchar(data$name), , drop = FALSE])
  if (!nrow(data)) return(NULL)
  value <- list(table = data, urls = urls, retrieved = tb_reference_utc(), metabolic_ids = metabolic_ids)
  tb_reference_save(value, path)
  value
}
