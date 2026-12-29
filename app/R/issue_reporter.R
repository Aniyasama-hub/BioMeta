TB_ISSUE_CATEGORIES <- c(
  ui = "前端元素",
  algorithm = "分析算法",
  r_code = "R代码",
  install_env = "环境与安装",
  other = "其他意见"
)

tb_issue_text <- function(value) {
  if (!is.character(value) || length(value) != 1L || is.na(value)) return("")
  enc2utf8(value)
}

tb_issue_token <- function(root, token = "") {
  token <- trimws(tb_issue_text(token))
  if (nzchar(token)) return(token)
  if (exists("tb_read_settings", mode = "function")) {
    token <- tryCatch(trimws(tb_issue_text(tb_read_settings(root)$github_token)), error = function(e) "")
  }
  if (nzchar(token)) token else trimws(Sys.getenv("GITHUB_TOKEN", unset = ""))
}

tb_issue_redact <- function(text, token = "") {
  credentials <- unique(c(token, Sys.getenv(c("GITHUB_TOKEN", "GH_TOKEN"), unset = "")))
  for (credential in credentials[nzchar(credentials)]) {
    text <- gsub(credential, "[已隐藏]", text, fixed = TRUE)
  }
  text <- gsub("(?i)\\b(?:github_pat_|gh[pousr]_)[a-z0-9_]+", "[已隐藏]", text, perl = TRUE)
  text <- gsub("(?i)(\\b(?:Bearer|Authorization:[ \\t]*Basic)[ \\t]+)[^\\s\"'`,;<>]+",
               "\\1[已隐藏]", text, perl = TRUE)
  key <- "(?i)(\\b(?:github_token|gh_token|token|password|passwd|secret|api[_-]?key)[\"']?[ \\t]*[:=][ \\t]*)"
  text <- gsub(paste0(key, "([\"'])([^\\r\\n]*?)\\2"), "\\1\\2[已隐藏]\\2", text, perl = TRUE)
  text <- gsub(paste0(key, "[^\\s\"'`,;<>]+"), "\\1[已隐藏]", text, perl = TRUE)
  text <- gsub("(?i)(https?://)[^/\\s@]+@", "\\1[已隐藏]@", text, perl = TRUE)
  gsub("(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----",
       "[已隐藏]", text, perl = TRUE)
}

tb_issue_diagnostics <- function() {
  packages <- c("shiny", "htmltools", "jsonlite", "curl", "DESeq2", "limma", "clusterProfiler", "Seurat")
  versions <- setNames(lapply(packages, function(package) {
    tryCatch(as.character(utils::packageVersion(package)), error = function(e) NULL)
  }), packages)
  list(
    r_version = as.character(getRversion()),
    os = paste(unname(Sys.info()[c("sysname", "release")]), collapse = " "),
    packages = Filter(Negate(is.null), versions)
  )
}

