tb_metab_table <- function(path) {
  ext <- tolower(tools::file_ext(sub("(?i)[.]gz$", "", path, perl = TRUE)))
  table <- if (ext %in% c("xlsx", "xls")) as.data.frame(readxl::read_excel(path, col_types = "text",
    .name_repair = "minimal")) else tb_read_preview(path, n = -1L, colClasses = "character")
  if (anyDuplicated(names(table))) stop("Table column names must be unique.")
  table
}

tb_metab_alias <- function(table, aliases) {
  keys <- gsub("[^a-z0-9]+", "_", tolower(trimws(names(table))))
  matches <- match(aliases, keys, nomatch = 0L)
  matches[matches > 0L]
}

tb_metab_field <- function(table, aliases) {
  columns <- tb_metab_alias(table, aliases)
  result <- rep("", nrow(table))
  for (column in columns) {
    values <- trimws(as.character(table[[column]]))
    fill <- !nzchar(result) & !is.na(values) & nzchar(values)
    result[fill] <- values[fill]
  }
  result
}

tb_metab_fields <- function(table) list(
  feature_id = tb_metab_field(table, c("feature_id", "metabolite_id", "peak_id", "id")),
  standard_name = tb_metab_field(table, c("standard_name", "name", "metabolite", "compound", "compound_name")),
  formula = tb_metab_field(table, c("formula", "molecular_formula")),
  smiles = tb_metab_field(table, c("smiles", "canonical_smiles", "isomeric_smiles")),
  inchikey = tb_metab_field(table, c("inchikey", "inchi_key")),
  exact_mass = tb_metab_field(table, c("exact_mass", "monoisotopic_mass")),
  molecular_weight = tb_metab_field(table, c("molecular_weight", "mw")),
  mz = tb_metab_field(table, c("mz", "m_z", "precursor_mz")),
  adduct = tb_metab_field(table, "adduct"),
  pubchem_cid = tb_metab_field(table, c("pubchem_cid", "cid")),
  kegg_compound_id = tb_metab_field(table, c("kegg_compound_id", "kegg_id")))

tb_metab_compound_id <- function(x) {
  x <- toupper(sub("^(?i:cpd:)", "", trimws(x), perl = TRUE))
  ifelse(grepl("^C[0-9]{5}$", x), x, "")
}

tb_metab_ids <- function(fields) {
  id <- fields$feature_id
  fallback <- fields$standard_name
  missing <- !nzchar(fallback)
  fallback[missing] <- paste0("feature_", which(missing))
  id[!nzchar(id)] <- fallback[!nzchar(id)]
  make.unique(id)
}

tb_metab_name_index <- function(snapshot) {
  if (!tb_compound_valid(snapshot)) return(list())
  labels <- strsplit(snapshot$table$name, ";[[:space:]]*")
  split(rep(snapshot$table$compound_id, lengths(labels)), tolower(trimws(unlist(labels))))
}

tb_metab_kegg_ids <- function(table, index) {
  fields <- tb_metab_fields(table)
  id <- tb_metab_compound_id(fields$kegg_compound_id)
  for (i in which(!nzchar(id) & nzchar(fields$standard_name))) {
    candidates <- unique(index[[tolower(fields$standard_name[i])]])
    if (length(candidates) == 1L) id[i] <- candidates
  }
  id
}

tb_metab_adduct <- function(adduct, mode) {
  shifts <- c("[M+H]+" = 1.00727647, "[M-H]-" = -1.00727647, "[M+NA]+" = 22.989218,
    "[M+NH4]+" = 18.033823, "[M+HCOO]-" = 44.998201, "[M+FA-H]-" = 44.998201,
    "[M+K]+" = 38.963158, "[M+CL]-" = 34.969402, "[M+2H]2+" = 2.01455294,
    "[M-2H]2-" = -2.01455294)
  adduct <- toupper(gsub("[[:space:]]+", "", adduct))
  adduct[!nzchar(adduct)] <- switch(mode, positive = "[M+H]+", negative = "[M-H]-", "")
  list(shift = unname(shifts[adduct]), charge = ifelse(grepl("]2", adduct, fixed = TRUE), 2, 1),
    adduct = adduct)
}

tb_metab_candidate_labels <- function(ids, names) {
  names <- sub(";.*$", "", names)
  ifelse(!is.na(names) & nzchar(names), paste(ids, names, sep = ":"), ids)
}

tb_metab_pubchem <- function(query, kind, fetch) {
  props <- "IUPACName,MolecularFormula,ExactMass,MolecularWeight,CanonicalSMILES,IsomericSMILES,InChIKey,XLogP,Title"
  url <- paste0("https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/", kind, "/",
    utils::URLencode(query, reserved = TRUE), "/property/", props, "/JSON")
  body <- fetch(url)
  result <- if (!is.null(body)) tryCatch(jsonlite::fromJSON(body)$PropertyTable$Properties,
    error = function(e) NULL)
  if (is.data.frame(result)) result else NULL
}

tb_metab_store_pubchem <- function(path, updates) {
  if (!length(updates)) return(invisible(NULL))
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  lock <- paste0(path, ".lock")
  for (attempt in seq_len(40L)) {
    acquired <- dir.create(lock, showWarnings = FALSE)
    if (acquired) break
    Sys.sleep(0.05)
  }
  if (!acquired) {
    warning("PubChem cache is locked; annotations were saved only in the job output.", call. = FALSE)
    return(invisible(NULL))
  }
  on.exit(unlink(lock, recursive = TRUE))
  old <- tb_reference_read(path)
  if (!is.list(old)) old <- list()
  old[names(updates)] <- updates
  tb_reference_save(old, path)
}

