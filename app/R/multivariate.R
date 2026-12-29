# Multivariate discriminant analysis (PLS-DA and OPLS-DA) sharing the Count/VST workflow with PCA.

.mv_center_x <- function(X, scale_features) {
  Xc <- scale(X, center = TRUE, scale = FALSE)
  if (!scale_features) return(Xc)
  center <- attr(Xc, "scaled:center")
  scales <- sqrt(colSums(Xc^2) / max(1L, nrow(Xc) - 1L))
  scales[scales == 0] <- 1
  Xc <- sweep(Xc, 2L, scales, "/")
  attr(Xc, "scaled:center") <- center
  attr(Xc, "scaled:scale") <- scales
  Xc
}

.mv_nipals_pls <- function(X, Y, ncomp) {
  n <- nrow(X)
  p <- ncol(X)
  q <- ncol(Y)
  ncomp <- max(0L, min(as.integer(ncomp), n - 1L, p))
  X_res <- X
  Y_res <- Y
  ssx_tot <- sum(X^2)
  ssy_tot <- sum(Y^2)
  x_tol <- 1e-12 * sqrt(ssx_tot)
  cross_tol <- x_tol * sqrt(ssy_tot)
  T_mat <- matrix(0, n, ncomp)
  P_mat <- matrix(0, p, ncomp)
  W_mat <- matrix(0, p, ncomp)
  C_mat <- matrix(0, q, ncomp)
  r2x <- numeric(ncomp)
  r2y <- numeric(ncomp)
  used <- 0L
  for (h in seq_len(ncomp)) {
    cross_xy <- crossprod(X_res, Y_res)
    w <- cross_xy[, which.max(colSums(cross_xy^2))]
    w_len <- sqrt(sum(w^2))
    if (w_len <= cross_tol) break
    w <- w / w_len
    for (iter in seq_len(200L)) {
      y_weight <- drop(crossprod(cross_xy, w))
      w_new <- drop(cross_xy %*% (y_weight / sqrt(sum(y_weight^2))))
      w_new <- w_new / sqrt(sum(w_new^2))
      converged <- sqrt(sum((w_new - w)^2)) < 1e-9
      w <- w_new
      if (converged) break
    }
    t_vec <- drop(X_res %*% w)
    t_norm <- sum(t_vec^2)
    if (sqrt(t_norm) <= x_tol) break
    p_vec <- drop(crossprod(X_res, t_vec)) / t_norm
    c_vec <- drop(crossprod(Y_res, t_vec)) / t_norm
    X_res <- X_res - tcrossprod(t_vec, p_vec)
    Y_res <- Y_res - tcrossprod(t_vec, c_vec)
    T_mat[, h] <- t_vec
    P_mat[, h] <- p_vec
    W_mat[, h] <- w
    C_mat[, h] <- c_vec
    r2x[h] <- if (ssx_tot > 0) sum(tcrossprod(t_vec, p_vec)^2) / ssx_tot else 0
    r2y[h] <- if (ssy_tot > 0) sum(tcrossprod(t_vec, c_vec)^2) / ssy_tot else 0
    used <- h
  }
  list(T = T_mat[, seq_len(used), drop = FALSE], P = P_mat[, seq_len(used), drop = FALSE],
    W = W_mat[, seq_len(used), drop = FALSE], C = C_mat[, seq_len(used), drop = FALSE],
    R2X = r2x[seq_len(used)], R2Y = r2y[seq_len(used)], ncomp = used,
    ssy_comp = r2y[seq_len(used)] * ssy_tot)
}

