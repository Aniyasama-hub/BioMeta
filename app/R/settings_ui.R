tb_settings_help <- function(control, explanation) {
  div(class = "control-help", `data-help` = explanation, control)
}

tb_settings_actions <- function(...) div(class = "settings-actions", ...)

tb_settings_section <- function(title, ...) tags$section(class = "settings-section",
  tags$h4(class = "settings-section-title", title), div(class = "settings-grid", ...))

tb_runtime_picker <- function(id, label, value) div(class = "runtime-picker",
  tb_settings_help(textInput(paste0("settings_", id), label, value),
    "浏览本机选择、自动检测或手动输入可执行文件的完整路径。"),
  selectInput(paste0("runtime_method_", id), "配置方式",
    c("选择方式…" = "", "自动嗅探" = "detect", "浏览本地选择" = "browse", "手动输入" = "manual")),
  uiOutput(paste0("runtime_candidates_", id)))

tb_system_ui <- function(root, project_ui, selected = NULL) {
  cfg <- tb_read_settings(root)
  github_token_field <- htmltools::tagQuery(passwordInput("settings_github_token", "GitHub Token"))$
    find("input")$addAttrs(autocomplete = "new-password")$allTags()
  modalDialog(title = "设置", size = "l", easyClose = TRUE,
    div(class = "workbench-settings", tabsetPanel(id = "settings_tabs", selected = selected,
      tabPanel("工作空间", value = "项目工作空间", project_ui),
      tabPanel("界面与交互", value = "界面风格",
        div(class = "settings-grid",
          div(
            selectInput("settings_language", "界面语言", c("简体中文" = "zh-CN",
              "繁體中文" = "zh-TW", "English" = "en", "Français" = "fr"), selected = cfg$language),
            actionButton("settings_language_save", "应用语言", class = "small-button")),
          radioButtons("settings_theme", "界面主题", c("黑夜" = "night", "亮色" = "classic", "护眼" = "eyecare"),
            selected = cfg$theme, inline = TRUE),
          tb_settings_help(selectInput("settings_motion", "动效",
            c("标准" = "standard", "减少动效" = "reduced"), selected = cfg$motion, selectize = FALSE),
            "减少面板与控件切换时的动画。系统的减少动态效果设置也有效。"),
          selectInput("settings_density", "界面密度",
            c("舒适" = "comfortable", "紧凑" = "compact"), selected = cfg$density, selectize = FALSE),
          tb_settings_help(selectInput("settings_tooltip", "悬停与焦点提示",
            c("启用" = "hover", "关闭" = "off"), selected = cfg$tooltip, selectize = FALSE),
            "指针悬停或键盘聚焦时显示操作说明。"),
          tb_settings_help(checkboxInput("settings_collapse_advanced", "默认折叠高级面板", cfg$collapse_advanced),
            "设定新打开的高级参数区的展开状态。")),
        tb_settings_actions(actionButton("settings_theme_save", "保存界面设置", class = "primary-button"))),
      tabPanel("分析与绘图默认",
        tb_settings_section("差异分析与 PCA",
          tb_settings_help(numericInput("settings_padj", "默认调整后 P 值阈值", cfg$padj,
            min = 0, max = 1, step = 0.01), "调整后 P 值阈值须大于 0 且不超过 1。"),
          tb_settings_help(numericInput("settings_log2fc", "默认 |log₂FC| 阈值", cfg$log2fc,
            min = 0, step = 0.1), "按变化倍数的绝对值筛选差异基因。"),
          tb_settings_help(selectInput("settings_direction", "差异方向", c("全部" = "all", "上调" = "up", "下调" = "down"),
            selected = cfg$direction, selectize = FALSE), "决定差异基因筛选保留上调、下调还是两个方向。"),
          tb_settings_help(selectInput("settings_fit_type", "离散度拟合",
            c("Parametric" = "parametric", "Local" = "local", "Mean" = "mean"),
            selected = cfg$fit_type, selectize = FALSE), "设定 DESeq2 拟合基因平均表达量与离散度关系的方法。"),
          tb_settings_help(numericInput("settings_min_count", "Count 下限", cfg$min_count, min = 0, step = 1),
            "原始计数达到此下限才计入表达样本。"),
          tb_settings_help(numericInput("settings_min_samples", "至少达到下限的样本数", cfg$min_samples, min = 1, step = 1),
            "至少几个样本达到计数下限才保留基因。"),
          tb_settings_help(numericInput("settings_pca_top", "参与 PCA 的高变基因数", cfg$pca_top, min = 2, step = 1),
            "选波动最大的前 N 个基因做 PCA。"),
          tb_settings_help(checkboxInput("settings_pca_scale", "PCA 前按基因标准化", cfg$pca_scale),
            "统一特征尺度后计算 PCA。")),
        tb_settings_section("热图",
          tb_settings_help(numericInput("settings_heatmap_top", "默认热图行数上限", cfg$heatmap_top,
            min = 1, step = 1), "限制热图展示的候选基因或通路数量。"),
          tb_settings_help(checkboxInput("settings_row_scale", "默认按行标准化", cfg$row_scale),
            "按行标准化，比较同一基因的相对高低。"),
          tb_settings_help(selectInput("settings_distance", "默认距离度量",
            c("Pearson" = "pearson", "Spearman" = "spearman", "欧氏距离" = "euclidean", "曼哈顿距离" = "manhattan"),
            selected = cfg$distance, selectize = FALSE), "聚类时衡量表达模式之间的距离。"),
          tb_settings_help(selectInput("settings_linkage", "默认聚类连接算法",
            c("Complete 完全连接" = "complete", "Average 平均连接" = "average", "Single 单连接" = "single", "Ward.D2 最小方差" = "ward.D2"),
            selected = cfg$linkage, selectize = FALSE), "合并两个簇时计算簇间距离。Ward.D2 须搭配欧氏距离。")),
        tb_settings_section("单细胞分析",
          tb_settings_help(selectInput("settings_sc_norm_method", "归一化算法", c("LogNormalize", "edgeR_TMM", "SCTransform"),
            selected = cfg$sc_norm_method, selectize = FALSE), "归一化处理细胞间的测序深度差异，生成供后续分析使用的表达值。"),
          tb_settings_help(selectInput("settings_sc_dimred_method", "降维算法", c("UMAP", "tSNE", "PCA"),
            selected = cfg$sc_dimred_method, selectize = FALSE), "将每个细胞的表达特征压缩成少量坐标，用于展示细胞间关系。"),
          tb_settings_help(selectInput("settings_sc_cluster_method", "聚类算法", c("Louvain", "Leiden", "Walktrap"),
            selected = cfg$sc_cluster_method, selectize = FALSE), "根据细胞近邻图识别表达相似的细胞群。"),
          tb_settings_help(selectInput("settings_sc_doublet_method", "双细胞识别算法",
            c("关闭" = "none", "pANN kNN（内置）" = "pANN_kNN", "scDblFinder"),
            selected = cfg$sc_doublet_method, selectize = FALSE), "内置 pANN kNN 模拟双细胞并根据其近邻比例评分。"),
          tb_settings_help(selectInput("settings_sc_trajectory_method", "拟时序算法",
            c("MST_Diffusion_内置" = "MST_Diffusion", "Slingshot", "Monocle3"),
            selected = cfg$sc_trajectory_method, selectize = FALSE), "内置方法结合聚类中心最小生成树和细胞图扩散距离。"),
          tb_settings_help(selectInput("settings_sc_deg_method", "单细胞差异分析方法",
            c("细胞组 Wilcoxon" = "wilcoxon", "按生物样本汇总后运行 DESeq2" = "pseudobulk"),
            selected = cfg$sc_deg_method, selectize = FALSE),
            "Wilcoxon 用于细胞组探索。若要比较生物样本，请选择伪批量 DESeq2，每组至少两个独立样本。")),
        tb_settings_section("图形样式与导出",
          tb_settings_help(selectInput("settings_palette_preset", "科研配色预设",
            c("使用各工具默认配色" = "default", stats::setNames(names(tb_palettes()), names(tb_palettes()))),
            selected = cfg$palette_preset, selectize = FALSE), "为支持配色的新图选择初始色板。"),
          tb_settings_help(selectInput("settings_plot_theme", "坐标版式",
            c("简洁轴线" = "classic", "细网格" = "minimal", "完整边框" = "bw"),
            selected = cfg$plot_theme, selectize = FALSE), "设定坐标轴、网格和图框的初始样式。"),
          tb_settings_help(selectInput("settings_font_family", "图形字体",
            c("无衬线 Sans" = "sans", "衬线 Serif" = "serif", "等宽 Mono" = "mono"),
            selected = cfg$font_family, selectize = FALSE), "为新图选择标签和标题的字体类别。"),
          tb_settings_help(selectInput("settings_legend_position", "图例位置",
            c("右侧" = "right", "下方" = "bottom", "左侧" = "left", "上方" = "top", "隐藏" = "none"),
            selected = cfg$legend_position, selectize = FALSE),
            "选择图例放在主图哪一边，或隐藏图例。图例会占用独立空间，以减少与主图相互遮挡。"),
          tb_settings_help(selectInput("settings_legend_direction", "图例排列方向",
            c("随位置自动" = "auto", "横排" = "horizontal", "竖排" = "vertical"),
            selected = cfg$legend_direction, selectize = FALSE), "单独控制图例项是横排还是竖排，不受图例所在方位限制。"),
          tb_settings_help(selectInput("settings_dpi", "默认导出分辨率", c("300 DPI" = "300", "600 DPI" = "600"),
            selected = as.character(cfg$dpi), selectize = FALSE), "控制 PNG、TIFF 等栅格图的像素密度。"),
          selectInput("settings_export_format", "默认导出格式", c("PNG" = "png", "PDF" = "pdf", "SVG" = "svg", "TIFF" = "tiff"),
            selected = cfg$export_format, selectize = FALSE)),
        tb_settings_actions(actionButton("settings_analysis_save", "保存分析默认值", class = "primary-button"))),
      tabPanel("保存与导出", value = "保存设置",
        tb_settings_help(textInput("settings_export_folder", "导出文件夹", cfg$export_folder),
          "完成的任务自动复制到该文件夹。留空时，结果保存在工作站任务目录。"),
        tb_settings_actions(actionButton("settings_export_browse", "浏览本地文件夹", class = "secondary-button")),
        tb_settings_help(checkboxInput("settings_workflow_autosave", "自动化分析逐步保存", cfg$workflow_autosave),
          "保存流程进度、输入和选图。重新打开工作站后可以继续。"),
        tb_settings_help(checkboxInput("settings_include_reproduce", "导出时附带 reproduce.R", cfg$include_reproduce),
          "在分析结果包中附带独立复现脚本及其所需输入。"),
        tb_settings_actions(actionButton("settings_storage_save", "保存导出设置", class = "primary-button"))),
      tabPanel("示例数据", uiOutput("example_catalog"), uiOutput("example_details"),
        tb_settings_actions(downloadButton("download_example_data", "下载示例数据包",
          `data-help` = "打包当前示例提供的输入文件、来源与使用说明。"))),
      tabPanel("运行环境",
        tb_runtime_picker("rscript", "Rscript 路径", cfg$rscript),
        tb_runtime_picker("python", "Python 路径（可选）", cfg$python),
        tb_runtime_picker("rstudio", "RStudio 路径（可选）", cfg$rstudio),
        tb_settings_help(numericInput("settings_parallel_workers", "并行工作进程", cfg$parallel_workers,
          min = 1, max = 8, step = 1), "适用于支持并行的分析，增加进程数会占用更多内存。"),
        tb_settings_actions(
          actionButton("settings_probe", "检查环境与版本", class = "secondary-button",
            `data-help` = "查询所选 R、Python 和 RStudio 的版本，以及所选 R 对应的 Bioconductor 发行版。"),
          actionButton("settings_runtime_save", "保存运行环境", class = "primary-button",
            `data-help` = "Rscript 路径于工作站下次启动时生效。")),
        verbatimTextOutput("settings_versions")),
      tabPanel("R 软件包", uiOutput("package_controls"),
        uiOutput("dependency_table", class = "package-table-scroll"), verbatimTextOutput("package_update_log")),
      tabPanel("缓存与系统", value = "任务缓存",
        tb_settings_help(numericInput("settings_retain", "保留最近任务数", cfg$retain, min = 0, max = 10000, step = 1),
          "0 表示不限。正在运行、当前查看或被工作流引用的任务会保留。"),
        tb_settings_actions(actionButton("settings_retain_save", "保存并清理", class = "primary-button")),
        tb_settings_actions(
          actionButton("settings_clean_empty", "清理空缓存目录", class = "secondary-button",
            `data-help` = "清理闲置的空缓存和工作站临时目录。"),
          downloadButton("settings_diagnostics", "导出系统诊断",
            `data-help` = "下载 R 运行环境与软件包版本报告。"),
          actionButton("settings_report_issue", "提交报错", class = "secondary-button"),
          actionButton("settings_exit", "退出工作站", class = "secondary-button",
            `data-help` = "结束本机工作站服务。已保存的任务可在下次启动后查看。")),
        tb_settings_help(github_token_field, "用于直接提交 GitHub 反馈，留空可在浏览器中提交。"),
        htmltools::tagAppendAttributes(textOutput("settings_github_token_status"), role = "status"),
        tb_settings_actions(
          actionButton("settings_github_token_save", "保存 GitHub Token", class = "primary-button"),
          actionButton("settings_github_token_clear", "清除 GitHub Token", class = "secondary-button"))))),
    footer = tagList(actionButton("settings_report_issue_footer", "提交报错", class = "secondary-button"),
      modalButton("关闭")))
}

