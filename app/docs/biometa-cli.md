# `biometa` CLI 架构设计与 AI 协同落地方案

## 1. 定位转型：从传统 GUI 到“AI 可调度确定性底座”

在 AI 生信能力大幅提升的背景下，普通科研人员不再需要通过几十个静态表单手动调参。`biometa` 的核心价值应从“点鼠标跑分析的 GUI 工具箱”转型为**“本地隐私合规、计算可审计、计算/重绘分离的确定性执行引擎与出版级出图工作台”**。

| 能力维度 | 交给 AI 处理 | `biometa` 守住的核心壁垒 |
| :--- | :--- | :--- |
| **交互与规划** | 自然语言理解、分析方案设计、工作流参数生成 | 标准化参数校验（`style_schema.R`）、预设固化 |
| **数据与算力** | 调度本地命令、读取摘要并推理下一步 | 本地数据不出域、Rust 高速计算、真实 R Worker 执行 |
| **可信与审计** | 解释生物学机制、撰写结论草稿 | 基因 ID 映射审计（`audit.json`）、固定统计口径、防幻觉 |
| **科研交付** | 按需提出修改意见 | 计算/重绘分离、独立科研配色、可复现包（`reproduce.R`）与 ZIP 导出 |

---

## 2. 现有资产复用盘点

`BioWorkbench` 已具备构建 `biometa` CLI 的核心底层模块，无需重写生信算法：

- **原生 Rust 加速 CLI**：`app/bin/biometa-core.exe`（源码位于 `native/biometa-core/src/main.rs`），已实现 `qc-matrix`、`map-genes`、`matrix-algo`、`ppi-filter`、`gmt-filter` 五个子命令。
- **后台 R 任务执行器**：`app/toolbox_worker.R` 与 `app/R/` 下各分析模块（如 `bulk_workflow.R`、`multivariate.R`、`network_analysis.R`、`toolbox_analysis.R`、`toolbox_render.R`）。
- **参数与目录规范**：`app/R/style_schema.R` 与 `tb_tool_catalog()`。
- **独立复现编译器**：`app/R/portable_export.R`（可抽取最小闭包生成 `reproduce.R`）。
- **方法学知识库**：`content/biomethod/`（29 篇方法学文章、`scripts.json`、`references.json`）。

---

## 3. `biometa` CLI 架构设计

### 3.1 统一入口与命令路由

建立统一入口命令 `biometa`（可在 `native/biometa-core` 上扩展子命令分发，或使用轻量封装脚本路由至 `biometa-core.exe` 与 `Rscript`）：

```text
biometa <subcommand> [flags]
  ├── 原生高速子命令（直通 biometa-core.exe）
  │     ├── qc-matrix      # 矩阵质控与样本统计
  │     ├── map-genes      # 基因 ID/Symbol 映射与审计
  │     ├── matrix-algo    # 方差筛选、Z-score、距离矩阵、K-means
  │     ├── ppi-filter     # 蛋白互作网络过滤与度统计
  │     └── gmt-filter     # 通路基因集过滤
  │
  └── 分析与出图子命令（路由至 R Worker / cli_runner.R）
        ├── list           # 列出可用工具与工作流 ID
        ├── schema <tool>  # 输出指定工具的 JSON 参数规范与默认值
        ├── run <tool>     # 执行单步分析（DEG、GSEA、WGCNA、PLS-DA 等）
        ├── workflow       # 按 Preset JSON 执行完整 Bulk/单细胞流程
        ├── redraw         # 计算/重绘分离：仅调整配色、尺寸、DPI 重新出图
        └── export         # 调用 portable_export.R 导出 reproduce.R 与 ZIP
```

### 3.2 面向 AI 的 CLI 工程准则

给 AI 调用的 CLI 必须严格满足无交互、结构化与低噪声要求：

1. **输入/输出全 JSON 化（`--json`）**
   - **流分离**：R 包加载日志、警告与进度信息全部写入 `stderr` 或日志文件；`stdout` 仅输出**单行结构化 JSON**。
   - **标准返回结构**：
     ```json
     {
       "status": "ok",
       "tool": "deg",
       "job_id": "job_20261231_001",
       "outputs": {
         "table": "C:/.../deg_results.csv",
         "rds": "C:/.../deg_state.rds",
         "plot": "C:/.../volcano.png",
         "audit": "C:/.../audit.json"
       },
       "metrics": {
         "total_genes": 18420,
         "mapped_fraction": 0.964,
         "up_genes": 312,
         "down_genes": 248
       },
       "error_code": null
     }
     ```