.mv_cv_q2 <- function(X, Y, groups, predict_fn, n_models = 1L, scale_features = FALSE, k_max = 5L) {
  n <- nrow(X)
  unavailable <- rep(NA_real_, n_models)
  if (n < 4L || any(table(groups) < 2L)) return(unavailable)
  folds <- if (n <= 8L) seq_len(n) else {
    f <- integer(n)
    for (lvl in levels(groups)) {
      idx <- which(groups == lvl)
      f[idx] <- rep_len(seq_len(min(k_max, n)), length(idx))
    }
    f
  }
  press <- numeric(n_models)
  tss <- sum(scale(Y, center = TRUE, scale = FALSE)^2)
  if (tss <= 0) return(unavailable)
  for (fold in unique(folds)) {
    train <- folds != fold
    test <- !train
    x_tr <- .mv_center_x(X[train, , drop = FALSE], scale_features)
    center_x <- attr(x_tr, "scaled:center")
    y_tr <- scale(Y[train, , drop = FALSE], center = TRUE, scale = FALSE)
    center_y <- attr(y_tr, "scaled:center")
    x_te <- sweep(X[test, , drop = FALSE], 2L, center_x, "-")
    if (scale_features) x_te <- sweep(x_te, 2L, attr(x_tr, "scaled:scale"), "/")
    y_te <- sweep(Y[test, , drop = FALSE], 2L, center_y, "-")
    predictions <- tryCatch(predict_fn(x_tr, y_tr, x_te), error = function(e) NULL)
    if (is.null(predictions)) return(unavailable)
    press <- press + vapply(predictions, function(y_hat) {
      if (is.null(y_hat)) return(NA_real_)
      sum((y_te - y_hat)^2)
    }, numeric(1L))
  }
  1 - press / tss
}

.mv_vip_scores <- function(W, ssy_comp, p) {
  ssy_sum <- sum(ssy_comp)
  if (ssy_sum <= 0 || ncol(W) == 0L) return(rep(0, p))
  w_sq <- sweep(W^2, 2L, colSums(W^2), "/")
  sqrt(p * drop(w_sq %*% ssy_comp) / ssy_sum)
}

tb_fit_plsda <- function(X, samples, ncomp = 2L, genes = NULL, scale_features = FALSE) {
  groups <- factor(samples$condition)
  if (nlevels(groups) < 2L) stop("PLS 判别分析至少需要两个分组。")
  Y_raw <- stats::model.matrix(~ 0 + groups)
  colnames(Y_raw) <- levels(groups)
  Xc <- .mv_center_x(X, scale_features)
  Yc <- scale(Y_raw, center = TRUE, scale = FALSE)
  fit <- .mv_nipals_pls(Xc, Yc, ncomp)
  if (fit$ncomp < 2L) stop("PLS 提取的有效潜变量不足 2 个，请增加样本或调整特征数量。")
  predict_fn <- function(x_tr, y_tr, x_te) {
    sub <- .mv_nipals_pls(x_tr, y_tr, fit$ncomp)
    predictions <- vector("list", fit$ncomp)
    y_hat <- matrix(0, nrow(x_te), ncol(y_tr))
    for (component in seq_len(sub$ncomp)) {
      score <- drop(x_te %*% sub$W[, component])
      y_hat <- y_hat + tcrossprod(score, sub$C[, component])
      predictions[[component]] <- y_hat
      x_te <- x_te - tcrossprod(score, sub$P[, component])
    }
    predictions
  }
  q2 <- .mv_cv_q2(X, Y_raw, groups, predict_fn, fit$ncomp, scale_features)
  vip <- .mv_vip_scores(fit$W, fit$ssy_comp, ncol(X))
  gene_ids <- colnames(X)
  gene_names <- if (!is.null(genes)) as.character(genes[gene_ids, "gene_name"]) else gene_ids
  gene_names[is.na(gene_names) | !nzchar(gene_names)] <- gene_ids[is.na(gene_names) | !nzchar(gene_names)]
  vip_df <- data.frame(gene_id = gene_ids, gene_name = gene_names, VIP = vip,
    loading_1 = fit$P[, 1L], loading_2 = fit$P[, 2L], stringsAsFactors = FALSE)
  vip_df <- vip_df[order(vip_df$VIP, decreasing = TRUE), , drop = FALSE]
  loadings <- data.frame(gene_id = gene_ids, gene_name = gene_names,
    stats::setNames(as.data.frame(fit$P), paste0("Comp", seq_len(fit$ncomp))),
    VIP = vip, stringsAsFactors = FALSE)
  scores <- as.data.frame(fit$T)
  colnames(scores) <- paste0("PC", seq_len(fit$ncomp))
  data <- data.frame(sample_id = rownames(X), condition = as.character(samples$condition), scores, check.names = FALSE)
  metrics <- data.frame(component = paste0("Comp", seq_len(fit$ncomp)),
    R2X = round(fit$R2X, 4), R2X_cum = round(cumsum(fit$R2X), 4),
    R2Y = round(fit$R2Y, 4), R2Y_cum = round(cumsum(fit$R2Y), 4),
    Q2_cum = round(q2, 4), stringsAsFactors = FALSE)
  variance <- fit$R2X * 100
  axis_labels <- c(sprintf("Comp 1 (R²X = %.1f%%)", variance[1L]), sprintf("Comp 2 (R²X = %.1f%%)", variance[2L]))
  list(type = "pls", data = data, extras = list(variance = variance, axis_labels = axis_labels,
    vip_scores = vip_df, model_metrics = metrics, loadings_table = loadings, genes = gene_ids))
}