tb_metab_annotate <- function(spec, root, output) {
  p <- spec$params
  stopifnot(p$ion_mode %in% c("positive", "negative", "none"), p$mass_tolerance_ppm > 0)
  tab <- tb_metab_table(spec$inputs$matrix)
  if (!nrow(tab)) stop("Compound input has no data rows.")
  fields <- tb_metab_fields(tab)
  id <- tb_metab_ids(fields)
  adduct <- tb_metab_adduct(fields$adduct, p$ion_mode)
  neutral <- tb_numeric(fields$mz) * adduct$charge - adduct$shift
  neutral[!is.finite(neutral) | neutral <= 0] <- NA_real_
  search_mass <- ifelse(is.finite(neutral), neutral, tb_numeric(fields$exact_mass))
  client <- tb_reference_client(p$reference_offline)
  snapshot <- tb_reference_read(file.path(tb_reference_dir(root), "kegg-compound.rds"))
  index <- tb_metab_name_index(snapshot)
  supplied_id <- tb_metab_compound_id(fields$kegg_compound_id)
  kegg <- tb_metab_kegg_ids(tab, index)
  cid <- fields$pubchem_cid
  cid[!grepl("^[1-9][0-9]*$", cid)] <- ""
  name <- fields$standard_name
  mass <- tb_numeric(fields$exact_mass)
  molecular_weight <- tb_numeric(fields$molecular_weight)
  formula <- fields$formula
  smiles <- fields$smiles
  inchikey <- fields$inchikey
  iupac <- tb_metab_field(tab, "iupac_name")
  xlogp <- tb_numeric(tb_metab_field(tab, "xlogp"))
  method <- ifelse(nzchar(supplied_id), "provided_kegg", ifelse(nzchar(kegg), "kegg_exact_name", ""))
  ambiguity <- logical(nrow(tab))
  pubchem_ambiguity <- logical(nrow(tab))
  candidate_matches <- character(nrow(tab))
  kegg_names <- if (tb_compound_valid(snapshot)) stats::setNames(snapshot$table$name, snapshot$table$compound_id)
    else stats::setNames(character(), character())
  pubchem <- file.path(tb_reference_dir(root), "pubchem-cache.rds")
  cached <- tb_reference_read(pubchem)
  if (!is.list(cached)) cached <- list()
  updates <- list()
  attempted <- new.env(parent = emptyenv())
  fetch <- function(url) {
    if (exists(url, envir = attempted, inherits = FALSE)) return(attempted[[url]])
    res <- client(url)
    assign(url, res, envir = attempted)
    res
  }
  for (i in seq_len(nrow(tab))) {
    label <- kegg_names[kegg[i]]
    label <- if (!is.na(label)) sub(";.*$", "", label) else ""
    if (!nzchar(name[i])) name[i] <- label
    pubchem_candidates <- kegg_candidates <- character()
    queries <- c(cid = cid[i], inchikey = inchikey[i], smiles = smiles[i],
      name = name[i], fastformula = formula[i])
    for (kind in names(queries)[nzchar(queries)]) {
      query <- queries[[kind]]
      key <- paste(kind, query, sep = ":")
      hit <- updates[[key]] %||% cached[[key]]
      if (is.null(hit)) {
        hit <- tb_metab_pubchem(query, kind, fetch)
        if (!is.null(hit) && nrow(hit)) updates[[key]] <- hit
      }
      if (!is.data.frame(hit) || !nrow(hit)) next
      if (nzchar(formula[i])) hit <- hit[hit$MolecularFormula == formula[i], , drop = FALSE]
      if (is.finite(search_mass[i])) hit <- hit[which(abs(tb_numeric(hit$ExactMass) - search_mass[i]) <=
        search_mass[i] * p$mass_tolerance_ppm / 1e6), , drop = FALSE]
      if (nrow(hit) != 1L) {
        if (nrow(hit) > 1L) {
          pubchem_ambiguity[i] <- TRUE
          labels <- hit$Title %||% hit$IUPACName %||% rep(NA_character_, nrow(hit))
          pubchem_candidates <- unique(c(pubchem_candidates,
            tb_metab_candidate_labels(paste0("CID", hit$CID), labels)))
        }
        next
      }
      get <- function(keys, fallback = "") {
        for (key in keys) if (!is.null(hit[[key]]) && !is.na(hit[[key]]) && nzchar(hit[[key]]))
          return(as.character(hit[[key]]))
        fallback
      }
      cid[i] <- get("CID", cid[i])
      if (!nzchar(name[i])) name[i] <- get("Title")
      if (!nzchar(iupac[i])) iupac[i] <- get("IUPACName")
      if (!nzchar(formula[i])) formula[i] <- get("MolecularFormula")
      if (!is.finite(mass[i])) mass[i] <- tb_numeric(get("ExactMass"))
      if (!is.finite(molecular_weight[i])) molecular_weight[i] <- tb_numeric(get("MolecularWeight"))
      if (!nzchar(smiles[i])) smiles[i] <- get(c("SMILES", "IsomericSMILES", "ConnectivitySMILES", "CanonicalSMILES"))
      if (!nzchar(inchikey[i])) inchikey[i] <- get("InChIKey")
      if (!is.finite(xlogp[i])) xlogp[i] <- tb_numeric(get("XLogP"))
      pubchem_ambiguity[i] <- FALSE
      if (!nzchar(method[i])) method[i] <- paste0("pubchem_", kind)
      break
    }
    if (!nzchar(kegg[i]) && nzchar(name[i])) {
      candidates <- unique(index[[tolower(name[i])]])
      if (!length(candidates)) {
        key <- utils::URLencode(name[i], reserved = TRUE)
        exact <- tb_reference_tsv(fetch(paste0("https://rest.kegg.jp/find/compound/", key)), c("id", "name"))
        matches <- vapply(strsplit(exact$name, ";[[:space:]]*"),
          function(x) tolower(name[i]) %in% tolower(trimws(x)), logical(1L))
        candidates <- unique(tb_metab_compound_id(exact$id[matches]))
        valid <- matches & nzchar(tb_metab_compound_id(exact$id))
        kegg_names[tb_metab_compound_id(exact$id[valid])] <- exact$name[valid]
      }
      candidates <- candidates[nzchar(candidates)]
      ambiguity[i] <- length(candidates) > 1L
      if (ambiguity[i]) kegg_candidates <- candidates
      if (length(candidates) == 1L && nzchar(candidates)) {
        kegg[i] <- candidates
        method[i] <- "kegg_exact_name"
      }
    }
    if (!nzchar(kegg[i]) && is.finite(search_mass[i]) && search_mass[i] > 0) {
      tolerance <- search_mass[i] * p$mass_tolerance_ppm / 1e6
      range <- paste(formatC(search_mass[i] + c(-tolerance, tolerance), digits = 9L, format = "f"), collapse = "-")
      exact <- tb_reference_tsv(fetch(paste0("https://rest.kegg.jp/find/compound/", range, "/exact_mass")), c("id", "mass"))
      error <- abs(tb_numeric(exact$mass) - search_mass[i])
      take <- which(error <= tolerance & nzchar(tb_metab_compound_id(exact$id)))
      take <- take[order(error[take], exact$id[take])]
      if (length(take) == 1L) {
        kegg[i] <- tb_metab_compound_id(exact$id[take])
        if (!is.finite(mass[i])) mass[i] <- tb_numeric(exact$mass[take])
        method[i] <- "kegg_mass_candidate"
        ambiguity[i] <- FALSE
      } else if (length(take) > 1L) {
        ambiguity[i] <- TRUE
        kegg_candidates <- unique(c(tb_metab_compound_id(exact$id[take]), kegg_candidates))
        # Isomers can share one reference mass even without a unique identity.
        candidate_masses <- unique(tb_numeric(exact$mass[take]))
        if (length(candidate_masses) == 1L && !is.finite(mass[i])) mass[i] <- candidate_masses
      }
    }
    if (ambiguity[i] || (pubchem_ambiguity[i] && !nzchar(method[i]))) {
      top <- utils::head(kegg_candidates, 5L)
      unknown <- top[is.na(kegg_names[top])]
      if (length(unknown)) {
        labels <- tb_reference_tsv(fetch(paste0("https://rest.kegg.jp/list/",
          paste(unknown, collapse = "+"))), c("id", "name"))
        label_ids <- tb_metab_compound_id(labels$id)
        valid <- nzchar(label_ids)
        kegg_names[label_ids[valid]] <- labels$name[valid]
      }
      matches <- c(tb_metab_candidate_labels(top, unname(kegg_names[top])), pubchem_candidates)
      candidate_matches[i] <- paste(utils::head(unique(matches), 5L), collapse = ";")
    }
    if (nzchar(kegg[i]) && (!nzchar(name[i]) || !nzchar(formula[i]) || !is.finite(mass[i]))) {
      record <- fetch(paste0("https://rest.kegg.jp/get/", kegg[i]))
      if (!is.null(record)) {
        lines <- strsplit(record, "\n", fixed = TRUE)[[1L]]
        get <- function(key) trimws(sub(paste0("^", key, "[[:space:]]+"), "",
          grep(paste0("^", key, "[[:space:]]"), lines, value = TRUE)[1L]))
        value <- get("NAME")
        if (!is.na(value) && !nzchar(name[i])) name[i] <- sub(";.*$", "", value)
        value <- get("FORMULA")
        if (!is.na(value) && !nzchar(formula[i])) formula[i] <- value
        value <- tb_numeric(get("EXACT_MASS"))
        if (is.finite(value) && !is.finite(mass[i])) mass[i] <- value
      }
    }
  }
  tb_metab_store_pubchem(pubchem, updates)
  theoretical <- (mass + adduct$shift) / adduct$charge
  status <- ifelse(ambiguity & !nzchar(kegg), "ambiguous_candidate",
    ifelse(nzchar(method), method, ifelse(pubchem_ambiguity, "ambiguous_candidate",
      ifelse(nzchar(cid), "provided_cid", "offline_or_unmatched"))))
  columns <- list(feature_id = id, pubchem_cid = cid, kegg_compound_id = kegg, standard_name = name,
    iupac_name = iupac, formula = formula, exact_mass = mass, molecular_weight = molecular_weight,
    neutral_mass = neutral, theoretical_mz = theoretical, smiles = smiles, inchikey = inchikey,
    xlogp = xlogp, annotation_status = status, candidate_matches = candidate_matches)
  # Existing quantitative columns retain their positions and values.
  existing <- intersect(names(columns), names(tab))
  for (key in existing) {
    if (key %in% c("feature_id", "kegg_compound_id", "pubchem_cid", "annotation_status",
      "candidate_matches", "neutral_mass", "theoretical_mz"))
      tab[[key]] <- columns[[key]]
    else {
      missing <- is.na(tab[[key]]) | !nzchar(trimws(tab[[key]]))
      tab[[key]][missing] <- columns[[key]][missing]
    }
  }
  new <- setdiff(names(columns), existing)
  # Put generated annotation fields before the original input columns.
  tab <- cbind(as.data.frame(columns[new], check.names = FALSE), tab)
  counts <- as.data.frame(table(annotation_status = status), responseName = "features")
  covered <- nzchar(kegg) | nzchar(cid)
  metrics <- list(input_features = nrow(tab), mapped_features = sum(covered), mapped_fraction = mean(covered),
    kegg_features = sum(nzchar(kegg)), pubchem_features = sum(nzchar(cid)), by_status = as.list(table(status)))
  plot <- ggplot2::ggplot(counts, ggplot2::aes(features, stats::reorder(annotation_status, features))) +
    ggplot2::geom_col(fill = "#305C68") + tb_extension_theme() + ggplot2::labs(x = "Features", y = NULL)
  tb_extension_csv(tab, output, "metabolites_annotated.csv")
  tb_extension_json(metrics, output, "mapping_quality.json")
  tb_extension_bundle(list(metab_annotation_coverage = plot), metrics)
}