2. **自描述能力（Self-Describing）**
   - 通过 `biometa list` 和 `biometa schema <tool>` 直接向 AI 暴露参数类型、枚举值、默认值和必填项，避免 AI 凭空猜测参数名。
3. **绝对无交互与确定性退出码**
   - 禁用一切图形弹窗、文件选择对话框和 `readline()` 阻塞。
   - `exit 0` 表示成功；非零退出码配合既有 `BW` 错误码返回具体失败原因（如文件缺失、ID 列不匹配、缺少 R 包）。
4. **控制输出体积**
   - 禁止向 `stdout` 打印全量矩阵或长表格。CLI 只返回输出文件路径与关键统计摘要，AI 需要明细时再按需读取目标文件的前若干行。

---

## 4. AI 调用 `biometa` CLI 的底层原理

大模型本身只能处理文本，无法直接读写本地文件或执行程序。AI 驱动 `biometa` CLI 依赖**“宿主代理（Agent Runtime）+ 工具协议 + 观测闭环”**，主要有以下两种接入方式：

### 4.1 方式一：终端执行 + `SKILL.md` 规范注入（最轻量、最快落地）

```text
用户提需求 ──▶ LLM 读取 SKILL.md，推理出命令字符串
                  │
                  ▼ (Tool Call: run_command)
         宿主代理（Codex / Claude Code / Antigravity 等）
                  │
                  ▼ (在本地终端真实执行)
         biometa run deg --input counts.tsv --json
                  │
                  ▼ (捕获 stdout JSON + exit code)
         结果回传 LLM ──▶ 解析指标与审计结果，决定下一步或生成结论
```

- **实现成本极低**：只需提供一份 `SKILL.md`，声明“遇到生信分析时优先调用 `biometa` CLI，先查 `biometa schema` 再执行”。
- **自治纠错闭环**：若 `map-genes` 返回 `mapped_fraction` 过低或报错，AI 读取 JSON 后可自动更换 `--key-col` 参数重试，或向用户提示数据列异常。

### 4.2 方式二：MCP Server（标准化结构化协议）

```text
AI 客户端 ──(stdio / JSON-RPC)──▶ biometa MCP Server (FastMCP / TS)
                                        │
                                        ▼ (subprocess)
                                  biometa CLI / Rscript
```

- **强类型 Schema 约束**：用少量 Python（`FastMCP`）或 Node.js 代码将 `biometa` 子命令注册为 MCP Tool，客户端启动时通过 `tools/list` 获取精确参数定义，消除命令行引号转义和拼写错误。
- **跨端复用**：一套 MCP Server 可同时服务桌面端 AI 对话工具、IDE 助手以及未来 `biometa` 自身的嵌入式 AI 侧边栏。

---

## 5. 最小可行落地路线（MVP）

1. **阶段一：封装 `cli_runner.R`（1–2 天）**
   - 复用 `app/toolbox_worker.R` 的任务执行逻辑，支持通过命令行传入 `--tool`、`--params-file` 与 `--out-dir`。
   - 屏蔽 R 启动冗余输出，执行结束后向 `stdout` 打印标准 JSON 摘要。
2. **阶段二：统一入口与 `SKILL.md`（半天）**
   - 将 `biometa-core.exe` 的原生子命令与 `cli_runner.R` 整合至统一的 `biometa` 命令入口。
   - 编写 `SKILL.md`，验证主流 Coding/Research Agent 能否独立完成“查 Schema → 质控 → 映射 → 分析 → 出图”全流程。
3. **阶段三：MCP 封装与 `BioMethod` 联动（按需扩展）**
   - 在 CLI 稳定后套一层 `FastMCP` 作为标准 MCP Server。
   - 接入 `content/biomethod/` 知识库索引，使 AI 在规划分析流程前先检索方法学依据，并在本地计算完成后仅基于脱敏统计摘要生成带数据锚点的生物学结论。