tb_settings_server <- function(input, output, session, root, refresh_history, project_ui,
                               preferences_changed = function(keys) NULL, open_issue_report = NULL) {
  versions <- reactiveVal(paste("R", getRversion()))
  candidates <- reactiveValues(rscript = NULL, python = NULL, rstudio = NULL)
  github_token_configured <- reactiveVal(nzchar(tb_read_settings(root)$github_token))
  notify_error <- function(e) showNotification(conditionMessage(e), type = "error", duration = 12)
  save_preferences <- function(values) {
    cfg <- tb_save_settings(root, utils::modifyList(tb_read_settings(root), values))
    preferences_changed(names(values))
    cfg
  }
  settings_inputs <- function(keys) {
    values <- lapply(keys, function(key) {
      value <- input[[paste0("settings_", key)]]
      req(!is.null(value))
      value
    })
    stats::setNames(values, keys)
  }
  observeEvent(input$settings_language_save, tryCatch({
    cfg <- save_preferences(settings_inputs("language"))
    session$sendCustomMessage("workbench-language", cfg$language)
  }, error = notify_error))
  observeEvent(input$settings_theme_save, tryCatch({
    cfg <- save_preferences(settings_inputs(c("language", "theme", "motion", "density", "tooltip", "collapse_advanced")))
    session$sendCustomMessage("workbench-language", cfg$language)
    session$sendCustomMessage("workbench-theme", list(theme = cfg$theme))
    session$sendCustomMessage("workbench-preferences", list(motion = cfg$motion, density = cfg$density,
      tooltip = cfg$tooltip, collapseAdvanced = cfg$collapse_advanced))
    showNotification("界面设置已保存。", type = "message")
  }, error = notify_error))
  observeEvent(input$settings_analysis_save, tryCatch({
    values <- settings_inputs(c(
      "padj", "log2fc", "direction", "fit_type", "min_count", "min_samples", "pca_top", "pca_scale",
      "heatmap_top", "row_scale", "distance", "linkage",
      "sc_norm_method", "sc_dimred_method", "sc_cluster_method", "sc_doublet_method", "sc_trajectory_method", "sc_deg_method",
      "palette_preset", "plot_theme", "font_family", "legend_position", "legend_direction", "dpi", "export_format"
    ))
    values$dpi <- as.integer(values$dpi)
    if (identical(values$linkage, "ward.D2") && !identical(values$distance, "euclidean"))
      stop("Ward.D2 须搭配欧氏距离。")
    save_preferences(values)
    showNotification("分析默认值已保存。", type = "message")
  }, error = notify_error))
  observeEvent(input$settings_export_browse, tryCatch({
    path <- tb_pick_local(root, "folder")
    if (nzchar(path)) updateTextInput(session, "settings_export_folder", value = path)
  }, error = notify_error))
  observeEvent(input$settings_storage_save, tryCatch({
    path <- trimws(input$settings_export_folder %||% "")
    if (nzchar(path)) {
      if (!grepl("^([A-Za-z]:[/\\\\]|/|\\\\\\\\)", path)) stop("请填写完整的本地文件夹地址。")
      dir.create(path, recursive = TRUE, showWarnings = FALSE)
      if (!dir.exists(path) || file.access(path, 2) != 0L) stop("保存地址不存在或不可写。")
      path <- normalizePath(path, winslash = "/", mustWork = TRUE)
    }
    values <- settings_inputs(c("workflow_autosave", "include_reproduce"))
    save_preferences(c(list(export_folder = path), values))
    showNotification("保存设置已更新。")
  }, error = notify_error))
  runtime_fields <- function() {
    if (any(vapply(c("rscript", "python", "rstudio"), function(field) !is.null(candidates[[field]]), logical(1))))
      stop("请先确认嗅探结果中的环境，或取消本次选择。")
    r <- trimws(input$settings_rscript %||% "")
    python <- trimws(input$settings_python %||% "")
    rv <- tb_runtime_version(r, "R")
    pv <- tb_runtime_version(python, "Python")
    studio <- trimws(input$settings_rstudio %||% "")
    if (nzchar(studio) && (!file.exists(studio) || !grepl("^rstudio[.]exe$", basename(studio), ignore.case = TRUE))) stop("请选择真实的 rstudio.exe。")
    selected_r <- if (nzchar(r)) r else file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
    bioc <- processx::run(selected_r, c("--vanilla", "-e", "if(requireNamespace('BiocManager',quietly=TRUE)) cat(as.character(BiocManager::version())) else cat('—')"), timeout = 15000, env = tb_runtime_env(), windows_hide_window = TRUE)$stdout
    studio_version <- if (nzchar(studio)) processx::run("powershell.exe",
      c("-NoProfile", "-Command", "(Get-Item -LiteralPath $env:BIOMETA_PROBE_RSTUDIO).VersionInfo.ProductVersion"),
      timeout = 10000, env = c(tb_runtime_env(), BIOMETA_PROBE_RSTUDIO = studio), windows_hide_window = TRUE)$stdout else ""
    rust_bin <- if (exists("tb_rust_binary", mode = "function")) tb_rust_binary(root) else NULL
    versions(paste("R", if (nzchar(rv)) rv else paste(getRversion(), "（当前）"),
      "\nPython", if (nzchar(pv)) sub("^Python ", "", pv) else "—", "\nBioconductor", trimws(bioc),
      "\nRStudio", if (nzchar(trimws(studio_version))) trimws(studio_version) else "—",
      "\nRust core", if (!is.null(rust_bin)) rust_bin else "未启用（纯 R 模式）"))
    list(rscript = r, python = python, rstudio = studio)
  }
  open_settings <- function(selected = NULL) {
    github_token_configured(nzchar(tb_read_settings(root)$github_token))
    showModal(tb_system_ui(root, project_ui(), selected = selected), session = session)
  }
  observeEvent(input$show_environment, open_settings())
  observeEvent(input$settings_probe, tryCatch(runtime_fields(), error = notify_error))
  observeEvent(input$settings_runtime_save, tryCatch({
    values <- runtime_fields()
    previous_r <- tb_read_settings(root)$rscript
    save_preferences(c(values, settings_inputs("parallel_workers")))
    if (!identical(previous_r, values$rscript)) report(NULL)
    showNotification("已保存，R 路径在下次启动生效。")
  }, error = notify_error))
  for (id in c("rscript", "python", "rstudio")) local({
    field <- id; kind <- c(rscript = "R", python = "Python", rstudio = "RStudio")[[field]]
    output[[paste0("runtime_candidates_", field)]] <- renderUI({
      rows <- candidates[[field]]
      if (is.null(rows)) return(NULL)
      div(class = "runtime-candidates", strong(paste("发现", nrow(rows), "个", kind, "环境，请指定本工作站使用的版本")),
        radioButtons(paste0("runtime_choice_", field), "版本与实际地址",
          stats::setNames(rows$path, paste(rows$version, "·", rows$path, "·", rows$source)), selected = character()),
        actionButton(paste0("runtime_confirm_", field), "使用所选环境", class = "primary-button"),
        actionButton(paste0("runtime_cancel_", field), "取消选择", class = "small-button"))
    })
    observeEvent(input[[paste0("runtime_confirm_", field)]], tryCatch({
      rows <- candidates[[field]]; chosen <- input[[paste0("runtime_choice_", field)]] %||% ""
      if (!nzchar(chosen) || !chosen %in% rows$path[rows$available]) stop("请选择一个能正常运行的环境。不可用环境可浏览或手动重新指定。")
      updateTextInput(session, paste0("settings_", field), value = chosen)
      candidates[[field]] <- NULL
      showNotification("环境已选定；检查后点击保存。")
    }, error = notify_error))
    observeEvent(input[[paste0("runtime_cancel_", field)]], candidates[[field]] <- NULL)
    observeEvent(input[[paste0("runtime_method_", field)]], tryCatch({
      method <- input[[paste0("runtime_method_", field)]]
      if (identical(method, "detect")) {
        note <- showNotification(paste("正在查找", kind, "环境并核验版本…"), duration = NULL)
        on.exit(removeNotification(note))
        rows <- tb_find_runtimes(kind, root, input[[paste0("settings_", field)]] %||% "")
        if (nrow(rows) == 1L && rows$available[1]) {
          updateTextInput(session, paste0("settings_", field), value = rows$path[1])
          candidates[[field]] <- NULL
          showNotification(paste("找到", kind, rows$version[1], "；请检查并保存。"))
        } else candidates[[field]] <- rows
      }
      if (identical(method, "browse")) {
        path <- tb_pick_local(root, kind)
        if (nzchar(path)) {
          candidates[[field]] <- NULL
          updateTextInput(session, paste0("settings_", field), value = path)
        }
      }
      if (identical(method, "manual")) {
        candidates[[field]] <- NULL
        session$sendCustomMessage("runtime-focus", paste0("settings_", field))
      }
      updateSelectInput(session, paste0("runtime_method_", field), selected = "")
    }, error = notify_error))
  })
  output$settings_versions <- renderText(versions())

  observeEvent(input$settings_retain_save, tryCatch({
    n <- input$settings_retain
    if (length(n) != 1L || !is.finite(n) || n != floor(n) || n < 0L || n > 10000L)
      stop("保留条目数须为 0–10000 的整数。")
    cfg <- save_preferences(list(retain = as.integer(n)))
    removed <- tb_prune_runs(root, cfg$retain)
    refresh_history()
    showNotification(paste("已保存。清理任务", removed, "项。"))
  }, error = notify_error))
  observeEvent(input$settings_clean_empty, tryCatch({
    removed <- tb_clean_empty_cache(root)
    showNotification(tagList(span("已清理空目录"), " ", removed), type = "message")
  }, error = notify_error))
  output$settings_github_token_status <- renderText({
    if (github_token_configured()) "已保存 GitHub Token" else "尚未保存 GitHub Token"
  })
  observeEvent(input$settings_github_token_save, tryCatch({
    token <- input$settings_github_token
    if (!is.character(token) || length(token) != 1L || is.na(token) || !nzchar(trimws(token)))
      stop("请输入 GitHub Token。")
    save_preferences(list(github_token = trimws(token)))
    github_token_configured(TRUE)
    updateTextInput(session, "settings_github_token", value = "")
    showNotification("GitHub Token 已保存。", type = "message")
  }, error = notify_error))
  observeEvent(input$settings_github_token_clear, tryCatch({
    save_preferences(list(github_token = ""))
    github_token_configured(FALSE)
    updateTextInput(session, "settings_github_token", value = "")
    showNotification("GitHub Token 已清除。", type = "message")
  }, error = notify_error))
  if (is.function(open_issue_report)) {
    observeEvent(input$settings_report_issue, open_issue_report())
    observeEvent(input$settings_report_issue_footer, open_issue_report())
  }
  output$settings_diagnostics <- downloadHandler(
    filename = function() paste0("biometa-system-", Sys.Date(), ".txt"),
    content = function(file) {
      deps <- tb_dependency_report()
      writeLines(enc2utf8(c("biometa system diagnostics", format(Sys.time(), tz = "UTC", usetz = TRUE),
        paste("OS:", R.version$os), paste("Active R:", getRversion()), versions(), "", "R packages",
        paste(deps$package, ifelse(deps$installed, deps$version, "missing"),
          ifelse(deps$required, "required", "optional"), sep = "\t"))), file, useBytes = TRUE)
    }, contentType = "text/plain")

  report <- reactiveVal(NULL)
  package_process <- reactiveVal(NULL)
  package_busy <- reactiveVal(FALSE)
  package_message <- reactiveVal("")
  package_log <- reactiveVal(NULL)
  output$package_controls <- renderUI(tb_settings_actions(
    actionButton("settings_check_packages", "检查版本", class = "secondary-button",
      disabled = if (package_busy()) "disabled",
      `data-help` = "联网查询与所选 R 和 Bioconductor 兼容的软件包版本。"),
    actionButton("settings_update_packages", "安装与更新", class = "primary-button",
      disabled = if (package_busy()) "disabled",
      `data-help` = "在工作站专用库安装所需软件包或更新旧版本。重启后加载新版本。")))
  output$dependency_table <- renderUI({
    data <- report()
    required <- tb_dependency_report()
    if (is.null(data)) data <- data.frame(package = required$package,
      current = ifelse(required$installed, required$version, "未安装"), latest = NA_character_,
      description = required$role, url = tb_package_url(required$package), outdated = FALSE)
    render_packages <- function(data) tags$table(class = "table table-striped", tags$thead(tags$tr(lapply(
      c("包名", "当前版本", "最新版本", "功能简介", "包对应网址", "操作"), tags$th))),
      tags$tbody(lapply(seq_len(nrow(data)), function(i) {
        row <- data[i, ]
        tags$tr(tags$td(row$package), tags$td(row$current), tags$td(if (is.na(row$latest)) "—" else row$latest),
          tags$td(row$description), tags$td(if (grepl("^https?://", row$url)) tags$a(href = row$url, target = "_blank", rel = "noopener", "包主页")),
          tags$td(tags$button(type = "button", class = if (row$outdated) "primary-button" else "small-button",
            disabled = if (!row$outdated || package_busy()) "disabled", `data-update-package` = row$package,
            if (row$outdated) { if (row$current == "未安装") "安装包" else "更新包" } else "—")))
      })))
    core_names <- required$package[required$required]
    core <- data[data$package %in% core_names, , drop = FALSE]
    purpose <- unname(tb_package_purpose[core$package])
    core$description[!is.na(purpose)] <- purpose[!is.na(purpose)]
    extra <- data[!data$package %in% core_names, , drop = FALSE]
    tagList(h4("必需软件包"), render_packages(core), h4("可选软件包"), render_packages(extra))
  })
  start_packages <- function(mode, packages = character()) {
    if (tb_jobs_running() || tb_package_updating() || (!is.null(package_process()) && package_process()$is_alive())) stop("请等待分析或包管理任务完成。")
    cfg <- tb_read_settings(root)
    selected_r <- if (nzchar(cfg$rscript)) cfg$rscript else file.path(R.home("bin"), "Rscript.exe")
    selected_version <- trimws(processx::run(selected_r,
      c("--vanilla", "-e", "cat(as.character(getRversion()))"), timeout = 10000, env = tb_runtime_env())$stdout)
    lib <- cfg$package_library
    if (!nzchar(lib) || !identical(cfg$library_r, selected_version))
      lib <- file.path(root, "results", "toolbox", "libraries", paste0("R-", selected_version))
    if (mode == "update") {
      previous <- lib
      lib <- tempfile("update-", tmpdir = file.path(root, "results", "toolbox", "libraries"))
      dir.create(dirname(lib), recursive = TRUE, showWarnings = FALSE)
      dir.create(lib)
      if (dir.exists(previous)) {
        files <- list.files(previous, full.names = TRUE, all.files = TRUE, no.. = TRUE)
        if (length(files) && !all(file.copy(files, lib, recursive = TRUE))) stop("无法准备独立更新库。")
      }
    }
    dir.create(lib, recursive = TRUE, showWarnings = FALSE)
    path <- tempfile("package-report-", tmpdir = dirname(lib), fileext = ".rds")
    events_path <- paste0(path, ".events.jsonl")
    seen_events <- 0L
    summary_sent <- FALSE
    process <- tb_package_job(root, mode, path, packages, lib)
    package_process(process)
    .tb_package_update$busy <- TRUE
    package_busy(TRUE)
    package_log(paste0(path, ".log"))
    package_message(if (mode == "update") "正在后台静默下载与更新；可关闭设置继续使用工作站…" else "正在读取所选 R 的软件包与仓库版本…")
    emit_toast <- function(payload) {
      tryCatch(session$sendCustomMessage("bm-package-toast", payload), error = function(e) NULL)
    }
    if (mode == "update") {
      emit_toast(list(kind = "info", title = "开始后台更新 R 软件包",
        detail = if (identical(packages, "__all__")) "正在检查并逐个更新可升级的包" else paste("共", length(packages), "个软件包"),
        duration = 2800L))
    }
    drain_events <- function() {
      if (mode != "update" || !file.exists(events_path)) return()
      lines <- tryCatch(readLines(events_path, warn = FALSE, encoding = "UTF-8"), error = function(e) character())
      lines <- lines[nzchar(trimws(lines))]
      if (length(lines) <= seen_events) return()
      for (idx in seq.int(seen_events + 1L, length(lines))) {
        ev <- tryCatch(jsonlite::fromJSON(lines[idx], simplifyVector = TRUE), error = function(e) NULL)
        if (is.null(ev) || is.null(ev$event)) next
        if (identical(ev$event, "pkg_done")) {
          ok <- identical(ev$status, "ok")
          emit_toast(list(
            kind = if (ok) "success" else "error",
            title = paste0(ev$package, if (ok) " 更新完成" else " 更新失败"),
            detail = if (ok) paste0(ev$from %||% "", " → ", ev$to %||% "") else (ev$error %||% "请查看日志"),
            duration = if (ok) 3200L else 5500L
          ))
        } else if (identical(ev$event, "all_done")) {
          summary_sent <<- TRUE
          failed_n <- as.integer(ev$failed %||% 0L)
          updated_n <- as.integer(ev$updated %||% 0L)
          emit_toast(list(
            kind = if (failed_n == 0L) "success" else "error",
            title = if (failed_n == 0L) "全部 R 包更新完成" else "R 包更新完成（部分失败）",
            detail = paste0("成功 ", updated_n, " 个，失败 ", failed_n, " 个"),
            duration = 5500L
          ))
        }
      }
      seen_events <<- length(lines)
    }
    finish <- function() {
      drain_events()
      if (process$is_alive()) { later::later(finish, 0.5); return() }
      drain_events()
      .tb_package_update$busy <- FALSE
      package_busy(FALSE)
      if (file.exists(path)) {
        res <- readRDS(path)
        report(res)
        if (mode == "update") {
          upd <- attr(res, "update_summary")
          failed_n <- if (!is.null(upd)) length(upd$failed) else 0L
          updated_n <- if (!is.null(upd)) as.integer(upd$updated %||% 0L) else 0L
          if (process$get_exit_status() == 0L || updated_n > 0L) {
            cfg <- tb_read_settings(root); cfg$package_library <- lib
            cfg$library_r <- attr(res, "R_version"); tb_save_settings(root, cfg)
          } else if (dir.exists(lib) && grepl("^update-", basename(lib))) {
            unlink(lib, recursive = TRUE)
          }
          if (!summary_sent) {
            emit_toast(list(
              kind = if (failed_n == 0L && process$get_exit_status() == 0L) "success" else "error",
              title = if (failed_n == 0L && process$get_exit_status() == 0L) "全部 R 包更新完成" else "R 包更新完成（部分失败）",
              detail = paste0("成功 ", updated_n, " 个，失败 ", failed_n, " 个"),
              duration = 5500L
            ))
          }
          package_message(if (failed_n == 0L && process$get_exit_status() == 0L) "全部更新完成。请重启工作站加载新版本。"
            else paste0("更新完成：成功 ", updated_n, " 个，失败 ", failed_n, " 个，详情见下方日志。"))
        } else if (process$get_exit_status() == 0L) {
          package_message("检测完成。最新版本指与所选 R / Bioconductor 发行版兼容的仓库版本。")
        } else {
          package_message("软件包操作失败。请查看日志中的错误并重试。")
        }
      } else {
        if (mode == "update" && !summary_sent) {
          emit_toast(list(kind = "error", title = "R 包更新失败", detail = "请查看设置中的安装日志", duration = 5500L))
        }
        if (mode == "update" && dir.exists(lib) && grepl("^update-", basename(lib))) unlink(lib, recursive = TRUE)
        package_message("软件包操作失败。请查看日志中的错误并重试。")
      }
    }
    later::later(finish, 0.5)
  }
  output$package_update_log <- renderText({
    if (package_busy()) invalidateLater(1000, session)
    path <- package_log()
    log <- if (!is.null(path) && file.exists(path)) tail(readLines(path, warn = FALSE), 20)
    paste(c(package_message(), log), collapse = "\n")
  })
  check_packages <- function() tryCatch(start_packages("check"), error = notify_error)
  observeEvent(input$settings_check_packages, check_packages())
  observeEvent(input$settings_update_packages, tryCatch({
    data <- report()
    if (is.null(data)) return(start_packages("update", "__all__"))
    dependencies <- tb_dependency_report()
    required <- dependencies$package[dependencies$required]
    packages <- data$package[data$outdated & (data$current != "未安装" | data$package %in% required)]
    if (!length(packages)) stop("目前没有检测到可更新的包。")
    start_packages("update", packages)
  }, error = notify_error))
  observeEvent(input$update_one_package, tryCatch({
    data <- req(report()); name <- input$update_one_package
    if (!name %in% data$package[data$outdated]) stop("该包没有可更新版本。")
    start_packages("update", name)
  }, error = notify_error))

  observeEvent(input$settings_exit, {
    if (tb_jobs_running() || tb_package_updating()) {
      showNotification("请等待运行中的分析或更新结束，再退出工作站。", type = "warning")
    } else {
      showModal(modalDialog(title = "确认退出工作站？",
        footer = tagList(modalButton("返回"), actionButton("settings_exit_confirm", "确认退出"))))
    }
  })
  observeEvent(input$settings_exit_confirm, {
    if (tb_jobs_running() || tb_package_updating()) return(showNotification("还有任务正在运行。", type = "warning"))
    shiny::stopApp()
  })
  invisible(list(open_settings = open_settings, check_packages = check_packages))
}