.mv_nipals_opls <- function(X, y, n_ortho = 1L) {
  n <- nrow(X)
  p <- ncol(X)
  n_ortho <- max(0L, min(as.integer(n_ortho), n - 2L, p - 1L))
  Xc <- X
  ssx_tot <- sum(X^2)
  ssy_tot <- sum(y^2)
  x_tol <- 1e-12 * sqrt(ssx_tot)
  cross_tol <- x_tol * sqrt(ssy_tot)
  To <- matrix(0, n, n_ortho)
  Po <- matrix(0, p, n_ortho)
  Wo <- matrix(0, p, n_ortho)
  r2x_ortho <- numeric(n_ortho)
  kept <- 0L
  wp_raw <- drop(crossprod(Xc, y))
  wp_len <- sqrt(sum(wp_raw^2))
  if (wp_len <= cross_tol) stop("OPLS-DA 无法从输入特征提取与分组相关的预测成分。")
  wp0 <- wp_raw / wp_len
  for (k in seq_len(n_ortho)) {
    tp_tmp <- drop(Xc %*% wp0)
    tp_norm <- sum(tp_tmp^2)
    if (sqrt(tp_norm) <= x_tol) break
    p_tmp <- drop(crossprod(Xc, tp_tmp)) / tp_norm
    wo <- p_tmp - sum(wp0 * p_tmp) * wp0
    wo_len <- sqrt(sum(wo^2))
    if (wo_len < 1e-12) break
    wo <- wo / wo_len
    to <- drop(Xc %*% wo)
    to_norm <- sum(to^2)
    if (sqrt(to_norm) <= x_tol) break
    po <- drop(crossprod(Xc, to)) / to_norm
    Xc <- Xc - tcrossprod(to, po)
    To[, k] <- to
    Po[, k] <- po
    Wo[, k] <- wo
    r2x_ortho[k] <- if (ssx_tot > 0) sum(tcrossprod(to, po)^2) / ssx_tot else 0
    kept <- k
  }
  # Orthogonal deflation leaves the covariance with y unchanged.
  wp <- wp0
  tp <- drop(Xc %*% wp)
  tp_norm <- sum(tp^2)
  if (sqrt(tp_norm) <= x_tol) stop("OPLS-DA 无法从输入特征提取有效的预测得分。")
  pp <- drop(crossprod(Xc, tp)) / tp_norm
  qp <- sum(y * tp) / tp_norm
  r2x_pred <- if (ssx_tot > 0) sum(tcrossprod(tp, pp)^2) / ssx_tot else 0
  r2y <- if (ssy_tot > 0) sum((tp * qp)^2) / ssy_tot else 0
  to1 <- if (kept >= 1L) To[, 1L] else rep(0, n)
  r2x_o1 <- if (kept >= 1L) r2x_ortho[1L] else 0
  list(tp = tp, pp = pp, wp = wp, qp = qp, to = to1, To = To[, seq_len(kept), drop = FALSE],
    Po = Po[, seq_len(kept), drop = FALSE], Wo = Wo[, seq_len(kept), drop = FALSE], X_clean = Xc,
    r2x_pred = r2x_pred, r2x_ortho = r2x_ortho[seq_len(kept)], r2x_o1 = r2x_o1, r2y = r2y)
}