tb_format_issue_payload <- function(category, description, project_row = NULL, title = "",
                                    include_diag = TRUE, root = app_root) {
  category <- tb_issue_text(category)
  if (!category %in% names(TB_ISSUE_CATEGORIES)) stop("请选择有效的反馈类别。", call. = FALSE)
  description <- tb_issue_text(description)
  if (!nzchar(trimws(description, whitespace = "[\\h\\v]"))) {
    stop("请填写问题描述。", call. = FALSE)
  }
  token <- tb_issue_token(root)
  description <- tb_issue_redact(gsub("\\r\\n?", "\n", description, perl = TRUE), token)

  category_label <- unname(TB_ISSUE_CATEGORIES[[category]])
  prefix <- paste0("[", category_label, "] ")
  subject <- trimws(gsub("[\\r\\n]+", " ", tb_issue_redact(tb_issue_text(title), token), perl = TRUE),
                    whitespace = "[\\h\\v]")
  if (startsWith(subject, prefix)) subject <- trimws(substring(subject, nchar(prefix) + 1L))
  if (!nzchar(subject)) subject <- sub("\n.*", "", trimws(description, whitespace = "[\\h\\v]"))
  title_limit <- 120L - nchar(prefix)
  if (nchar(subject) > title_limit) subject <- paste0(substr(subject, 1L, title_limit - 1L), "…")
  title <- paste0(prefix, subject)
  labels <- c("bug", category)

  project <- NULL
  project_lines <- character()
  if (is.list(project_row) && nzchar(tb_issue_text(project_row[["id"]]))) {
    fields <- c(id = "任务 ID", tool = "工具", created = "创建时间", status = "状态")
    project <- lapply(project_row[intersect(names(fields), names(project_row))], function(value) {
      trimws(gsub("[\\r\\n`]+", " ", tb_issue_redact(tb_issue_text(value), token), perl = TRUE))
    })
    project_lines <- c("", "## 关联任务", "", paste0("- ", fields[names(project)], "：", unlist(project)))
  }

  diagnostics <- NULL
  diagnostic_lines <- character()
  if (isTRUE(include_diag)) {
    diagnostics <- tb_issue_diagnostics()
    diagnostic_lines <- c("", "## 环境诊断", "", paste0("- R：", diagnostics$r_version),
      paste0("- 操作系统：", diagnostics$os),
      paste0("- ", names(diagnostics$packages), "：", unlist(diagnostics$packages), recycle0 = TRUE))
  }
  body <- paste(c(
    "## 反馈类别", "", category_label, "", paste0("标签：", paste(labels, collapse = ", ")),
    project_lines, "", "## 问题描述", "", description, diagnostic_lines
  ), collapse = "\n")

  payload <- list(
    category = category, category_label = category_label, title = title,
    description = description, body = body, labels = labels, project = project,
    diagnostics = diagnostics, created_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    root = root
  )
  paths <- tb_issue_archive(payload)
  if (is.null(paths)) stop("无法写入本地反馈归档，请检查工作站结果目录的写入权限。", call. = FALSE)
  c(payload, paths)
}

tb_issue_validate_repository <- function(repo) {
  if (nchar(tb_issue_text(repo)) > 255L ||
      !grepl("^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$", tb_issue_text(repo)) ||
      basename(repo) %in% c(".", "..")) {
    stop("GitHub 仓库应为 owner/repo 格式。", call. = FALSE)
  }
}

tb_github_issue_url <- function(payload, repo = "Aniyasama-hub/Biometa") {
  tb_issue_validate_repository(repo)
  encode <- function(value) utils::URLencode(enc2utf8(value), reserved = TRUE, repeated = TRUE)
  url_prefix <- paste0("https://github.com/", repo, "/issues/new?title=", encode(payload$title), "&body=")
  body <- encode(payload$body)
  max_bytes <- 6000L
  available <- max_bytes - nchar(url_prefix, type = "bytes")
  if (nchar(body, type = "bytes") > available) {
    notice <- "\n\n（预填链接已截短。请打开本地 Markdown 归档，复制完整正文。）"
    lower <- 0L
    upper <- min(nchar(payload$body), available)
    while (lower < upper) {
      middle <- (lower + upper + 1L) %/% 2L
      candidate <- encode(paste0(substr(payload$body, 1L, middle), notice))
      if (nchar(candidate, type = "bytes") <= available) lower <- middle else upper <- middle - 1L
    }
    body <- encode(paste0(substr(payload$body, 1L, lower), notice))
  }
  paste0(url_prefix, body)
}

tb_issue_archive <- function(payload) {
  tryCatch(suppressWarnings({
    directory <- file.path(normalizePath(payload$root, winslash = "/", mustWork = TRUE),
                           "results", "toolbox", "issues")
    if (!dir.exists(directory)) dir.create(directory, recursive = TRUE, showWarnings = FALSE)
    previous <- tools::file_path_sans_ext(basename(tb_issue_text(payload$md_path)))
    if (!grepl("^issue-[0-9]{8}-[0-9]{6}-[0-9a-f]+$", previous)) {
      previous <- basename(tempfile(paste0("issue-", format(Sys.time(), "%Y%m%d-%H%M%S"), "-"),
                                    tmpdir = directory))
    }
    stem <- file.path(directory, previous)
    paths <- list(md_path = paste0(stem, ".md"), json_path = paste0(stem, ".json"))
    complete <- FALSE
    on.exit(if (!complete) unlink(unlist(paths)), add = TRUE)
    payload[c("root", "md_path", "json_path")] <- NULL
    json <- jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, null = "null")
    writeLines(enc2utf8(json), paths$json_path, useBytes = TRUE)
    writeLines(enc2utf8(c(paste0("# ", payload$title), "", payload$body)), paths$md_path, useBytes = TRUE)
    complete <- TRUE
    paths
  }), error = function(e) NULL)
}