tb_metab_groups <- function(path, p, minimum = 1L, matrix_path = NULL) {
  samples <- tb_read_groups(path, tb_matrix_sample_ids(matrix_path), p$sc_deg_group_by)
  groups <- unique(samples$condition)
  if (all(c(p$control, p$treatment) %in% groups) && p$control != p$treatment)
    groups <- c(p$control, p$treatment)
  else if (length(groups) != 2L || !identical(c(p$control, p$treatment), c("Control", "Treatment")))
    stop("Select distinct control and treatment groups present in the metadata.")
  samples <- samples[samples$condition %in% groups, , drop = FALSE]
  samples$condition <- factor(samples$condition, levels = groups)
  if (any(table(samples$condition) < minimum)) stop("At least ", minimum, " samples per group are required.")
  samples
}

tb_metab_sample_columns <- function(table, samples) {
  column <- match(samples$sample_id, names(table))
  fallback <- is.na(column)
  column[fallback] <- match(samples$source_sample_id[fallback], names(table))
  column
}

tb_metab_quant <- function(table, samples) {
  column <- tb_metab_sample_columns(table, samples)
  if (anyNA(column) || anyDuplicated(column)) stop("Quantitative columns must match unique sample IDs from groups.")
  numeric <- lapply(table[column], function(x) {
    value <- tb_numeric(x)
    missing <- is.na(x) | tolower(trimws(as.character(x))) %in% c("", "na", "nan", "nd", "n/a", "null")
    if (any(!is.finite(value) & !missing)) stop("Sample columns must contain finite numbers or missing values.")
    value[missing] <- NA_real_
    value
  })
  matrix <- do.call(cbind, numeric)
  colnames(matrix) <- samples$sample_id
  matrix
}