tb_fit_oplsda <- function(X, samples, n_ortho = 1L, control = NULL, treatment = NULL, genes = NULL,
                         scale_features = FALSE) {
  cond <- as.character(samples$condition)
  groups <- unique(cond)
  if (length(groups) != 2L) stop("OPLS-DA 严格要求恰好两个分组（对照组与实验组）。")
  neg <- if (!is.null(control) && control %in% groups) control else groups[1L]
  pos <- if (!is.null(treatment) && treatment %in% groups && treatment != neg) treatment else setdiff(groups, neg)[1L]
  y_raw <- matrix(ifelse(cond == pos, 1, -1), ncol = 1L)
  Xc <- .mv_center_x(X, scale_features)
  yc <- scale(y_raw, center = TRUE, scale = FALSE)
  fit <- .mv_nipals_opls(Xc, drop(yc), n_ortho)
  predict_fn <- function(x_tr, y_tr, x_te) {
    sub <- .mv_nipals_opls(x_tr, drop(y_tr), n_ortho)
    for (component in seq_len(ncol(sub$Wo))) {
      score <- drop(x_te %*% sub$Wo[, component])
      x_te <- x_te - tcrossprod(score, sub$Po[, component])
    }
    list((x_te %*% sub$wp) * sub$qp)
  }
  q2 <- .mv_cv_q2(X, y_raw, factor(cond), predict_fn, scale_features = scale_features)
  vip <- sqrt(ncol(X) * (fit$wp^2 / max(sum(fit$wp^2), 1e-14)))
  p_cov <- apply(fit$X_clean, 2L, function(col) stats::cov(fit$tp, col))
  sd_tp <- stats::sd(fit$tp)
  p_corr <- apply(fit$X_clean, 2L, function(col) {
    s <- stats::sd(col)
    if (s <= 0 || sd_tp <= 0) 0 else stats::cor(fit$tp, col)
  })
  gene_ids <- colnames(X)
  gene_names <- if (!is.null(genes)) as.character(genes[gene_ids, "gene_name"]) else gene_ids
  gene_names[is.na(gene_names) | !nzchar(gene_names)] <- gene_ids[is.na(gene_names) | !nzchar(gene_names)]
  vip_df <- data.frame(gene_id = gene_ids, gene_name = gene_names, VIP = vip,
    p_cov = p_cov, p_corr = p_corr, significant_vip = vip >= 1, stringsAsFactors = FALSE)
  vip_df <- vip_df[order(vip_df$VIP, decreasing = TRUE), , drop = FALSE]
  splot_df <- vip_df
  data <- data.frame(sample_id = rownames(X), condition = cond,
    PC1 = fit$tp, PC2 = fit$to, t_pred = fit$tp, t_ortho1 = fit$to, check.names = FALSE)
  orthogonal_components <- sprintf("Orthogonal (to%d)", seq_along(fit$r2x_ortho))
  metrics <- data.frame(component = c("Predictive (t1)", orthogonal_components),
    R2X = round(c(fit$r2x_pred, fit$r2x_ortho), 4),
    R2X_cum = round(cumsum(c(fit$r2x_pred, fit$r2x_ortho)), 4),
    R2Y = round(c(fit$r2y, rep(0, length(fit$r2x_ortho))), 4),
    Q2Y = round(q2, 4), stringsAsFactors = FALSE)
  variance <- c(fit$r2x_pred, fit$r2x_o1) * 100
  axis_labels <- c(sprintf("Predictive t1 (R²X = %.1f%%)", variance[1L]),
    sprintf("Orthogonal to1 (R²X = %.1f%%)", variance[2L]))
  list(type = "oplsda", data = data, extras = list(variance = variance, axis_labels = axis_labels,
    vip_scores = vip_df, splot_data = splot_df, model_metrics = metrics, genes = gene_ids))
}