tb_issue_github_error <- function(status) {
  detail <- switch(as.character(status),
    "401" = "请检查 GitHub Token 是否有效。",
    "403" = "请检查 Token 的 Issues 写入权限及 GitHub 的限流提示。",
    "404" = "请检查仓库是否可访问，以及 Token 是否有该仓库的权限。",
    "410" = "请检查仓库是否已启用 Issues。",
    "422" = "GitHub 拒绝了反馈内容。请通过预填链接核对标题和正文。",
    "429" = "GitHub 正在限流，请稍后提交。",
    "请前往 GitHub 查看仓库状态。"
  )
  paste0("GitHub 提交失败（HTTP ", status, "）。", detail)
}

tb_submit_github_issue <- function(payload, token = "", repo = "Aniyasama-hub/Biometa") {
  token <- tb_issue_token(payload$root, token)
  archived <- payload
  for (field in c("description", "title", "body")) {
    payload[[field]] <- tb_issue_redact(payload[[field]], token)
  }
  if (!is.null(payload$project)) payload$project <- lapply(payload$project, tb_issue_redact, token = token)
  result <- list(
    ok = FALSE, authenticated = nzchar(token), message = "", issue_url = tb_github_issue_url(payload, repo),
    body = payload$body,
    md_path = NULL, json_path = NULL, number = NULL, html_url = NULL, status_code = NULL
  )
  paths <- payload[c("md_path", "json_path")]
  if (!identical(archived, payload) || length(unlist(paths)) != 2L || !all(file.exists(unlist(paths)))) {
    paths <- tb_issue_archive(payload)
  }
  if (is.null(paths)) {
    result$message <- "无法写入本地反馈归档，请检查工作站结果目录的写入权限。"
    return(result)
  }
  result[names(paths)] <- paths
  if (!result$authenticated) {
    result$message <- "GitHub 不允许非登录用户匿名调用 API 提交 Issue。反馈已保存在本地，请打开预填链接，在 GitHub 登录并提交。"
    return(result)
  }
  if (grepl("[[:space:][:cntrl:]]", token)) {
    result$message <- "GitHub Token 格式无效，请检查设置后再提交。"
    return(result)
  }
  if (!requireNamespace("curl", quietly = TRUE)) {
    result$message <- "缺少 curl 包，请通过 GitHub 预填链接提交。"
    return(result)
  }

  request <- jsonlite::toJSON(
    list(title = payload$title, body = payload$body, labels = payload$labels), auto_unbox = TRUE
  )
  response <- tryCatch({
    handle <- curl::new_handle(
      customrequest = "POST", postfields = enc2utf8(request), connecttimeout = 8,
      timeout = 25, followlocation = FALSE
    )
    curl::handle_setheaders(handle,
      "Accept" = "application/vnd.github+json",
      "Authorization" = paste("Bearer", token),
      "Content-Type" = "application/json",
      "User-Agent" = "BioWorkbench",
      "X-GitHub-Api-Version" = "2026-03-10"
    )
    curl::curl_fetch_memory(paste0("https://api.github.com/repos/", repo, "/issues"), handle = handle)
  }, error = function(e) NULL)
  if (is.null(response)) {
    result$message <- "连接 GitHub 失败，提交状态未确认。请先在仓库的 Issues 页面查看。"
    return(result)
  }
  result$status_code <- response$status_code
  if (response$status_code != 201L) {
    result$message <- tb_issue_github_error(response$status_code)
    return(result)
  }

  issue <- tryCatch(jsonlite::fromJSON(rawToChar(response$content)), error = function(e) NULL)
  number <- issue$number
  if (!is.numeric(number) || length(number) != 1L || !is.finite(number) ||
      number < 1 || number != trunc(number)) {
    result$message <- "GitHub 已创建反馈（HTTP 201）。请在仓库的 Issues 页面查看编号。"
    return(result)
  }
  result$ok <- TRUE
  result$number <- number
  result$html_url <- paste0("https://github.com/", repo, "/issues/", format(number, scientific = FALSE))
  result$message <- paste0("已提交到 GitHub，Issue #", number, "。")
  result
}