tb_metab_diff <- function(spec, engine, output) {
  p <- spec$params
  norm <- tolower(p$metab_norm)
  scaling <- tolower(p$metab_scaling)
  stopifnot(norm %in% c("tic", "median", "none"), scaling %in% c("pareto", "auto", "none"),
    p$max_missing_rate >= 0, p$max_missing_rate < 1, p$vip_cutoff >= 0,
    p$metab_test %in% c("welch", "wilcoxon"), p$metab_p_metric %in% c("pvalue", "FDR"),
    p$metab_p_cutoff > 0, p$metab_p_cutoff <= 1, p$log2fc >= 0, p$opls_ortho >= 1, p$heatmap_top >= 1)
  tab <- tb_metab_table(spec$inputs$matrix)
  fields <- tb_metab_fields(tab)
  samples <- tb_metab_groups(spec$inputs$groups, p, minimum = 2L, matrix_path = spec$inputs$matrix)
  x <- tb_metab_quant(tab, samples)
  if (any(x < 0, na.rm = TRUE)) stop("Metabolite intensities must be nonnegative.")
  keep <- rowMeans(is.na(x)) <= p$max_missing_rate & rowSums(x > 0, na.rm = TRUE) > 0L
  imputed <- sum(is.na(x[keep, , drop = FALSE]))
  qc <- data.frame(sample_id = samples$sample_id, condition = samples$condition,
    missing_rate = colMeans(is.na(x)), raw_tic = colSums(x, na.rm = TRUE))
  x <- x[keep, , drop = FALSE]
  if (nrow(x) < 2L) stop("At least two detected metabolites must pass missingness filtering.")
  for (i in which(rowSums(is.na(x)) > 0L)) x[i, is.na(x[i, ])] <- min(x[i, x[i, ] > 0 & !is.na(x[i, ])]) / 2
  factors <- switch(norm, tic = colSums(x), median = apply(x, 2L, stats::median), none = rep(1, ncol(x)))
  if (any(!is.finite(factors) | factors <= 0))
    stop("Normalization requires positive sample totals/medians. Check zero-heavy samples or use metab_norm = 'tic' or 'none'.")
  normalized <- sweep(x, 2L, factors / stats::median(factors), "/")
  qc$normalization_factor <- factors / stats::median(factors)
  logged <- log2(normalized + 1)
  sd <- apply(logged, 1L, stats::sd)
  variable <- is.finite(sd) & sd > 0
  if (sum(variable) < 2L) stop("PCA and OPLS-DA require at least two variable metabolites.")
  feature <- tb_metab_ids(fields)[keep]
  label <- fields$standard_name[keep]
  label[!nzchar(label)] <- feature[!nzchar(label)]
  kegg <- tb_metab_compound_id(fields$kegg_compound_id[keep])
  rownames(logged) <- feature
  X <- t(logged[variable, , drop = FALSE])
  divisors <- switch(scaling, pareto = sqrt(sd[variable]), auto = sd[variable], none = rep(1, sum(variable)))
  X <- sweep(X, 2L, divisors, "/")
  pca <- stats::prcomp(X, center = TRUE, scale. = FALSE, rank. = 2L)
  explained <- 100 * head(pca$sdev^2 / sum(pca$sdev^2), 2L)
  scores <- data.frame(sample_id = samples$sample_id, condition = samples$condition, pca$x[, 1:2, drop = FALSE])
  groups <- levels(samples$condition)
  model <- tryCatch(engine$tb_fit_oplsda(X, samples, n_ortho = p$opls_ortho,
    control = groups[1L], treatment = groups[2L]), error = function(e) {
      warning("OPLS-DA unavailable: ", conditionMessage(e), call. = FALSE)
      NULL
    })
  vip <- model$extras$vip_scores
  measures <- model$extras$model_metrics
  summary <- list(status = if (is.null(model)) "unavailable" else "fitted",
    R2X = if (nrow(measures %||% data.frame())) tail(measures$R2X_cum, 1L) else NA_real_,
    R2X_predictive = measures$R2X[1L] %||% NA_real_, R2Y = measures$R2Y[1L] %||% NA_real_,
    Q2 = measures$Q2Y[1L] %||% NA_real_, components = measures,
    scaling = scaling, cv = "Held-out model refitting after full-table preprocessing")
  if (!is.null(model)) tb_extension_csv(model$data, output, "metab_oplsda_scores.csv")
  control <- samples$condition == groups[1L]
  pvalue <- vapply(seq_len(nrow(logged)), function(i)
    tb_extension_test(logged[i, !control], logged[i, control], p$metab_test), numeric(1L))
  means <- cbind(rowMeans(normalized[, control, drop = FALSE]), rowMeans(normalized[, !control, drop = FALSE]))
  offset <- apply(normalized, 1L, function(x) min(x[x > 0]) / 2)
  zero <- rowSums(means == 0) > 0L
  effect <- log2((means[, 2L] + ifelse(zero, offset, 0)) / (means[, 1L] + ifelse(zero, offset, 0)))
  result <- data.frame(feature_id = feature, standard_name = label, kegg_compound_id = kegg, log2FC = effect,
    pvalue = pvalue, FDR = stats::p.adjust(pvalue, "BH"),
    VIP = if (is.null(vip)) rep(NA_real_, length(feature)) else vip$VIP[match(feature, vip$gene_id)],
    control_mean = means[, 1L], treatment_mean = means[, 2L], row.names = NULL)
  result$significant <- with(result, is.finite(VIP) & VIP > p$vip_cutoff &
    is.finite(result[[p$metab_p_metric]]) & result[[p$metab_p_metric]] <= p$metab_p_cutoff & abs(log2FC) >= p$log2fc)
  result$direction <- ifelse(result$significant, ifelse(result$log2FC > 0, "Up", "Down"), "Other")
  result <- result[order(result[[p$metab_p_metric]], -abs(result$log2FC)), , drop = FALSE]
  hits <- result[result$significant, , drop = FALSE]
  totals <- list(tested = sum(is.finite(pvalue)), retained_features = nrow(result), input_features = nrow(tab),
    filtered_features = sum(!keep), imputed_values = imputed, sample_count = nrow(samples),
    significant = nrow(hits), up = sum(hits$direction == "Up"), down = sum(hits$direction == "Down"),
    not_significant = sum(!result$significant & is.finite(result$pvalue)), control = groups[1L], treatment = groups[2L])
  tb_extension_csv(result, output, "metab_deg_all.csv")
  tb_extension_csv(hits, output, "metab_deg_significant.csv")
  tb_extension_csv(data.frame(feature_id = feature, standard_name = label, kegg_compound_id = kegg,
    logged, check.names = FALSE), output, "metab_normalized.csv")
  tb_extension_csv(scores, output, "metab_pca_scores.csv")
  tb_extension_csv(qc, output, "metab_qc.csv")
  tb_extension_json(summary, output, "metab_oplsda_summary.json")
  tb_extension_csv(as.data.frame(totals), output, "deg_summary.csv")
  pca_plot <- ggplot2::ggplot(scores, ggplot2::aes(PC1, PC2, colour = condition)) + ggplot2::geom_point(size = 3) +
    tb_extension_theme() + ggplot2::labs(x = sprintf("PC1 (%.1f%%)", explained[1L]),
      y = sprintf("PC2 (%.1f%%)", explained[2L]), colour = "Group")
  result$minus_log10_p <- -log10(pmax(result[[p$metab_p_metric]], .Machine$double.xmin))
  highlight <- head(result[result$significant, ], 10)
  highlight$label <- sprintf("%s (VIP %.2f)", highlight$standard_name, highlight$VIP)
  volcano <- ggplot2::ggplot(result, ggplot2::aes(log2FC, minus_log10_p, colour = direction)) +
    ggplot2::geom_point(na.rm = TRUE, alpha = .8) +
    ggplot2::scale_colour_manual(values = c(Up = "#D73027", Down = "#4575B4", Other = "#A6A6A6")) +
    ggplot2::geom_vline(xintercept = c(-p$log2fc, p$log2fc), linetype = 3, colour = "grey65") +
    ggplot2::geom_hline(yintercept = -log10(p$metab_p_cutoff), linetype = 3, colour = "grey65") +
    ggrepel::geom_text_repel(data = highlight, ggplot2::aes(label = label), seed = 1, show.legend = FALSE) +
    tb_extension_theme() + ggplot2::labs(y = paste0("-log10(", p$metab_p_metric, ")"), colour = NULL)
  heat <- tb_extension_note("Differential metabolite heatmap", "No features meet the selected thresholds")
  if (nrow(hits)) {
    selected <- head(hits$feature_id, p$heatmap_top)
    z <- t(scale(t(logged[selected, , drop = FALSE])))
    z[!is.finite(z)] <- 0
    if (nrow(z) > 1L) z <- z[stats::hclust(stats::dist(z))$order, , drop = FALSE]
    ids <- unlist(lapply(groups, function(group) {
      ids <- samples$sample_id[samples$condition == group]
      if (length(ids) > 1L) ids <- ids[stats::hclust(stats::dist(t(z[, ids, drop = FALSE])))$order]
      ids
    }), use.names = FALSE)
    long <- as.data.frame(as.table(z), responseName = "z")
    names(long)[1:2] <- c("feature", "sample")
    long$feature <- factor(long$feature, levels = rev(rownames(z)))
    long$sample <- factor(long$sample, levels = ids)
    long$group <- samples$condition[match(long$sample, samples$sample_id)]
    heat <- ggplot2::ggplot(long, ggplot2::aes(sample, feature, fill = z)) + ggplot2::geom_tile() +
      ggplot2::facet_grid(cols = ggplot2::vars(group), scales = "free_x", space = "free_x") +
      ggplot2::scale_fill_gradient2(low = "#4575B4", mid = "white", high = "#D73027") +
      tb_extension_theme() + ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 55, hjust = 1)) +
      ggplot2::labs(x = NULL, y = NULL, fill = "Row Z")
  }
  if (is.null(model)) summary$components <- NULL
  tb_extension_bundle(list(metab_pca = pca_plot, metab_volcano = volcano, metab_heatmap = heat),
    c(totals, list(pca_variance_pct = as.list(explained), oplsda = summary)))
}

