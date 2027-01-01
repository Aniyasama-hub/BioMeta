# biometa 工作站前端。启动时只构建界面；分析仅由“运行当前工具”触发。
app_root <- local({
  file <- tryCatch(sys.frame(1)$ofile, error = function(e) NULL)
  if (!is.null(file)) dirname(normalizePath(file, winslash = "/")) else getwd()
})
if (!file.exists(file.path(app_root, "R", "toolbox.R"))) {
  app_root <- file.path(getwd(), "app")
}
if (!requireNamespace("shiny", quietly = TRUE)) stop("缺少 shiny，请先安装界面依赖。")
library(shiny)
source(file.path(app_root, "R", "toolbox.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "multivariate.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "example_inputs.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "control_help.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "figure_layout.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "immune.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "bulk_workflow.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "workflow_graph.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "string_reference.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "workbench_settings.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "issue_reporter.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "settings_tools.R"), encoding = "UTF-8")
source(file.path(app_root, "R", "settings_ui.R"), encoding = "UTF-8")
project_root <- dirname(app_root)
source(file.path(project_root, "shared", "platform.R"), encoding = "UTF-8")
source(file.path(project_root, "apps", "biomethod", "R", "service.R"), encoding = "UTF-8")
addResourcePath("platform-assets", file.path(project_root, "shared", "www"))
addResourcePath("biomethod-assets", file.path(project_root, "apps", "biomethod", "www"))
if (dir.exists(file.path(project_root, "portal"))) {
  addResourcePath("portal", file.path(project_root, "portal"))
}
preview_root <- file.path(app_root, "www", "catalog-previews")

upload_limit <- 1024^3
options(shiny.maxRequestSize = upload_limit) # 单文件上传上限 1 GiB；较大文件使用本地路径。

catalog <- tb_tool_catalog()
sc_extension_cards <- c("sc_annotate", tb_sc_advanced_tools, "survival")
heatmap_modes <- c("目标基因表达" = "custom_heatmap", "通路注释与差异表达" = "manual_heatmap")
heatmap_title <- "基因表达与通路注释热图"
menu_catalog <- rbind(data.frame(id = "bulk", title = "Bulk RNA-seq 自动化分析", category = "分析流程",
  description = "从样本质控到差异、通路、热图与组图。", kind = "workflow"),
  data.frame(id = "sc_workflow", title = "单细胞转录组", category = "分析流程",
    description = "从队列质控和细胞过滤到差异、通路、网络与免疫浸润。", kind = "workflow"),
  data.frame(id = "metabolomics", title = "代谢组学自动化分析", category = "分析流程",
    description = "依次确认化合物注释、差异代谢物、KEGG 富集与通路网络。", kind = "workflow"),
  catalog[catalog$id != "manual_heatmap", , drop = FALSE])
target_entry <- menu_catalog$id == "custom_heatmap"
menu_catalog$title[target_entry] <- heatmap_title
menu_catalog$description[target_entry] <- "按目标基因列表绘图，或依据差异表达结果按通路分块展示。"
defaults <- tb_default_settings(project_root)
`%or%` <- function(x, y) if (is.null(x) || !length(x)) y else x
tool_help <- list(
  bulk = "从原始计数开始，逐步完成差异和下游分析。",
  metabolomics = "依次确认化合物注释、差异代谢物、KEGG 富集与通路网络。",
  metab_annotate = "根据化合物标识、名称或质荷比匹配参考库，报告匹配覆盖率。",
  metab_diff = "比较两组代谢物丰度，结合 VIP、显著性和倍数变化筛选差异代谢物。",
  metab_kegg = "以已检测且有 KEGG 映射的化合物为背景，检验通路富集并计算通路影响值。",
  metab_pathway_map = "按 KEGG 反应连接化合物，用色块展示两组的平均相对丰度。",
  sc_qc = "按细胞与队列汇总单细胞质控指标。",
  sc_filter = "按质量阈值或 MAD 过滤低质量细胞，并可检测双细胞。",
  sc_umap = "全局聚类和逐级亚群分析，导出分组图与计数表。",
  sc_cellcomm = "通过配体和受体表达及置换检验估计细胞群间通讯。",
  sc_annotate = "检验各聚类的标志基因，并按标志字典给出细胞类型建议。",
  sc_lisi = "用等权近邻 LISI 和轮廓宽度比较批次混合与细胞类型分离。",
  sc_feature_corr = "先计算供体平均表达，再比较目标基因的 Spearman 相关性和 BH-FDR。",
  sc_tf_regulon = "根据有符号的 TF 靶基因权重估计活性，按细胞类型比较独立供体。",
  sc_metabolism = "评估单细胞代谢通路活性，按细胞类型比较独立供体。",
  sc_external_val = "在独立临床队列检验预先定义的基因签名或 Hub 基因，报告 ROC AUC 与 95% CI。",
  survival = "按目标基因表达分组，绘制 Kaplan–Meier 曲线并计算 Log-rank 与 Cox 统计量。",
  wgcna = "识别共表达模块并计算模块与样本性状的相关性。",
  sc_trajectory = "细胞轨迹与基因趋势",
  pca = "用高变基因比较样本整体相似程度。",
  pls = "用已知分组提取判别潜变量，查看样本得分和基因的重要性。",
  oplsda = "分离两组比较中的预测成分和正交成分，查看得分、S-Plot 和 VIP。",
  deg = "用 DESeq2 比较实验组与对照组的表达。",
  volcano = "用完整差异表展示变化方向、幅度与显著性。",
  heatmap = "展示差异或高变基因在样本中的表达模式。",
  custom_heatmap = "按指定基因 ID 或名称绘制表达热图。",
  manual_heatmap = "按目的通路分块展示基因表达。",
  go = "检验差异基因在哪些 GO 功能中富集。",
  kegg = "检验差异基因在哪些 KEGG 通路中富集。",
  gsea = "检验基因集在完整排序中的富集方向。",
  gsva = "计算各样本的通路评分，再比较组间差异。",
  network = "根据参考互作表绘制候选蛋白网络。",
  matrix_pca = "对数值矩阵做 PCA，比较样本差异。",
  matrix_heatmap = "用色块展示数值矩阵，可按行列聚类。",
  circos = "在圆形画布展示染色体、区域及连线。",
  immune = "用单样本 GSEA 计算免疫基因集评分。",
  figure_layout = "将多张科研图排成论文面板。",
  sankey = "用带宽表示类别之间的流量。",
  venn = "比较两个或三个集合的交集和独有成员。",
  kmeans = "用 K-means 将相近对象划分为指定组数。",
  beeswarm = "展示各组单个样本值和分布。",
  radar = "比较多个对象在各数值指标上的轮廓。"
)
input_meta <- list(
  counts = c("原始计数矩阵", "每行一个基因，每列一个样本，首列填 gene_id；可加 gene_name。数值应为测序得到的原始非负整数，不能用已取对数的表达量代替。", tb_table_extensions),
  groups = c("样本分组表格", "每行对应一个样本，填写样本名称和分组。可用 Sample、Group 两列，或 sample_id、condition 两列。可加 batch 列；sample_id 应与表达表的列名完全相同。", tb_table_extensions),
  targets = c("目标基因表", "GeneKey 列填写你希望查看的基因 ID 或名称，每行一个。可加 Use 列标记是否使用，填 FALSE 的行会跳过；输入前先核对表达表是否包含这些基因。", ".csv,.tsv,.txt"),
  annotation = c("上传富集通路注释（手工注释表）", "CSV 四列：编号、基因名、通路名、是否纳入注释。编号填写 DEG 的稳定 gene_id，留空时按基因名匹配；同一基因可填写多条通路。也兼容旧 Excel GeneAnnotation。", ".csv,.tsv,.xlsx"),
  volcano_targets = c("目的基因表（可选）", "单列基因名称或 ID，也可在参数区每行输入一个。", ".csv,.tsv,.txt,.xlsx"),
  pathway_names = c("上传富集通路注释（GO/KEGG 通路清单，可选）", "单列或单行通路正式名称 / ID，也可在参数区每行输入一个。", ".csv,.tsv,.txt,.xlsx"),
  gmt = c("上传富集通路注释（GMT 基因集）", "GMT 是基因集文件。每一行依次写通路 ID、通路名称和属于该通路的基因，用制表符隔开；基因 ID 的格式要与分析数据一致。", ".gmt"),
  embedding_before = c("校正前降维坐标（可选）", "每行一个细胞，首列是细胞 ID，其余为降维坐标。", tb_table_extensions),
  embedding_after = c("校正后降维坐标（可选）", "可单独提交当前坐标，也可与校正前坐标一起提交。上传坐标后无需表达矩阵。", tb_table_extensions),
  tf_network = c("TF–靶基因网络（可选）", "每行一个调控关系，填 tf、target，可加有符号的 weight。留空使用内置核心集合。", tb_table_extensions),
  lr_table = c("自定义配体–受体表（可选）", "每行一个配对，填写 ligand、receptor，可加 pathway。", tb_table_extensions),
  nodes = c("Node · 节点表", "节点表的每行表示一个基因或蛋白，需有唯一 ID。可额外提供显示名称、变化幅度或分组，这些信息会用于节点标签和颜色。", ".csv,.tsv,.txt"),
  edges = c("Edge · 连线表", "连线表每行表示一对互作。用 from、to 两列写两端节点 ID，也支持 source、target。score 可以填写参考库中的互作置信分数。", ".csv,.tsv,.txt"),
  matrix = c("数值矩阵", "第一列放基因或指标名称，其余各列放样本数值。请把通路和说明放在单独的注释表里。", tb_table_extensions),
  deg = c("已有差异结果（可选）", "上传已经计算完成的差异表达结果，保留所有受检基因。需要基因 ID、变化幅度和显著性等列；可以直接使用工作站输出的 deg_all.csv。", tb_table_extensions),
  chromosomes = c("染色体长度", "CSV / TSV，含表头 chr,length；长度单位 bp。", ".tsv,.txt,.csv"),
  features = c("区域特征（可选）", "CSV / TSV，含表头 chr,start,end,label；0 起点、半开区间。", ".tsv,.txt,.csv"),
  links = c("区间连线（可选）", "CSV / TSV，含表头 chr1,start1,end1,chr2,start2,end2。", ".tsv,.txt,.csv")
)
comparison_fields <- c("comparison_deg" = "deg", "comparison_matrix" = "matrix", "comparison_groups" = "groups")
for (key in names(comparison_fields)) {
  input_meta[[key]] <- input_meta[[comparison_fields[[key]]]]
}
input_meta$comparison_deg[1L] <- "完整差异结果表 · deg_all.csv"
input_meta$comparison_matrix[1L] <- "处理后表达矩阵 · vst.csv"
input_meta$comparison_groups[1L] <- "样本分组表格 · sample_mapping.csv"
sc_matrix_tools <- c(tb_sc_tools, "sc_workflow", "sc_annotate", tb_sc_advanced_tools)
input_extensions <- function(key, tool) {
  if (key == "matrix" && tool %in% sc_matrix_tools) return(paste0(tb_table_extensions, ",.rds"))
  if (key == "targets" && tool == "sc_annotate") return(".csv,.tsv,.json")
  input_meta[[key]][3L]
}

panel_keys <- tb_panel_fields(12)
input_meta[panel_keys] <- lapply(seq_along(panel_keys), function(i) c(paste("图片", i),
  "单帧 PNG、JPEG 或 TIFF，最多 1 亿像素。", ".png,.jpg,.jpeg,.tif,.tiff"))

# Explanation is attached to its local control after Shiny renders dynamic inputs.
help_note <- function(text) tags$span(class = "context-note", `data-note` = text, hidden = "hidden")


tb_palette_ui <- function(style) {
  presets <- tb_palettes()
  div(class = "palette-tool", `data-default-colors` = paste(c(style$low, style$mid, style$high), collapse = ";"),
    tags$details(class = "palette-list", tags$summary("科研配色预设"),
      lapply(names(presets), function(name) {
        p <- presets[[name]]
        colors <- p$colors %or% c(p$low, p$mid, p$high)
        tags$button(type = "button", class = "palette-option", `data-colors` = paste(colors, collapse = ";"),
          span(name), span(class = "palette-ramp", style = paste0("background:linear-gradient(90deg,", paste(colors, collapse = ","), ")")))
      })),
    uiOutput("saved_palettes"),
    div(class = "palette-ramp palette-current", `aria-label` = "当前配色色尺"),
    tags$label("自定义色尺", tags$select(class = "palette-mode",
      tags$option(value = "1", "单色"), tags$option(value = "2", "双色"),
      tags$option(value = "3", selected = "selected", "三色"),
      tags$option(value = "4", "多色（4 色起，可输入 4–8 色）"))),
    div(class = "palette-pickers"),
    textInput("style_gradient", "HEX / RGB 颜色（分号分隔）", value = style$gradient %or% "",
      placeholder = "#245F67; rgb(239,235,217); #A95A46"),
    div(class = "group-refresh", textInput("palette_name", "预设名称", value = ""),
      actionButton("save_palette", "保存当前配色", class = "small-button")))
}
section_title <- function(title, hint = NULL) {
  div(class = "section-heading", h3(title, `data-help` = hint, tabindex = if (!is.null(hint)) "0"))
}
file_control <- function(name, value = NULL, meta = input_meta[[name]], uploaded = NULL, example_id, example_checked = FALSE) {
  div(class = "file-control", `data-help` = meta[2], textInput(paste0("path_", name), meta[1],
      value = value %or% defaults$inputs[[name]] %or% "", placeholder = "本机路径 / 上传文件"),
      div(class = if (!is.null(example_id)) "upload-with-example", div(class = "upload-zone", `data-key` = name, `data-limit` = format(upload_limit, scientific = FALSE),
        tags$button(type = "button", class = "upload-drop",
          span("拖拽或点击上传多个文件"),
          tags$small(paste0(gsub(",", " / ", toupper(meta[3])), " · 单文件最大 1 GiB", if (startsWith(name, "panel_")) " · 1 亿像素"))),
        div(class = "upload-file-row", hidden = if (!nzchar(value %or% "")) "hidden",
          span(class = "upload-filename", if (identical(uploaded$path, value)) uploaded$name else basename(value %or% "")),
          tags$button(type = "button", class = "upload-remove small-button", "移除")),
        div(class = "upload-library", role = "group", `aria-label` = "已上传文件"),
        tags$button(type = "button", class = "upload-local small-button", "填写本机路径"),
        div(class = "upload-native", fileInput(paste0("upload_", name), NULL, accept = meta[3], multiple = TRUE)),
        div(class = "upload-feedback", `aria-live` = "polite")),
        if (!is.null(example_id)) checkboxInput(example_id, "示例数据", value = example_checked)))
}
num <- function(name, label, default, min = 0, max = NA, step = 1) {
  tb_control_help(name, numericInput(name, label, value = defaults$params[[name]] %or% default,
               min = min, max = max, step = step))
}
check <- function(name, label, default = FALSE) {
  tb_control_help(name, checkboxInput(name, label, defaults$params[[name]] %or% default))
}

workbench_asset_href <- function(name) platform_asset_href(name, file.path(app_root, "www", name))

workbench_ui <- function(project = "workstation") {
  cfg <- tb_read_settings(app_root)
  attributes <- list(theme = cfg$theme, motion = cfg$motion, density = cfg$density,
    tooltip = cfg$tooltip, collapseAdvanced = tolower(as.character(cfg$collapse_advanced)))
  fluidPage(
  lang = "zh-CN",
  tags$head(platform_assets(project_root), tags$title("biometa"), tags$script(src = workbench_asset_href("uploads.js"), defer = "defer"), tags$script(src = workbench_asset_href("settings-actions.js"), defer = "defer"),
    tags$script(HTML(paste0("window.BiometaLanguage=", jsonlite::toJSON(cfg$language, auto_unbox = TRUE), ";"))),
    tags$script(src = workbench_asset_href("i18n.js"), defer = "defer"), tags$link(rel = "stylesheet", href = workbench_asset_href("i18n.css")),
    tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
    tags$link(rel = "stylesheet", href = workbench_asset_href("toolbox.css")),
    tags$link(rel = "stylesheet", href = workbench_asset_href("studio.css")),
    tags$link(rel = "stylesheet", href = workbench_asset_href("themes.css")),
    tags$link(rel = "stylesheet", href = workbench_asset_href("mindmap.css")),
    tags$script(HTML(paste0("Object.assign(document.documentElement.dataset,",
      jsonlite::toJSON(attributes, auto_unbox = TRUE), ");"))),
    tags$script(src = workbench_asset_href("workbench-ui.js"), defer = "defer"),
    tags$script(src = workbench_asset_href("toolbox.js"), defer = "defer"),
    tags$script(src = workbench_asset_href("mindmap.js"), defer = "defer")),
  div(id = "workstation-host", class = "app-shell platform-view", hidden = if (project == "biomethod") "hidden",
    tags$aside(class = "sidebar",
      platform_switcher(project_root, "workstation"),
      actionButton("show_home", "目录", class = "home-button"),

      uiOutput("tool_navigation")),
    tags$main(class = "main-shell",
      div(class = "topbar", div(textOutput("breadcrumb_tool", inline = TRUE)),
        div(class = "topbar-right", span(class = "local-badge", `data-help` = "工作站只允许本机浏览器连接。分析和绘图由本机 R 执行；公共注释库首次使用时可能需要联网下载，输入数据和结果仍保存在本机。", tabindex = "0", "本机"),
            actionButton("refresh_history", "任务记录", class = "quiet-button"),
            actionButton("show_environment", "设置", class = "quiet-button"))),
      uiOutput("workspace"))),
  biomethod_shell(project_root, active = project == "biomethod")
  )
}

guide_heading <- function(title, key) {
  mapping <- jsonlite::read_json(file.path(project_root, "shared", "feature-map.json"))
  known <- key %in% names(mapping)
  h1(title, tags$a(class = "help-mark analysis-guide",
    href = if (known) paste0("/biomethod/articles/", mapping[[key]]) else paste0("?guide=", key),
    target = if (!known) "_blank", rel = "noopener", `data-help` = "功能与展示",
    `aria-label` = "功能与展示", "?"))
}

ui <- function(request) {
  if (identical(request$PATH_INFO %or% "", "/api/health")) {
    cors_headers <- list(
      "Access-Control-Allow-Origin" = "*",
      "Access-Control-Allow-Methods" = "GET, OPTIONS",
      "Cache-Control" = "no-store",
      "X-Content-Type-Options" = "nosniff"
    )
    if (identical(request$REQUEST_METHOD, "OPTIONS")) {
      return(shiny::httpResponse(204L, "text/plain", "", headers = cors_headers))
    }
    ver <- tryCatch(jsonlite::read_json(file.path(project_root, "shared", "platform.json"))$version, error = function(e) "0.2.1")
    payload <- jsonlite::toJSON(list(app = "biometa", status = "ok", version = ver), auto_unbox = TRUE)
    return(shiny::httpResponse(200L, "application/json; charset=UTF-8", payload, headers = cors_headers))
  }
  if (startsWith(request$PATH_INFO %or% "", "/api/knowledge/")) return(bm_http(request, project_root))
  path <- request$PATH_INFO %or% "/"
  if (path %in% c("/portal", "/portal/") && dir.exists(file.path(project_root, "portal"))) {
    return(shiny::httpResponse(302L, "text/plain", "", headers = list(Location = "/portal/index.html")))
  }
  if (!path %in% c("/", "/workstation", "/workstation/", "/biomethod", "/biomethod/") &&
      !startsWith(path, "/biomethod/")) return(NULL)
  key <- parseQueryString(request$QUERY_STRING %or% "")$guide
  if (is.null(key) || !key %in% c(catalog$id, "bulk")) return(platform_document(workbench_ui(if (startsWith(path, "/biomethod")) "biomethod" else "workstation")))
  content <- readLines(file.path(app_root, "docs", "analysis-guides.md"), encoding = "UTF-8", warn = FALSE)
  markers <- grep("^<!-- tool: ", content)
  at <- match(paste0("<!-- tool: ", key, " -->"), content[markers])
  if (is.na(at)) return(platform_document(workbench_ui(if (startsWith(path, "/biomethod")) "biomethod" else "workstation")))
  end <- c(markers[-1L], length(content) + 1L)[at] - 1L
  body <- content[seq.int(markers[at] + 1L, end)]
  fluidPage(lang = "zh-CN", tags$head(tags$title("功能与展示 · biometa"), tags$link(rel = "stylesheet", href = workbench_asset_href("toolbox.css")),
      tags$link(rel = "stylesheet", href = workbench_asset_href("studio.css")), tags$link(rel = "stylesheet", href = workbench_asset_href("themes.css")),
      tags$script(HTML(paste0("document.documentElement.dataset.theme=",
        jsonlite::toJSON(tb_read_settings(app_root)$theme, auto_unbox = TRUE), ";")))),
    tags$main(class = "workspace guide-page",
      tags$a(href = "./", "返回工作站"),
      HTML(markdown::mark(text = paste(body, collapse = "\n"), format = "html", template = FALSE))))
}

# The tray owns this per-launch request path; no network endpoint is exposed.
.bw_exit_savers <- new.env(parent = emptyenv())
bw_exit_request <- Sys.getenv("BIOMETA_EXIT_REQUEST")
if (nzchar(bw_exit_request)) {
  poll_exit_request <- function() {
    if (file.exists(bw_exit_request)) {
      shutdown <- identical(trimws(readLines(bw_exit_request, warn = FALSE)[1L]), "shutdown")
      errors <- character()
      for (callback in Filter(is.function, as.list(.bw_exit_savers))) {
        tryCatch(isolate(callback()), error = function(e) errors <<- c(errors, conditionMessage(e)))
      }
      if (shutdown && !length(errors)) for (job in as.list(.tb_jobs)) {
        if (job$process$is_alive()) tryCatch(tb_stop_job(job), error = function(e) errors <<- c(errors, conditionMessage(e)))
      }
      writeLines(if (length(errors)) paste("ERROR", paste(errors, collapse = " | ")) else "OK",
        paste0(bw_exit_request, ".ack"), useBytes = TRUE)
      unlink(bw_exit_request)
      if (shutdown && !length(errors)) {
        later::later(function() shiny::stopApp(), 0.2)
        return(invisible(NULL))
      }
    }
    later::later(poll_exit_request, 0.25)
  }
  later::later(poll_exit_request, 0.25)
}
server <- function(input, output, session) {
  saved_project <- tb_read_settings(app_root)
  defaults <- tb_default_settings(project_root, saved_project)
  selected <- reactiveVal("home")
  bulk <- reactiveVal(NULL)
  bulk_active <- reactiveVal(FALSE)
  bulk_step <- function() {
    flow <- bulk()
    if (bulk_active() && !is.null(flow)) tb_flow_nodes(flow)[[flow$step]]$tool else NULL
  }
  bulk_key <- function() { flow <- bulk(); if (bulk_active() && !is.null(flow)) tb_flow_nodes(flow)[[flow$step]]$id else NULL }
  in_bulk_step <- function() identical(selected(), bulk_step())
  job <- reactiveVal(NULL)
  result <- reactiveVal(NULL)
  last_spec <- reactiveVal(NULL)
  history_tick <- reactiveVal(0L)
  view_id <- reactiveVal(NULL)
  visible_job <- reactive({
    current <- job()
    if (!is.null(current) && identical(current$id, view_id()) && identical(current$tool, selected())) current
  })
  visible_result <- reactive(if (!is.null(visible_job())) result())
  sync_pins <- function() {
    flow <- bulk()
    .tb_task_views[[session$token]] <- unique(c(view_id(), basename(as.character(unlist(flow$approved %or% list()))),
      vapply(as.list(bulk_jobs), function(run) run$id, character(1))))
  }
  observe(sync_pins())
  refresh_defaults <- function(keys) {
    saved_project <<- tb_read_settings(app_root)
    defaults <<- tb_default_settings(project_root, saved_project)
  }
  settings_actions <- tb_settings_server(input, output, session, app_root, function() history_tick(history_tick() + 1L),
    function() project_settings_ui(), preferences_changed = refresh_defaults,
    open_issue_report = function() open_issue_report())
  group_choices <- reactiveVal(unique(c(defaults$params$control, defaults$params$treatment)))
  group_columns <- reactiveVal(character())
  group_column_choices <- function(value = "auto") {
    columns <- isolate(group_columns())
    if (!length(columns)) columns <- c("condition", "group", "cohort", "cluster")
    c("自动选择" = "auto", unique(c(columns, setdiff(value, c("", "auto")))))
  }
  group_column_ui <- function(initial) selectInput("sc_deg_group_by", "比较分组列",
    group_column_choices(initial$sc_deg_group_by), selected = initial$sc_deg_group_by)
  group_pair <- function(choices, control, treatment) {
    if (!length(choices)) return(c(control = "", treatment = ""))
    control <- if (length(control) && control %in% choices) control else choices[1L]
    rest <- setdiff(choices, control)
    treatment <- if (length(treatment) && treatment %in% rest) treatment else if (length(rest)) rest[1L] else ""
    c(control = control, treatment = treatment)
  }
  groups_message <- reactiveVal("")
  metab_group_source <- reactiveVal(NULL)
  upload_paths <- reactiveValues()
  upload_library <- reactiveVal(list())
  comparison_selected <- reactiveVal(NULL)
  comparison_edits <- reactiveVal(list())
  path_cache <- reactiveValues()
  style_cache <- reactiveValues()
  rendered_style <- NULL
  resource_paths <- character()
  example_selection <- reactiveVal(saved_project$example_dataset %or% "synthetic")
  folder <- if (dir.exists(saved_project$project_folder)) saved_project$project_folder else dirname(app_root)
  project_folder <- reactiveVal(folder)
  project_auto <- reactiveVal(isTRUE(saved_project$project_auto))
  detected <- if (isTRUE(saved_project$project_auto)) tb_project_inputs(folder) else character()
  auto_paths <- reactiveVal(detected)
  for (name in names(detected)) path_cache[[name]] <- unname(detected[name])
  output$project_name <- renderText(basename(project_folder()))
  palette_file <- file.path(app_root, "results", "toolbox", "palette_presets.json")
  read_palettes <- function() {
    if (!file.exists(palette_file)) return(list())
    tryCatch(jsonlite::read_json(palette_file, simplifyVector = FALSE), error = function(e) list())
  }
  saved_palettes <- reactiveVal(read_palettes())
  output$saved_palettes <- renderUI({
    presets <- saved_palettes()
    if (!length(presets)) return(NULL)
    tags$details(class = "palette-list", tags$summary("我的配色"),
      lapply(names(presets), function(name) {
        colors <- unlist(presets[[name]], use.names = FALSE)
        tags$button(type = "button", class = "palette-option", `data-colors` = paste(colors, collapse = ";"),
          span(name), span(class = "palette-ramp", style = if (length(colors) == 1L) paste0("background:", colors)
            else paste0("background:linear-gradient(90deg,", paste(colors, collapse = ","), ")")))
      }))
  })
  observeEvent(input$save_palette, {
    tryCatch({
      name <- trimws(input$palette_name %or% "")
      if (!nzchar(name) || nchar(name) > 40) stop("请填写 1–40 个字符作为预设名称。")
      colors <- tb_gradient_colors(list(gradient = input$style_gradient),
        unlist(defaults$style[c("low", "mid", "high")], use.names = FALSE))
      presets <- read_palettes()
      presets[[name]] <- unname(colors)
      dir.create(dirname(palette_file), recursive = TRUE, showWarnings = FALSE)
      jsonlite::write_json(presets, palette_file, auto_unbox = FALSE, pretty = TRUE)
      saved_palettes(presets)
      showNotification("已保存科研配色。", type = "message")
    }, error = function(e) showNotification(conditionMessage(e), type = "error"))
  })
  project_settings_ui <- function() tagList(
    div(class = "settings-folder-row", tags$output(id = "project-folder-display", `aria-live` = "polite", project_folder()),
      actionButton("project_browse", "浏览选择工作文件夹", class = "secondary-button")),
    div(class = "control-help", `data-help` = "匹配工作文件夹中名称明确且唯一的 Count、分组和注释文件。",
      checkboxInput("project_scan", "自动选取原始数据", project_auto())),
    div(class = "control-help", `data-help` = "新工具与流程的初始物种。示例数据使用各自的物种。",
      selectInput("settings_species", "默认物种", tb_species_choices, selected = defaults$params$species)),
    actionButton("save_project", "应用工作空间", class = "primary-button"))
  project_pending <- reactiveVal(NULL)
  observeEvent(input$project_browse, tryCatch({
    path <- tb_pick_local(app_root, "folder")
    if (nzchar(path)) {
      project_pending(path)
      session$sendCustomMessage("local-folder-selected", path)
    }
  }, error = function(e) showNotification(conditionMessage(e), type = "error")))
  observeEvent(input$save_project, {
    path <- project_pending() %or% project_folder()
    if (!dir.exists(path)) {
      showNotification("工作文件夹不存在。", type = "error")
      return()
    }
    path <- normalizePath(path, winslash = "/")
    settings <- tb_read_settings(app_root)
    settings$project_folder <- path
    settings$project_auto <- isTRUE(input$project_scan)
    if (isTRUE(input$settings_species %in% unname(tb_species_choices))) settings$species <- input$settings_species
    saved <- tryCatch({ tb_save_settings(app_root, settings); TRUE }, error = function(e) {
      showNotification(conditionMessage(e), type = "error")
      FALSE
    })
    if (!saved) return()
    refresh_defaults("species")
    old <- auto_paths()
    found <- if (isTRUE(input$project_scan)) tb_project_inputs(path) else character()
    for (name in union(names(old), names(found))) {
      current <- path_cache[[name]] %or% ""
      if (!nzchar(current) || identical(current, unname(old[name]))) {
        value <- if (name %in% names(found)) unname(found[name]) else ""
        path_cache[[name]] <- value
        updateTextInput(session, paste0("path_", name), value = value)
      }
    }
    project_folder(path)
    project_auto(isTRUE(input$project_scan))
    auto_paths(found)
    showNotification(paste0("工作文件夹：", basename(path), " · 唯一匹配文件 ", length(found), " 项"))
  })
  for (name in names(input_meta)) local({
    key <- name
    observeEvent(input[[paste0("path_", key)]], {
      value <- input[[paste0("path_", key)]]
      changed <- !identical(path_cache[[key]], value)
      path_cache[[key]] <- value
      if (changed && key %in% c("groups", "matrix", "counts") && file.exists(read_input("groups"))) refresh_groups()
    }, ignoreNULL = TRUE)
  })

  choose_tool <- function(id) {
    previous <- isolate(selected())
    if (identical(rendered_style$tool, previous) && !rendered_style$workflow) {
      saved <- list()
      for (field in names(rendered_style$defaults)) {
        value <- isolate(input[[paste0("style_", field)]])
        if (!is.null(value) && !isTRUE(all.equal(value, rendered_style$defaults[[field]], check.attributes = FALSE)))
          saved[[field]] <- value
      }
      style_cache[[previous]] <- saved
    }
    if (!identical(previous, id)) rendered_style <<- NULL
    if (!identical(previous, id)) view_id(NULL)
    if (!identical(id, "sc_workflow")) {
      sc_mindmap_active(FALSE)
      sc_mindmap_draft(NULL)
      sc_order(NULL)
      sc_graph(NULL)
      sc_png(NULL)
    }
    selected(id)
  }
  observeEvent(input$show_home, { if (bulk_active() || selected() %in% c("bulk", "sc_workflow", "metabolomics")) save_current_flow(automatic = TRUE); bulk(NULL); bulk_active(FALSE); sc_mindmap_active(FALSE); sc_mindmap_draft(NULL); choose_tool("home") })
  observeEvent(input$platform_home, { if (bulk_active() || selected() %in% c("bulk", "sc_workflow", "metabolomics")) save_current_flow(automatic = TRUE); bulk(NULL); bulk_active(FALSE); sc_mindmap_active(FALSE); sc_mindmap_draft(NULL); choose_tool("home") })
  observe({
    session$sendCustomMessage("platform-feature", list(feature = selected(), runId = view_id()))
  })
  observeEvent(input$tool_id, {
    workflow_ids <- menu_catalog$id[menu_catalog$kind == "workflow"]
    if (input$tool_id %in% workflow_ids) {
      open_workflow(input$tool_id)
    } else if (input$tool_id %in% catalog$id) {
      if (bulk_active()) save_current_flow()
      bulk(NULL)
      bulk_active(FALSE)
      choose_tool(input$tool_id)
    }
  })

  for (name in names(input_meta)) local({
    key <- name
    observeEvent(input[[paste0("upload_", key)]], {
      uploaded <- input[[paste0("upload_", key)]]
      req(uploaded)
      extensions <- vapply(uploaded$name, function(name) paste0(".", tolower(tb_file_extension(name))), character(1))
      if (any(uploaded$size > upload_limit) ||
          any(!extensions %in% strsplit(input_extensions(key, selected()), ",", fixed = TRUE)[[1L]])) {
        session$sendCustomMessage("upload-state", list(key = key, error = "[BW-I06] 文件类型或大小超出上传限制。"))
        return()
      }
      directory <- file.path(app_root, "results", "toolbox", "workflow", "uploads", session$token)
      dir.create(directory, recursive = TRUE, showWarnings = FALSE)
      entries <- lapply(seq_len(nrow(uploaded)), function(i) {
        folder <- tempfile("file-", tmpdir = directory)
        dir.create(folder)
        destination <- file.path(folder, basename(uploaded$name[i]))
        if (!file.copy(uploaded$datapath[i], destination)) stop("无法保存上传文件。")
        list(path = destination, name = basename(uploaded$name[i]))
      })
      upload_library(c(upload_library(), entries))
      bind_upload(key, entries[[1L]])
    }, ignoreNULL = TRUE)
    observeEvent(input[[paste0("remove_upload_", key)]], {
      bind_upload(key, list(path = "", name = ""))
    }, ignoreNULL = TRUE)
  })
  bind_upload <- function(key, entry) {
    upload_paths[[key]] <- entry
    path_cache[[key]] <- entry$path
    if (startsWith(key, "panel_")) updateCheckboxInput(session, "panel_auto_favorites", value = FALSE)
    updateCheckboxInput(session, example_key(), value = FALSE)
    updateTextInput(session, paste0("path_", key), value = entry$path)
    session$sendCustomMessage("upload-state", list(key = key, name = entry$name))
    if (key %in% c("groups", "matrix", "counts") && file.exists(read_input("groups"))) refresh_groups()
  }
  available_uploads <- function() {
    entries <- upload_library()
    if (bulk_active() && !is.null(bulk())) {
      flow <- bulk()
      paths <- unique(c(unlist(flow$inputs, use.names = FALSE),
        unlist(lapply(flow$approved, function(dir) list.files(file.path(dir, "outputs"),
          recursive = TRUE, full.names = TRUE)), use.names = FALSE)))
      paths <- paths[nzchar(paths) & file.exists(paths)]
      for (path in paths) {
        if (any(vapply(entries, function(x) identical(x$path, path), logical(1)))) next
        owners <- names(flow$approved)[vapply(flow$approved, function(dir) startsWith(path, paste0(dir, "/")), logical(1))]
        suffix <- if (length(owners)) " (上游步骤生成)" else ""
        if (length(owners) && sum(basename(paths) == basename(path)) > 1L) {
          relative <- substring(path, nchar(flow$approved[[owners[1L]]]) + 2L)
          comparison <- regmatches(relative, regexpr("comparison-[0-9]+", relative))
          suffix <- paste0(" (上游步骤生成 · ", owners[1L], if (length(comparison)) paste("·", comparison), ")")
        }
        entries <- c(entries, list(list(path = path, name = paste0(basename(path), suffix))))
      }
    }
    entries
  }
  observeEvent(list(upload_library(), bulk(), bulk_active(), input$upload_library_ready), {
    entries <- available_uploads()
    session$sendCustomMessage("upload-library", lapply(seq_along(entries), function(i)
      list(id = i, name = entries[[i]]$name, removable = i <= length(upload_library()),
        extension = paste0(".", tolower(tb_file_extension(entries[[i]]$path))))))
  }, ignoreNULL = FALSE)
  observeEvent(input$upload_library_remove, {
    i <- as.integer(input$upload_library_remove)
    entries <- upload_library()
    req(length(i) == 1L, !is.na(i), i %in% seq_along(entries))
    path <- entries[[i]]$path
    for (field in names(input_meta)) if (identical(path_cache[[field]], path)) bind_upload(field, list(path = "", name = ""))
    upload_library(entries[-i])
  })
  observeEvent(input$upload_pick, {
    key <- input$upload_pick$key
    entries <- available_uploads()
    i <- suppressWarnings(as.integer(input$upload_pick$id))
    req(key %in% active_fields(), length(i) == 1L, !is.na(i), i >= 1L, i <= length(entries))
    entry <- entries[[i]]
    req(file.exists(entry$path), paste0(".", tolower(tb_file_extension(entry$path))) %in%
      strsplit(input_extensions(key, selected()), ",", fixed = TRUE)[[1L]])
    bind_upload(key, entry)
  })

  example_key <- function() paste("example", selected(), sep = "_")
  example_checked <- function(name = NULL) isTRUE(input[[example_key()]])
  output$example_catalog <- renderUI({
    folders <- tb_geo_catalog(app_root)
    selectInput("example_choice", "默认示例数据集",
      c("通用合成示例" = "synthetic", stats::setNames(names(folders), gsub("_", " ", names(folders), fixed = TRUE))),
      selected = isolate(example_selection()))
  })
  output$download_example_data <- downloadHandler(
    filename = function() paste0(example_selection(), "_data.zip"),
    content = function(file) tb_zip_example(app_root, example_selection(), file))
  output$download_pathway_template <- downloadHandler(
    filename = function() "target_pathways_example.csv",
    content = function(file) {
      source <- if (example_checked() && example_dataset() == "synthetic") "custom" else input$pathway_source %or% selected()
      organism <- if (identical(input$species, "human")) "hsa" else "mmu"
      values <- switch(source, go = c("GO:0006955", "immune response"),
        kegg = paste0(organism, c("04620", "04630")), reactome = "Immune System", c("DEMO_1", "Synthetic set 2"))
      utils::write.csv(data.frame(pathway_name = values), file, row.names = FALSE, fileEncoding = "UTF-8")
    })
  output$download_annotation_template <- downloadHandler(
    filename = function() "pathway_annotation_template.csv",
    content = function(file) utils::write.csv(tb_annotation_template(), file, row.names = FALSE, fileEncoding = "UTF-8"))
  output$example_details <- renderUI({
    folder <- tb_geo_catalog(app_root)[example_selection()]
    file <- if (!length(folder) || is.na(folder)) file.path(app_root, "examples", "README.md")
      else file.path(folder, "README.md")
    div(class = "example-document", tb_example_document(file))
  })
  observeEvent(input$example_choice, {
    choice <- input$example_choice
    if (!choice %in% c("synthetic", names(tb_geo_catalog(app_root)))) return()
    if (identical(choice, isolate(example_selection()))) return()
    tryCatch({
      tb_save_settings(app_root, utils::modifyList(tb_read_settings(app_root), list(example_dataset = choice)))
      example_selection(choice)
      showNotification("默认示例已保存；分析页勾选示例数据后使用。", type = "message")
    }, error = function(e) showNotification(conditionMessage(e), type = "error"))
  }, ignoreInit = TRUE)
  output$active_example <- renderText({
    if (!example_checked()) return("")
    dataset <- example_dataset()
    if (dataset == "synthetic") "当前：通用合成示例" else paste("当前：", gsub("_", " ", dataset, fixed = TRUE))
  })
  example_switch <- function() div(
    `data-help` = "勾选后，本页所需输入全部使用菜单中选定的系统示例，不会混入你上传的文件。取消勾选后可使用自己的文件；特殊图型自动使用格式匹配的合成示例。",
    checkboxInput(example_key(), "示例数据", isolate(example_checked())),
    textOutput("active_example", inline = TRUE))
  active_fields <- function() {
    id <- selected()
    if (id == "sc_workflow") return(c("matrix", "groups"))
    if (id == "metabolomics") return(c("matrix", "groups", "pathway_names"))
    if (id == "bulk") return(c("counts", "groups", "gmt", "edges"))
    if (in_bulk_step() && id != "figure_layout") {
      spec <- tb_bulk_spec(bulk(), id, defaults)
      if (id == "network") spec$params$network_mode <- input$network_mode %or% spec$params$network_mode
      for (key in c("heatmap_kind", "annotation_mode", "annotation_source", "heatmap_input_mode", "heatmap_filtered_deg", "matrix_use_groups"))
        spec$params[[key]] <- input[[key]] %or% spec$params[[key]]
      if (id == "immune") spec$params$immune_source <- "custom"
      fields <- tb_active_inputs(spec)
      if (!is.null(spec$upstream_deg)) fields <- unique(c(setdiff(fields, c("counts", "matrix", "deg")), "groups", comparison_slots(spec)))
      return(fields)
    }
    if (id == "figure_layout") {
      count <- input$panel_count %or% defaults$params$panel_count
      if (!is.finite(count) || count != floor(count) || count < 1 || count > 12) return(character())
      return(tb_panel_fields(count))
    }
    if (id == "home") return(character())
    params <- defaults$params
    params$downstream_input <- id %in% c(tb_processed_tools, "volcano")
    params$network_mode <- input$network_mode %or% params$network_mode
    params$matrix_use_groups <- isTRUE(input$matrix_use_groups)
    for (key in c("heatmap_kind", "annotation_mode", "annotation_source", "heatmap_input_mode", "heatmap_filtered_deg", "matrix_use_groups")) params[[key]] <- input[[key]] %or% params[[key]]
    # Keep optional GMT upload mounted when switching reference sources.
    if (id == "immune") params$immune_source <- "custom"
    group_mode <- input$group_mode %or% params$group_mode
    params$heatmap_mode <- switch(group_mode, joint = "variable", pair = input$heatmap_mode %or% params$heatmap_mode, "deg")
    tb_active_inputs(list(tool = id, params = params, inputs = list(matrix = "", deg = "")))
  }
  example_dataset <- function() {
    id <- selected()
    if (id %in% c(tb_general_tools, "circos", "manual_heatmap") ||
      (id == "network" && identical(input$network_mode %or% "files", "files"))) return("synthetic")
    example_selection()
  }
  example_preset <- function() tb_geo_preset(app_root, example_dataset())
  example_path <- function(name) tb_example_path(app_root, selected(), name,
    list(dataset = example_dataset(), network_mode = if (selected() == "bulk") "deg" else input$network_mode))
  read_input <- function(name) {
    if (!in_bulk_step() && example_checked(name) && !name %in% c("volcano_targets", "pathway_names")) {
      return(example_path(name))
    }
    path <- path_cache[[name]] %or% input[[paste0("path_", name)]] %or% defaults$inputs[[name]] %or% ""
    uploaded <- upload_paths[[name]]$path
    if (!file.exists(path) && !is.null(uploaded) && identical(path_cache[[name]], uploaded)) path <- uploaded
    trimws(path)
  }
  group_data <- function(paths, field = "auto", sc = FALSE) {
    path <- paths$groups %or% ""
    if (!file.exists(path)) stop("分组表不存在。")
    meta <- tb_read_preview(path, n = -1L, colClasses = "character")
    matrix_path <- paths$counts %or% ""
    if (!nzchar(matrix_path)) matrix_path <- paths$matrix %or% ""
    ids <- tb_matrix_sample_ids(matrix_path)
    schema <- tb_infer_group_schema(meta, ids, field)
    values <- if (is.na(schema$group)) character() else if (sc) meta[[schema$group]] else
      tb_read_groups(path, ids, field)$condition
    choices <- unique(trimws(as.character(values)))
    list(choices = choices[!is.na(choices) & nzchar(choices)], schema = schema, n = nrow(meta))
  }
  refresh_groups <- function() {
    tryCatch({
      paths <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults)$inputs else list()
      for (key in intersect(c("groups", "counts", "matrix"), active_fields())) paths[[key]] <- read_input(key)
      path <- paths$groups %or% ""
      sc <- selected() %in% c("sc_workflow", tb_sc_advanced_tools) ||
        (in_bulk_step() && identical(bulk()$kind, "sc_workflow"))
      field <- isolate(input$sc_deg_group_by) %or% "auto"
      info <- tryCatch(group_data(paths, field, sc), error = function(e) group_data(paths, "auto", sc))
      choices <- info$choices
      previous_columns <- group_columns()
      previous_choices <- group_choices()
      group_columns(info$schema$candidates)
      if (!field %in% c("auto", info$schema$candidates)) field <- "auto"
      if (!identical(previous_columns, info$schema$candidates) || !identical(field, input$sc_deg_group_by))
        updateSelectInput(session, "sc_deg_group_by", choices = group_column_choices(field), selected = field)
      group_choices(choices)
      if (selected() == "metabolomics") metab_group_source(normalizePath(path, winslash = "/"))
      subset <- intersect(isolate(input$group_subset) %or% character(), choices)
      updateSelectizeInput(session, "group_subset", choices = choices, selected = subset)
      preset <- if (example_checked()) example_preset()
      contrast <- group_pair(choices, preset$control %or% isolate(input$control) %or% defaults$params$control,
        preset$treatment %or% isolate(input$treatment) %or% defaults$params$treatment)
      if (!identical(previous_choices, choices) || !isTRUE(input$control %in% choices) ||
          (length(choices) > 1L && (!isTRUE(input$treatment %in% choices) || identical(input$control, input$treatment)))) {
        updateSelectInput(session, "control", choices = choices, selected = contrast[["control"]])
        updateSelectInput(session, "treatment", choices = choices, selected = contrast[["treatment"]])
      }
      groups_message(paste(info$n, "个样本 ·", length(choices), "个组：", paste(choices, collapse = " / "),
        if (!is.na(info$schema$group)) paste0("（", info$schema$group, "）") else ""))
    }, error = function(e) {
      if (selected() == "metabolomics") metab_group_source(NULL)
      groups_message(conditionMessage(e))
      showNotification(conditionMessage(e), type = "warning")
    })
  }
  observeEvent(input$refresh_groups, refresh_groups())
  observeEvent(input$sc_deg_group_by, {
    if (selected() %in% c("bulk", "sc_workflow", "metabolomics", "deg", "pca", "volcano", "heatmap",
        "custom_heatmap", "manual_heatmap", tb_pathway_tools, "network", tb_sc_advanced_tools, tb_metabolomics_steps) &&
        file.exists(read_input("groups"))) refresh_groups()
  }, ignoreInit = TRUE)

  search_query <- reactiveVal("")
  observeEvent(input$tool_search, {
    search_query(input$tool_search %or% "")
  }, ignoreNULL = TRUE)
  filtered_catalog <- reactive({
    search <- tolower(trimws(search_query()))
    if (!nzchar(search)) return(menu_catalog)
    menu_catalog[grepl(search, tolower(paste(menu_catalog$title, menu_catalog$id,
      menu_catalog$category, menu_catalog$description)), fixed = TRUE), , drop = FALSE]
  })
  output$tool_navigation <- renderUI({
    tools <- filtered_catalog()
    tagList(lapply(unique(tools$category), function(category) {
      members <- tools[tools$category == category, , drop = FALSE]
      div(class = "nav-category", div(class = "category-label", category),
        lapply(seq_len(nrow(members)), function(i) {
          tags$button(type = "button", class = paste("tool-nav", if ((bulk_active() && members$id[i] == (bulk()$kind %or% "bulk")) || (!bulk_active() && selected() == members$id[i]) ||
            (members$id[i] == "custom_heatmap" && selected() == "manual_heatmap")) "active"),
            `data-tool` = members$id[i], `data-help` = tool_help[[members$id[i]]] %or% members$description[i],
            span(class = "nav-dot"), members$title[i])
        }))
    }))
  })
  output$breadcrumb_tool <- renderText({
    id <- if (bulk_active()) bulk()$kind %or% "bulk" else selected()
    if (id == "home") "工具总览"
    else if (id %in% heatmap_modes) heatmap_title
    else menu_catalog$title[match(id, menu_catalog$id)]
  })

  output$workspace <- renderUI({
    if (selected() == "home") {
      return(div(class = "workspace home-workspace",
        div(class = "home-hero",
          h1("分析工具目录"),
          div(class = "home-hero-actions",
            div(class = "home-search-box",
              textInput("tool_search", NULL, value = isolate(search_query()), placeholder = "搜索工具 / PCA / PLS / 热图…")),
            tags$button(type = "button", class = "primary-button hero-start", `data-tool` = "bulk",
              `data-help` = tool_help$bulk, "开始分析"))),
        div(class = "catalog-filters", radioButtons("catalog_category", "分析分类",
          c("全部" = "all", unique(menu_catalog$category)), inline = TRUE)),
        uiOutput("tool_cards"),
        div(class = "history-section", div(class = "home-section-title", h2("最近任务")), uiOutput("history_list"))))
    }
    if (selected() == "sc_workflow") return(if (!is.null(sc_order())) sc_order_ui() else if (isTRUE(sc_mindmap_active())) sc_mindmap_ui() else sc_setup_ui())
    if (selected() == "bulk") return(bulk_setup_ui())
    if (selected() == "metabolomics") return(metabolomics_setup_ui())
    tool <- catalog[match(selected(), catalog$id), , drop = FALSE]
    div(class = "workspace tool-workspace",
      div(class = "tool-header",
        if (selected() %in% c(tb_metabolomics_steps, sc_extension_cards)) h1(tool$title, `data-help` = tool_help[[selected()]], tabindex = "0")
        else guide_heading(if (selected() %in% heatmap_modes) heatmap_title else tool$title, selected())),
      if (bulk_active()) uiOutput("bulk_progress"),
      uiOutput("analysis_steps"),
      div(class = "tool-layout",
        div(class = "configuration-column",
          tags$details(class = "panel configuration-panel", open = NA, `data-panel-key` = paste0(selected(), ":input"),
            if (selected() == "figure_layout") tags$summary("图片输入", `data-help` = "选择图片数量，再上传 PNG、JPEG 或 TIFF。")
            else tags$summary("数据输入", `data-help` = if (selected() %in% c(tb_metabolomics_steps, sc_extension_cards))
              "拖入文件或填写本机路径。" else "拖入文件、填写路径，或使用示例数据。"),
            if (selected() == "figure_layout") tagList(
              if (bulk_active()) checkboxInput("panel_auto_favorites", "按分析顺序自动填入标星图片，并调整图片数量", FALSE),
              num("panel_count", "图片数量", 4, 1, 12)),
            if (!bulk_active() && !selected() %in% c("figure_layout", tb_sc_tools, "sc_cellcomm", "wgcna", tb_metabolomics_steps, sc_extension_cards)) example_switch(),
              if (selected() %in% heatmap_modes && !in_bulk_step()) div(class = "group-refresh",
                lapply(names(heatmap_modes), function(label) {
                  mode <- heatmap_modes[[label]]
                  tags$button(type = "button", class = "small-button heatmap-mode",
                    `data-tool` = mode, `aria-pressed` = if (selected() == mode) "true" else "false",
                    disabled = if (selected() == mode) "disabled", label)
                })),
              uiOutput("input_controls")),
          tags$details(class = "panel configuration-panel", open = NA, `data-panel-key` = paste0(selected(), ":parameters"),
              tags$summary("分析参数", `data-help` = tool_help[[selected()]]),
              uiOutput("parameter_controls")),
          if (selected() == "figure_layout") conditionalPanel("output.figure_ready === true",
            tags$details(class = "panel configuration-panel", `data-panel-advanced` = "", `data-panel-key` = paste0(selected(), ":style"),
              tags$summary("纸张、布局与导出", `data-help` = "选择纸张、方向、每行图数和面板编号。预览会反映分栏；导出后可进入编辑器微调。"), uiOutput("style_controls")))
          else if (selected() != "deg") div(class = "panel", tags$details(`data-panel-advanced` = "", `data-panel-key` = paste0(selected(), ":style"), tags$summary("图形样式与导出",
              `data-help` = "修改样式后可直接重绘，DPI 影响位图分辨率。"),
              div(class = "details-content", uiOutput("style_controls")))),
          div(class = "run-bar",
              if (bulk_active()) actionButton("save_flow_exit", "保存并退出", class = "secondary-button"),
              actionButton("validate_inputs", "检查输入", class = "secondary-button"),
              actionButton("run_tool", "运行当前工具", class = if (bulk_active()) "secondary-button" else "primary-button")),
          help_note("修改样式后可直接重绘已有结果。")),
        div(class = "results-column", uiOutput("job_status"), uiOutput("mapping_quality"),
          div(class = "panel result-panel", div(class = "result-heading", h3("结果工作区"),
              uiOutput("result_badge")),
            uiOutput("comparison_picker"),
            tabsetPanel(id = "result_tab", type = "tabs",
              selected = if ((isolate(visible_result())$status %or% "") %in% c("queued", "running", "failed")) "运行日志",
              tabPanel("图形预览", uiOutput("preview_panel")),
              if (selected() == "network") tabPanel("交互网络", uiOutput("interactive_network")),
              tabPanel(if (selected() == "sc_umap") "数据表 / Count 阅读框" else "数据表", value = "数据表",
                uiOutput("data_selector"), tableOutput("data_preview")),
              tabPanel("运行日志", tags$pre(class = "job-log", textOutput("job_log"))),
              tabPanel("输出文件", uiOutput("file_list"))),
            uiOutput("redraw_action"), uiOutput("download_actions")))))
  })
  output$tool_cards <- renderUI({
    tools <- filtered_catalog()
    category <- input$catalog_category %or% "all"
    if (category != "all") tools <- tools[tools$category == category, , drop = FALSE]
    if (!nrow(tools)) return(div(class = "empty-small", "没有匹配的工具，请换一个关键词。"))
    div(class = "tool-card-grid", lapply(seq_len(nrow(tools)), function(i) {
      preview <- paste0(tools$id[i], ".png")
      tags$button(type = "button", class = "tool-card", `data-tool` = tools$id[i], `data-help` = tool_help[[tools$id[i]]] %or% tools$description[i],
        if (file.exists(file.path(preview_root, preview))) tags$img(class = "tool-card-preview",
          src = paste0("catalog-previews/", preview), alt = "", loading = "lazy", `aria-hidden` = "true"),
        h3(tools$title[i]), span(class = "card-link", "↗", `aria-hidden` = "true"))
    }))
  })
  output$input_controls <- renderUI({
    id <- selected()
    req(id != "home")
    # Keep source selectors mounted above the upload fields they change.
    source_control <- if (id %in% c(tb_heatmap_tools, "network")) {
      initial <- if (in_bulk_step()) isolate(tb_bulk_spec(bulk(), id, defaults)$params) else defaults$params
      if (id == "network") selectInput("network_mode", "数据来源",
        c("直接绘图 · Node + Edge" = "files", "生成 Node / Edge · 已有 DEG" = "results",
          "生成 Node / Edge · 原始 Count + 分组" = "deg"), selected = initial$network_mode %or% "files")
      else radioButtons("heatmap_input_mode", "热图数据选择方式",
        c(if (id == "custom_heatmap" && in_bulk_step() && identical(bulk()$kind, "sc_workflow"))
          c("使用上游 DEG 并手动选择目标基因" = "targets")
          else c("工具默认选基因" = "standard", "上传完整 DEG 并选择富集／目标基因" = "targets"),
          "直接上传筛选后要展示的矩阵／DEG" = "prefiltered"), selected = initial$heatmap_input_mode)
    }
    tagList(source_control, uiOutput("input_file_rows"), if (id %in% tb_pathway_tools) uiOutput("reference_detail"))
  })
  comparison_index <- function(spec) {
    if (is.null(spec$upstream_deg)) return(NULL)
    index <- utils::read.csv(file.path(spec$upstream_deg, "outputs", "comparisons.csv"))
    index[index$status == "completed", , drop = FALSE]
  }
  comparison_slots <- function(spec) {
    fields <- if (spec$tool == "gsva") c("matrix", "groups") else if (spec$tool == "heatmap") c("deg", "matrix", "groups") else "deg"
    names(comparison_fields)[comparison_fields %in% fields]
  }
  comparison_defaults <- function(spec, id) {
    if (is.null(id)) return(list())
    directory <- file.path(spec$upstream_deg, "outputs", id)
    files <- c(deg = "deg_all.csv", matrix = "vst.csv", groups = "sample_mapping.csv")
    stats::setNames(as.list(file.path(directory, files[comparison_fields[comparison_slots(spec)]])), comparison_slots(spec))
  }
  capture_comparison <- function(spec) {
    id <- comparison_selected()
    edits <- comparison_edits()
    if (is.null(spec$upstream_deg) || is.null(id)) return(edits)
    base <- comparison_defaults(spec, id)
    paths <- stats::setNames(lapply(names(base), read_input), names(base))
    changes <- paths[!vapply(names(paths), function(key) identical(paths[[key]], base[[key]]), logical(1))]
    edits[[id]] <- stats::setNames(changes, unname(comparison_fields[names(changes)]))
    edits
  }
  open_comparison <- function(spec, id) {
    comparison_selected(id)
    defaults <- comparison_defaults(spec, id)
    edits <- comparison_edits()[[id]]
    for (key in names(defaults)) {
      path_cache[[key]] <- edits[[comparison_fields[[key]]]] %or% defaults[[key]]
      upload_paths[[key]] <- NULL
    }
  }
  observeEvent(input$bulk_comparison_input, {
    req(in_bulk_step())
    spec <- tb_bulk_spec(bulk(), selected(), defaults)
    index <- comparison_index(spec)
    req(input$bulk_comparison_input %in% index$id, !identical(input$bulk_comparison_input, comparison_selected()))
    comparison_edits(capture_comparison(spec))
    open_comparison(spec, input$bulk_comparison_input)
  })
  input_file_rows <- function(advanced_bulk = FALSE) {
    id <- selected()
    req(id != "home")
    fields <- active_fields()
    if (id == "bulk") fields <- intersect(fields, if (advanced_bulk) c("gmt", "edges") else c("counts", "groups"))
    if (!id %in% c("metabolomics", tb_metabolomics_steps)) fields <- setdiff(fields, "pathway_names")
    using_example <- example_checked() && !in_bulk_step() && selected() != "figure_layout"
    example_files <- if (using_example) tagList(lapply(fields, function(name) {
      path <- example_path(name)
      if (nzchar(path)) div(class = "empty-small", strong(input_meta[[name]][1]), " · ", basename(path))
      else if (!name %in% c("gmt", "edges")) div(class = "empty-small", input_meta[[name]][1], " · 此示例未提供")
    }))
    if (selected() == "figure_layout") validate(need(length(fields), "图片数量须为 1–12 的整数。"))
    pathway <- selected() %in% tb_pathway_tools
    immune <- selected() == "immune"
    staged <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults) else NULL
    panel_choices <- if (!is.null(staged) && selected() == "figure_layout") unlist(lapply(isolate(gallery()), `[[`, "path")) else character()
    heatmap_mode <- if (selected() %in% tb_heatmap_tools) input$heatmap_input_mode %or% "standard" else "standard"
    index <- comparison_index(staged %or% list())
    tagList(example_files,
      if (!is.null(index) && nrow(index)) tagList(
        selectInput("bulk_comparison_input", "上游比较文件（逐项选择与替换）",
          stats::setNames(index$id, paste(index$treatment, "vs", index$control)),
          selected = comparison_selected()),
        help_note("各比较使用各自的上游文件。选择比较后可替换该比较的文件，运行时按所选分组执行。")),
      if (pathway) selectInput("pathway_source", "参考注释库", tb_pathway_sources(selected()),
        selected = staged$params$pathway_source %or% isolate(input$pathway_source)),
      if (immune) tagList(selectInput("immune_source", "基因集来源", tb_immune_sources,
        selected = isolate(input$immune_source) %or% "cell"), uiOutput("immune_presets")),
      lapply(fields, function(name) {
        meta <- if (selected() %in% tb_general_tools) c("绘图数据表", tool_help[[selected()]], input_meta[[name]][3]) else input_meta[[name]]
        if (name %in% names(comparison_fields)) meta[1L] <- paste("当前比较 ·", meta[1L])
        if (id %in% sc_matrix_tools) {
          if (name == "matrix") meta <- c(if (id == "sc_external_val") "外部队列表达矩阵" else "单细胞表达矩阵",
            if (id == "sc_external_val") "首列为基因 ID，其余列为独立受试者的归一化表达量。"
            else "支持以基因为行、以细胞为列的 CSV、TSV 和 matrix、dgCMatrix、Seurat RDS。Seurat 对象读取 counts 层。",
            input_extensions(name, id))
          if (name == "groups") meta[1:2] <- switch(id,
            sc_lisi = c("细胞分组与注释表格", "含唯一 cell_id、batch，以及 cell_type、lineage 或 cluster。"),
            sc_feature_corr = c("细胞分组与注释表格", "含唯一 cell_id 和 donor_id 或 sample_id。"),
            sc_annotate = c("细胞分组与注释表格", "含唯一 cell_id 和 cluster。Seurat 可直接使用对象的 cluster 元数据。"),
            sc_external_val = c("独立队列临床分组表格", "含唯一 sample_id 和 condition/group，每行一位独立受试者。"),
            sc_tf_regulon =, sc_metabolism = c("细胞分组与注释表格", "含 cell_id、donor_id 或 sample_id、condition。可加 cell_type、lineage 或 cluster 进行分层比较。"),
            c("细胞分组与注释表格（可选）", "首列为 cell_id，可含 sample_id、batch、condition/group、cluster。Seurat 可读取内嵌元数据。"))
          if (name == "targets" && id == "sc_annotate") meta <- c("标志基因字典（可选）",
            "CSV/TSV 含 cell_type、gene，或使用以细胞类型为键的 JSON 字典。", input_extensions(name, id))
          if (name == "targets" && id %in% c("sc_feature_corr", "sc_external_val")) meta[2L] <-
            if (id == "sc_feature_corr") "填写 gene 或 GeneKey。上传文件时优先于参数中的目标基因。"
            else "填写 gene。可用 set 指定签名，role 填 hub 可单独检验 Hub 基因。"
        }
        if (in_bulk_step() && identical(bulk()$kind, "sc_workflow") && id == "deg" && name == "groups")
          meta[1:2] <- c("细胞分组与注释表格", "cell_id 对应计数矩阵列；提供 sample_id、condition/group，可加 batch、cluster。")
        if (id == "survival" && name == "groups") meta[1:2] <- c("生存随访表",
          "含 sample_id、time 和 status，status 为 0（删失）或 1（事件）。")
        if (selected() == "sc_cellcomm") {
          if (name == "matrix") meta[1:2] <- c("单细胞表达矩阵", "首列为基因 ID，其余列为细胞表达量或原始计数。")
          if (name == "groups") meta[1:2] <- c("细胞分组与注释表格", "首列为 cell_id，需包含 cluster、group 或 condition。")
        }
        if (selected() == "wgcna" && name == "groups")
          meta[1:2] <- c("样本分组与性状表格（可选）", "首列为样本 ID，其余列为分组或数值性状。")
        if (name == "deg") meta[1L:2L] <- if (selected() == "gsea")
          c("完整差异结果或排序表", "每行放一个基因，gene_id 列填写基因编号，stat 或 score 列填写带正负方向的排序分数。保留全部有效基因，不要只留下显著差异基因；分数的正方向应对应实验组更高。")
          else c("完整差异结果表 · deg_all.csv", "每行一个受检基因，保留基因 ID、表达变化幅度和显著性。可直接使用差异分析下载的完整结果表。")
        if (name == "matrix" && selected() %in% tb_processed_tools) meta[1L:2L] <-
          c("处理后表达矩阵 · vst.csv", "第一列放基因 ID，其余列放每个样本的处理后表达量。可以使用工作站差异分析输出的 vst.csv，列名要能与分组表对应。")
        if (selected() %in% tb_heatmap_tools && heatmap_mode != "standard") {
          if (name == "matrix") meta[1:2] <- c("数值矩阵", "首列为基因 ID，其余为样本数值；DEG 提供基因筛选或注释依据。")
          if (name == "deg" && heatmap_mode == "prefiltered") meta[1:2] <- c("筛选后的 DEG", "只保留需要展示的基因，基因 ID 须在表达矩阵中。")
        }
        if (id %in% c("metabolomics", tb_metabolomics_steps)) {
          if (name == "matrix") meta[1:2] <- c("代谢定量 / 化合物表", "每行一个代谢特征，使用 feature_id 标识，可加名称、KEGG 化合物 ID 或质荷比。定量列名须与样本分组表格一致。")
          if (name == "groups") meta[1:2] <- c("样本分组表格", "每行一个样本。使用 Sample 与 Group，或 sample_id 与 condition 两列，可加 batch。")
          if (name == "deg") meta[1:2] <- c("完整差异代谢物表 · metab_deg_all.csv", "使用差异分析输出的完整表作为检测背景，保留 significant 列。KEGG 步骤优先使用此表。")
          if (id == "metab_kegg" && name == "matrix") meta[2L] <- paste(meta[2L], "未选择完整差异代谢物表时使用此表。")
          if (name == "pathway_names") meta <- c("上传富集通路注释（目标 KEGG 通路清单，可选）",
            "每行填一个 KEGG 通路 ID，例如 map00010。上传清单时优先使用文件。", ".csv,.tsv,.txt")
        }
        if (name == "groups" && selected() %in% tb_processed_tools) meta[1L] <- "样本分组表格 · sample_mapping.csv"
        initial <- isolate(path_cache[[name]]) %or% staged$inputs[[name]]
        bound <- isolate(upload_paths[[name]])
        if (is.null(bound) && !is.null(staged) && nzchar(initial %or% "") &&
            any(vapply(bulk()$approved, function(dir) startsWith(initial, paste0(dir, "/")), logical(1))))
          bound <- list(path = initial, name = paste0(basename(initial), " (上游步骤生成)"))
        control <- file_control(name, initial %or% isolate(path_cache[[name]]), meta, bound,
          NULL)
        if (!in_bulk_step() && !selected() %in% c("figure_layout", "sc_workflow", tb_sc_tools, "sc_cellcomm", "wgcna", "metabolomics", tb_metabolomics_steps, sc_extension_cards) && !name %in% c("volcano_targets", "pathway_names"))
          control <- conditionalPanel(sprintf("!input.%s", example_key()), control)
        if (selected() == "figure_layout") {
          key <- paste0("weight_", name)
          slider <- sliderInput(key, "相对大小", min = 50, max = 200, step = 10,
            value = isolate(input[[key]]) %or% 100, post = "%", ticks = FALSE)
          controls <- tagList(control, slider)
          if (length(panel_choices)) controls <- tagList(tags$button(type = "button", class = "secondary-button",
            `data-bulk-pick-panel` = name, "从本次自动化流程挑选"), controls)
          return(div(class = "figure-input-panel", `data-panel-field` = name,
            div(class = "panel-position-tools",
              tags$button(type = "button", class = "panel-grip", draggable = "true", `data-panel-drag` = name,
                `aria-label` = "按住拖动图片位置", HTML('<svg width="18" height="18" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path d="M4 6h16M4 12h16M4 18h16"/></svg>')),
              tags$button(type = "button", `data-panel-move` = name, `data-position` = "top", "置顶"),
              tags$button(type = "button", `data-panel-move` = name, `data-position` = "bottom", "置尾")),
            div(class = "panel-upload-row", imageOutput(paste0("panel_thumb_", name), width = "90px", height = "90px"), div(controls))))
        }
        if (pathway && name == "gmt") conditionalPanel("input.pathway_source === 'custom'", control)
        else if (immune && name == "gmt") conditionalPanel("input.immune_source === 'custom'", control)
        else control
      }),
      if (selected() %in% c("matrix_pca", "matrix_heatmap"))
        help_note("勾选分析参数中的“使用分组表”，即可上传分组并用于绘图。"))
  }
  output$input_file_rows <- renderUI(input_file_rows())
  output$bulk_optional_files <- renderUI({
    req(selected() == "bulk")
    input_file_rows(advanced_bulk = TRUE)
  })
  outputOptions(output, "bulk_optional_files", suspendWhenHidden = FALSE)

  observeEvent(list(example_checked(), example_dataset(), active_fields()), {
    req(example_checked(), !in_bulk_step())
    preset <- example_preset()
    synthetic <- is.null(preset)
    if (selected() == "bulk") updateCheckboxInput(session, "bulk_custom", value = FALSE)
    if (!synthetic) {
      updateSelectInput(session, "species", selected = preset$species)
      updateCheckboxInput(session, if (selected() == "bulk") "bulk_batch" else "use_batch", value = preset$use_batch)
      updateSelectInput(session, "fit_type", selected = preset$fit_type %or% "parametric")
      updateTextInput(session, if (selected() == "bulk") "bulk_covariates" else "covariates", value = preset$covariates)
      if ("counts" %in% active_fields() && !isTRUE(preset$count))
        showNotification("这套示例只有归一化表达量。请用矩阵绘图或选择含原始 Count 的示例。", type = "warning")
    } else if ((example_selection()) != "synthetic") {
      showNotification("此工具使用独立的合成示例，以匹配它的输入格式。", type = "message")
    }
    if (selected() %in% tb_pathway_tools) updateSelectInput(session, "pathway_source",
      selected = if (synthetic) "custom" else unname(tb_pathway_sources(selected())[1]))
    if (selected() == "immune") updateSelectInput(session, "immune_source", selected = if (synthetic) "custom" else "cell")
    if ("groups" %in% active_fields() && !selected() %in% c("matrix_pca", "matrix_heatmap") &&
        (!"counts" %in% active_fields() || synthetic || isTRUE(preset$count))) refresh_groups()
  }, ignoreInit = TRUE)

  output$immune_presets <- renderUI({
    source <- input$immune_source %or% "cell"
    if (source == "custom") return(NULL)
    choices <- tb_immune_choices(app_root, input$species %or% defaults$params$species, source)
    if (!length(choices)) return(div(class = "empty-small", "此物种的预设缓存不可用，请检查 references 目录。"))
    selectizeInput("immune_terms", "预设基因集", choices, selected = head(unname(choices), 6),
      multiple = TRUE, options = list(maxItems = 40, placeholder = "搜索基因集 ID 或名称"))
  })

  output$reference_detail <- renderUI({
    source <- input$pathway_source
    if (is.null(source) || source == "custom") return(NULL)
    species <- if (in_bulk_step()) bulk()$params$species else input$species %or% defaults$params$species
    info <- Filter(function(x) x$id == source, bm_annotation_inventory(project_root))[[1L]]
    local <- info$local[[species]]
    div(class = "reference-summary",
      span(local$status, if (!is.null(local$terms)) paste(" · ", local$terms, "个通路 /", local$genes, "个基因")),
      tags$a(href = paste0("/biomethod/articles/", if (source == "reactome") "reactome" else "go-kegg"),
        `data-help` = paste(c(info$source, local$retrieved, local$release), collapse = " · "), "注释库详情"))
  })

  group_mode_ui <- function(tool, initial) {
    # refresh_groups updates the mounted selects without replacing the panel.
    choices <- isolate(group_choices())
    modes <- c(if (tool == "bulk") c("单组质控与 PCA" = "single"), "指定两组" = "pair",
      if (tool %in% c("pca", "custom_heatmap", "heatmap")) c("多组联合展示" = "joint"),
      if (tool == "pls") c("多组联合建模" = "joint"),
      if (!isTRUE(initial$sc_workflow_deg) && !tool %in% c("pca", "pls", "custom_heatmap", "heatmap", "manual_heatmap"))
        c("各组分别对照基准组" = "reference", "所有组两两比较" = "all_pairs"))
    current <- if (in_bulk_step()) initial$group_mode else isolate(input$group_mode) %or% initial$group_mode
    if (!current %in% modes) current <- "pair"
    pair <- group_pair(choices, if (in_bulk_step()) initial$control else isolate(input$control) %or% initial$control,
      if (in_bulk_step()) initial$treatment else isolate(input$treatment) %or% initial$treatment)
    control <- pair[["control"]]
    treatment <- pair[["treatment"]]
    tagList(group_column_ui(initial), selectInput("group_mode", "分组分析方式", modes, selected = current),
      conditionalPanel("input.group_mode !== 'pair' && input.group_mode !== 'single'",
        selectizeInput("group_subset", "纳入组别（留空使用全部）", choices, multiple = TRUE,
          selected = intersect(isolate(input$group_subset) %or% character(), choices))),
      div(class = "two-columns",
        conditionalPanel("input.group_mode === 'pair' || input.group_mode === 'reference' || input.group_mode === 'single'",
          selectInput("control", "对照组 · 分母", choices, selected = control)),
        conditionalPanel("input.group_mode === 'pair'",
          selectInput("treatment", "实验组 · 分子", choices, selected = treatment))))
  }


  pathway_entry <- function(initial, staged = NULL, annotation = FALSE) {
    mode_id <- if (annotation) "annotation_input" else "target_pathway_input"
    text_id <- if (annotation) "annotation_terms" else "target_pathways"
    mode <- initial[[mode_id]] %or% "auto"
    path <- isolate(path_cache[["pathway_names"]]) %or% staged$inputs$pathway_names %or% ""
    if (mode == "auto") mode <- if (nzchar(path) && !nzchar(initial[[text_id]] %or% "")) "table" else "text"
    div(class = "pathway-entry",
      radioButtons(mode_id, "通路名称输入方式", c("直接填写" = "text", "上传名称表" = "table"),
        selected = mode, inline = TRUE),
      conditionalPanel(sprintf("input.%s === 'text'", mode_id),
        textAreaInput(text_id, "通路正式名称或 ID · 每行一项", initial[[text_id]], rows = 4),
        actionButton("pathway_lookup", "从当前注释库查找名称或编号", class = "secondary-button")),
      conditionalPanel(sprintf("input.%s === 'table'", mode_id),
        file_control("pathway_names", path,
          c("上传富集通路注释（名称或 ID 清单）", "单列，每行一项；与直接填写是同一内容的两种输入方式，只读取当前选中的方式。", ".csv,.tsv,.txt,.xlsx"),
          isolate(upload_paths[["pathway_names"]]), NULL),
        downloadButton("download_pathway_template", "下载名称表示例")),
      help_note("可以填写注释库中的正式名称或稳定编号。使用所选输入方式，名称和编号都精确匹配；不会按模糊相似名称替代。"))
  }

  pathway_lookup_target <- reactiveVal("target_pathways")
  observeEvent(input$pathway_lookup, tryCatch({
    annotation <- selected() %in% c("heatmap", "manual_heatmap")
    source <- if (annotation) input$annotation_source %or% "go"
      else input$pathway_source %or% unname(tb_pathway_sources(selected())[1L])
    species <- if (in_bulk_step()) bulk()$params$species else input$species %or% defaults$params$species
    catalog <- tb_library_catalog(app_root, source, species)
    pathway_lookup_target(if (annotation) "annotation_terms" else "target_pathways")
    showModal(modalDialog(title = "选择注释库中的目的通路", size = "l",
      div(class = "control-help", `data-help` = "加入时保存稳定编号。也可在原输入框填写正式名称。",
        selectizeInput("pathway_library_selection", "搜索正式名称或稳定编号", choices = NULL, multiple = TRUE,
        options = list(placeholder = "准备好目录后可输入名称或编号", maxOptions = 60, closeAfterSelect = TRUE,
          onInitialize = I("function(){this.disable();}"), onLoad = I("function(){this.enable();}")))),
      footer = tagList(modalButton("取消"), actionButton("pathway_library_add", "加入目的通路"))))
    session$onFlushed(function() updateSelectizeInput(session, "pathway_library_selection",
      choices = stats::setNames(catalog$term, paste(catalog$label, "·", catalog$term)), server = TRUE), once = TRUE)
  }, error = function(e) showNotification(conditionMessage(e), type = "error", duration = 12)))
  observeEvent(input$pathway_library_add, {
    values <- input$pathway_library_selection %or% character()
    if (!length(values)) return(showNotification("请先选择一个或多个通路。", type = "warning"))
    id <- pathway_lookup_target()
    existing <- tb_read_items(input[[id]] %or% "")
    updateTextAreaInput(session, id, value = paste(unique(c(existing, values)), collapse = "\n"))
    removeModal()
    showNotification(paste("已加入", length(values), "个通路编号。"))
  })

  parameter_ids <- reactiveVal(character())
  metab_parameter_ui <- function(fields, initial) {
    pick <- function(name, label, choices) tb_control_help(name,
      selectInput(name, label, choices, selected = initial[[name]]))
    number <- function(name, label, min = 0, max = NA, step = 1) tb_control_help(name,
      numericInput(name, label, initial[[name]], min = min, max = max, step = step))
    choices <- isolate(group_choices())
    controls <- list(
      control = function() pick("control", "对照组", choices),
      treatment = function() pick("treatment", "实验组", choices),
      ion_mode = function() pick("ion_mode", "离子模式", c("正离子" = "positive", "负离子" = "negative", "中性质量" = "none")),
      mass_tolerance_ppm = function() number("mass_tolerance_ppm", "质量容差（ppm）", 0.01, step = 0.1),
      reference_offline = function() tb_control_help("reference_offline",
        checkboxInput("reference_offline", "仅使用本地参考", initial$reference_offline)),
      max_missing_rate = function() number("max_missing_rate", "缺失比例上限", 0, 0.99, 0.01),
      metab_norm = function() pick("metab_norm", "样本归一化", c("中位数" = "median", "总信号" = "tic", "无" = "none")),
      metab_scaling = function() pick("metab_scaling", "特征缩放", c("Pareto" = "pareto", "单位方差" = "auto", "无" = "none")),
      metab_test = function() pick("metab_test", "组间检验", c("Welch t 检验" = "welch", "Wilcoxon 秩和检验" = "wilcoxon")),
      metab_p_metric = function() pick("metab_p_metric", "显著性指标", c("FDR", "原始 P 值" = "pvalue")),
      vip_cutoff = function() number("vip_cutoff", "VIP 下限", step = 0.1),
      metab_p_cutoff = function() number("metab_p_cutoff", "显著性上限", 0.000001, 1, 0.01),
      log2fc = function() number("log2fc", "绝对 log2 倍数变化下限", step = 0.1),
      opls_ortho = function() number("opls_ortho", "OPLS-DA 正交成分数", 1),
      heatmap_top = function() number("heatmap_top", "热图代谢物数量上限", 1),
      pathway_top = function() number("pathway_top", "通路数量上限", 1),
      target_pathways = function() div(class = "wide-field", tb_control_help("target_pathways",
        textAreaInput("target_pathways", "目标 KEGG 通路 ID（可选）", initial$target_pathways,
          rows = 2, placeholder = "map00010, map00020"))))
    tagList(
      if ("control" %in% fields) group_column_ui(initial),
      if ("control" %in% fields) div(class = "group-refresh",
        actionButton("refresh_groups", "读取当前分组", class = "small-button"),
        textOutput("group_summary", inline = TRUE)),
      div(class = "two-columns", lapply(controls[intersect(fields, names(controls))], function(control) control())))
  }
  sc_extension_parameter_ui <- function(id, initial, staged) {
    help <- function(key, control) tb_control_help(key, control)
    pick <- function(key, label, choices, value = initial[[key]])
      help(key, selectInput(key, label, choices, selected = value))
    number <- function(key, label, min = 1, max = NA, step = 1)
      help(key, numericInput(key, label, initial[[key]], min = min, max = max, step = step))
    text <- function(key, label) help(key, textInput(key, label, initial[[key]]))
    plot_top <- number("sc_top", "图中条目上限")
    input_scale <- pick("sc_score_input", "输入尺度", c("原始计数" = "counts", "已归一化" = "normalized"))
    min_cells <- number("sc_min_cells", "每位供体每个细胞群的最少细胞数")
    overlap <- number("sc_min_overlap", "每个基因集的最少匹配基因数")
    method <- pick("sc_score_method", "基因集评分", c("秩 AUC" = "rank_auc", "ssGSEA" = "ssgsea"))
    targets <- help("target_genes", textAreaInput("target_genes", "目标基因", initial$target_genes, rows = 2))
    group <- if ("control" %in% tb_extension_parameters(id)) {
      choices <- c("自动（两组）" = "", isolate(group_choices()))
      tagList(group_column_ui(initial), div(class = "group-refresh", actionButton("refresh_groups", "读取当前分组", class = "small-button"),
        textOutput("group_summary", inline = TRUE)),
        div(class = "two-columns",
          pick("control", "对照组", choices, if (is.null(staged)) "" else initial$control),
          pick("treatment", "实验组", choices, if (is.null(staged)) "" else initial$treatment)))
    }
    tagList(if (id %in% c("sc_annotate", "sc_metabolism"))
        selectInput("species", "物种", tb_species_choices, selected = initial$species),
      group,
      switch(id,
        sc_annotate = tagList(pick("sc_expression_scale", "表达尺度", c("线性计数或表达量" = "linear",
          "自然对数 log1p" = "log1p", "以 2 为底 log2(x+1)" = "log2p1")),
          pick("sc_marker_test", "标志基因检验", c("Wilcoxon" = "wilcoxon", "Welch" = "welch"))),
        sc_lisi = div(class = "two-columns", number("sc_lisi_k", "近邻数", 2), number("sc_asw_max", "轮廓宽度最多抽取细胞数", 3),
          number("sc_n_pcs", "用于比较的主成分数", 2)),
        sc_feature_corr = tagList(targets, div(class = "two-columns", input_scale, min_cells, plot_top)),
        sc_tf_regulon = div(class = "two-columns", input_scale, overlap, min_cells, plot_top),
        sc_metabolism = div(class = "two-columns", method, overlap, min_cells, plot_top,
          help("sc_metabolism_offline", checkboxInput("reference_offline", "使用内置或自建基因集", initial$reference_offline))),
        sc_external_val = tagList(targets, div(class = "two-columns", method, overlap, plot_top,
          pick("sc_roc_direction", "实验组预期评分", c("更高" = "higher", "更低" = "lower")))),
        survival = tagList(text("target_gene", "目标基因"),
          pick("survival_cutoff", "表达分组阈值", c("中位数" = "median", "最优切点" = "best")),
          number("survival_min_fraction", "每组的最小样本比例", .01, .49, .01))))
  }

  read_params <- function(initial, fields) {
    for (name in intersect(names(initial), fields)) {
      value <- input[[name]]
      if (!is.null(value)) initial[[name]] <- value
    }
    initial
  }

  output$parameter_controls <- renderUI({
    id <- selected()
    req(id != "home")
    matrix_tool <- id %in% c("matrix_pca", "matrix_heatmap", "circos", "immune", "figure_layout", tb_general_tools)
    staged <- if (in_bulk_step()) tb_bulk_spec(bulk(), id, defaults) else NULL
    initial <- staged$params %or% defaults$params
    if (!is.null(staged) && length(isolate(group_choices()))) {
      pair <- group_pair(isolate(group_choices()), initial$control, initial$treatment)
      initial$control <- pair[["control"]]; initial$treatment <- pair[["treatment"]]
    }
    if (id %in% tb_metabolomics_steps) {
      fields <- tb_extension_parameters(id)
      if (id == "metab_pathway_map") fields <- setdiff(fields, "pathway_top")
      controls <- metab_parameter_ui(fields, initial)
      parameter_ids(tb_ui_ids(controls))
      return(controls)
    }
    if (id %in% sc_extension_cards) {
      controls <- sc_extension_parameter_ui(id, initial, staged)
      parameter_ids(tb_ui_ids(controls))
      return(controls)
    }
    if (id == "go" && (is.null(staged) || is.null(bulk()$stage_params[[bulk_key()]]$pathway_top)))
      initial$pathway_top <- 5L
    num <- function(name, label, default, min = 0, max = NA, step = 1) tb_control_help(name,
      numericInput(name, label, initial[[name]] %or% default, min = min, max = max, step = step))
    check <- function(name, label, default = FALSE) tb_control_help(name,
      checkboxInput(name, label, initial[[name]] %or% default))
    supervised <- id %in% c("pls", "oplsda")
    counts_model <- id %in% c("network", "pca", "deg") || supervised
    needs_groups <- counts_model || id %in% c("heatmap", "custom_heatmap", "manual_heatmap", "gsva")
    stage_groups <- !is.null(staged) && id %in% c("pca", "deg", "volcano", "heatmap", "custom_heatmap",
      "manual_heatmap", tb_pathway_tools, "network")
    stage_group_ui <- if (stage_groups && !(id == "pca" && isTRUE(bulk()$single_group))) tagList(
      group_mode_ui(id, initial), div(class = "group-refresh",
        actionButton("refresh_groups", "读取当前分组", class = "small-button"), textOutput("group_summary", inline = TRUE)))
    basic <- if (needs_groups && !matrix_tool && !(id == "pca" && in_bulk_step() && isTRUE(bulk()$single_group))) tagList(
      if (!stage_groups) tagList(group_mode_ui(id, initial),
        div(class = "group-refresh", actionButton("refresh_groups", "读取当前分组", class = "small-button"),
          textOutput("group_summary", inline = TRUE))),
      if (counts_model) div(class = "two-columns",
        num("min_count", "Count 下限", 10, 0),
        num("min_samples", "至少达到下限的样本数", 3, 1),
        if (!supervised) num("alpha", "模型显著性水平", 0.05, 0.000001, 1, 0.01)),
      if (counts_model || id == "gsva") tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":model"), tags$summary("高阶算法与筛选"), div(class = "details-content two-columns",
        if (id != "gsva") div(class = "wide-field", selectInput("fit_type", "离散度拟合", c("Parametric" = "parametric", "Local" = "local", "Mean" = "mean"),
           selected = initial$fit_type)),
        check("use_batch", "将技术批次纳入模型"),
        div(class = "wide-field", textInput("covariates", "需额外考虑的分组表列名（逗号分隔）", defaults$params$covariates %or% ""))),
        help_note("批次与实验分组完全重合时，无法区分两者影响。")))
    selection <- if (id %in% c("deg", "volcano", "heatmap", "network")) tagList(
      div(class = "two-columns", num("padj", "校正显著性上限", 0.05, 0.000001, 1, 0.01),
          num("log2fc", "表达变化幅度下限（对数倍数）", 1, 0, step = 0.1)),
      selectInput("direction", "差异方向", c("全部" = "all", "上调" = "up", "下调" = "down"),
                  selected = initial$direction))
    annotation_controls <- tagList(
      selectInput("annotation_mode", "通路注释方式", c("自动嗅探" = "auto", "手动注释" = "manual"), selected = initial$annotation_mode),
      conditionalPanel("input.annotation_mode === 'auto'",
        selectInput("annotation_source", "注释库", c("Gene Ontology" = "go", "KEGG" = "kegg", "Reactome" = "reactome", "本地 GMT" = "custom"), selected = initial$annotation_source),
        pathway_entry(initial, staged, TRUE),
        help_note("按正式名称或稳定 ID 精确匹配，不以模糊相似名称替代。请核对物种；使用公共库可能需要联网下载注释。")),
      conditionalPanel("input.annotation_mode === 'manual'", downloadButton("download_annotation_template", "下载 CSV 注释模板")),
      check("pathway_cluster", "按通路分块，块内按表达模式聚类", TRUE),
      help_note("填写编号时优先匹配 DEG 的 gene_id；只填基因名时报告重名歧义。同一基因可在不同通路中重复展示，汇总表保留完整统计值和表达量。"))
    specific <- switch(id,
      pca = tagList(tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":pca"), tags$summary("高阶算法与筛选"), div(class = "details-content", num("pca_top", "参与 PCA 的高变基因数", 500, 2), check("pca_scale", "PCA 前按基因标准化"))),
                   check("labels", "显示样本标签")),
      pls = , oplsda = tagList(
        tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":components"),
          tags$summary("高阶算法与筛选"), div(class = "details-content",
            tb_control_help("pca_top", numericInput("pca_top", "建模使用的高变基因数", initial$pca_top, min = 2, step = 1),
              "按变换后表达的方差从高到低选取基因。"),
            tb_control_help("pca_scale", checkboxInput("pca_scale", "建模前按基因标准化", initial$pca_scale),
              "对每个基因减去均值并除以标准差，使基因具有相同方差。"),
            if (id == "pls") num("pls_ncomp", "PLS 潜变量数", 2, 2)
            else num("opls_ortho", "OPLS-DA 正交成分数", 1, 1))),
        check("labels", "显示样本标签")),
      deg = if (isTRUE(initial$sc_workflow_deg)) tagList(
        tb_control_help("sc_deg_method", selectInput("sc_deg_method", "单细胞差异分析方法",
          c("细胞组 Wilcoxon" = "wilcoxon", "按生物样本汇总后运行 DESeq2" = "pseudobulk"),
          selected = initial$sc_deg_method),
          "Wilcoxon 用于细胞组探索。若要比较生物样本，请选择伪批量 DESeq2，每组至少两个独立样本。"),
        NULL)
      else help_note("所有变化都以实验组相对对照组计算：正值表示实验组更高，负值表示更低。输出包括完整受检基因表和按当前阈值筛选的结果，后续富集或排序分析应保留完整表。"),
      volcano = tagList(textAreaInput("target_text", "目的基因（每行一个基因名或 ID，可与单列表格合并）", initial$target_text, rows = 4),
                         help_note("目的基因默认红字、黄点，颜色可在图形样式中单独调整。每次同时导出上下发散和左右发散两版火山图。"),
                         check("labels", "额外标注显著基因"),
                         help_note("可直接上传差异表达任务输出的 deg_all.csv，系统会按当前阈值给上调和下调基因着色。请保留未达到阈值的基因，便于展示完整分布；修改阈值后需要重新运行筛选。")),
      heatmap = tagList(selectInput("heatmap_kind", "热图类型", c("表达热图" = "expression", "带通路注释的热图" = "annotated"), selected = initial$heatmap_kind),
        conditionalPanel("input.heatmap_kind === 'annotated'", annotation_controls),
        conditionalPanel("input.group_mode === 'pair' && input.heatmap_input_mode === 'standard'",
          selectInput("heatmap_mode", "候选基因", c("差异基因" = "deg", "高变基因" = "variable"),
            selected = defaults$params$heatmap_mode))),
      custom_heatmap = help_note("每一行只比较同一个基因在不同样本中的高低。勾选按行标准化后，各基因可以共用同一个色尺。"),
      manual_heatmap = annotation_controls,

      network = tagList(
        selectInput("network_layout", "静态导出布局", c("力导向 FR" = "fr", "Kamada–Kawai" = "kk", "圆形" = "circle", "网格" = "grid"), selected = defaults$params$network_layout %or% "fr"),
        selectInput("network_score_scale", "Edge 分数单位", c("按字段名识别（combined_score ÷ 1000）" = "auto", "已是 0–1" = "unit", "STRING 0–1000" = "thousand"), selected = defaults$params$network_score_scale %or% "auto"),
        num("ppi_score", "标准化置信分数下限（0–1）", 0.7, 0, 1, 0.05),
        conditionalPanel("input.network_mode === 'files'",
          help_note("节点表给出要画的基因或蛋白，连线表说明它们如何相连。连线两端的名称应能在节点表里找到。")),
        conditionalPanel("input.network_mode !== 'files'",
          help_note("按差异阈值筛选基因，再与互作参考匹配，导出可重新导入的 Node 和 Edge。留空参考边表时使用本机 STRING 物理互作库。"))),
      matrix_pca = tagList(check("matrix_use_groups", "使用分组表（可选）", FALSE),
                           tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":pca"), tags$summary("高阶算法与筛选"), div(class = "details-content", check("pca_scale", "PCA 前按特征标准化", TRUE))), check("labels", "显示样本标签"),
                           help_note("每行填写一个基因或指标，每列填写一个样本。第一列放每行唯一的名称，其他列只填数值。")),
      matrix_heatmap = tagList(check("matrix_use_groups", "使用分组表（可选）", FALSE),
                selectInput("matrix_transform", "矩阵变换", c("不变换" = "none", "取对数，减少极端高值的影响" = "log2"),
                selected = defaults$params$matrix_transform %or% "none"),
                num("log_pseudocount", "取对数前加的数（避免零值）", 1, 0.000001, NA, 0.1)),
      circos = help_note("长度与区域起止必须使用相同单位。跨染色体连线的端点须存在于长度表。"))
    heatmap_options <- if (id %in% c("heatmap", "custom_heatmap", "manual_heatmap", "matrix_heatmap", "gsva")) tagList(
      if (id == "gsva") num("heatmap_top", "最多显示基因 / 通路数", 50, 1) else
        conditionalPanel("input.heatmap_input_mode === 'standard' || (input.heatmap_input_mode === 'targets' && input.heatmap_kind === 'annotated')",
          num("heatmap_top", "最多显示基因 / 通路数", 50, 1)),
      check("row_scale", "按行标准化，比较同一基因的相对高低", TRUE),
      tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":cluster"), tags$summary("高阶算法与筛选"), div(class = "details-content",
      div(class = "two-columns", check("cluster_rows", "聚类基因／条目（行）", TRUE),
          check("cluster_columns", "聚类样本（列）", FALSE)),
      conditionalPanel("input.cluster_columns",
        selectInput("column_cluster_mode", "样本聚类范围",
          c("按组分块，组内聚类" = "within", "全局聚类，可跨组排列" = "global"),
          selected = defaults$params$column_cluster_mode)),
      tagList(tb_control_help("distance", selectInput("distance", "距离度量",
        c("Pearson · 比较变化趋势" = "pearson", "Spearman · 比较高低排序" = "spearman", "欧氏距离" = "euclidean", "曼哈顿距离" = "manhattan"),
          selected = initial$distance)),
        tb_control_help("linkage", selectInput("linkage", "层次聚类连接算法", c("Complete 完全连接" = "complete",
          "Average 平均连接" = "average", "Single 单连接" = "single", "Ward.D2 最小方差" = "ward.D2"),
          selected = initial$linkage))),
      help_note("组内聚类保留分组，Ward.D2 须搭配欧氏距离。"))))
    pathway_options <- if (id %in% tb_pathway_tools) tagList(
      uiOutput("pathway_mapping_controls"),
      if (id %in% c("go", "kegg")) uiOutput("ora_metric_controls"),
      if (id == "go") conditionalPanel("input.pathway_source === 'go'", tagList(
        selectInput("go_output_scope", "GO 出图内容",
          c("三类合并与各类单图" = "both", "仅三类合并图" = "combined", "仅单类图" = "single"),
          selected = initial$go_output_scope),
        conditionalPanel("input.go_output_scope === 'single'",
          checkboxGroupInput("go_ontology_multi", "要导出的单类图", c("生物过程 · BP" = "BP", "细胞组分 · CC" = "CC", "分子功能 · MF" = "MF"),
            selected = initial$go_ontology, inline = TRUE)),
        help_note("合并图始终分面展示 BP、CC、MF；没有符合阈值的类别保留面板并说明。单图按所选类别分别导出，统计校正在各分类内进行。"))),
      if (id %in% c("gsea", "gsva")) conditionalPanel("input.pathway_source === 'go'",
        selectInput("go_ontology", "GO 分类", c("生物过程 · BP" = "BP", "细胞组分 · CC" = "CC",
          "分子功能 · MF" = "MF"), selected = head(initial$go_ontology, 1))),
      if (id %in% c("go", "kegg")) tagList(
        selectInput("ora_result_metric", "富集结果保留指标", c("Adjusted P value · BH" = "padj", "FDR · BH" = "FDR", "P value · 未校正" = "pvalue"), selected = initial$ora_result_metric),
        num("ora_fdr", "所选富集结果指标的上限", .05, .000001, 1, .01)),
      if (id == "kegg") conditionalPanel("input.pathway_source === 'kegg'",
        selectInput("kegg_maps", "KEGG 官网机制图",
          c("下载本次出图通路" = "displayed", "下载所有符合结果阈值的通路" = "significant", "不下载" = "off"), selected = initial$kegg_maps),
        help_note("下载官网原始 PNG 参考图，未叠加本次表达量。文件、官网链接和下载状态一同导出；全部通路模式可能需要较长时间。")),
      if (id %in% c("go", "kegg", "gsva")) tags$fieldset(class = "style-group target-pathways",
        tags$legend("目的通路"),
        pathway_entry(initial, staged),
        help_note("示例演示单列格式，正式使用请替换成当前库的名称或 ID。匹配到的通路名称默认标红，样式中可改文字和背景颜色；不改变统计、阈值或排名，匹配与是否出图另存报告。")),
      num("pathway_top", if (id == "gsea") "输出前 N 条通路曲线" else if (id == "go") "每个 GO 分类的出图条目数" else "出图条目数", 15, 1,
        if (id == "gsea") 100 else NA),
      tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":pathways"), tags$summary("基因集、通路排序与指定条目"), div(class = "details-content",
      conditionalPanel("input.pathway_source === 'custom'", selectInput("gmt_id_type", "GMT 基因标识", c("Gene Symbol" = "SYMBOL", "稳定 gene_id" = "gene_id"),
        selected = initial$gmt_id_type),
      textInput("database_version", "本地数据库版本 / 来源标记",
        value = initial$database_version, placeholder = "如 MSigDB 版本或下载日期")),
      div(class = "two-columns", num("min_set_size", "最小基因集大小", 10, 1),
          num("max_set_size", "最大基因集大小", 500, 1)),
      div(class = "two-columns",
        selectInput("gsea_sort", "通路排序指标", c("P value" = "pvalue", "Adjusted P value · BH" = "padj", "FDR · BH" = "FDR",
          if (id %in% c("go", "kegg")) c("Gene ratio" = "gene_ratio", "基因数量" = "count"),
          if (id == "gsva") c("logFC 绝对值" = "logFC")), selected = initial$gsea_sort),
        selectInput("gsea_order", "排序方向", c("从低到高" = "asc", "从高到低" = "desc"), selected = initial$gsea_order)),
      help_note("在本工作站的 BH 校正结果中，Adjusted P value 与 FDR 指向同一列。这里排列的是通路结果；前面的候选基因筛选读取上传 DEG 的实际列，两者分别记录。"),
      if (id == "gsea") textInput("pathway_id", "指定曲线通路 ID（可选）",
        initial$pathway_id, placeholder = "留空按结果选择")
      else textInput("pathway_terms", "限定出图条目 ID（高级筛选，可选）", initial$pathway_terms,
        placeholder = "多个 ID 用逗号或空格分隔"),
      help_note("参考库决定每条通路包含哪些基因。内置 GO 会自动记录注释包版本；自备 GMT 请填写下载来源和版本日期，并核对物种和基因名称格式，以便之后复现分析。" ))))
    immune_options <- if (id == "immune") tagList(
      conditionalPanel("input.immune_source === 'custom'",
        textInput("database_version", "标志基因集来源与版本", "")),
      num("immune_min_genes", "每组最少匹配基因数", 5, 2))
    general <- switch(id,
      figure_layout = num("panel_trim", "裁白容差（%）", 3, 0, 20, 1),
      wgcna = tagList(
        num("wgcna_top_genes", "高变基因数上限", 1000, 4, 5000),
        selectInput("wgcna_network_type", "共表达网络类型", c("有符号" = "signed", "无符号" = "unsigned"),
          selected = initial$wgcna_network_type),
        num("wgcna_min_module_size", "模块最少基因数", 20, 2, 5000)),
      sc_cellcomm = tagList(
        selectInput("cellcomm_group_by", "通讯分析分组列",
          c("自动识别" = "auto", "聚类" = "cluster", "分组" = "group", "条件" = "condition", "队列" = "cohort"),
          selected = initial$cellcomm_group_by),
        selectInput("cellcomm_expression_type", "通讯分析表达量类型",
          c("自动识别" = "auto", "原始计数" = "counts", "归一化表达量" = "normalized"),
          selected = initial$cellcomm_expression_type),
        num("cellcomm_min_cells", "每组最少细胞数", 3, 2),
        num("cellcomm_permutations", "细胞标签置换次数", 100, 10, 10000),
        num("cellcomm_top_pairs", "出图配体–受体对数", 20, 1, 100)),
      sankey = num("sankey_gap", "节点间隔（总流量比例）", .1, 0, .5, .02),
      venn = help_note("每行填写集合名和一个成员，同一集合内重复的成员只统计一次。图上的数字表示交集或独有成员数，圆的面积不按成员数缩放；精确成员可查看导出的数据表。"),
      kmeans = tagList(num("kmeans_k", "聚类数 K", 3, 2, 100), num("kmeans_seed", "随机种子", 1, 0, 100000),
        check("kmeans_scale", "按列标准化后聚类")),
      beeswarm = tagList(check("beeswarm_box", "叠加箱线图"), check("beeswarm_log", "使用 log10 纵轴")),
      radar = check("radar_normalize", "各指标按输入对象范围归一化至 0–1"))
    sc_controls <- NULL
    if (id %in% tb_sc_tools) {
      pick <- function(key, label, choices) tb_control_help(key, selectInput(key, label, choices, selected = initial[[key]]))
      qc_tool <- id %in% c("sc_qc", "sc_filter")
      sc_controls <- tagList(
        if (id == "sc_qc") pick("sc_cohort_mode", "队列模式", c("单队列" = "single", "多队列" = "multi")),
        if (qc_tool) tagList(
          div(class = "two-columns", num("min_genes", "最少检出基因数", 10, 0), num("min_umi", "最少 UMI", 20, 0)),
          div(class = "two-columns", num("max_mt_pct", "最大线粒体比例（%）", 20, 0, 100),
            if (id == "sc_filter") num("max_genes", "最多检出基因数（0 为不限）", 0, 0))),
        if (id == "sc_filter") tagList(
          pick("sc_doublet_method", "双细胞识别算法", c("关闭" = "none", "pANN kNN（内置）" = "pANN_kNN", "scDblFinder")),
          conditionalPanel("input.sc_doublet_method !== 'none'",
            num("sc_doublet_rate", "预期双细胞比例（0–1）", .05, 0, .99, .01))),
        if (id == "sc_umap") tagList(
          num("sc_umap_levels", "降维层数", 2, 1, 3, 1),
          conditionalPanel("input.sc_umap_levels >= 2", textInput("sc_level2_cluster", "L2 父群 ID",
            initial$sc_level2_cluster, placeholder = "留空选择细胞最多的群")),
          conditionalPanel("input.sc_umap_levels >= 3", textInput("sc_level3_cluster", "L3 父群 ID",
            initial$sc_level3_cluster, placeholder = "留空选择细胞最多的群"))),
        if (id == "sc_trajectory") textInput("sc_root_cluster", "起始细胞群", initial$sc_root_cluster),
        tags$details(class = "advanced-panel", `data-panel-key` = paste0(id, ":sc"), tags$summary("高阶算法与筛选"),
          div(class = "details-content",
            if (qc_tool) pick("sc_qc_method", "质控算法", c("基础阈值过滤" = "threshold", "MAD 自适应过滤" = "MAD")) else tagList(
              pick("sc_norm_method", "归一化算法", c("LogNormalize", "edgeR_TMM", "SCTransform")),
              pick("sc_batch_method", "批次校正算法", c("none", "limma", "Harmony")),
              pick("sc_dimred_method", "降维算法", c("UMAP", "tSNE", "PCA")),
              pick("sc_cluster_method", "聚类算法", c("Louvain", "Leiden", "Walktrap")),
              num("sc_n_pcs", "主成分数", 20, 2), num("sc_resolution", "聚类分辨率", 1, .01, 10, .1),
              num("sc_n_neighbors", "近邻数", 15, 2),
              if (id == "sc_trajectory") pick("sc_trajectory_method", "拟时序算法", c("MST_Diffusion_内置" = "MST_Diffusion", "Slingshot", "Monocle3"))))))
    }
    controls <- if (id %in% tb_sc_tools) sc_controls else tagList(if (is.null(staged) && !id %in% c(tb_general_tools, "figure_layout", "wgcna")) selectInput("species", "物种", tb_species_choices,
      selected = isolate(if (example_checked()) example_preset()$species %or% defaults$params$species else defaults$params$species)),
      stage_group_ui,
      if (id %in% c("heatmap", "custom_heatmap")) conditionalPanel(
        if (id == "heatmap") "input.heatmap_input_mode === 'standard' || input.heatmap_kind === 'annotated'" else "input.heatmap_input_mode === 'standard'",
        basic, selection) else if (id == "network") tagList(
          conditionalPanel("input.network_mode === 'deg'", basic),
          conditionalPanel("input.network_mode !== 'files'", selection)) else tagList(basic, selection),
      if (id %in% tb_heatmap_tools) tagList(
        conditionalPanel("input.heatmap_input_mode === 'targets'",
          help_note("另外上传表达矩阵，用目标基因表或通路注释选出要显示的基因。")),
        conditionalPanel("input.heatmap_input_mode === 'prefiltered'",
          help_note("直接使用筛选后的矩阵；也可搭配筛选后的 DEG 指定要显示的行。通路注释热图还需要 DEG 的统计列和对应注释。")),
        if (id != "manual_heatmap") conditionalPanel(
          if (id == "heatmap") "input.heatmap_input_mode === 'prefiltered' && input.heatmap_kind !== 'annotated'" else "input.heatmap_input_mode === 'prefiltered'",
          check("heatmap_filtered_deg", "用筛选后的 DEG 指定展示行", FALSE)),
        if (id %in% c("heatmap", "custom_heatmap")) conditionalPanel(
          if (id == "heatmap") "input.heatmap_input_mode !== 'standard' && input.heatmap_kind !== 'annotated'" else "input.heatmap_input_mode !== 'standard'",
          check("matrix_use_groups", "使用分组表（可选）", FALSE))),
      specific, heatmap_options, pathway_options, immune_options, general)
    ids <- tb_ui_ids(controls)
    if (id %in% tb_heatmap_tools) ids <- c(ids, "heatmap_input_mode")
    if (id == "network") ids <- c(ids, "network_mode")
    if (id %in% tb_pathway_tools) ids <- c(ids, "gene_id_column", "gene_name_column", "pathway_source")
    if (id %in% c("go", "kegg")) ids <- c(ids, "ora_filter_mode", "ora_p_column", "ora_effect_column", "padj", "log2fc", "direction")
    if (id == "immune") ids <- c(ids, "immune_source", "immune_terms")
    parameter_ids(unique(ids))
    controls
  })
  output$group_summary <- renderText(groups_message())
  output$figure_ready <- reactive({
    if (selected() != "figure_layout") return(FALSE)
    paths <- vapply(active_fields(), figure_input, character(1))
    length(paths) > 0L && all(file.exists(paths))
  })
  outputOptions(output, "figure_ready", suspendWhenHidden = FALSE)
  output$style_controls <- renderUI({
    req(selected() != "home")
    schema <- tb_style_schema(selected())
    pca_style <- selected() %in% c("pca", "matrix_pca")
    if (!length(schema)) return(help_note("差异分析输出统计表，本工具没有图形样式。图像设置请在火山图或热图中调整。"))
    workflow <- in_bulk_step()
    saved <- isolate(if (workflow) bulk()$stage_styles[[bulk_key()]] %or% bulk()$style %or% list() else style_cache[[selected()]] %or% list())
    baseline <- defaults$style
    if (selected() == "figure_layout") baseline$panel_paper <- "A4"
    if (selected() == "sc_umap") baseline$formats <- c("png", "svg", "tiff", "pdf")
    fields <- c(names(do.call(c, unname(schema))), "formats", "gradient")
    rendered_style <<- list(tool = selected(), workflow = workflow, defaults = baseline[fields])
    style <- utils::modifyList(baseline, saved)
    render_field <- function(name, definition) {
      id <- paste0("style_", name)
      value <- style[[name]]
      control <- switch(definition$type,
        text = textInput(id, definition$label, value, placeholder = definition$placeholder),
        number = numericInput(id, definition$label, value, min = definition$min, max = definition$max, step = definition$step),
        color = if (name %in% c("pathway_target_color", "pathway_target_fill")) div(class = "hex-color-control",
          textInput(id, definition$label, value, placeholder = if (name == "pathway_target_fill") "#FFF2CC 或 transparent" else "#C62828"),
          div(class = "hex-color-preview", `data-color-preview-for` = id,
            `data-allow-transparent` = tolower(as.character(name == "pathway_target_fill")),
            tags$span(class = "hex-color-swatch", `aria-hidden` = "true"), tags$small(class = "hex-color-code")))
          else div(class = "color-control", tags$span(class = "color-swatch", style = paste0("background:", value)), textInput(id, definition$label, value)),
        select = selectInput(id, definition$label, definition$choices, selected = value),
        flag = checkboxInput(id, definition$label, value))
      region_on <- if (pca_style) "(input.style_pca_ellipse_2d || input.style_pca_ellipse_3d)" else "input.style_pca_ellipse_2d"
      marginal_on <- if (pca_style) "(input.style_pca_marginal_2d || input.style_pca_marginal_3d)" else "input.style_pca_marginal_2d"
      condition <- if (name %in% c("pca_confidence", "pca_region_type", "pca_region_fill")) region_on
        else if (name == "pca_marginal_bins") paste(marginal_on, "&& input.style_pca_marginal_type === 'histogram'")
        else if (name == "pca_marginal_adjust") paste(marginal_on, "&& input.style_pca_marginal_type === 'density'")
        else if (name %in% c("pca_marginal_type", "pca_marginal_size", "pca_marginal_alpha")) marginal_on
        else if (name == "pca_region_color") paste(region_on, "&& input.style_pca_region_fill === 'solid'")
        else if (name == "pca_region_alpha") paste(region_on, "&& input.style_pca_region_fill !== 'outline'")
        else if (name %in% c("legend_direction", "legend_align", "legend_ncol", "legend_text_size", "legend_title_size", "legend_key_size", "legend_gap", "legend_key_spacing")) "input.style_legend_position !== 'none'"
        else if (selected() == "figure_layout" && name %in% c("width", "height")) "input.style_panel_paper === 'custom'"
        else if (name == "panel_orientation") "input.style_panel_paper !== 'custom'"
        else if (name %in% c("enrichment_orientation", "enrichment_bar_width", "enrichment_bar_length")) "input.style_enrichment_kind !== 'dot'"
        else if (name %in% c("enrichment_size_min", "enrichment_size_max")) "input.style_enrichment_kind !== 'bar'" else if (name %in% c("network_low", "network_mid", "network_high")) "input.style_network_color_by === 'auto' || input.style_network_color_by === 'log2FC'" else if (name == "network_node_color") "input.style_network_color_by !== 'log2FC'" else if ((name == "network_label_top" || (selected() == "network" && name == "label_size"))) "input.style_network_labels" else NULL
      explanation <- switch(name,
        pathway_target_fill = "仅铺在目的通路名称后面。填 # 加 6 位十六进制色，如 #FFF2CC；transparent 表示不填充。",
        pathway_target_color = "仅改变目的通路名称的文字。填 # 加 6 位十六进制色，如 #C62828。",
        pca_marginal_2d = if (pca_style) "在上方显示 PC1、右侧显示 PC2 的分组投影，沿用散点配色和坐标范围。修改后可仅重绘。"
          else "在得分图上方和右侧显示相应坐标轴的分组投影。",
        pca_marginal_3d = "在三维图侧边分别显示 PC1、PC2、PC3 的一维分布；需要已有 PC3 坐标。",
        pca_marginal_type = "密度按组归一化，不表示样本数；直方图使用各组共用的分箱，显示样本数。少量或恒定取值组仅以刻线表示密度投影位置。",
        pca_marginal_adjust = if (pca_style) "以该主成分全体样本计算共同带宽，再乘此系数。较大时曲线更平滑，较小时保留更多局部起伏。"
          else "各组共用同一带宽。调大系数可使密度曲线更平滑。",
        pca_marginal_bins = if (pca_style) "同一主成分的所有分组共用这些分箱，便于比较。分箱越多，柱子越窄。"
          else "同一坐标轴上的各组共用分箱。分箱越多，柱子越窄。",
        pca_marginal_size = "设为 0.25 时，边缘区域约为主图相应方向尺寸的四分之一。画布尺寸保持使用当前设置。",
        heat_cell_width = "设置每一列色块的宽度，填 0 由程序自动安排。宽度合计超过画布时会缩回可用范围，请配合画布尺寸调整。",
        heat_cell_height = "设置每一行色块的高度，填 0 自动安排。行很多时，可增大画布高度；很小的色块会自动缩小文字以避免重叠。",
        show_row_tree = "显示基因或条目的相似关系分支。请先在分析设置里启用行聚类；隐藏树后仍保留已有排列。",
        show_column_tree = "显示样本相似关系的分支。需先启用列聚类；按组聚类时，每一组有自己的分支。",
        reverse_rows = "把行的阅读方向上下颠倒。表达数值、基因名称和注释会一起调整。",
        reverse_columns = "把列的阅读方向左右颠倒。样本名称、分组条和图形内容会同步调整。",
        enrichment_bar_width = "统一调整所有柱子的粗细，数值越大，柱子越粗。各条目的真实比例保持原样。",
        enrichment_bar_length = "调整最长一条柱子占数值轴的比例。较小的百分比会留下更多空白，所有柱子按同一尺度变化，统计值保持原样。",
        z_limit = "控制热图颜色变化到哪一个数值达到最深。超过范围的值使用端点颜色，作图原始数据会完整保留。",
        legend_position = "选择图例放在主图哪一边，或隐藏图例。图例会占用独立空间，以减少与主图相互遮挡。",
        legend_direction = "单独控制图例项是横排还是竖排，不受图例所在方位限制。",
        legend_ncol = "指定图例分几列排列，填 0 由程序按方向自动排布。",
        legend_gap = "调整图例与主图坐标区之间的距离（毫米）。",
        legend_key_spacing = "调整图例中各个条目之间的间距（毫米）。",
        plot_margin = "调整整张图形四周留白宽度（毫米）。",
        panel_margin = "调整组图四周页边距占画布的比例（%）。",
        panel_gap_x = "调整同一行相邻子图之间的水平间距（%）。",
        panel_gap_y = "调整相邻行子图之间的垂直间距（%）。",
        legend_text_size = "调整图例中每个名称的字号。分组名或条目名很长时，可配合图例位置和画布尺寸调整。",
        term_wrap = "通路名称每行最多显示的字符数。调小会换成更多行，调大则名称横向更长。",
        NULL)
      control <- tb_control_help(id, control, explanation)
      if (name == "panel_rows") control <- tagList(control, uiOutput("paper_preview"))
      if (is.null(condition)) control else conditionalPanel(condition, control)
    }
    render_section <- function(group) tags$fieldset(class = "style-group",
      tags$legend(group), div(class = if (group == "目的通路标记") "pathway-color-fields" else "two-columns",
        lapply(names(schema[[group]]), function(name) render_field(name, schema[[group]][[name]]))))
    submenu_groups <- intersect(names(schema), c("图例", "间距与边距"))
    basic_groups <- setdiff(names(schema), submenu_groups)
    formats_ui <- checkboxGroupInput("style_formats", "导出格式", c("PNG" = "png", "SVG" = "svg", "TIFF" = "tiff", "PDF" = "pdf"),
      selected = style$formats, inline = TRUE)
    basic_ui <- tagList(if (selected() != "figure_layout") tb_palette_ui(style),
      lapply(basic_groups, render_section), formats_ui)
    if (!length(submenu_groups)) return(basic_ui)
    tabsetPanel(id = "style_submenu", type = "tabs",
      tabPanel("图形与配色", basic_ui),
      tabPanel("图例与排版微调", lapply(submenu_groups, render_section)))
  })

  output$paper_preview <- renderUI({
    req(selected() == "figure_layout")
    fields <- active_fields()
    req(length(fields))
    style <- defaults$style
    for (name in c("panel_paper", "panel_orientation", "width", "height", "panel_rows")) {
      style[[name]] <- input[[paste0("style_", name)]] %or% style[[name]]
    }
    style$panel_weights <- vapply(fields, function(key) (input[[paste0("weight_", key)]] %or% 100) / 100, numeric(1))
    tryCatch({
      paper <- tb_figure_paper(style)
      req(is.finite(paper$width), is.finite(paper$height), paper$width > 0, paper$height > 0)
      panels <- tb_figure_positions(list(images = rep(list(list(crop = c(0, 0, 4, 3))), length(fields))), paper)
      height <- 100 * paper$height / paper$width
      tags$figure(class = "paper-preview",
        tags$svg(viewBox = paste(0, 0, 100, height), role = "img", `aria-label` = "纸张分栏预览",
          tags$rect(x = 0, y = 0, width = 100, height = height, fill = "white", stroke = "#9B9789"),
          lapply(seq_len(nrow(panels)), function(i) {
            p <- panels[i, ]
            tags$g(tags$rect(x = p$x * 100, y = p$y * height, width = p$width * 100,
              height = p$height * height, fill = "#E6EAE1", stroke = "#637266", `stroke-width` = .4),
              tags$text(x = (p$x + p$width / 2) * 100, y = (p$y + p$height / 2) * height,
                `text-anchor` = "middle", `dominant-baseline` = "middle", `font-size` = 5, i))
          })),
        tags$figcaption("分栏示意 · 实际排版按裁切后的图片比例调整"))
    }, error = function(e) {
      if (inherits(e, "shiny.silent.error")) return(NULL)
      div(class = "field-help", role = "alert", conditionMessage(e))
    })
  })

  cache_base <- file.path(app_root, "results", "toolbox", "bulk-cache")
  dir.create(cache_base, recursive = TRUE, showWarnings = FALSE)
  cache_dir <- tempfile("flow-", tmpdir = cache_base)
  dir.create(cache_dir)
  cache_prefix <- paste0("bulk-cache-", substr(session$token, 1, 12))
  addResourcePath(cache_prefix, cache_dir)
  gallery <- reactiveVal(list())
  gallery_mode <- reactiveVal("review")
  gallery_panel <- reactiveVal("")
  auto_panel_count <- reactiveVal(NA_integer_)
  gallery_step <- reactiveVal("")
  flow_draft <- reactiveVal(NULL)
  sc_mindmap_draft <- reactiveVal(NULL)
  sc_mindmap_active <- reactiveVal(FALSE)
  sc_order <- reactiveVal(NULL)
  setup_record <- reactiveVal(NULL)
  sc_graph <- reactiveVal(NULL)
  sc_png <- reactiveVal(NULL)
  flow_plan <- reactiveVal(tb_read_settings(app_root)$workflow_preset %or% tb_flow_nodes())
  clear_bulk_cache <- function() {
    parent <- normalizePath(dirname(cache_dir), winslash = "/", mustWork = TRUE)
    if (!identical(parent, normalizePath(cache_base, winslash = "/", mustWork = TRUE))) stop("缓存边界校验失败。")
    files <- list.files(cache_dir, full.names = TRUE)
    if (length(files)) unlink(files, recursive = TRUE)
    gallery(list())
  }
  cache_collect <- function(directory, step) {
    files <- list.files(file.path(directory, "outputs"), pattern = "[.]png$", recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
    items <- isolate(gallery())
    for (file in files) {
      key <- digest::digest(normalizePath(file, winslash = "/"), algo = "md5")
      target <- file.path(cache_dir, paste0(key, ".png"))
      if (!file.copy(file, target, overwrite = TRUE)) stop("无法保存流程图片缓存。")
      items[[key]] <- list(id = key, tool = tb_job_request(directory)$tool, step = step, name = basename(file), path = target,
        size = unname(file.info(target)$size), favorite = isTRUE(items[[key]]$favorite))
    }
    gallery(items)
  }
  show_bulk_gallery <- function(mode, panel = "") {
    gallery_mode(mode); gallery_panel(panel); gallery_step(bulk_key())
    nodes <- tb_flow_nodes(bulk())
    ids <- vapply(nodes, `[[`, character(1), "id")
    labels <- paste(seq_along(nodes), vapply(nodes, function(x) catalog$title[match(x$tool, catalog$id)], character(1)))
    showModal(modalDialog(title = if (mode %in% c("review", "star")) "哪些图片值得保留关注？" else "从本次自动化流程挑选", size = "l",
      if (!mode %in% c("review", "star")) tagList(
        div(class = "bulk-gallery-stages", paste(labels, collapse = " → ")),
        selectInput("gallery_step", "分析步骤", c("全部" = "all",
          if (!is.null(bulk()$mindmap_png) && file.exists(bulk()$mindmap_png)) c("0 流程思维导图" = "__mindmap__"),
          stats::setNames(ids, labels))),
        checkboxInput("gallery_favorites", "只看感兴趣的图片", FALSE),
        selectInput("gallery_sort", "排序", c("文件大小：从大到小" = "desc", "文件大小：从小到大" = "asc"))),
      uiOutput("bulk_gallery_images"),
      footer = if (mode == "review") tagList(modalButton("返回"), actionButton("bulk_gallery_continue", "完成选择，进入下一步")) else modalButton("关闭")))
  }
  output$bulk_gallery_images <- renderUI({
    items <- gallery()
    if (gallery_mode() %in% c("review", "star")) {
      items <- Filter(function(x) identical(x$step, gallery_step()), items)
    } else items <- Filter(function(x) (!isTRUE(input$gallery_favorites) || x$favorite) &&
      ((input$gallery_step %or% "all") == "all" || identical(x$step, input$gallery_step)), items)
    if (!length(items)) return(div(class = "empty-small", if (gallery_mode() %in% c("review", "star")) "本步骤没有可选的 PNG，请返回检查当前任务输出。"
      else "当前筛选下没有图片。可取消感兴趣筛选或切换分析步骤。"))
    order <- order(vapply(items, `[[`, numeric(1), "size"), decreasing = !identical(input$gallery_sort, "asc"))
    div(class = "bulk-gallery", lapply(items[order], function(x) {
      tool_label <- if (identical(x$tool, "sc_workflow")) "流程思维导图" else catalog$title[match(x$tool, catalog$id)]
      tags$button(type = "button", class = "bulk-gallery-item", `data-gallery-image` = x$id,
        `data-help` = if (gallery_mode() %in% c("review", "star")) "点击切换图片星标。" else "点击将这张图片填入当前组图位置。",
        `aria-pressed` = tolower(as.character(x$favorite)),
        tags$img(src = paste0("/", cache_prefix, "/", basename(x$path)), alt = x$name),
        tags$span(class = paste("gallery-star", if (x$favorite) "favorite"), HTML('<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m12 2 3 6 7 1-5 5 1 7-6-3-6 3 1-7-5-5 7-1z"/></svg>')),
        tags$span(paste(tool_label, x$name, paste0(round(x$size / 1024), " KB"))))
    }))
  })
  observeEvent(input$gallery_image, {
    items <- gallery(); item <- items[[input$gallery_image]]; req(item, bulk_active())
    if (gallery_mode() %in% c("review", "star")) {
      item$favorite <- !item$favorite; items[[item$id]] <- item; gallery(items)
    } else {
      field <- gallery_panel(); req(field %in% active_fields(), selected() == "figure_layout")
      updateCheckboxInput(session, "panel_auto_favorites", value = FALSE)
      path_cache[[field]] <- item$path
      upload_paths[[field]] <- NULL
      session$sendCustomMessage("upload-state", list(key = field, name = item$name))
      updateTextInput(session, paste0("path_", field), value = item$path)
      removeModal(); showNotification(paste("已添加", item$name))
    }
  })
  observeEvent(input$bulk_pick_panel, {
    req(in_bulk_step(), selected() == "figure_layout", input$bulk_pick_panel %in% active_fields())
    show_bulk_gallery("pick", input$bulk_pick_panel)
  })
  observeEvent(bulk_active(), {
    if (!bulk_active()) {
      save_bulk_progress(); clear_bulk_cache(); bulk(NULL)
      rm(list = ls(bulk_jobs), envir = bulk_jobs)
    }
  }, ignoreInit = TRUE)
  observeEvent(input$platform_project, {
    if (identical(input$platform_project, "biomethod") && bulk_active()) bulk_active(FALSE)
  })
  session$onSessionEnded(function() {
    if (isTRUE(tryCatch(isolate(save_current_flow(automatic = TRUE)), error = function(e) FALSE))) clear_bulk_cache()
    if (dir.exists(cache_dir) && !length(list.files(cache_dir, all.files = TRUE, no.. = TRUE))) unlink(cache_dir, recursive = TRUE)
    removeResourcePath(cache_prefix)
  })
  observeEvent(input$ppi_cache_image, {
    req(bulk_active(), bulk_step() == "network")
    value <- input$ppi_cache_image
    if (!is.character(value) || length(value) != 1L || nchar(value) > 20000000L || !startsWith(value, "data:image/png;base64,")) return()
    bytes <- base64enc::base64decode(sub("^data:image/png;base64,", "", value))
    if (length(bytes) < 8 || !identical(as.integer(bytes[1:8]), c(137L,80L,78L,71L,13L,10L,26L,10L))) return()
    key <- paste0("ppi-", format(Sys.time(), "%H%M%OS6")); key <- gsub("[^a-zA-Z0-9-]", "", key)
    path <- file.path(cache_dir, paste0(key, ".png")); writeBin(bytes, path)
    items <- gallery(); items[[key]] <- list(id = key, tool = "network", step = bulk_key(), name = "ppi_edited.png", path = path,
      size = length(bytes), favorite = TRUE); gallery(items)
    showNotification("PPI 精细编辑图片已加入本次流程缓存。")
  })
  output$download_bulk_all <- downloadHandler(
    filename = function() paste0(basename(project_folder()), "_", format(Sys.time(), "%Y%m%d%H%M%S", tz = "Asia/Shanghai"), ".zip"),
    content = function(file) {
      tb_bulk_archive(req(bulk()), as.list(bulk_jobs), gallery(), file,
        include_reproduce = tb_read_settings(app_root)$include_reproduce)
    })

  bulk_jobs <- new.env(parent = emptyenv())
  save_bulk_progress <- function() {
    tryCatch({
      isolate({
        flow <- bulk()
        if (!is.null(flow)) { flow$uploads <- upload_library(); tb_flow_save(app_root, flow, as.list(bulk_jobs), gallery()) }
      })
      TRUE
    }, error = function(e) {
      showNotification(paste("流程保存失败：", conditionMessage(e)), type = "error", duration = NULL)
      FALSE
    })
  }
  observeEvent(list(bulk(), gallery()), save_bulk_progress(), ignoreInit = TRUE)
  restore_flow <- function(saved) {
    req(saved, !identical(saved$active, FALSE))
    if (!is.null(job()) && job()$process$is_alive() &&
        !job()$directory %in% vapply(saved$jobs, `[[`, character(1), "directory")) {
      showNotification("请等待当前任务完成，或取消后恢复其他流程。", type = "warning")
      return(invisible(NULL))
    }
    flow <- saved$flow
    upload_library(flow$uploads %or% list())
    if (!is.null(flow$group_choices)) group_choices(flow$group_choices)
    group_columns(flow$group_columns %or% character())
    groups_message(flow$groups_message %or% "")
    metab_group_source(flow$metab_group_source)
    if (!is.null(flow$phase)) {
      setup_record(flow$id)
      for (key in names(input_meta)) path_cache[[key]] <- flow$inputs[[key]] %or% ""
      bulk_active(FALSE)
      sc_mindmap_draft(if (flow$phase %in% c("graph", "order")) flow else NULL)
      sc_mindmap_active(flow$phase %in% c("graph", "order"))
      sc_graph(flow$graph)
      sc_png(flow$graph_png)
      sc_order(if (flow$phase == "order") flow$order_nodes else NULL)
      choose_tool(flow$kind)
      restore_form(flow$form)
      if (identical(flow$phase, "bulk_plan")) {
        flow_draft(flow); flow_plan(flow$plan_nodes)
        show_bulk_plan(flow, flow$plan_mode, flow$plan_preset)
      }
      return(invisible(NULL))
    }
    clear_bulk_cache(); rm(list = ls(bulk_jobs), envir = bulk_jobs)
    for (key in names(saved$jobs)) if (dir.exists(saved$jobs[[key]]$directory))
      bulk_jobs[[key]] <- tb_restored_job(saved$jobs[[key]])
    items <- saved$gallery
    for (key in names(items)) {
      target <- file.path(cache_dir, paste0(key, ".png"))
      if (!file.copy(items[[key]]$path, target, overwrite = TRUE)) stop("流程图片缺失：", items[[key]]$name)
      items[[key]]$path <- target
    }
    gallery(items)
    for (key in names(saved$jobs)) if (identical(tb_read_status(saved$jobs[[key]]$directory)$status, "completed"))
      cache_collect(saved$jobs[[key]]$directory, key)
    open_bulk_step(flow)
    if (is.null(flow$stage_forms[[bulk_key()]]) && (is.null(flow$form_step) || identical(flow$form_step, bulk_key())))
      restore_form(flow$form)
    showNotification("已恢复上次流程、参数和选图。")
  }
  restore_form <- function(form) {
    session$onFlushed(function() session$sendCustomMessage("restore-flow-form", form %or% list()), once = TRUE)
  }
  active_record <- function(kind) {
    records <- Filter(function(x) !identical(x$active, FALSE) &&
      identical(x$flow$kind %or% "bulk", kind), tb_flow_records(app_root))
    if (length(records)) records[[1L]] else NULL
  }
  pending_workflow <- reactiveVal(NULL)
  fresh_workflow <- function(kind, blank = FALSE) {
    bulk_active(FALSE)
    sc_order(NULL); sc_graph(NULL); sc_png(NULL); sc_mindmap_active(FALSE); sc_mindmap_draft(NULL)
    setup_record(NULL); flow_draft(NULL)
    detected <- auto_paths()
    for (key in names(input_meta)) {
      path_cache[[key]] <- if (!blank && key %in% names(detected)) unname(detected[key]) else ""
      upload_paths[[key]] <- NULL
    }
    groups_message(""); metab_group_source(NULL)
    group_choices(unique(c(defaults$params$control, defaults$params$treatment)))
    group_columns(character())
    choose_tool(kind)
    if (file.exists(path_cache[["groups"]] %or% "")) session$onFlushed(function() refresh_groups(), once = TRUE)
  }
  open_workflow <- function(kind) {
    if (bulk_active() && identical(bulk()$kind %or% "bulk", kind)) return()
    if (bulk_active()) { save_current_flow(); bulk(NULL); bulk_active(FALSE) }
    if (identical(selected(), kind) && !bulk_active()) return()
    saved <- active_record(kind)
    if (is.null(saved)) return(fresh_workflow(kind))
    pending_workflow(saved)
    showModal(modalDialog(title = "你有正在进行的分析，是否继续？",
      footer = tagList(actionButton("flow_resume_no", "否", class = "secondary-button"),
        actionButton("flow_resume_yes", "是", class = "primary-button"))))
  }
  observeEvent(input$flow_resume_yes, {
    saved <- req(pending_workflow()); removeModal(); restore_flow(saved)
  })
  observeEvent(input$flow_resume_no, {
    saved <- req(pending_workflow()); removeModal()
    tb_flow_discard(app_root, saved); history_tick(history_tick() + 1L)
    upload_library(list())
    fresh_workflow(saved$flow$kind %or% "bulk", blank = TRUE)
  })
  observeEvent(input$bulk_resume, restore_flow(req(active_record(selected()))))
  observeEvent(input$flow_history_resume, {
    records <- Filter(function(x) identical(x$flow$id, input$flow_history_resume) &&
      !identical(x$active, FALSE), tb_flow_records(app_root))
    if (length(records)) { removeModal(); restore_flow(records[[1L]]) }
  })
  capture_form <- function() {
    ids <- unique(c(names(defaults$params), paste0("style_", names(defaults$style)),
      "style_gradient", "style_formats", "go_ontology_multi", "panel_auto_favorites",
      paste0("weight_", panel_keys), "bulk_palette", "sc_palette", "metab_palette",
      "sc_mindmap_mode", "sc_annotation_hint", "bulk_min_count", "bulk_min_samples", "bulk_fit_type",
      "bulk_batch", "bulk_covariates", "bulk_go", "bulk_kegg", "bulk_gsea", "bulk_gsva",
      "bulk_custom", "bulk_gmt_version", "bulk_gmt_id", example_key()))
    Filter(Negate(is.null), stats::setNames(lapply(ids, function(id) input[[id]]), ids))
  }
  capture_active_flow <- function() {
    flow <- bulk()
    spec <- tryCatch(collect_spec(), error = function(e) {
      # A draft may contain incomplete parameters. Preserve the editable values.
      base <- tb_bulk_spec(flow, selected(), defaults)
      base$params <- read_params(base$params, parameter_ids())
      fields <- setdiff(active_fields(), names(comparison_fields))
      base$inputs <- utils::modifyList(base$inputs, stats::setNames(lapply(fields, read_input), fields))
      base$comparison_inputs <- capture_comparison(base)
      for (field in names(base$style)) base$style[[field]] <- input[[paste0("style_", field)]] %or% base$style[[field]]
      base
    })
    key <- bulk_key()
    flow$stage_params[[key]] <- spec$params
    flow$stage_styles[[key]] <- spec$style
    flow$stage_comparison_inputs[[key]] <- spec$comparison_inputs
    flow$stage_comparison_selection[[key]] <- comparison_selected()
    flow$stage_inputs[[key]] <- NULL
    base <- tb_bulk_spec(flow, selected(), defaults)
    flow$stage_inputs[[key]] <- spec$inputs[names(spec$inputs)[vapply(names(spec$inputs), function(field)
      !identical(spec$inputs[[field]], base$inputs[[field]]), logical(1))]]
    flow$kind <- flow$kind %or% "bulk"

    flow$stage_forms[[key]] <- capture_form()
    flow$form_step <- key
    flow
  }
  save_current_flow <- function(automatic = FALSE) {
    kind <- selected()
    if (automatic && !bulk_active() && kind %in% c("bulk", "sc_workflow", "metabolomics") &&
        !sc_mindmap_active() && is.null(flow_draft()) && is.null(setup_record()) &&
        !any(vapply(active_fields(), function(key) nzchar(read_input(key)), logical(1)))) return(invisible(TRUE))
    if (bulk_active() && in_bulk_step()) {
      flow <- capture_active_flow()
    } else if (kind %in% c("bulk", "sc_workflow", "metabolomics")) {
      flow <- sc_mindmap_draft() %or% list(id = setup_record() %or% basename(tempfile("flow-")), kind = kind, step = 1L,
        inputs = stats::setNames(lapply(active_fields(), read_input), active_fields()))
      if (kind == "bulk" && !is.null(flow_draft())) {
        flow <- flow_draft()
        flow$plan_mode <- input$flow_plan_mode
        flow$plan_nodes <- flow_plan()
        flow$plan_preset <- input$flow_save_preset
        flow$phase <- "bulk_plan"
      } else flow$phase <- if (!is.null(sc_order())) "order" else if (sc_mindmap_active()) "graph" else "setup"
      setup_record(flow$id)
      flow$graph <- sc_graph(); flow$graph_png <- sc_png(); flow$order_nodes <- sc_order()
    } else return(invisible(TRUE))
    flow$form <- capture_form()
    if (!bulk_active()) {
      flow$group_choices <- group_choices()
      flow$group_columns <- group_columns()
    }
    flow$groups_message <- groups_message()
    flow$metab_group_source <- metab_group_source()
    flow$uploads <- upload_library()
    tb_flow_save(app_root, flow, as.list(bulk_jobs), gallery(), force = TRUE)
    history_tick(history_tick() + 1L)
    invisible(TRUE)
  }
  exit_saved_flow <- function() {
    if (save_current_flow()) {
      bulk(NULL); bulk_active(FALSE); flow_draft(NULL); sc_order(NULL); sc_graph(NULL); sc_png(NULL)
      choose_tool("home")
    }
  }
  .bw_exit_savers[[session$token]] <- function() save_current_flow(automatic = TRUE)
  session$onSessionEnded(function() {
    if (exists(session$token, .bw_exit_savers, inherits = FALSE)) rm(list = session$token, envir = .bw_exit_savers)
  })
  observeEvent(input$sc_mindmap_live, {
    if (sc_mindmap_active() && is.null(sc_order())) sc_graph(input$sc_mindmap_live)
  })
  observeEvent(input$save_flow_plan, { removeModal(); exit_saved_flow() })
  observeEvent(input$save_flow_exit, tryCatch(exit_saved_flow(), error = function(e)
    showNotification(conditionMessage(e), type = "error")))
  observeEvent(input$sc_mindmap_save_draft, {
    sc_graph(input$sc_mindmap_save_draft$graph)
    sc_png(input$sc_mindmap_save_draft$png)
    exit_saved_flow()
  })

  sc_setup_ui <- function() {
    draft <- isolate(sc_mindmap_draft())
    mindmap_checked <- !is.null(draft)
    div(class = "workspace tool-workspace",
      div(class = "tool-header", h1("单细胞转录组",
        `data-help` = "从队列质控和细胞过滤到差异、通路、网络与免疫浸润。", tabindex = "0")),
      div(class = "panel", uiOutput("input_controls"),
        div(class = "two-columns",
          selectInput("species", "物种", tb_species_choices,
            selected = draft$params$species %or% defaults$params$species),
          tb_control_help("sc_mindmap_group_by", group_column_ui(draft$params %or% defaults$params))),
        div(class = "two-columns",
          selectInput("control", "对照组", c("未选择" = "", isolate(group_choices())),
            selected = draft$params$control %or% ""),
          selectInput("treatment", "实验组", c("未选择" = "", isolate(group_choices())),
            selected = draft$params$treatment %or% "")),
        div(class = "group-refresh", actionButton("refresh_groups", "读取当前分组", class = "small-button"),
          textOutput("group_summary", inline = TRUE)),
        tb_control_help("sc_annotation_hint", textInput("sc_annotation_hint", "注释说明（可选）",
          value = draft$annotation_hint %or% "", placeholder = "如：按 condition 比较，关注 T 细胞亚群")),
        selectInput("sc_palette", "本次流程科研配色（必选）", names(tb_palettes()),
          selected = draft$palette_name %or% (if (saved_project$palette_preset != "default") saved_project$palette_preset)),
        tb_control_help("sc_mindmap_mode", checkboxInput("sc_mindmap_mode", "以思维导图呈现（Beta）", value = mindmap_checked)),
        actionButton("save_flow_exit", "保存并退出", class = "secondary-button"),
        actionButton("sc_start", if (mindmap_checked) "进入下一步" else "进入第一步", class = "primary-button"),
        if (!is.null(tb_flow_load(app_root))) actionButton("bulk_resume", "恢复上次自动化分析")))
  }
  observeEvent(input$sc_mindmap_mode, {
    req(selected() == "sc_workflow", !isTRUE(sc_mindmap_active()))
    updateActionButton(session, "sc_start", label = if (isTRUE(input$sc_mindmap_mode)) "进入下一步" else "进入第一步")
  }, ignoreInit = TRUE)
  sc_mindmap_ui <- function() {
    ordered_cats <- c("单细胞组学", "表达与差异", "热图与注释", "通路与网络", "临床分析", "通用绘图")
    cats <- c(intersect(ordered_cats, unique(catalog$category)), setdiff(unique(catalog$category), ordered_cats))
    bootstrap_json <- jsonlite::toJSON(list(
      catalog = lapply(seq_len(nrow(catalog)), function(i) list(
        id = catalog$id[i],
        title = catalog$title[i],
        category = catalog$category[i]
      )),
      categories = cats,
      graph = isolate(sc_graph()),
      scTemplate = lapply(tb_sc_steps, function(id) list(
        tool = id,
        title = catalog$title[match(id, catalog$id)]
      ))
    ), auto_unbox = TRUE)
    div(class = "workspace tool-workspace",
      div(class = "tool-header",
        h1("单细胞流程思维导图（Beta）",
          `data-help` = "从下端组件库拖拽或点击添加节点到上方点阵画布，连出有向箭头并选择方向后确认排序。",
          tabindex = "0")),
      div(class = "sc-mindmap-shell",
        tags$script(type = "application/json", class = "sc-mindmap-bootstrap", HTML(gsub("<", "\\u003c", bootstrap_json, fixed = TRUE))),
        div(class = "sc-mindmap-toolbar",
          div(class = "sc-mindmap-toolbar-group",
            div(class = "sc-mindmap-note-wrap",
              tags$input(type = "text", id = "sc-mindmap-note-input", class = "sc-mindmap-note-input",
                placeholder = "选中节点后填写简短备注", disabled = "disabled", `aria-label` = "节点备注"))),
          div(class = "sc-mindmap-toolbar-group",
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-connect-mode` = "true",
              `aria-pressed` = "false", `data-help` = "开启后依次点击源节点与目标节点即可连线；也可直接拖动节点右侧方点。", "连线模式"),
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-delete` = "true",
              disabled = "disabled", "删除选中"),
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-fit` = "true", "适应视角"),
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-template` = "true", "载入默认模板"),
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-clear` = "true", "清空画布"),
            tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-preview` = "true", "导出预览"))),
        div(id = "sc-mindmap-error", class = "sc-mindmap-error", role = "alert", hidden = "hidden"),
        div(class = "sc-mindmap-canvas-wrap", `data-no-translate` = "",
          div(class = "sc-mindmap-canvas-empty", "从下方组件库拖拽或点击添加节点；拖动输出端或使用连线模式连接后续步骤"),
          tags$svg(class = "sc-mindmap-edges", `aria-hidden` = "true",
            tags$defs(
              tags$marker(id = "sc-mindmap-arrow", viewBox = "0 0 10 10", refX = "9", refY = "5",
                markerWidth = "7", markerHeight = "7", orient = "auto-start-reverse",
                tags$path(d = "M 0 1 L 10 5 L 0 9 z", fill = "#09090B"))),
            tags$g(class = "sc-mindmap-edge-layer"),
            tags$path(class = "sc-mindmap-edge-preview", hidden = "hidden", d = "")),
          div(class = "sc-mindmap-node-layer"),
          div(class = "sc-mindmap-canvas-meta", "0 节点 · 0 连线 · 100%")),
        div(class = "sc-mindmap-library",
          div(class = "sc-mindmap-categories", role = "tablist", `aria-label` = "工具分类"),
          div(class = "sc-mindmap-palette-grid")),
        div(class = "sc-mindmap-footer",
          tags$button(type = "button", id = "sc_mindmap_save", class = "secondary-button", "保存并退出"),
          tags$button(type = "button", id = "sc_mindmap_back", class = "secondary-button", "返回输入设置"),
          tags$button(type = "button", id = "sc_mindmap_confirm", class = "primary-button", "确认导图草稿")),
        div(class = "sc-mindmap-preview-backdrop", hidden = "hidden",
          div(class = "sc-mindmap-preview-dialog", role = "dialog", `aria-modal` = "true", `aria-label` = "导图 PNG 预览",
            div(class = "sc-mindmap-preview-head",
              h3("导图 PNG 预览"),
              tags$button(type = "button", class = "sc-mindmap-btn", `data-mindmap-preview-close` = "true", "关闭")),
            tags$img(class = "sc-mindmap-preview-img", alt = "单细胞流程思维导图预览"),
            div(class = "sc-mindmap-toolbar-group",
              tags$a(class = "btn secondary-button", download = "workflow_mindmap.png",
                `data-mindmap-preview-download` = "true", "下载预览 PNG"))))))
  }
  observeEvent(input$sc_start, tryCatch({
    req(selected() == "sc_workflow", is.null(job()) || !job()$process$is_alive())
    paths <- stats::setNames(lapply(active_fields(), read_input), active_fields())
    if (!file.exists(paths$matrix)) stop("请上传单细胞表达矩阵。")
    if (nzchar(paths$groups %or% "") && !file.exists(paths$groups)) stop("细胞分组与注释表格文件不存在。")
    palette <- tb_palette_style(input$sc_palette)
    if (is.null(palette)) stop("请先选择本次流程的科研配色。")
    group_by <- input$sc_deg_group_by %or% defaults$params$sc_deg_group_by
    info <- if (file.exists(paths$groups %or% "")) group_data(paths, group_by, TRUE)
    choices <- info$choices %or% character()
    if (identical(group_by, "auto") && length(choices) >= 2L) group_by <- info$schema$group
    pair <- group_pair(choices, input$control, input$treatment)
    flow <- list(id = setup_record() %or% basename(tempfile("flow-")), kind = "sc_workflow", style = palette,
      palette_name = input$sc_palette, step = 1L, furthest = 1L, nodes = tb_flow_nodes_from_tools(tb_sc_steps),
      stage_params = list(), group_choices = choices, group_columns = group_columns(),
      inputs = paths, params = list(species = input$species %or% defaults$params$species,
        min_count = defaults$params$min_count, sc_deg_group_by = group_by,
        control = pair[["control"]], treatment = pair[["treatment"]]),
      annotation_hint = trimws(input$sc_annotation_hint %or% ""),
      terms = list(), custom = FALSE,
      synthetic = FALSE, approved = list(), skipped = list(), project_name = basename(project_folder()))
    if (isTRUE(input$sc_mindmap_mode)) {
      flow$nodes <- NULL
      sc_mindmap_draft(flow)
      sc_mindmap_active(TRUE)
      return(invisible(NULL))
    }
    sc_mindmap_draft(NULL)
    sc_mindmap_active(FALSE)
    clear_bulk_cache(); rm(list = ls(bulk_jobs), envir = bulk_jobs)
    open_bulk_step(flow); save_bulk_progress()
  }, error = function(e) showNotification(conditionMessage(e), type = "error")))
  observeEvent(input$sc_mindmap_back, {
    req(selected() == "sc_workflow", isTRUE(sc_mindmap_active()))
    sc_mindmap_active(FALSE)
  })
  observeEvent(input$sc_mindmap_submit, tryCatch({
    req(selected() == "sc_workflow", isTRUE(sc_mindmap_active()))
    payload <- input$sc_mindmap_submit
    nodes <- tb_graph_nodes(payload$graph, catalog$id)
    sc_graph(payload$graph)
    sc_png(payload$png)
    sc_order(nodes)
  }, error = function(e) showNotification(conditionMessage(e), type = "error")))
  sc_order_ui <- function() {
    nodes <- sc_order()
    edges <- isolate(sc_graph())$edges
    div(class = "workspace tool-workspace", div(class = "tool-header", h1("确认分析执行顺序（手动排序）")),
      div(class = "panel",
        tags$ol(class = "flow-plan-editor", lapply(seq_along(nodes), function(i) {
          node <- nodes[[i]]
          targets <- vapply(Filter(function(edge) identical(edge$from, node$graph_id), edges), `[[`, character(1), "to")
          titles <- vapply(Filter(function(n) n$graph_id %in% targets, nodes), `[[`, character(1), "title")
          tags$li(span(paste(i, node$title)),
            span(node$note, if (length(titles)) paste(" → ", paste(titles, collapse = "、"))),
            tags$button(type = "button", class = "small-button", `data-sc-order` = i, `data-sc-delta` = -1, disabled = if (i == 1L) "disabled", "上移"),
            tags$button(type = "button", class = "small-button", `data-sc-order` = i, `data-sc-delta` = 1, disabled = if (i == length(nodes)) "disabled", "下移"))
        })),
        actionButton("save_flow_exit", "保存并退出", class = "secondary-button"),
        actionButton("sc_order_back", "返回导图修改", class = "secondary-button"),
        actionButton("sc_order_confirm", "确认顺序并进入第 1 步", class = "primary-button")))
  }
  observeEvent(input$sc_order_move, {
    nodes <- req(sc_order())
    i <- as.integer(input$sc_order_move$i)
    j <- i + as.integer(input$sc_order_move$delta)
    req(i %in% seq_along(nodes), j %in% seq_along(nodes), abs(i-j) == 1L)
    nodes[c(i,j)] <- nodes[c(j,i)]
    sc_order(nodes)
  })
  observeEvent(input$sc_order_back, sc_order(NULL))
  observeEvent(input$sc_order_confirm, tryCatch({
    nodes <- req(sc_order())
    tb_flow_validate(nodes, catalog$id)
    payload <- list(graph = sc_graph(), png = sc_png())
    flow <- req(sc_mindmap_draft())
    clear_bulk_cache(); rm(list = ls(bulk_jobs), envir = bulk_jobs)
    flow_dir <- file.path(app_root, "results", "toolbox", "workflow", flow$id)
    mindmap_path <- tb_save_mindmap_png(payload$png, flow_dir)
    cache_mindmap <- file.path(cache_dir, "workflow_mindmap.png")
    if (!file.copy(mindmap_path, cache_mindmap, overwrite = TRUE)) stop("无法缓存导图 PNG。")
    flow$phase <- NULL
    flow$form <- NULL
    flow$nodes <- nodes
    flow$mindmap <- list(
      nodes = payload$graph$nodes,
      edges = payload$graph$edges,
      order = vapply(nodes, `[[`, character(1), "graph_id")
    )
    flow$mindmap_png <- mindmap_path
    gallery(list(mindmap = list(
      id = "mindmap",
      tool = "sc_workflow",
      step = "__mindmap__",
      name = "workflow_mindmap.png",
      path = cache_mindmap,
      size = unname(file.info(cache_mindmap)$size),
      favorite = FALSE
    )))
    sc_mindmap_active(FALSE)
    sc_mindmap_draft(NULL)
    sc_order(NULL)
    sc_graph(NULL)
    sc_png(NULL)
    open_bulk_step(flow)
    save_bulk_progress()
    showNotification(paste0("已确认执行顺序，共 ", length(nodes), " 个分析步骤。"), type = "message")
  }, error = function(e) {
    msg <- conditionMessage(e)
    session$sendCustomMessage("sc-mindmap-error", list(message = msg))
    showNotification(msg, type = "error", duration = 12)
  }))
  metab_setup_fields <- c("control", "treatment", "sc_deg_group_by", "ion_mode", "mass_tolerance_ppm", "reference_offline",
    "metab_norm", "metab_scaling", "target_pathways")
  metabolomics_setup_ui <- function() {
    initial <- defaults$params
    pair <- group_pair(isolate(group_choices()), initial$control, initial$treatment)
    initial$control <- pair[["control"]]; initial$treatment <- pair[["treatment"]]
    saved <- tb_flow_load(app_root)
    div(class = "workspace tool-workspace",
      div(class = "tool-header", h1("代谢组学自动化分析", `data-help` = tool_help$metabolomics, tabindex = "0")),
      div(class = "panel", uiOutput("input_controls"),
        metab_parameter_ui(metab_setup_fields, initial),
        tb_control_help("metab_palette", selectInput("metab_palette", "本次流程科研配色（必选）",
          c("请选择…" = "", names(tb_palettes())),
          selected = if (saved_project$palette_preset != "default") saved_project$palette_preset else "")),
        actionButton("save_flow_exit", "保存并退出", class = "secondary-button"),
        actionButton("metab_start", "进入第一步", class = "primary-button"),
        if (identical(saved$flow$kind, "metabolomics")) actionButton("bulk_resume", "恢复上次自动化分析", class = "secondary-button")))
  }
  observeEvent(input$metab_start, tryCatch({
    req(selected() == "metabolomics")
    if (!is.null(job()) && job()$process$is_alive()) stop("请等待当前任务完成。")
    palette <- tb_palette_style(input$metab_palette)
    if (is.null(palette)) stop("请先选择本次流程的科研配色。")
    fields <- active_fields()
    paths <- stats::setNames(lapply(fields, read_input), fields)
    if (!file.exists(paths$matrix)) stop("请上传代谢定量表。")
    if (!file.exists(paths$groups) ||
        !identical(metab_group_source(), normalizePath(paths$groups, winslash = "/", mustWork = FALSE)))
      stop("请上传样本分组表格并读取分组。")
    if (nzchar(paths$pathway_names) && !file.exists(paths$pathway_names)) stop("目标 KEGG 通路清单不存在。")
    params <- read_params(defaults$params[metab_setup_fields], metab_setup_fields)
    if (identical(params$sc_deg_group_by, "auto"))
      params$sc_deg_group_by <- group_data(paths, "auto")$schema$group
    if (!all(nzchar(c(params$control, params$treatment))) || identical(params$control, params$treatment))
      stop("请选择不同的对照组与实验组。")
    tb_metab_groups(paths$groups, params, minimum = 2L, matrix_path = paths$matrix)
    if (nzchar(paths$pathway_names)) {
      terms <- readLines(paths$pathway_names, warn = FALSE, encoding = "UTF-8")
      terms <- trimws(gsub('"', "", sub("^\ufeff", "", terms), fixed = TRUE))
      terms <- terms[!tolower(terms) %in% c("pathway", "pathway_id", "kegg_id")]
      params$target_pathways <- paste(tb_reference_pathways(terms), collapse = ",")
    } else tb_reference_pathways(params$target_pathways)
    flow <- list(id = setup_record() %or% basename(tempfile("flow-")), kind = "metabolomics", style = palette,
      palette_name = input$metab_palette, step = 1L, furthest = 1L, inputs = paths, params = params,
      stage_params = list(), group_choices = group_choices(), group_columns = group_columns(),
      approved = list(), skipped = list(), project_name = basename(project_folder()))
    clear_bulk_cache(); rm(list = ls(bulk_jobs), envir = bulk_jobs)
    open_bulk_step(flow); save_bulk_progress()
  }, error = function(e) showNotification(conditionMessage(e), type = "error")))
  bulk_setup_ui <- function() {
    div(class = "workspace tool-workspace",
      div(class = "tool-header", h1("Bulk RNA-seq 自动化分析", `data-help` = tool_help$bulk, tabindex = "0")),
      div(class = "panel",
        example_switch(), uiOutput("input_controls"),
        selectInput("species", "物种", tb_species_choices, selected = defaults$params$species),
        group_mode_ui("bulk", defaults$params),
        div(class = "group-refresh", actionButton("refresh_groups", "读取当前分组", class = "small-button"),
          textOutput("group_summary", inline = TRUE)),
        tb_control_help("bulk_palette", selectInput("bulk_palette", "本次流程科研配色（必选）",
          c("请选择…" = "", names(tb_palettes())),
          selected = if (saved_project$palette_preset != "default") saved_project$palette_preset else "")),
        tags$details(class = "advanced-panel", `data-panel-key` = "bulk:advanced", tags$summary("高级参数"),
          div(class = "details-content",
            tags$details(class = "advanced-panel", `data-panel-key` = "bulk:model", tags$summary("共享模型参数"),
              div(class = "details-content two-columns",
                tb_control_help("min_count", num("bulk_min_count", "Count 下限", defaults$params$min_count, 0)),
                tb_control_help("min_samples", num("bulk_min_samples", "最少样本数", defaults$params$min_samples, 1)),
                tb_control_help("bulk_fit_type", selectInput("bulk_fit_type", "离散度拟合",
                  c("Parametric" = "parametric", "Local" = "local", "Mean" = "mean"), selected = defaults$params$fit_type)),
                tb_control_help("use_batch", checkboxInput("bulk_batch", "纳入技术批次")),
                div(class = "wide-field", tb_control_help("bulk_covariates",
                  textInput("bulk_covariates", "协变量列名（逗号分隔）"))))),
            tags$details(class = "advanced-panel", `data-panel-key` = "bulk:pathways",
              tags$summary("通路与互作预设", `data-help` = "多个通路 ID 用逗号或空格分隔。GSEA 选择一条曲线。PPI 默认使用本机 STRING 物理互作库，也可上传含 from、to、score 的 Edge 表。"),
              div(class = "details-content",
                div(class = "two-columns",
                  textInput("bulk_go", "GO 条目 ID（可选）", placeholder = "GO:0006955"),
                  textInput("bulk_kegg", "KEGG 条目 ID（可选）", placeholder = "hsa04620 或 mmu04620"),
                  textInput("bulk_gsea", "GSEA 曲线条目 ID（可选）"),
                  textInput("bulk_gsva", "GSVA 热图条目 ID（可选）"),
                  div(class = "wide-field", checkboxInput("bulk_custom", "GSEA 和 GSVA 使用已上传的自建 GMT")),
                  selectInput("bulk_gmt_id", "自建 GMT 的基因标识", c("Gene Symbol" = "SYMBOL", "稳定 gene_id" = "gene_id")),
                  textInput("bulk_gmt_version", "自建 GMT 来源与版本")),
                uiOutput("bulk_optional_files", class = "bulk-optional-files"))))),
        actionButton("save_flow_exit", "保存并退出", class = "secondary-button"),
        actionButton("bulk_start", "选择分析流程", class = "primary-button"),
        if (!is.null(tb_flow_load(app_root))) actionButton("bulk_resume", "恢复上次自动化分析", class = "secondary-button")))
  }

  restore_job <- function(current) {
    job(current)
    view_id(current$id)
    last_spec(if (!is.null(current)) readRDS(file.path(current$directory, "request.rds")) else NULL)
    result(if (!is.null(current)) tb_read_job(current$directory) else NULL)
  }

  submit_job <- function(spec, redraw_from = NULL) {
    if (tb_package_updating()) stop("软件包更新正在进行，请稍后再运行分析。")
    current <- tb_launch_job(spec, app_root, redraw_from)
    restore_job(current)
    if (in_bulk_step()) {
      key <- bulk_key()
      flow <- bulk(); nodes <- tb_flow_nodes(flow)
      invalid <- vapply(nodes[seq.int(flow$step, length(nodes))], `[[`, character(1), "id")
      for (id in invalid) {
        flow$approved[[id]] <- NULL
        if (exists(id, bulk_jobs, inherits = FALSE)) rm(list = id, envir = bulk_jobs)
      }
      old <- gallery(); remove <- vapply(old, function(x) x$step %in% invalid, logical(1))
      for (x in old[remove]) if (file.exists(x$path)) unlink(x$path)
      gallery(old[!remove])
      flow$furthest <- flow$step
      flow$stage_params[[key]] <- spec$params
      flow$stage_inputs[[key]] <- NULL
      stage <- tb_bulk_spec(flow, selected(), defaults)
      flow$stage_inputs[[key]] <- spec$inputs[names(spec$inputs)[vapply(names(spec$inputs), function(field)
        !identical(spec$inputs[[field]], stage$inputs[[field]]), logical(1))]]
      flow$stage_styles[[key]] <- spec$style
      flow$stage_comparison_inputs[[key]] <- spec$comparison_inputs
      flow$stage_comparison_selection[[key]] <- comparison_selected()
      flow$stage_forms[[key]] <- capture_form()
      flow$form_step <- key
      flow$form <- flow$stage_forms[[key]]
      bulk(flow)
      bulk_jobs[[key]] <- current
      flow <- bulk()
      shared <- c("species", "min_count", "min_samples", "alpha", "fit_type", "use_batch", "covariates", "group_mode", "group_subset")
      if ((selected() == "pca" && isTRUE(flow$params$group_mode %in% c("reference", "all_pairs"))) ||
          (selected() %in% tb_heatmap_tools && spec$params$heatmap_input_mode != "standard"))
        shared <- setdiff(shared, c("group_mode", "control", "treatment", "group_subset"))
      if (selected() %in% c("sc_external_val", "sc_tf_regulon", "sc_metabolism"))
        shared <- setdiff(shared, c("control", "treatment"))
      for (key in intersect(shared, parameter_ids())) flow$params[[key]] <- spec$params[[key]]
      bulk(flow)
      save_bulk_progress()
    }
    sync_pins()
    history_tick(history_tick() + 1L)
    invisible(current)
  }

  open_bulk_step <- function(flow) {
    current <- job()
    node <- tb_flow_nodes(flow)[[flow$step]]
    step <- node$tool
    saved <- bulk_jobs[[node$id]]
    if (!is.null(current) && current$process$is_alive() && !identical(current$directory, saved$directory)) {
      showNotification("请先等待当前任务完成，或取消后再返回流程。", type = "warning")
      return(invisible(NULL))
    }
    bulk(flow)
    bulk_active(TRUE)
    stage <- tb_bulk_spec(flow, step, defaults)
    for (field in names(input_meta)) {
      path_cache[[field]] <- stage$inputs[[field]] %or% ""
      upload_paths[[field]] <- NULL
    }
    comparison_selected(NULL)
    comparison_edits(stage$comparison_inputs %or% list())
    index <- comparison_index(stage)
    if (!is.null(index) && nrow(index)) {
      previous <- flow$stage_comparison_selection[[node$id]] %or% index$id[1L]
      open_comparison(stage, if (previous %in% index$id) previous else index$id[1L])
    }
    info <- tryCatch(group_data(stage$inputs, stage$params$sc_deg_group_by,
      identical(flow$kind, "sc_workflow")), error = function(e) NULL)
    if (is.null(info) && file.exists(stage$inputs$groups %or% "")) {
      info <- tryCatch(group_data(stage$inputs, "auto", identical(flow$kind, "sc_workflow")), error = function(e) NULL)
      if (!is.null(info)) {
        flow$stage_params[[node$id]]$sc_deg_group_by <- "auto"
        bulk(flow)
      }
    }
    group_choices(if (!is.null(info)) info$choices else flow$group_choices %or%
      unique(c(stage$params$control, stage$params$treatment)))
    group_columns(if (!is.null(info)) info$schema$candidates else flow$group_columns %or% character())
    groups_message("")
    choose_tool(step)
    session$onFlushed(function() {
      for (field in names(input_meta)) updateTextInput(session, paste0("path_", field), value = isolate(path_cache[[field]]))
    }, once = TRUE)
    restore_job(saved)
    if (!is.null(saved)) {
      request <- tb_bulk_spec(flow, step, defaults)
      session$onFlushed(function() {
        for (id in intersect(names(request$params), c(isolate(parameter_ids()), if (step == "figure_layout") "panel_count"))) session$sendInputMessage(id, list(value = request$params[[id]]))
        if (step == "go") updateCheckboxGroupInput(session, "go_ontology_multi", selected = request$params$go_ontology)
        style_ids <- unique(c(names(do.call(c, unname(tb_style_schema(step)))), "formats", "gradient"))
        for (id in intersect(names(request$style), style_ids)) session$sendInputMessage(paste0("style_", id), list(value = request$style[[id]]))
      }, once = TRUE)
    }
    if (!is.null(flow$stage_forms[[node$id]])) restore_form(flow$stage_forms[[node$id]])
    invisible(NULL)
  }

  observeEvent(input$bulk_start, {
    if (selected() != "bulk" || (!is.null(job()) && job()$process$is_alive())) return()
    tryCatch({
      palette <- tb_palette_style(input$bulk_palette)
      if (is.null(palette)) stop("请先选择本次流程的科研配色。")
      fields <- active_fields()
      paths <- stats::setNames(lapply(fields, read_input), fields)
      has_groups <- nzchar(paths$groups %or% "") && file.exists(paths$groups)
      group_by <- input$sc_deg_group_by %or% "auto"
      info <- if (has_groups) group_data(paths, group_by)
      groups <- if (has_groups) info$choices else c("Control", "Treatment")
      if (has_groups && identical(group_by, "auto") && !is.na(info$schema$group)) group_by <- info$schema$group
      mode <- if (has_groups) input$group_mode %or% "pair" else "pair"
      single <- length(groups) == 1L || mode == "single"
      qc_group <- if (length(groups) == 1L) groups else input$control
      if (single && !isTRUE(qc_group %in% groups)) stop("请先读取分组表，并选择质控组。")
      subset <- input$group_subset %or% character()
      included <- if (length(subset) && mode != "pair") intersect(groups, subset) else groups
      if (!single && length(included) < 2L) stop("至少纳入两个组。")
      contrast <- if (single) rep(qc_group, 2L) else switch(mode, pair = if (has_groups) c(input$control, input$treatment) else c("Control", "Treatment"),
        reference = c(input$control, setdiff(included, input$control)[1L]), all_pairs = included[1:2])
      if (!single && (length(contrast) != 2L || anyDuplicated(contrast) || !all(contrast %in% included)))
        stop("请先读取分组表，并选择两个不同的组。")
      ids <- c(go = trimws(input$bulk_go), kegg = trimws(input$bulk_kegg),
        gsea = trimws(input$bulk_gsea), gsva = trimws(input$bulk_gsva))
      if (length(tb_parse_terms(ids[["gsea"]])) > 1L) stop("GSEA 曲线只接受一个条目 ID。")
      synthetic <- example_checked() && example_dataset() == "synthetic"
      custom <- isTRUE(input$bulk_custom)
      if (custom && (!file.exists(paths$gmt) || !nzchar(trimws(input$bulk_gmt_version))))
        stop("自建注释需要上传 GMT 并填写来源与版本。")
      preset <- if (example_checked()) example_preset()
      species <- preset$species %or% input$species
      parameters <- list(species = species, control = contrast[1L], treatment = contrast[2L],
        sc_deg_group_by = group_by,
        group_mode = if (single) "pair" else mode, group_subset = if (single) character() else subset,
        model_groups = if (single) qc_group else character(),
        min_count = input$bulk_min_count, min_samples = input$bulk_min_samples, fit_type = input$bulk_fit_type,
        use_batch = isTRUE(input$bulk_batch), covariates = input$bulk_covariates %or% "",
        database_version = if (synthetic) "biometa synthetic example" else input$bulk_gmt_version,
        gmt_id_type = if (synthetic) "gene_id" else input$bulk_gmt_id)
      flow <- list(id = setup_record() %or% basename(tempfile("flow-")), kind = "bulk", style = palette, palette_name = input$bulk_palette, step = 1L, furthest = 1L, nodes = flow_plan(), stage_params = list(), inputs = paths, params = parameters, terms = ids,
        custom = custom, synthetic = synthetic, approved = list(), skipped = list(),
        project_name = basename(project_folder()))
      flow$single_group <- single
      flow$group_choices <- groups; flow$group_columns <- group_columns()
      flow_draft(flow)
      show_bulk_plan(flow)
    }, error = function(e) showNotification(conditionMessage(e), type = "error", duration = 15))
  })

  show_bulk_plan <- function(flow, mode = NULL, preset = FALSE) {
      showModal(modalDialog(title = "选择本次分析流程", size = "l",
        radioButtons("flow_plan_mode", "流程方案", c(if (isTRUE(flow$single_group)) c("单组质控、PCA 与组图" = "default") else c("默认完整流程" = "default"), "自定义 / 本地预设" = "custom"), selected = mode %or% if (isTRUE(flow$single_group) || is.null(tb_read_settings(app_root)$workflow_preset)) "default" else "custom"),
        selectInput("flow_add_tool", "添加工作站已有分析", stats::setNames(catalog$id, catalog$title)),
        actionButton("flow_add", "添加步骤"), uiOutput("flow_plan_editor"),
        checkboxInput("flow_save_preset", "保存为下次自定义预设（保留在本机设置中）", preset),
        footer = tagList(actionButton("save_flow_plan", "保存并退出"), modalButton("返回"), actionButton("flow_plan_start", "确认流程，进入第一步"))))
  }

  output$flow_plan_editor <- renderUI({
    nodes <- if (identical(input$flow_plan_mode, "default")) tb_bulk_default_nodes(flow_draft()) else flow_plan()
    if (!length(nodes)) return(div(class = "empty-small", "尚未选择步骤，请从上方添加本次需要的分析。"))
    tags$ol(class = "flow-plan-editor", lapply(seq_along(nodes), function(i) {
      node <- nodes[[i]]
      tags$li(`data-flow-index` = i, tags$button(type = "button", draggable = "true", `data-flow-drag` = i,
        `aria-label` = "拖动调整步骤", class = "flow-handle", HTML('<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M4 6h16M4 12h16M4 18h16"/></svg>')),
        span(paste(i, catalog$title[match(node$tool, catalog$id)])),
        tags$button(type = "button", `data-flow-remove` = i, "删除"))
    }))
  })
  observeEvent(input$flow_add, {
    req(input$flow_add_tool %in% catalog$id)
    nodes <- if (identical(input$flow_plan_mode, "default")) tb_bulk_default_nodes(flow_draft()) else flow_plan()
    tools <- vapply(nodes, `[[`, character(1), "tool")
    flow_plan(tb_flow_nodes_from_tools(c(tools, input$flow_add_tool)))
    updateRadioButtons(session, "flow_plan_mode", selected = "custom")
  })
  observeEvent(input$flow_remove, {
    i <- as.integer(input$flow_remove); nodes <- if (identical(input$flow_plan_mode, "default")) tb_bulk_default_nodes(flow_draft()) else flow_plan()
    if (!is.na(i) && i >= 1L && i <= length(nodes)) flow_plan(nodes[-i])
    updateRadioButtons(session, "flow_plan_mode", selected = "custom")
  })
  observeEvent(input$flow_reorder, {
    order <- as.integer(unlist(input$flow_reorder)); nodes <- if (identical(input$flow_plan_mode, "default")) tb_bulk_default_nodes(flow_draft()) else flow_plan()
    if (length(order) == length(nodes) && setequal(order, seq_along(nodes))) flow_plan(nodes[order])
    updateRadioButtons(session, "flow_plan_mode", selected = "custom")
  })
  observeEvent(input$flow_plan_start, tryCatch({
    nodes <- if (identical(input$flow_plan_mode, "default")) tb_bulk_default_nodes(flow_draft()) else flow_plan()
    tb_flow_validate(nodes, catalog$id)
    flow <- req(flow_draft()); flow$nodes <- nodes; flow$phase <- NULL; flow$form <- NULL
    if (isTRUE(input$flow_save_preset)) {
      cfg <- tb_read_settings(app_root); cfg$workflow_preset <- nodes; tb_save_settings(app_root, cfg)
    }
    clear_bulk_cache(); rm(list = ls(bulk_jobs), envir = bulk_jobs)
    flow_plan(nodes); flow_draft(NULL); removeModal(); open_bulk_step(flow)
    save_bulk_progress()
  }, error = function(e) showNotification(conditionMessage(e), type = "error")))

  output$bulk_progress <- renderUI({
    flow <- req(bulk())
    step <- req(bulk_step())
    current <- job()
    match_job <- !is.null(current) && identical(current$directory, bulk_jobs[[bulk_key()]]$directory)
    complete <- match_job && identical(result()$status, "completed")
    div(class = "panel bulk-progress",
      tags$ol(lapply(seq_along(tb_flow_nodes(flow)), function(i) {
        node <- tb_flow_nodes(flow)[[i]]
        tags$li(class = if (i == flow$step) "current" else if (!is.null(flow$approved[[node$id]])) "approved" else if (isTRUE(flow$skipped[[node$id]])) "skipped",
          tags$button(type = "button", `data-bulk-jump` = node$id,
            `data-help` = if (identical(flow$kind, "metabolomics")) tool_help[[node$tool]],
            disabled = if (i > (flow$furthest %or% flow$step)) "disabled",
            `aria-current` = if (i == flow$step) "step", catalog$title[match(node$tool, catalog$id)]))
      })),
      if (step == "network" && is.null(current) && !identical(flow$kind, "sc_workflow"))
        div(class = "field-help", "请补交本地互作 Edge 表，再运行本步。"),
      div(class = "bulk-action-bar",
        div(class = "bulk-action-left",
          if (flow$step > 1L) tags$button(type = "button", class = "secondary-button", `data-bulk-jump` = tb_flow_nodes(flow)[[flow$step - 1L]]$id, disabled = if (!is.null(current) && current$process$is_alive()) "disabled", "上一步"),
          if (!complete && !identical(flow$kind, "metabolomics") && (flow$step > 1L || identical(flow$kind, "sc_workflow")) && flow$step < length(tb_flow_nodes(flow)) && !step %in% c("deg", "figure_layout") && is.null(flow$approved[[bulk_key()]]) && (is.null(current) || !current$process$is_alive()))
            actionButton("bulk_skip", "跳过", class = "ghost-button"),
          if ((step %in% c("pca", "sc_qc", "metab_annotate") || (identical(flow$kind, "sc_workflow") && flow$step == 1L)) && !complete && (is.null(current) || !current$process$is_alive()))
        actionButton("bulk_back_setup", "返回输入设置", class = "secondary-button")),
        div(class = "bulk-action-tools",
          if (!is.null(flow$mindmap_png) && file.exists(flow$mindmap_png)) actionButton("bulk_view_mindmap", "查看导图", class = "secondary-button"),
          if (complete) tags$button(type = "button", class = "secondary-button", `data-rerun-current` = "true", "重新运行"),
          if (complete) actionButton("bulk_star", "标星", class = "bulk-star ghost-button", `aria-pressed` = tolower(as.character(any(vapply(gallery(), function(x) identical(x$step, bulk_key()) && isTRUE(x$favorite), logical(1))))), `data-help` = "选择本步需要标星的图片。"),
          if (complete && flow$step < length(tb_flow_nodes(flow))) downloadButton("download_bulk_all", "下载全流程结果", class = "secondary-button"),
          if (complete && flow$step == length(tb_flow_nodes(flow))) actionButton("bulk_new", switch(flow$kind %or% "bulk", sc_workflow = "新建单细胞流程",
            metabolomics = "新建代谢组学流程", "新建 Bulk 流程"), class = "secondary-button")),
        div(class = "bulk-action-primary",
      if (complete && flow$step < length(tb_flow_nodes(flow))) actionButton("bulk_next", "确认并下一步", class = "primary-button"),
      if (flow$step == length(tb_flow_nodes(flow)) && complete) downloadButton("download_bulk_all", "完成分析 · 下载全流程", class = "primary-button"))))
  })

  advance_bulk <- function() {
    flow <- req(bulk()); step <- bulk_step(); key <- bulk_key()
    current <- req(job())
    req(identical(current$directory, bulk_jobs[[key]]$directory), identical(result()$status, "completed"))
    flow <- capture_active_flow()
    flow$approved[[key]] <- current$directory
    flow$skipped[[key]] <- NULL
    if (step == "deg") flow$params[c("padj", "log2fc", "direction")] <- last_spec()$params[c("padj", "log2fc", "direction")]
    if (step == "metab_kegg")
      flow$params[c("pathway_top", "target_pathways")] <- last_spec()$params[c("pathway_top", "target_pathways")]
    if (flow$step < length(tb_flow_nodes(flow))) {
      flow$step <- flow$step + 1L
      flow$furthest <- max(flow$furthest %or% 1L, flow$step)
      open_bulk_step(flow)
    }
  }
  observeEvent(input$bulk_skip, {
    flow <- req(bulk()); key <- bulk_key()
    req(!identical(flow$kind, "metabolomics"), flow$step > 1L || identical(flow$kind, "sc_workflow"),
      flow$step < length(tb_flow_nodes(flow)),
      !bulk_step() %in% c("deg", "figure_layout"), is.null(flow$approved[[key]]),
      is.null(job()) || !job()$process$is_alive())
    flow <- capture_active_flow()
    flow$skipped[[key]] <- TRUE
    flow$step <- flow$step + 1L
    flow$furthest <- max(flow$furthest %or% 1L, flow$step)
    open_bulk_step(flow)
  })
  observeEvent(input$bulk_jump, {
    flow <- req(bulk())
    nodes <- tb_flow_nodes(flow)
    index <- match(input$bulk_jump, vapply(nodes, `[[`, character(1), "id"))
    if (is.na(index) || index > (flow$furthest %or% flow$step)) return()
    if (!is.null(job()) && job()$process$is_alive()) return(showNotification("请先完成或取消当前任务。", type = "warning"))
    flow <- capture_active_flow()
    flow$step <- index; open_bulk_step(flow)
  })
  observeEvent(input$bulk_star, {
    cache_collect(req(visible_job())$directory, bulk_key())
    show_bulk_gallery("star")
  })
  observeEvent(input$bulk_next, {
    cache_collect(req(visible_job())$directory, bulk_key())
    show_bulk_gallery("review")
  })
  observeEvent(input$bulk_gallery_continue, { removeModal(); advance_bulk() })
  reset_bulk <- function() {
    kind <- bulk()$kind %or% "bulk"
    saved <- Filter(function(x) identical(x$flow$id, bulk()$id), tb_flow_records(app_root))
    if (length(saved)) tb_flow_discard(app_root, saved[[1L]])
    clear_bulk_cache()
    bulk(NULL)
    rm(list = ls(bulk_jobs), envir = bulk_jobs)
    bulk_active(FALSE)
    if (identical(kind, "metabolomics")) {
      metab_group_source(NULL)
      groups_message("")
    }
    fresh_workflow(kind, blank = TRUE)
  }
  observeEvent(input$bulk_view_mindmap, {
    flow <- req(bulk())
    req(!is.null(flow$mindmap_png), file.exists(flow$mindmap_png))
    cache_mindmap <- file.path(cache_dir, "workflow_mindmap.png")
    if (!file.exists(cache_mindmap)) file.copy(flow$mindmap_png, cache_mindmap, overwrite = TRUE)
    nodes <- tb_flow_nodes(flow)
    labels <- vapply(seq_along(nodes), function(i) {
      node <- nodes[[i]]
      title <- catalog$title[match(node$tool, catalog$id)]
      note <- if (nzchar(node$note %or% "")) paste0("（", node$note, "）") else ""
      paste0(i, ". ", title, note)
    }, character(1))
    showModal(modalDialog(title = "流程思维导图", size = "l", easyClose = TRUE,
      tags$img(src = paste0("/", cache_prefix, "/workflow_mindmap.png"),
        class = "sc-mindmap-modal-img", alt = "单细胞流程思维导图"),
      div(class = "sc-mindmap-modal-steps", paste(labels, collapse = " → ")),
      footer = tagList(downloadButton("download_mindmap_png", "下载导图 PNG", class = "secondary-button"),
        modalButton("关闭"))))
  })
  output$download_mindmap_png <- downloadHandler(
    filename = function() "workflow_mindmap.png",
    content = function(file) {
      path <- req(bulk()$mindmap_png)
      req(file.exists(path))
      file.copy(path, file, overwrite = TRUE)
    },
    contentType = "image/png"
  )
  observeEvent(input$bulk_back_setup, {
    flow <- req(bulk())
    req(bulk_step() %in% c("pca", "sc_qc", "metab_annotate") || (identical(flow$kind, "sc_workflow") && flow$step == 1L),
      is.null(job()) || !job()$process$is_alive())
    reset_bulk()
  })
  observeEvent(input$bulk_new, {
    req(bulk()$step == length(tb_flow_nodes(bulk())), identical(result()$status, "completed"))
    reset_bulk()
  })

  for (key in tb_panel_fields(12)) local({
    field <- key
    output[[paste0("panel_thumb_", field)]] <- renderImage({
      req(selected() == "figure_layout")
      path <- read_input(field)
      req(nzchar(path), file.exists(path))
      extension <- tolower(tools::file_ext(path))
      if (extension %in% c("tif", "tiff")) {
        image <- magick::image_resize(magick::image_read(path)[1], "120x120")
        path <- tempfile(fileext = ".png"); magick::image_write(image, path)
      }
      list(src = path, alt = basename(path), width = "90px", height = "90px")
    }, deleteFile = FALSE)
  })
  observeEvent(input$figure_order, {
    req(selected() == "figure_layout")
    fields <- active_fields(); order <- unlist(input$figure_order, use.names = FALSE)
    if (length(order) != length(fields) || !setequal(order, fields)) return()
    paths <- stats::setNames(lapply(fields, read_input), fields)
    uploads <- stats::setNames(lapply(fields, function(x) upload_paths[[x]]), fields)
    weights <- stats::setNames(lapply(fields, function(x) input[[paste0("weight_", x)]] %or% 100), fields)
    updateCheckboxInput(session, "panel_auto_favorites", value = FALSE)
    for (i in seq_along(fields)) {
      field <- fields[i]; from <- order[i]
      path_cache[[field]] <- paths[[from]]; upload_paths[[field]] <- uploads[[from]]
      updateTextInput(session, paste0("path_", field), value = paths[[from]])
      updateSliderInput(session, paste0("weight_", field), value = weights[[from]])
      cached <- Filter(function(x) identical(x$path, paths[[from]]), gallery())
      session$sendCustomMessage("upload-state", list(key = field,
        name = uploads[[from]]$name %or% if (length(cached)) cached[[1L]]$name
          else if (nzchar(paths[[from]])) basename(paths[[from]]) else ""))
    }
  })
  observeEvent(input$panel_count, {
    if (selected() == "figure_layout" && isTRUE(input$panel_auto_favorites) &&
        !is.na(auto_panel_count()) && !identical(as.integer(input$panel_count), as.integer(auto_panel_count())))
      updateCheckboxInput(session, "panel_auto_favorites", value = FALSE)
  })
  observeEvent(list(input$panel_auto_favorites, gallery()), {
    req(selected() == "figure_layout", bulk_active(), isTRUE(input$panel_auto_favorites))
    items <- Filter(function(x) isTRUE(x$favorite), gallery())
    if (!length(items)) return(showNotification("还没有标星的图片，请先从本次流程中挑选。", type = "warning"))
    keys <- c(if (!is.null(bulk()$mindmap_png)) "__mindmap__", vapply(tb_flow_nodes(bulk()), `[[`, character(1), "id"))
    items <- items[order(vapply(items, function(x) match(x$step, keys), integer(1)))]
    if (length(items) > 12L) showNotification("单次组图最多 12 张，已按流程顺序填入前 12 张标星图片。", type = "warning")
    items <- head(items, 12L)
    auto_panel_count(length(items))
    updateNumericInput(session, "panel_count", value = length(items))
    for (i in seq_along(items)) path_cache[[tb_panel_fields(length(items))[i]]] <- items[[i]]$path
    session$onFlushed(function() {
      for (i in seq_along(items)) {
        field <- tb_panel_fields(length(items))[i]
        upload_paths[[field]] <- NULL
        updateTextInput(session, paste0("path_", field), value = items[[i]]$path)
        session$sendCustomMessage("upload-state", list(key = field, name = items[[i]]$name))
      }
    }, once = TRUE)
  }, ignoreInit = TRUE)

  figure_input <- function(name) {
    read_input(name)
  }


  output$ora_metric_controls <- renderUI({
    req(selected() %in% c("go", "kegg"))
    base <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults) else NULL
    path <- if (!is.null(base) && !"deg" %in% active_fields()) base$inputs$deg %or% "" else read_input("deg")
    data <- if (nzchar(path) && file.exists(path)) tb_read_preview(path, n = 25) else NULL
    initial <- base$params %or% defaults$params
    columns <- if (is.null(data)) unique(unlist(tb_metric_aliases)) else names(data)[vapply(data, function(x) {
      values <- suppressWarnings(as.numeric(x))
      any(is.finite(values)) && !any(is.na(values) & !is.na(x) & nzchar(trimws(as.character(x))))
    }, logical(1))]
    columns <- setdiff(columns, c("gene_id", "gene_name", "ENTREZID", "GeneID"))
    pick <- function(id, kind) {
      previous <- isolate(input[[id]]) %or% initial[[id]]
      if (nzchar(previous) && previous %in% columns) return(previous)
      known <- intersect(tb_metric_aliases[[kind]], columns)
      if (length(known)) known[1L] else ""
    }
    div(class = "ora-metric-controls",
      h4("候选基因筛选", tabindex = "0",
        `data-help` = if (is.null(data)) "上传 DEG 后可从文件的数值列中选择筛选指标。"
          else paste("DEG 文件列：", paste(names(data), collapse = "、"))),
      selectInput("ora_filter_mode", "筛选依据",
        c("自动按可用列组合" = "auto", "显著性与变化幅度" = "both", "仅显著性" = "probability", "仅变化幅度" = "effect"),
        selected = initial$ora_filter_mode),
      selectInput("ora_p_column", "显著性列 · 原始 P / Adjusted P / FDR", c("自动识别" = "", stats::setNames(columns, columns)),
        selected = pick("ora_p_column", "probability")),
      tb_control_help("padj", numericInput("padj", "所选显著性列上限", initial$padj, min = .000001, max = 1, step = .01),
        "可选用原始 P 值、校正后 P 值或 FDR，筛选规则以所选列为准。"),
      selectInput("ora_effect_column", "变化幅度列 · logFC", c("自动识别" = "", stats::setNames(columns, columns)),
        selected = pick("ora_effect_column", "effect")),
      tb_control_help("log2fc", numericInput("log2fc", "变化幅度绝对值下限", initial$log2fc, min = 0, step = .1)),
      selectInput("direction", "候选基因方向", c("全部" = "all", "上调" = "up", "下调" = "down"), selected = initial$direction),
      help_note("只按显著性时不要求 logFC；只按变化幅度时不要求显著性列。上调或下调仍需要 logFC。显著性筛选时，背景优先用有效原始 P 值，没有时使用所选显著性列；仅变化模式用有效变化值。再与注释成员匹配。"))
  })
  output$pathway_mapping_controls <- renderUI({
    req(selected() %in% tb_pathway_tools)
    base <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults) else NULL
    mapping_path <- function(key) {
      if (!is.null(base) && !key %in% active_fields()) return(base$inputs[[key]] %or% "")
      read_input(key)
    }
    path <- mapping_path(if (selected() == "gsva") "matrix" else "deg")
    if (!nzchar(path) || !file.exists(path)) path <- mapping_path("counts")
    columns <- if (length(path) && file.exists(path)) tryCatch(names(tb_read_preview(path, n = 1)), error = function(e) character()) else character()
    tags$details(class = "advanced-panel", `data-panel-key` = paste0(selected(), ":mapping"),
      tags$summary("基因编号与名称映射", `data-help` = "以稳定编号识别基因，名称冲突会中止。核对报告和原注释后，可选仅使用编号；仍核验编号格式、物种与多重映射。"),
      selectInput("gene_id_column", "编号列", c("自动识别" = "", stats::setNames(columns, columns)),
        selected = isolate(input$gene_id_column) %or% ""),
      selectInput("gene_name_column", "基因名称映射列", c("自动识别" = "", "仅使用编号（确认后不使用名称校验）" = "__id_only__", stats::setNames(columns, columns)),
        selected = isolate(input$gene_name_column) %or% ""))
  })
  observeEvent(input$go_select_all, updateCheckboxGroupInput(session, "go_ontology_multi", selected = tb_go_ontologies("ALL")))

  collect_spec <- function() {
    req(selected() != "home")
    parameters <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults)$params else defaults$params
    parameters$parallel_workers <- tb_read_settings(app_root)$parallel_workers
    parameters <- read_params(parameters, c(parameter_ids(), if (selected() == "figure_layout") "panel_count"))
    if (selected() == "go") parameters$go_ontology <- if (parameters$go_output_scope == "single")
      input$go_ontology_multi %or% character() else c("BP", "CC", "MF")
    if (!in_bulk_step()) {
      parameters$downstream_input <- selected() %in% c(tb_processed_tools, "volcano")
      if (selected() == "network" && parameters$network_mode %in% c("deg", "results")) {
        parameters$ppi_reference <- TRUE
        parameters$ppi_require_edges <- TRUE
      }
    }
    if (!selected() %in% c("pca", "pls", "oplsda", "deg", "volcano", "heatmap", "custom_heatmap", "manual_heatmap", tb_pathway_tools, "network") ||
        (selected() == "network" && parameters$network_mode != "deg")) parameters$group_mode <- "pair"
    if (selected() %in% tb_heatmap_tools && parameters$heatmap_input_mode != "standard") parameters$group_mode <- "pair"
    if (selected() == "heatmap" && parameters$group_mode != "pair")
      parameters$heatmap_mode <- if (parameters$group_mode == "joint") "variable" else "deg"
    style <- if (in_bulk_step()) tb_bulk_spec(bulk(), selected(), defaults)$style else defaults$style
    for (name in names(do.call(c, unname(tb_style_schema(selected()))))) {
      value <- input[[paste0("style_", name)]]
      if (!is.null(value)) style[[name]] <- value
    }
    style$gradient <- input$style_gradient %or% style$gradient %or% ""
    style$formats <- if (selected() == "deg") defaults$style$formats else input$style_formats %or% style$formats
    fields <- setdiff(active_fields(), names(comparison_fields))
    inputs <- stats::setNames(lapply(fields, if (selected() == "figure_layout") figure_input else read_input), fields)
    preset <- if (example_checked()) example_preset()
    if (!is.null(preset)) parameters$species <- preset$species
    if ("gmt" %in% fields && example_checked("gmt") && nzchar(example_path("gmt")) &&
        (identical(parameters$pathway_source, "custom") || identical(parameters$immune_source, "custom"))) {
      parameters$database_version <- "biometa synthetic example"
      parameters$gmt_id_type <- "gene_id"
    }
    if (!in_bulk_step() && selected() %in% c("volcano", "go", "kegg", "gsea", "manual_heatmap")) parameters$group_mode <- "pair"
    if (selected() == "figure_layout") style$panel_weights <- vapply(fields,
      function(key) (input[[paste0("weight_", key)]] %or% 100) / 100, numeric(1))
    input_names <- lapply(fields, function(key) {
      uploaded <- upload_paths[[key]]
      if (identical(inputs[[key]], uploaded$path)) uploaded$name
    })
    spec <- list(tool = selected(), inputs = inputs, params = parameters, style = style,
      project_name = basename(project_folder()),
      input_names = stats::setNames(input_names, fields))
    if (in_bulk_step() && selected() == "figure_layout") {
      flow <- bulk()
      spec$bulk_review <- list(approved_jobs = lapply(flow$approved, basename), skipped = flow$skipped)
    }
    if (in_bulk_step() && selected() != "figure_layout") {
      base <- tb_bulk_spec(bulk(), selected(), defaults)
      fixed <- c("ppi_require_edges", "ppi_reference", "downstream_input")
      spec$params[fixed] <- base$params[fixed]
      if (selected() == "heatmap" && spec$params$group_mode != "pair") spec$params$heatmap_mode <- "deg"
      spec$inputs <- utils::modifyList(base$inputs, spec$inputs)
      spec$style$formats <- unique(c(spec$style$formats, "png"))
      if (!is.null(base$upstream_deg)) {
        spec$comparison_inputs <- capture_comparison(base)
        if (spec$params$group_mode == "pair") {
          index <- comparison_index(base)
          hit <- index$id[index$control == spec$params$control & index$treatment == spec$params$treatment]
          if (length(hit) != 1L) stop("所选两组没有已确认的上游比较结果。")
          spec <- tb_link_deg_outputs(spec, file.path(base$upstream_deg, "outputs", hit))
          spec$inputs <- utils::modifyList(spec$inputs, spec$comparison_inputs[[hit]] %or% list())
          spec$comparison_inputs <- NULL
        } else spec$upstream_deg <- base$upstream_deg
      }
    }
    spec
  }
  observeEvent(input$validate_inputs, {
    spec <- NULL
    tryCatch({
      spec <- collect_spec()
      checks <- tb_validate_inputs(spec, app_root)
      body <- div(role = "status", paste(checks, collapse = "\n"))
      if (is.data.frame(checks)) {
        output$checks_table <- renderTable(checks, striped = TRUE)
        body <- tableOutput("checks_table")
      }
      showModal(modalDialog(title = "输入检查", body, easyClose = TRUE, footer = modalButton("关闭")))
    }, error = function(e) showNotification(tags$pre(tb_error_text(e, spec)), type = "error", duration = 15))
  })
  output$redraw_action <- renderUI({
    current <- job()
    state <- result()
    if (selected() != "deg" && !is.null(visible_job()) && !is.null(state) && state$status == "completed" &&
        identical(selected(), current$tool) && any(file.exists(file.path(current$directory, c("render.rds", "batch.rds"))))) {
      actionButton("redraw", "仅重新绘图", class = "secondary-button")
    }
  })
  observeEvent(input$redraw, {
    current <- req(visible_job())
    if (current$process$is_alive()) return()
    tryCatch({
      request <- collect_spec()
      submit_job(request, redraw_from = current$directory)
    }, error = function(e) showNotification(conditionMessage(e), type = "error"))
  })
  observeEvent(input$run_tool, {
    current <- job()
    if (!is.null(current) && current$process$is_alive()) {
      showNotification("已有任务正在运行，请等待完成或先取消。", type = "warning")
      return()
    }
    spec <- NULL
    tryCatch({
      spec <- collect_spec()
      submit_job(spec)
      updateTabsetPanel(session, "result_tab", selected = "运行日志")
      showNotification("任务已提交，正在独立 R 进程中运行。", type = "message")
    }, error = function(e) showNotification(tags$pre(tb_error_text(e, spec)), type = "error", duration = 15))
  })
  observe({
    invalidateLater(1000, session)
    current <- job()
    if (is.null(current)) return()
    if (!dir.exists(current$directory)) return(restore_job(NULL))
    state <- tb_read_job(current$directory)
    if (state$status %in% c("queued", "running") && !current$process$is_alive()) {
      state$status <- "failed"
      state$error <- state$error %or% "[BW-R02] 分析进程已结束，但没有完成记录。请查看运行日志。"
    }
    previous <- isolate(result())
    if (!identical(previous, state)) {
      result(state)
      if (!state$status %in% c("queued", "running") && !identical(previous$status, state$status)) {
        sync_pins()
        tb_prune_runs(app_root, tb_read_settings(app_root)$retain)
        history_tick(isolate(history_tick()) + 1L)
        if (state$status == "completed" && !is.null(visible_job())) {
          if (in_bulk_step()) { cache_collect(current$directory, bulk_key()); save_bulk_progress() }
          updateTabsetPanel(session, "result_tab", selected = "图形预览")
          showNotification("任务完成，结果与作图数据已保存。", type = "message")
        }
      }
    }
  })
  observeEvent(input$cancel_job, {
    current <- req(visible_job())
    tryCatch({
      tb_stop_job(current)
      sync_pins()
      tb_prune_runs(app_root, tb_read_settings(app_root)$retain)
      result(tb_read_job(current$directory))
      history_tick(history_tick() + 1L)
    }, error = function(e) showNotification(conditionMessage(e), type = "error"))
  })
  observe({
    current <- job()
    state <- result()
    busy <- !is.null(current) && !is.null(state) && state$status %in% c("queued", "running")
    session$sendCustomMessage("analysis-state", list(busy = busy))
  })
  output$analysis_steps <- renderUI({
    state <- visible_result()
    status <- state$status %or% "idle"
    active <- if (status == "completed") 4L else if (status %in% c("queued", "running")) 3L else 1L
    tags$ol(class = "analysis-steps", lapply(seq_len(4), function(i)
      tags$li(class = if (i == active) "current" else if (i < active) "done" else "",
        `aria-current` = if (i == active) "step", c("输入数据", "分析参数", "执行分析", "结果导出")[i])))
  })
  output$job_status <- renderUI({
    state <- visible_result()
    if (is.null(state)) return(div(class = "status-card status-idle", span(class = "status-dot"),
      div(strong("待运行"), `data-help` = "先提供当前工具需要的文件，再确认分组、比较方向和筛选条件，最后点击运行。完成后可查看图片与数据表；仅改颜色或字号时使用重新绘图。")))
    labels <- c(queued = "排队中", running = "正在计算", completed = "任务完成", failed = "运行失败", cancelled = "已取消")
    div(class = paste("status-card", paste0("status-", state$status)), `data-job-id` = visible_job()$id, span(class = "status-dot"),
      div(strong(labels[[state$status]] %or% state$status),
          if (!is.null(state$error) && nzchar(state$error)) tags$pre(class = "task-error", state$error)
          else if (length(state$summary)) div(class = "status-summary", paste(state$summary, collapse = " · ")),
          if (state$status == "failed" && grepl("BW-M02", state$error %or% "", fixed = TRUE))
            actionButton("review_mapping_conflicts", "查看冲突与编号运行选项", class = "secondary-button"),
          if (state$status %in% c("queued", "running", "completed")) {
            progress <- max(0, min(100, as.numeric(state$progress %or% 0)))
            tagList(div(class = "execution-progress", role = "progressbar", `aria-label` = "后台分析进度",
              `aria-valuenow` = progress, `aria-valuemin` = 0, `aria-valuemax` = 100,
              span(style = paste0("width:", progress, "%"))),
              span(class = "execution-percent", paste0(progress, "% · 后台阶段进度")))
          }),
      if (state$status %in% c("queued", "running")) actionButton("cancel_job", "取消", class = "small-button"))
  })
  observeEvent(input$review_mapping_conflicts, {
    req(visible_result()$status == "failed")
    path <- file.path(visible_job()$directory, "outputs/public_gene_mapping.csv")
    req(file.exists(path))
    rows <- read.csv(path, colClasses = "character", check.names = FALSE)
    rows <- rows[rows$conflict_reason == "confirmed_cross_gene", , drop = FALSE]
    columns <- intersect(c("input_id", "input_symbol", "database_symbol", "resolved_id", "symbol_resolved_ids", "symbol_ensembl_ids"), names(rows))
    showModal(modalDialog(title = "核对基因身份", size = "l",
      div(class = "field-help", role = "alert", "下列名称与稳定编号指向不同基因。核对原始注释并确认编号可信后，才选择仅使用稳定编号。"),
      div(style = "overflow-x:auto", tags$table(class = "table", tags$thead(tags$tr(lapply(columns, tags$th))),
        tags$tbody(lapply(seq_len(nrow(rows)), function(i) tags$tr(lapply(columns, function(key) tags$td(rows[[key]][i]))))))),
      footer = tagList(modalButton("保留严格校验"), actionButton("accept_primary_ids", "确认仅使用稳定编号", class = "primary-button"))))
  })
  observeEvent(input$accept_primary_ids, {
    req(visible_result()$status == "failed", grepl("BW-M02", visible_result()$error, fixed = TRUE))
    updateSelectInput(session, "gene_name_column", selected = "__id_only__")
    removeModal()
    showNotification("已选择仅使用编号。请确认当前输入文件与参数，再点击运行当前工具。", duration = 12)
  })
  output$mapping_quality <- renderUI({
    state <- visible_result(); current <- visible_job()
    if (is.null(state) || is.null(current)) return(NULL)
    path <- file.path(current$directory, "outputs/mapping_quality.json")
    if (!file.exists(path)) return(NULL)
    data <- tryCatch(jsonlite::read_json(path, simplifyVector = TRUE), error = function(e) NULL)
    if (is.null(data)) return(NULL)
    fields <- c(input_genes = "输入基因", mapped_genes = "成功映射", unmapped_genes = "未映射（含多重映射）",
      alias_or_name_updates = "别名或名称差异", confirmed_conflicts = "确认冲突", annotated_genes = "具有所选库注释",
      candidate_genes = "按阈值选中", final_universe_genes = "最终富集背景", final_enrichment_genes = "最终参与富集")
    tags$details(class = "mapping-quality", tags$summary(paste0("基因映射质量 · ", data$mapped_genes, "/", data$input_genes,
      "（", round(100 * data$mapped_fraction, 1), "%）"),
      `data-help` = "名称差异和未映射基因逐行记录于 public_gene_mapping.csv。"),
      div(class = "mapping-source", paste(data$species, data$source, data$version, "·", data$mode %or% "映射检查")),
      tags$dl(lapply(intersect(names(fields), names(data)), function(key) tagList(tags$dt(fields[[key]]), tags$dd(data[[key]])))))
  })
  output$result_badge <- renderUI({
    state <- visible_result()
    if (is.null(state)) span(class = "result-tag", "尚无结果") else {
      tool <- catalog$title[match(visible_job()$tool, catalog$id)]
      span(class = "result-tag", tool, " · ", length(state$files %or% character()), " 个文件")
    }
  })
  all_completed_files <- reactive({
    state <- visible_result()
    if (is.null(state) || state$status != "completed") return(character())
    files <- state$files %or% character()
    files[file.exists(files) & !dir.exists(files)]
  })
  comparison_records <- reactive({
    files <- all_completed_files()
    index <- files[basename(files) == "comparisons.csv"]
    if (length(index)) utils::read.csv(index[1L], stringsAsFactors = FALSE, fileEncoding = "UTF-8")
  })
  comparison_id <- reactive({
    records <- comparison_records()
    if (is.null(records)) return(NULL)
    id <- input$comparison_id %or% ""
    if (id %in% records$id) id else records$id[1L]
  })
  output$comparison_picker <- renderUI({
    records <- comparison_records()
    if (is.null(records)) return(NULL)
    label <- paste(records$treatment, "vs", records$control)
    label[records$status == "failed"] <- paste(label[records$status == "failed"], "· 未完成")
    tagList(selectInput("comparison_id", "查看比较", stats::setNames(records$id, label), selected = isolate(comparison_id())),
      textOutput("comparison_note"))
  })
  output$comparison_note <- renderText({
    records <- comparison_records()
    id <- comparison_id()
    if (length(id) && identical(records$status[match(id, records$id)], "failed")) records$message[match(id, records$id)]
  })
  completed_files <- reactive({
    files <- all_completed_files()
    id <- comparison_id()
    if (is.null(id)) return(files)
    base <- normalizePath(file.path(visible_job()$directory, "outputs", id), winslash = "/", mustWork = FALSE)
    normalized <- gsub("\\\\", "/", files)
    files[startsWith(normalized, paste0(base, "/")) | basename(files) == "comparisons.csv"]
  })
  output$preview_panel <- renderUI({
    files <- completed_files()
    images <- files[grepl("[.]png$", files, ignore.case = TRUE) & basename(dirname(files)) != "figure-assets"]
    if (!length(images)) {
      state <- visible_result()
      return(div(class = "preview-empty",
        h4(if (!is.null(state) && state$status == "completed") "此任务没有 PNG 预览" else "等待结果"),
        help_note(if (!is.null(state) && state$status == "completed") "差异分析请查看数据表；绘图预览需启用 PNG 导出。" else "配置参数并运行后显示结果。")))
    }
    if (selected() == "go") images <- images[order(!grepl("go_BP_CC_MF_", basename(images), fixed = TRUE))]
    names <- if (selected() == "gsea") tb_gsea_image_labels(images) else basename(images)
    if (selected() == "go") {
      combined <- grepl("go_BP_CC_MF_", basename(images), fixed = TRUE)
      names[combined] <- paste("GO · BP / CC / MF 合并 ·",
        ifelse(grepl("barplot", names[combined]), "柱形图", "气泡图"))
    }
    if (selected() %in% c("pca", "matrix_pca")) {
      variants <- basename(dirname(images))
      names <- ifelse(variants == "pca_3d", "PCA · 三维",
        ifelse(variants == "pca_loadings", "PCA · 变量负荷", "PCA · 二维"))
    } else if (selected() %in% c("pls", "oplsda")) {
      labels <- c(pls_scores = "PLS · 得分图", pls_vip = "PLS · VIP 重要基因",
        oplsda_scores = "OPLS-DA · 得分图", oplsda_splot = "OPLS-DA · S-Plot",
        oplsda_vip = "OPLS-DA · VIP 重要基因")
      variants <- match(tools::file_path_sans_ext(names), names(labels))
      recognized <- !is.na(variants)
      names[recognized] <- unname(labels[variants[recognized]])
    }
    tagList(selectInput("preview_file", "图形", stats::setNames(images, names)),
      downloadButton("download_preview", "下载当前图"),
      imageOutput("preview_image", height = "auto"))
  })
  output$interactive_network <- renderUI({
    files <- completed_files()
    network <- files[basename(files) == "network.html"]
    if (!length(network)) return(div(class = "preview-empty", h4("等待网络结果"), `data-help` = "网络计算完成后，这里会显示基因或蛋白之间的连接。可拖动节点、滚轮缩放或切换布局；点击精细编辑可打开独立窗口继续筛选和排版。", tabindex = "0"))
    prefix <- paste0("network-", substr(session$token, 1, 12), "-", basename(visible_job()$directory),
      if (!is.null(comparison_id())) paste0("-", comparison_id()))
    addResourcePath(prefix, dirname(network[1]))
    if (!prefix %in% resource_paths) resource_paths <<- c(resource_paths, prefix)
    tags$iframe(src = paste0(prefix, "/network.html"), title = "PPI interactive network", class = "network-frame")
  })
  output$preview_image <- renderImage({
    req(input$preview_file, input$preview_file %in% completed_files())
    list(src = input$preview_file, contentType = "image/png", alt = basename(input$preview_file), width = "100%")
  }, deleteFile = FALSE)
  output$download_preview <- downloadHandler(
    filename = function() {
      image <- req(input$preview_file)
      tb_output_name(image, selected())
    },
    content = function(file) {
      image <- req(input$preview_file)
      req(image %in% completed_files(), grepl("[.]png$", image, ignore.case = TRUE))
      if (!file.copy(image, file, overwrite = TRUE)) stop("无法下载当前图。")
    }
  )
  output$data_selector <- renderUI({
    files <- completed_files()[grepl("[.]csv$", completed_files(), ignore.case = TRUE)]
    if (!length(files)) return(div(class = "empty-small", "运行完成后可查看数据表。"))
    count_files <- files[grepl("^sc_umap_L[1-3]_(counts|matrix_preview)[.]csv$", basename(files))]
    other <- setdiff(files, count_files)
    choices <- if (length(count_files)) list("Count 阅读框" = stats::setNames(count_files, basename(count_files)),
      "其他数据表" = stats::setNames(other, basename(other))) else stats::setNames(files, basename(files))
    tagList(selectInput("data_file", if (length(count_files)) "选择 Count 阅读框或结果数据" else "选择结果数据",
      choices, selected = c(count_files, other)[1L]),
      help_note("为便于浏览，界面最多显示前 200 行，这不表示分析只用了这些行。下载所选文件或整个结果包可以取得完整数据，保留表头便于后续复核。"))
  })
  output$data_preview <- renderTable({
    req(input$data_file, input$data_file %in% completed_files())
    tb_read_preview(input$data_file, n = 200)
  }, striped = TRUE, bordered = FALSE, spacing = "s")
  output$job_log <- renderText({
    state <- visible_result()
    if (is.null(state)) return("暂无日志。")
    paste(state$log %or% "等待日志…", collapse = "\n")
  })
  output$file_list <- renderUI({
    files <- completed_files()
    if (!length(files)) return(div(class = "empty-small", "当前没有已完成的输出文件。"))
    tagList(div(class = "output-directory", visible_job()$directory %or% ""),
      selectInput("download_file_choice", "选择下载文件", stats::setNames(files, basename(files))),
      downloadButton("download_file", "下载所选文件", class = "secondary-button"),
      tags$ul(class = "output-files", lapply(files, function(file) tags$li(span(basename(file)),
          tags$small(format(file.info(file)$size, big.mark = ","), " bytes")))))
  })
  output$download_actions <- renderUI({
    files <- completed_files()
    if (!length(files)) return(NULL)
    editor <- files[basename(files) == "figure-layout.html"]
    open_editor <- if (length(editor)) {
      prefix <- paste0("figure-", substr(session$token, 1, 12), "-", basename(visible_job()$directory))
      if (!prefix %in% resource_paths) {
        addResourcePath(prefix, dirname(editor[1]))
        resource_paths <<- c(resource_paths, prefix)
      }
      tags$a(href = paste0(prefix, "/figure-layout.html"), target = "_blank", rel = "noopener",
        class = "btn secondary-button", "打开排版编辑器 ↗")
    }
    div(class = "download-actions", open_editor, downloadButton("download_zip", "下载结果包", class = "primary-button"),
      downloadButton("download_recipe", "复现 R 脚本", class = "secondary-button"))
  })
  output$download_file <- downloadHandler(
    filename = function() tb_output_name(req(input$download_file_choice), selected()),
    content = function(file) {
      req(input$download_file_choice %in% completed_files())
      file.copy(input$download_file_choice, file, overwrite = TRUE)
    })
  output$download_zip <- downloadHandler(
    filename = function() tb_archive_name(req(visible_job())$directory, basename(project_folder())),
    content = function(file) {
      req(visible_result()$status == "completed")
      tb_zip_results(visible_job()$directory, file, include_reproduce = tb_read_settings(app_root)$include_reproduce)
    }, contentType = "application/zip")
  output$download_recipe <- downloadHandler(
    filename = function() paste0("reproduce-", last_spec()$tool, ".R"),
    content = function(file) {
      req(visible_job(), last_spec())
      tb_write_reproduce(tb_job_request(req(visible_job())$directory), file, app_root)
    })

  history_page <- reactiveVal(1L)
  history_size <- reactiveVal(20L)
  workflow_history <- reactive({ history_tick(); tb_flow_records(app_root) })
  history_total <- reactive(nrow(history()) + length(workflow_history()))
  history_pages <- reactive(max(1L, ceiling(history_total() / history_size())))
  observeEvent(input$history_size, {
    size <- input$history_size
    if (length(size) == 1L && is.finite(size) && size == floor(size) && size >= 1L && size <= 200L) {
      history_size(as.integer(size))
      history_page(1L)
    }
  }, ignoreInit = TRUE)
  observeEvent(input$history_page, {
    page <- input$history_page
    if (is.numeric(page) && length(page) == 1L && is.finite(page)) history_page(max(1L, min(history_pages(), as.integer(page))))
  })
  observeEvent(history_pages(), if (history_page() > history_pages()) history_page(history_pages()))
  output$history_pager <- renderUI({
    page <- min(history_page(), history_pages())
    pages <- history_pages()
    button <- function(n, label, disabled = FALSE) tags$button(type = "button", class = "small-button",
      `data-history-page` = n, `aria-current` = if (identical(as.integer(n), as.integer(page))) "page",
      disabled = if (disabled) "disabled", label)
    div(class = "history-pages", span(paste0("第 ", page, " / ", pages, " 页 · ", history_total(), " 项")),
      button(page - 1L, "上一页", page <= 1L),
      lapply(sort(unique(c(1L, seq.int(max(1L, page-2L), min(pages, page+2L)), pages))), function(n) button(n, n)),
      button(page + 1L, "下一页", page >= pages))
  })
  observeEvent(input$refresh_history, {
    history_tick(history_tick() + 1L)
    showModal(modalDialog(title = "任务记录", size = "l", div(class = "history-scroll", uiOutput("history_modal")),
      easyClose = TRUE, footer = div(class = "history-footer",
        numericInput("history_size", "每页任务数", history_size(), min = 1, max = 200, step = 1),
        uiOutput("history_pager"), modalButton("关闭"))))
  })
  history <- reactive({
    history_tick()
    tb_list_runs(app_root)
  })
  acknowledge_route <- function(kind, nonce, run_id = NULL) {
    session$sendCustomMessage("platform-route-consumed",
      list(kind = kind, nonce = nonce, feature = selected(), runId = run_id))
  }

  issue_projects <- reactiveVal(NULL)
  issue_feedback <- reactiveVal(NULL)
  open_issue_report <- function() {
    history_tick(history_tick() + 1L)
    runs <- head(history(), 30L)
    issue_projects(runs)
    issue_feedback(NULL)
    titles <- catalog$title[match(runs$tool, catalog$id)]
    titles[is.na(titles)] <- runs$tool[is.na(titles)]
    projects <- if (nrow(runs)) stats::setNames(runs$id, paste(titles, runs$created, runs$id, sep = " · "))
    showModal(modalDialog(title = "提交报错", size = "l", easyClose = TRUE,
      div(class = "issue-report",
        selectInput("issue_project", "关联项目（非必选）",
          c("不指定 / 通用问题" = "", projects), selectize = FALSE, width = "100%"),
        selectInput("issue_category", "错误类别（必选）",
          c("请选择错误类别（必选）…" = "", stats::setNames(names(TB_ISSUE_CATEGORIES), TB_ISSUE_CATEGORIES)),
          selectize = FALSE, width = "100%"),
        textInput("issue_title", "问题摘要（选填）", width = "100%"),
        textAreaInput("issue_description", "问题描述（必选）", rows = 5, width = "100%"),
        checkboxInput("issue_diagnostics", "附带运行环境摘要", value = TRUE),
        p(class = "issue-note", "请从描述中移除个人信息、研究数据和凭据。"),
        uiOutput("issue_feedback", `aria-live` = "polite")),
      footer = tagList(modalButton("关闭"), actionButton("issue_report_submit", "提交报错", class = "primary-button"))))
  }
  output$issue_feedback <- renderUI({
    feedback <- req(issue_feedback())
    if (isTRUE(feedback$ok)) {
      return(div(class = "issue-feedback issue-feedback-success", role = "status",
        strong("GitHub Issue 已创建。"),
        tags$a(href = feedback$html_url, target = "_blank", rel = "noopener noreferrer",
          "查看 GitHub Issue", paste0("#", feedback$number))))
    }
    div(class = paste("issue-feedback", if (isFALSE(feedback$authenticated)) "issue-feedback-info" else "issue-feedback-error"),
      if (isFALSE(feedback$authenticated) && !is.null(feedback$md_path)) tagList(
        p("GitHub 不允许非登录用户匿名调用 API 提交 Issue。"),
        p("反馈已保存在本地。请打开预填链接，在 GitHub 登录并提交。")
      ) else p(feedback$message),
      if (!is.null(feedback$md_path)) div(class = "issue-note",
        span("本地归档"), tags$code(feedback$md_path)),
      if (!is.null(feedback$issue_url)) tagList(
        div(class = "issue-actions",
          tags$button(type = "button", class = "secondary-button issue-copy-button",
            `data-copy-issue` = "", "复制 Issue Markdown 内容"),
          tags$a(href = feedback$issue_url, target = "_blank", rel = "noopener noreferrer",
            class = "secondary-button", "在 GitHub 页面中预填提交")),
        tags$textarea(id = "issue_markdown", readonly = "readonly", hidden = "hidden",
          `aria-label` = "Issue Markdown 内容", feedback$body),
        tags$span(class = "issue-note", id = "issue_copy_status", role = "status")))
  })
  observeEvent(input$issue_report_submit, {
    if (isTRUE(issue_feedback()$ok)) return()
    keep_disabled <- FALSE
    on.exit(session$sendCustomMessage("issue-report-finished", list(completed = keep_disabled)))
    category <- input$issue_category %or% ""
    description <- input$issue_description %or% ""
    if (!category %in% names(TB_ISSUE_CATEGORIES) || !nzchar(trimws(description, whitespace = "[\\h\\v]"))) {
      invalid_category <- !category %in% names(TB_ISSUE_CATEGORIES)
      issue_feedback(list(message = if (invalid_category) "请选择错误类别。" else "请填写问题描述。"))
      session$sendCustomMessage("runtime-focus", if (invalid_category) "issue_category" else "issue_description")
      return()
    }
    runs <- issue_projects()
    project <- match(input$issue_project %or% "", runs$id)
    project_row <- if (!is.na(project)) runs[project, , drop = FALSE]
    tryCatch({
      payload <- tb_format_issue_payload(category, description, project_row, input$issue_title %or% "",
        include_diag = isTRUE(input$issue_diagnostics), root = app_root)
      submission <- tb_submit_github_issue(payload, token = tb_read_settings(app_root)$github_token)
      issue_feedback(submission)
      keep_disabled <- isTRUE(submission$ok)
    }, error = function(e) issue_feedback(list(message = "无法准备报错内容。请检查本地归档目录是否可写。")))
  })
  observeEvent(input$platform_action, {
    request <- input$platform_action
    switch(request$action,
      check_updates = {
        settings_actions$open_settings(selected = "R 软件包")
        settings_actions$check_packages()
      },
      report_issue = open_issue_report())
    acknowledge_route("action", request$nonce)
  }, priority = -1)
  pending_delete <- reactiveVal(NULL)
  history_ui <- function(modal = FALSE) {
    runs <- history()
    records <- workflow_history()
    total <- nrow(runs) + length(records)
    if (!total) return(div(class = "history-empty", span(class = "history-icon", "↗"),
      div(strong("暂无任务"))))
    page <- if (modal) min(history_page(), history_pages()) else 1L
    size <- if (modal) history_size() else 10L
    positions <- seq.int((page-1L)*size+1L, min(page*size, total))
    workflow_rows <- lapply(records[positions[positions <= length(records)]], function(record) {
      flow <- record$flow
      kind <- flow$kind %or% "bulk"
      div(class = "history-item", div(strong(menu_catalog$title[match(kind, menu_catalog$id)]),
        tags$small(format(record$saved), " · ", switch(flow$phase %or% "step", setup = "输入设置",
          graph = "导图草稿", order = "确认执行顺序", bulk_plan = "选择分析流程", paste("步骤", flow$step)))),
        span(class = "history-status", if (identical(record$active, FALSE)) "false" else "进行中"),
        if (!identical(record$active, FALSE)) tags$button(type = "button", class = "small-button",
          `data-flow-history-resume` = flow$id, "继续分析"))
    })
    indexes <- positions[positions > length(records)] - length(records)
    tags$div(class = "history-list", workflow_rows, lapply(indexes, function(i) {
      title <- catalog$title[match(runs$tool[i], catalog$id)]
      path <- runs$directory[i]
      live <- runs$status[i] %in% c("queued", "running")
      has_outputs <- !live && length(list.files(file.path(path, "outputs"), recursive = TRUE, all.files = TRUE)) > 0L
      quick <- if (has_outputs) {
        key <- paste0(if (modal) "history_zip_" else "recent_zip_", gsub("-", "_", runs$id[i]))
        output[[key]] <- downloadHandler(
          filename = function() tb_archive_name(path, basename(project_folder())),
          content = function(file) {
            req(dir.exists(path))
            tb_zip_outputs(path, file, include_reproduce = tb_read_settings(app_root)$include_reproduce)
          },
          contentType = "application/zip")
        downloadLink(key, "快速导出", class = "small-button")
      }
      failed <- identical(runs$status[i], "failed")
      diagnostic <- if (failed) {
        key <- paste0(if (modal) "history_debug_" else "recent_debug_", gsub("-", "_", runs$id[i]))
        output[[key]] <- downloadHandler(
          filename = function() sub("[.]zip$", "_debug.zip", tb_archive_name(path, basename(project_folder()))),
          content = function(file) tb_zip_diagnostics(path, file, app_root), contentType = "application/zip")
        downloadLink(key, "导出日志", class = "small-button diagnostic-export", title = "包含本任务输入、参数、样式、完整日志与脚本；可供本地排查。")
      } else tags$button(type = "button", class = "small-button diagnostic-disabled", disabled = "disabled",
        title = "仅失败任务提供诊断包", "导出日志")
      div(class = "history-item", div(strong(if (is.na(title)) runs$tool[i] else title),
          tags$small(runs$created[i], " · ", runs$id[i])),
        span(class = paste("history-status", paste0("history-", runs$status[i])), runs$status[i]),
        div(class = "history-actions",
          tags$button(type = "button", class = "small-button", `data-run` = path, "查看"),
          quick,
          diagnostic,
          tags$button(type = "button", class = "small-button", `data-run-delete` = path,
            disabled = if (live) "disabled", "删除")))
    }))
  }
  output$history_list <- renderUI(history_ui())
  output$history_modal <- renderUI(history_ui(modal = TRUE))
  observeEvent(input$history_delete, {
    runs <- history()
    req(input$history_delete %in% runs$directory)
    pending_delete(input$history_delete)
    showModal(modalDialog(title = "删除任务", div("删除任务 ", basename(input$history_delete), " 及其本地输出和输入快照？"),
      footer = tagList(modalButton("取消"), actionButton("history_delete_confirm", "确认删除"))))
  })
  observeEvent(input$history_delete_confirm, {
    path <- req(pending_delete())
    viewing <- identical(basename(path), view_id())
    if (viewing) view_id(NULL)
    sync_pins()
    removed <- tryCatch(tb_delete_run(app_root, path), error = function(e) {
      showNotification(conditionMessage(e), type = "error")
      FALSE
    })
    if (removed) {
      if (identical(job()$directory, path)) restore_job(NULL)
      history_tick(history_tick() + 1L)
      showNotification("任务已删除。")
    } else {
      if (viewing && dir.exists(path)) view_id(basename(path))
      sync_pins()
      showNotification("任务正在使用或已不存在。", type = "warning")
    }
    pending_delete(NULL)
    removeModal()
  })
  open_history_run <- function(row) {
    directory <- row$directory
    existing <- job()
    if (!is.null(existing) && !identical(existing$directory, directory) && existing$process$is_alive()) {
      showNotification("请等待当前任务完成后再查看其他记录。", type = "warning")
      return(FALSE)
    }
    if (!row$tool %in% catalog$id) {
      showNotification("当前工作站无法打开此任务所属的工具。", type = "warning")
      return(FALSE)
    }
    # 同一服务中仍在运行的历史任务保留真实进程句柄；查看不会启动新任务。
    stopped <- list(is_alive = function() FALSE)
    live <- tb_lookup_job(directory)
    restored <- live %or% list(process = stopped, directory = directory, id = row$id)
    restored$tool <- row$tool
    bulk_active(FALSE)
    choose_tool(row$tool)
    restore_job(restored)
    updateTabsetPanel(session, "result_tab",
      selected = if (result()$status %in% c("queued", "running", "failed")) "运行日志" else "图形预览")
    TRUE
  }
  observeEvent(input$history_run, {
    runs <- history()
    index <- match(input$history_run, runs$directory)
    req(!is.na(index))
    if (open_history_run(runs[index, , drop = FALSE])) removeModal()
  })
  observeEvent(input$platform_run, {
    request <- input$platform_run
    run_id <- NULL
    on.exit(acknowledge_route("run", request$nonce, run_id))
    history_tick(history_tick() + 1L)
    runs <- history()
    index <- match(request$id %or% "", runs$id)
    if (is.na(index)) {
      showNotification("未找到此任务。", type = "warning")
    } else if (open_history_run(runs[index, , drop = FALSE])) {
      run_id <- runs$id[index]
    }
  })
  session$onSessionEnded(function() {
    .tb_task_views[[session$token]] <- NULL
    for (prefix in resource_paths) removeResourcePath(prefix)
    # 浏览器断开后任务由服务注册表保持；关闭启动器会结束服务及其子进程。
    invisible(NULL)
  })
}

attr(ui, "http_methods_supported") <- c("GET", "POST", "PUT", "DELETE", "PATCH")
shinyApp(ui, server, uiPattern = ".*")
