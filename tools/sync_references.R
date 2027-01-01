reference_record <- function(cache, file, source, species, count, retrieved, version = NULL) {
  list(file = file, source = source, species = species, retrieved_utc = retrieved,
    package_version = version, entry_count = count,
    sha256 = digest::digest(file = file.path(cache, file), algo = "sha256"))
}

reference_manifest <- function(cache) {
  path <- file.path(cache, "manifest.json")
  if (!file.exists(path)) return(NULL)
  tryCatch({
    value <- jsonlite::read_json(path)
    valid_files <- function(files) all(grepl("^(?:[a-zA-Z0-9_-]+[.]rds|kegg-kgml/[a-zA-Z0-9_-]+[.](?:xml|kgml))$",
      files, perl = TRUE))
    if (identical(value$schema_version, 1L) && is.list(value$snapshots) &&
        (!length(value$snapshots) || length(names(value$snapshots)) == length(value$snapshots)) &&
        valid_files(names(value$snapshots))) value
  }, error = function(e) NULL)
}

reference_status <- function(root) {
  cache <- tb_reference_dir(root)
  manifest <- reference_manifest(cache)
  files <- list.files(cache, pattern = "[.]rds$", recursive = FALSE)
  kgml <- list.files(file.path(cache, "kegg-kgml"), pattern = "[.](xml|kgml)$")
  files <- sort(unique(c(files, file.path(rep("kegg-kgml", length(kgml)), kgml), names(manifest$snapshots))))
  snapshots <- lapply(files, function(file) {
    record <- manifest$snapshots[[file]]
    exists <- file.exists(file.path(cache, file)) && !dir.exists(file.path(cache, file))
    sha <- if (exists) digest::digest(file = file.path(cache, file), algo = "sha256")
    c(record %||% list(file = file, sha256 = sha), list(state = if (!exists) "missing"
      else if (is.null(record)) "untracked" else if (identical(sha, record$sha256)) "verified" else "checksum_mismatch"))
  })
  list(status = "ok", directory = cache, manifest = if (!is.null(manifest)) "valid"
    else if (file.exists(file.path(cache, "manifest.json"))) "invalid" else "missing", snapshots = snapshots)
}

reference_sync <- function(root, sources, species, force = FALSE, pathways = character()) {
  sources <- unique(sources)
  species <- unique(species)
  stopifnot(length(sources) > 0L, length(species) > 0L,
    all(sources %in% c("go", "kegg", "reactome", "kegg_compound")),
    all(species %in% c("human", "mouse")))
  pathways <- tb_reference_pathways(pathways)
  cache <- tb_reference_dir(root)
  dir.create(cache, recursive = TRUE, showWarnings = FALSE)
  lock <- file.path(cache, ".sync-lock")
  if (!dir.create(lock, showWarnings = FALSE)) stop("Reference sync is already running.")
  on.exit(unlink(lock, recursive = TRUE))
  records <- reference_manifest(cache)$snapshots %||% list()
  fetch <- tb_reference_client()
  outcomes <- list()
  update <- function(file, source, taxon, loader, is_xml = FALSE) {
    path <- file.path(cache, file)
    tryCatch({
      old_sha <- if (file.exists(path)) digest::digest(file = path, algo = "sha256")
      value <- loader()
      if (is.null(value)) stop("No valid response.")
      count <- if (is_xml) length(xml2::xml_find_all(value, "/pathway/entry")) else nrow(value$table)
      retrieved <- if (is_xml) format(file.info(path)$mtime, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
        else value$retrieved %||% tb_reference_utc()
      records[[file]] <<- reference_record(cache, file, source, taxon, count, retrieved, value$package_version)
      outcomes[[file]] <<- if (identical(old_sha, records[[file]]$sha256)) "cached" else "updated"
    }, error = function(e) {
      warning("Sync ", file, ": ", conditionMessage(e), call. = FALSE)
      outcomes[[file]] <<- if (file.exists(path)) "retained" else "unavailable"
    })
  }
  for (source in intersect(sources, c("go", "kegg", "reactome"))) for (taxon in species) {
    org <- if (taxon == "human") "hsa" else "mmu"
    file <- paste0(source, "-", org, ".rds")
    update(file, source, taxon, function() {
      path <- file.path(cache, file)
      if (source != "go") return(tb_public_table(source, taxon, root, force = force))
      old <- tb_reference_read(path)
      if (!force && tb_valid_go_reference(old, taxon)) return(old)
      value <- tb_go_reference(taxon)
      if (!tb_valid_go_reference(value, taxon)) stop("GO snapshot is empty or invalid.")
      tb_reference_save(value, path)
      value
    })
  }
  if ("kegg_compound" %in% sources) for (links in c(FALSE, TRUE)) {
    file <- if (links) "kegg-cpd-pathway.rds" else "kegg-compound.rds"
    update(file, "kegg_compound", "reference", function() tb_compound_snapshot(root, fetch, links, force))
  }
  for (id in pathways) update(paste0("kegg-kgml/", id, ".xml"), "kegg_kgml",
    switch(substr(id, 1L, 3L), hsa = "human", mmu = "mouse", "reference"),
    function() tb_reference_kgml(root, id, fetch, force), is_xml = TRUE)
  tb_reference_write(file.path(cache, "manifest.json"), function(file) {
    jsonlite::write_json(list(schema_version = 1L, snapshots = records), file, auto_unbox = TRUE, pretty = TRUE, null = "null")
  })
  result <- reference_status(root)
  result$sync <- outcomes
  if (any(unlist(outcomes) %in% c("retained", "unavailable"))) result$status <- "partial"
  result
}

reference_command <- function(command, root, sources = "go,kegg,reactome,kegg_compound",
                              species = "human,mouse", force = FALSE, pathways = "") {
  if (command == "db-status") return(reference_status(root))
  split <- function(x) trimws(strsplit(x, ",", fixed = TRUE)[[1L]])
  reference_sync(root, split(sources), split(species), force, pathways)
}

if (sys.nframe() == 0L) {
  script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])
  project <- dirname(dirname(normalizePath(script, winslash = "/", mustWork = TRUE)))
  # Use the same argument parser, diagnostics and one-line JSON protocol as biometa.
  status <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla",
    shQuote(file.path(project, "app", "cli_runner.R")), "db-sync", shQuote(commandArgs(TRUE))))
  quit(save = "no", status = status)
}