tb_metab_reactions <- function(doc, id) {
  empty <- data.frame(from = character(), to = character(), reaction_id = character(),
    reaction_type = character(), pathway_id = character())
  if (is.null(doc)) return(empty)
  reactions <- xml2::xml_find_all(doc, "/pathway/reaction")
  out <- lapply(reactions, function(reaction) {
    compounds <- function(tag) {
      values <- tb_metab_compound_id(xml2::xml_attr(xml2::xml_find_all(reaction, tag), "name"))
      unique(values[nzchar(values)])
    }
    links <- expand.grid(from = compounds("substrate"), to = compounds("product"), stringsAsFactors = FALSE)
    links <- links[links$from != links$to, , drop = FALSE]
    links$reaction_id <- rep(xml2::xml_attr(reaction, "name"), nrow(links))
    links$reaction_type <- rep(xml2::xml_attr(reaction, "type"), nrow(links))
    links$pathway_id <- rep(id, nrow(links))
    links
  })
  unique(do.call(rbind, c(list(empty), out)))
}

tb_metab_deg <- function(spec) {
  inputs <- spec$inputs
  path <- if (nzchar(inputs$deg)) inputs$deg else inputs$matrix
  table <- tb_metab_table(path)
  if (!"significant" %in% names(table))
    stop("Supply metab_deg_all.csv with a significant column.")
  flag <- tolower(trimws(table$significant))
  if (anyNA(flag) || any(!flag %in% c("true", "false", "1", "0"))) stop("Invalid significant values in the DEM table.")
  tested <- if ("pvalue" %in% names(table)) is.finite(tb_numeric(table$pvalue)) else rep(TRUE, nrow(table))
  list(table = table, tested = tested, significant = flag %in% c("true", "1"))
}