tb_multivariate_bundle <- function(analysis, spec) {
  expression <- analysis$vst
  if (!nrow(expression)) stop("剔除异常基因注释后没有可用于分析的基因。")
  variances <- apply(expression, 1L, stats::var)
  valid <- is.finite(variances) & variances > 0
  ids <- head(names(sort(variances[valid], decreasing = TRUE)), as.integer(spec$params$pca_top))
  if (length(ids) < 2L) stop("多变量判别至少需要两个非恒定基因。")
  X <- t(expression[ids, , drop = FALSE])
  samples <- analysis$samples[rownames(X), , drop = FALSE]
  scale_features <- isTRUE(spec$params$pca_scale)
  if (identical(spec$tool, "pls")) {
    tb_fit_plsda(X, samples, spec$params$pls_ncomp %||% 2L, analysis$genes, scale_features)
  } else {
    tb_fit_oplsda(X, samples, spec$params$opls_ortho %||% 1L,
      spec$params$control, spec$params$treatment, analysis$genes, scale_features)
  }
}

tb_multivariate_supplement <- function(bundle, spec, output, engine, style) {
  vip <- head(bundle$extras$vip_scores, 20L)
  vip$display <- ifelse(vip$gene_name != vip$gene_id, paste0(vip$gene_name, " (", vip$gene_id, ")"), vip$gene_id)
  vip$display <- factor(vip$display, levels = rev(vip$display))
  vip_plot <- ggplot2::ggplot(vip, ggplot2::aes(VIP, display)) +
    ggplot2::geom_vline(xintercept = 1, linetype = "dashed", color = style$threshold_color, linewidth = style$threshold_width) +
    ggplot2::geom_segment(ggplot2::aes(x = 0, xend = VIP, y = display, yend = display), color = "#9AA3AB") +
    ggplot2::geom_point(ggplot2::aes(color = VIP >= 1), size = style$point_size, shape = as.integer(style$point_shape)) +
    ggplot2::scale_color_manual(values = c("FALSE" = style$neutral, "TRUE" = style$up), guide = "none") +
    ggplot2::labs(x = "VIP Score", y = NULL, title = paste(toupper(bundle$type), "Top 20 VIP Genes")) +
    engine$.plot_theme(style)
  engine$.save_ggplot_bundle(vip_plot, file.path(output, paste0(bundle$type, "_vip")), style)
  if (identical(bundle$type, "oplsda") && !is.null(bundle$extras$splot_data)) {
    sp <- bundle$extras$splot_data
    sp$tier <- ifelse(sp$VIP >= 1, "VIP >= 1", "VIP < 1")
    sp_plot <- ggplot2::ggplot(sp, ggplot2::aes(p_cov, p_corr, color = tier)) +
      ggplot2::geom_hline(yintercept = 0, color = "grey85") +
      ggplot2::geom_vline(xintercept = 0, color = "grey85") +
      ggplot2::geom_point(size = style$point_size * 0.85, alpha = style$point_alpha, shape = as.integer(style$point_shape)) +
      ggplot2::scale_color_manual(values = c("VIP >= 1" = style$up, "VIP < 1" = style$neutral), name = NULL) +
      ggplot2::labs(x = "Covariance p[1]", y = "Correlation p(corr)[1]", title = "OPLS-DA S-Plot") +
      engine$.plot_theme(style)
    if (isTRUE(spec$params$labels)) {
      top_sp <- head(sp, 15L)
      sp_plot <- sp_plot + ggrepel::geom_text_repel(data = top_sp, ggplot2::aes(label = gene_name),
        size = style$label_size, seed = 1, max.overlaps = Inf, show.legend = FALSE)
    }
    engine$.save_ggplot_bundle(sp_plot, file.path(output, "oplsda_splot"), style)
  }
  invisible(NULL)
}
