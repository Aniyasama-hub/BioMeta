# Validate the canvas and keep the user's explicit order.
tb_graph_nodes <- function(graph, allowed) {
  if (!is.list(graph)) stop("流程图数据无效。")
  nodes <- lapply(graph$nodes, function(node) list(
    id = gsub("[^a-z0-9_]", "_", tolower(node$id)), tool = node$tool,
    title = node$title, note = node$note %||% "", x = node$x, y = node$y, graph_id = node$id))
  if (!length(nodes) || length(nodes) > 40L) stop("请选择 1–40 个分析步骤。")
  if (anyDuplicated(vapply(nodes, `[[`, character(1), "id")) ||
      !all(vapply(nodes, `[[`, character(1), "tool") %in% allowed)) stop("流程含无效步骤。")
  ids <- vapply(nodes, `[[`, character(1), "graph_id")
  for (edge in graph$edges) if (!all(c(edge$from, edge$to) %in% ids)) stop("连线端点不存在。")
  nodes
}

tb_save_mindmap_png <- function(png_data_url, directory, filename = "workflow_mindmap.png") {
  if (!is.character(png_data_url) || length(png_data_url) != 1L ||
      nchar(png_data_url) > 20000000L || !startsWith(png_data_url, "data:image/png;base64,")) {
    stop("导图 PNG 数据格式无效。")
  }
  if (!requireNamespace("base64enc", quietly = TRUE)) {
    stop("保存导图 PNG 需要 base64enc 包。")
  }
  bytes <- base64enc::base64decode(sub("^data:image/png;base64,", "", png_data_url))
  if (length(bytes) < 8L || !identical(as.integer(bytes[1:8]), c(137L, 80L, 78L, 71L, 13L, 10L, 26L, 10L))) {
    stop("导图 PNG 文件头校验失败。")
  }
  dir.create(directory, recursive = TRUE, showWarnings = FALSE)
  target <- file.path(directory, filename)
  writeBin(bytes, target)
  normalizePath(target, winslash = "/", mustWork = TRUE)
}