tb_metab_kegg <- function(spec, root, output) {
  p <- spec$params
  stopifnot(p$pathway_top >= 1, p$pathway_top == floor(p$pathway_top))
  deg <- tb_metab_deg(spec)
  fetch <- tb_reference_client(p$reference_offline)
  reference <- tb_compound_snapshot(root, fetch, links = TRUE)
  snapshot <- tb_reference_read(file.path(tb_reference_dir(root), "kegg-compound.rds"))
  if (is.null(snapshot) && any(!nzchar(tb_metab_fields(deg$table)$kegg_compound_id)))
    snapshot <- tb_compound_snapshot(root, fetch)
  ids <- tb_metab_kegg_ids(deg$table, tb_metab_name_index(snapshot))
  measured <- unique(ids[deg$tested & nzchar(ids)])
  dem <- unique(ids[deg$significant & deg$tested & nzchar(ids)])
  links <- reference$table
  metabolic_ids <- reference$metabolic_ids
  if (!length(metabolic_ids)) {
    # Compatibility with caches made before the KEGG BRITE classification was recorded.
    metabolic_ids <- unique(links$pathway_id[grepl("^map0(0[0-9]|1[0-2])[0-9]{2}$", links$pathway_id) &
      links$pathway_id != "map00970"])
  }
  if (!is.null(links)) links <- links[links$pathway_id %in% metabolic_ids, , drop = FALSE]
  universe <- intersect(measured, links$compound_id)
  target <- intersect(dem, universe)
  result <- data.frame(pathway_id = character(), pathway_name = character(), background_size = integer(),
    hits = integer(), pvalue = numeric(), FDR = numeric(), pathway_impact = numeric(), hit_ids = character(),
    topology_status = character())
  status <- if (is.null(reference)) "reference_unavailable"
    else if (!length(universe)) "no_mapped_background"
    else if (!length(target)) "no_mapped_dem"
    else "tested"
  if (status == "tested") {
    links <- links[links$compound_id %in% universe, , drop = FALSE]
    sets <- lapply(split(links$compound_id, links$pathway_id), unique)
    overlap <- lapply(sets, intersect, y = target)
    hits <- lengths(overlap)
    size <- lengths(sets)
    labels <- stats::setNames(links$name, links$pathway_id)
    prob <- stats::phyper(hits - 1L, size, length(universe) - size, length(target), lower.tail = FALSE)
    result <- data.frame(pathway_id = names(sets), pathway_name = unname(labels[names(sets)]),
      background_size = as.integer(size), hits = as.integer(hits), pvalue = prob, FDR = stats::p.adjust(prob, "BH"),
      pathway_impact = ifelse(hits == 0L, 0, NA_real_),
      hit_ids = vapply(overlap, paste, character(1L), collapse = ";"),
      topology_status = ifelse(hits == 0L, "no_hits", "not_requested"), row.names = NULL)
    result <- result[order(result$pvalue, -result$hits, result$pathway_id), , drop = FALSE]
    requested <- tb_reference_pathways(p$target_pathways)
    cached <- tools::file_path_sans_ext(list.files(file.path(tb_reference_dir(root), "kegg-kgml"),
      pattern = "[.](xml|kgml)$"))
    topology <- union(head(which(result$hits > 0L), p$pathway_top),
      which(result$pathway_id %in% c(requested, cached) & result$hits > 0L))
    for (i in topology) {
      id <- result$pathway_id[i]
      doc <- tb_reference_kgml(root, id, fetch)
      edges <- tb_metab_reactions(doc, id)
      if (!nrow(edges)) {
        result$topology_status[i] <- if (is.null(doc)) "kgml_unavailable" else "no_reactions"
        next
      }
      graph <- igraph::simplify(igraph::graph_from_data_frame(edges[c("from", "to")], directed = FALSE))
      degree <- igraph::degree(graph)
      hit <- overlap[[id]]
      result$pathway_impact[i] <- sum(degree[names(degree) %in% hit]) / sum(degree)
      result$topology_status[i] <- if (any(hit %in% names(degree))) "computed" else "hits_outside_kgml"
    }
  }
  shown <- result[is.finite(result$pathway_impact) & result$hits > 0, , drop = FALSE]
  shown$logp <- -log10(pmax(shown$pvalue, .Machine$double.xmin))
  plot <- if (nrow(shown)) ggplot2::ggplot(shown, ggplot2::aes(pathway_impact, logp, size = hits, colour = FDR)) +
    ggplot2::geom_point() + ggplot2::scale_colour_viridis_c(direction = -1) +
    ggrepel::geom_text_repel(ggplot2::aes(label = pathway_name), size = 3, show.legend = FALSE, seed = 1) +
    tb_extension_theme() + ggplot2::labs(x = "Pathway impact (degree)", y = "-log10(p)", size = "Hits")
  else tb_extension_note("KEGG pathway impact",
    switch(status, reference_unavailable = "KEGG compound-to-pathway reference unavailable",
      no_mapped_background = "No measured compounds in the KEGG pathway universe",
      no_mapped_dem = "No differential compounds in the KEGG pathway universe",
      "No usable KGML topology for pathways with hits"))
  tb_extension_csv(result, output, "metab_kegg_enrichment.csv")
  top <- head(result[result$hits > 0L, ], p$pathway_top)
  tb_extension_bundle(list(metab_kegg_impact = plot), list(status = status, background_compounds = length(universe),
    mapped_dem = length(target), pathways_tested = nrow(result), pathways_with_hits = sum(result$hits > 0L),
    significant_pathways = sum(result$FDR <= p$metab_p_cutoff), impact_computed = sum(result$topology_status == "computed"),
    top_pathways = lapply(seq_len(nrow(top)), function(i) as.list(top[i, , drop = FALSE]))))
}

tb_metab_core_nodes <- function(edges, targets) {
  if (!nrow(edges) || !length(targets)) return(character())
  graph <- igraph::simplify(igraph::graph_from_data_frame(edges[c("from", "to")], directed = FALSE))
  # Connect detected targets within each component using a minimum spanning tree
  # on shortest-path distances, then expand those links onto the reaction graph.
  targets <- intersect(targets, igraph::V(graph)$name)
  component <- igraph::components(graph)$membership[targets]
  nodes <- lapply(split(targets, component), function(ids) {
    if (length(ids) == 1L) return(ids)
    distances <- igraph::distances(graph, v = ids, to = ids)
    candidates <- which(upper.tri(distances), arr.ind = TRUE)
    pairs <- data.frame(from = ids[candidates[, 1L]], to = ids[candidates[, 2L]],
      weight = distances[candidates])
    tree <- igraph::mst(igraph::graph_from_data_frame(pairs, directed = FALSE))
    tree_edges <- igraph::as_data_frame(tree, what = "edges")
    paths <- lapply(seq_len(nrow(tree_edges)), function(i)
      igraph::as_ids(igraph::shortest_paths(graph, from = tree_edges$from[i],
        to = tree_edges$to[i], output = "vpath")$vpath[[1L]]))
    unique(c(ids, unlist(paths, use.names = FALSE)))
  })
  unique(unlist(nodes, use.names = FALSE))
}

tb_metab_node_values <- function(values, ids, samples, nodes) {
  sd <- apply(values, 1L, stats::sd, na.rm = TRUE)
  center <- rowMeans(values, na.rm = TRUE)
  z <- sweep(sweep(values, 1L, center, "-"), 1L, ifelse(sd > 0, sd, 1), "/")
  z[!is.finite(z)] <- NA_real_
  group_mean <- function(group) {
    avg <- rowMeans(z[, samples$condition == group, drop = FALSE], na.rm = TRUE)
    vapply(nodes, function(id) {
      v <- avg[ids == id & is.finite(avg)]
      if (length(v)) mean(v) else NA_real_
    }, numeric(1L), USE.NAMES = FALSE)
  }
  groups <- levels(samples$condition)
  cbind(Control = group_mean(groups[1L]), Treatment = group_mean(groups[2L]))
}

tb_metab_pathway_map <- function(spec, root, output) {
  p <- spec$params
  deg <- tb_metab_deg(spec)
  pathways <- tb_reference_pathways(p$target_pathways)
  if (nzchar(spec$inputs$pathway_names)) {
    text <- readLines(spec$inputs$pathway_names, warn = FALSE, encoding = "UTF-8")
    text <- gsub('"', "", sub("^\ufeff", "", text), fixed = TRUE)
    text <- text[!tolower(trimws(text)) %in% c("pathway", "pathway_id", "kegg_id")]
    pathways <- tb_reference_pathways(text)
  }
  if (!length(pathways)) pathways <- c("map00010", "map00020")
  samples <- tb_metab_groups(spec$inputs$groups, p, matrix_path = spec$inputs$matrix)
  raw_matrix <- spec$inputs$matrix
  tab <- NULL
  if (!nzchar(spec$inputs$deg)) {
    columns <- tb_metab_sample_columns(deg$table, samples)
    if (!anyNA(columns) && !anyDuplicated(columns)) tab <- deg$table
    else raw_matrix <- ""
  }
  if (!nzchar(raw_matrix)) {
    # Legacy inputs may keep the normalized matrix next to the DEM table.
    origin <- spec$origin_inputs$deg %||% spec$origin_inputs$matrix
    if (is.null(origin) || !nzchar(origin))
      origin <- if (nzchar(spec$inputs$deg)) spec$inputs$deg else spec$inputs$matrix
    raw_matrix <- file.path(dirname(origin), "metab_normalized.csv")
  }
  has_matrix <- !is.null(tab) || file.exists(raw_matrix)
  fetch <- tb_reference_client(p$reference_offline)
  docs <- stats::setNames(lapply(pathways, function(id) tb_reference_kgml(root, id, fetch)), pathways)
  pathway_names <- vapply(docs, function(doc) {
    if (is.null(doc)) return("")
    title <- xml2::xml_attr(doc, "title")
    if (is.na(title)) "" else trimws(title)
  }, character(1L))
  pathway_labels <- ifelse(nzchar(pathway_names), paste0(pathways, ": ", pathway_names), pathways)
  all_edges <- do.call(rbind, lapply(pathways, function(id) tb_metab_reactions(docs[[id]], id)))
  snapshot <- tb_reference_read(file.path(tb_reference_dir(root), "kegg-compound.rds"))
  index <- tb_metab_name_index(snapshot)
  ids <- tb_metab_kegg_ids(deg$table, index)
  targets <- unique(ids[deg$significant & nzchar(ids)])
  kegg_names <- if (tb_compound_valid(snapshot)) stats::setNames(sub(";.*$", "", snapshot$table$name),
    snapshot$table$compound_id) else stats::setNames(character(), character())
  for (doc in Filter(Negate(is.null), docs)) {
    entries <- xml2::xml_find_all(doc, "/pathway/entry[@type='compound']")
    entry_ids <- tb_metab_compound_id(xml2::xml_attr(entries, "name"))
    labels <- xml2::xml_attr(xml2::xml_find_first(entries, "graphics"), "name")
    useful <- nzchar(entry_ids) & !is.na(labels) & grepl("[[:alpha:]]", labels) &
      !grepl("^C[0-9]{5}([[:space:],]|$)", labels) & !entry_ids %in% names(kegg_names)
    kegg_names <- c(kegg_names, stats::setNames(labels[useful], entry_ids[useful]))
  }
  retained <- tb_metab_core_nodes(all_edges, targets)
  if (is.null(retained)) retained <- character()
  edges <- all_edges[all_edges$from %in% retained & all_edges$to %in% retained, , drop = FALSE]
  edges$pathway_name <- unname(pathway_names[edges$pathway_id])
  nodes <- data.frame(compound_id = retained, name = unname(kegg_names[retained]),
    role = ifelse(retained %in% targets, "DEM", "Intermediate"), stringsAsFactors = FALSE)
  input_names <- tb_metab_fields(deg$table)$standard_name
  input_labels <- match(retained, ids)
  blank <- is.na(nodes$name) | !nzchar(nodes$name)
  nodes$name[blank] <- input_names[input_labels[blank]]
  blank <- is.na(nodes$name) | !nzchar(nodes$name)
  nodes$name[blank] <- nodes$compound_id[blank]
  nodes$control_z <- nodes$treatment_z <- rep(NA_real_, nrow(nodes))
  nodes$pathway_ids <- vapply(retained, function(id)
    paste(sort(unique(all_edges$pathway_id[all_edges$from == id | all_edges$to == id])), collapse = ";"), character(1L))
  status <- if (!nrow(all_edges)) "kgml_unavailable_or_empty"
    else if (!nrow(nodes)) "no_dem_in_selected_pathways" else "mapped"
  plot <- tb_extension_note("KEGG reaction network", if (!nrow(all_edges)) "No usable KGML reactions"
    else "No differential compounds in selected pathways")
  if (has_matrix && nrow(nodes)) {
    if (is.null(tab)) tab <- tb_metab_table(raw_matrix)
    fields <- tb_metab_fields(tab)
    lookup <- stats::setNames(ids, tb_metab_ids(tb_metab_fields(deg$table)))
    qids <- tb_metab_kegg_ids(tab, index)
    missing <- !nzchar(qids)
    qids[missing] <- unname(lookup[tb_metab_ids(fields)[missing]])
    qids[is.na(qids)] <- ""
    means <- tb_metab_node_values(tb_metab_quant(tab, samples), qids, samples, nodes$compound_id)
    nodes$control_z <- means[, "Control"]
    nodes$treatment_z <- means[, "Treatment"]
  }
  if (nrow(nodes)) {
    graph <- igraph::graph_from_data_frame(edges[c("from", "to")], directed = TRUE, vertices = nodes$compound_id)
    xy <- if (nrow(nodes) > 1L) igraph::layout_with_fr(igraph::simplify(graph),
      coords = igraph::layout_in_circle(graph), niter = 700L, grid = "nogrid") else matrix(0, ncol = 2L, nrow = 1L)
    if (nrow(nodes) > 1L) xy <- igraph::norm_coords(xy, xmin = 0, xmax = 10, ymin = 0, ymax = 8)
    nodes$x <- xy[, 1L]
    nodes$y <- xy[, 2L]
    display_edges <- edges[!duplicated(edges[c("from", "to")]), , drop = FALSE]
    display_edges$x <- nodes$x[match(display_edges$from, nodes$compound_id)]
    display_edges$y <- nodes$y[match(display_edges$from, nodes$compound_id)]
    display_edges$xend <- nodes$x[match(display_edges$to, nodes$compound_id)]
    display_edges$yend <- nodes$y[match(display_edges$to, nodes$compound_id)]
    # Give arrowheads space before the destination node.
    display_edges$xend <- display_edges$xend - .05 * (display_edges$xend - display_edges$x)
    display_edges$yend <- display_edges$yend - .05 * (display_edges$yend - display_edges$y)
    label_above <- rank(nodes$x, ties.method = "first") %% 2L == 1L
    label_nudge <- ifelse(label_above, .42, -.42)
    tile_width <- min(.20, 1 / sqrt(nrow(nodes)))
    tile_y <- nodes$y + ifelse(label_above, -.19, .19)
    control_x <- nodes$x + tile_width * ifelse(label_above, 1.3, -2.3)
    tiles <- rbind(data.frame(x = control_x, y = tile_y, z = nodes$control_z),
      data.frame(x = control_x + tile_width, y = tile_y, z = nodes$treatment_z))
    # Empty labels act as obstacles for the label layout.
    edge_points <- do.call(rbind, lapply(seq(.1, .9, by = .1), function(t)
      data.frame(x = display_edges$x + t * (display_edges$xend - display_edges$x),
        y = display_edges$y + t * (display_edges$yend - display_edges$y))))
    obstacles <- unique(rbind(tiles[c("x", "y")], edge_points))
    label_data <- rbind(nodes[c("x", "y", "name")], transform(obstacles, name = ""))
    groups <- levels(samples$condition)
    plot <- ggplot2::ggplot() +
      ggplot2::geom_segment(data = display_edges, ggplot2::aes(x, y, xend = xend, yend = yend, colour = pathway_id),
        arrow = grid::arrow(length = grid::unit(2, "mm"), type = "closed"), linewidth = .45, alpha = .8) +
      ggplot2::geom_point(data = nodes, ggplot2::aes(x, y, shape = role), size = 2.6, colour = "#252A2D") +
      ggplot2::geom_tile(data = tiles, ggplot2::aes(x, y, fill = z), width = tile_width, height = .20,
        colour = "white", linewidth = .12, inherit.aes = FALSE) +
      ggrepel::geom_text_repel(data = label_data, ggplot2::aes(x, y, label = name), size = 3.1,
        seed = 10429, nudge_y = c(label_nudge, rep(0, nrow(obstacles))),
        box.padding = .5, point.padding = .25, force = 2, force_pull = .5, max.time = 2,
        max.iter = 30000, segment.size = .22, segment.color = "#747D83",
        min.segment.length = 0, max.overlaps = Inf) +
      ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = .13)) +
      ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = .10)) +
      ggplot2::scale_colour_discrete(breaks = pathways, labels = pathway_labels) +
      ggplot2::scale_fill_gradient2(low = "#4575B4", mid = "white", high = "#D73027", na.value = "#E6E6E6",
        limits = c(-2, 2), oob = scales::squish, breaks = c(-2, 2), labels = c("Low", "High"),
        guide = ggplot2::guide_colorbar(title.position = "top", title.hjust = 0.5, order = 3)) +
      ggplot2::scale_shape_manual(values = c(DEM = 17, Intermediate = 16)) +
      ggplot2::guides(colour = ggplot2::guide_legend(nrow = 2, order = 1),
        shape = ggplot2::guide_legend(order = 2)) +
      ggplot2::coord_equal(clip = "off") + ggplot2::theme_void(base_size = 12) +
      ggplot2::theme(legend.position = "bottom", legend.box = "vertical",
        plot.caption = ggplot2::element_text(margin = ggplot2::margin(t = 12)),
        plot.margin = ggplot2::margin(20, 25, 16, 25)) +
      ggplot2::labs(title = "KEGG reaction network",
        subtitle = paste("Node tiles (left to right):", paste(groups, collapse = "  |  ")),
        caption = paste0("Pathways: ", paste(pathways, collapse = "  |  ")), colour = "Pathway",
        shape = NULL, fill = "Group mean Z")
  }
  if (!"x" %in% names(nodes)) nodes$x <- nodes$y <- numeric()
  tb_extension_csv(nodes, output, "metab_pathway_nodes.csv")
  tb_extension_csv(edges, output, "metab_pathway_edges.csv")
  tb_extension_bundle(list(metab_pathway_map = plot), list(status = status, pathways = as.list(pathways),
    kgml_loaded = sum(!vapply(docs, is.null, logical(1L))), nodes = nrow(nodes), edges = nrow(edges),
    dem_nodes = sum(nodes$role == "DEM"), intermediate_nodes = sum(nodes$role == "Intermediate"),
    quantified_nodes = sum(is.finite(nodes$control_z) | is.finite(nodes$treatment_z)), quantitative_table = has_matrix))
}
