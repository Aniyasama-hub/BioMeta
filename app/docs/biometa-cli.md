# `biometa` CLI 详细使用说明（v0.2.3）

`biometa` CLI 是工作站的命令行执行入口，适合**批处理自动化任务、服务器无界面运行、以及 AI Agent 调度**。CLI 与图形界面共享同一套 `app/R/` 分析引擎、`app/bin/biometa-core.exe` 原生 Rust 计算引擎与 `app/results/toolbox/` 本地环境配置。

---

## 1. 入口结构与运行原理

- **Windows 入口**：根目录 [biometa.cmd](../../biometa.cmd) → [biometa.ps1](../../biometa.ps1)。
- **工作方式**：
  1. **原生计算子命令**（`qc-matrix`、`map-genes`、`matrix-algo`、`ppi-filter`、`gmt-filter`）由 `biometa.ps1` 直接转发给 `app/bin/biometa-core.exe` 执行，不启动 R。
  2. **R 分析与流程子命令**（`list`、`schema`、`run`、`workflow`、`redraw`、`export`、`db-status`、`db-sync`）自动读取 `app/results/toolbox/settings.json` 中保存的 `Rscript.exe` 与专属包库 `R_LIBS_USER`（缺失时自动探测本机 R），设置 `LC_ALL=English_United States.utf8` 后调用 `app/cli_runner.R`。
- **流分离与 JSON 协议**：
  - 所有 R 子命令将包加载日志、警告与进度写入 `stderr`；
  - `stdout` **严格只输出一行 UTF-8 JSON**（`"status": "ok" | "error"`、`outputs`、`metrics`、`error_code`），确保终端脚本与 AI 可稳定解析。

---

## 2. R 分析与流程子命令（`app/cli_runner.R`）

在项目根目录通过 `.\biometa.cmd <command> ...` 调用：

### 2.1 查看帮助与目录

```powershell
# 查看全部命令语法
.\biometa.cmd --help

# 列出全部可用工具 ID 与自动化流程（bulk / sc_workflow / metabolomics）
.\biometa.cmd list
```

### 2.2 查询工具参数规范（`schema`）

```powershell
.\biometa.cmd schema <tool_id>
# 示例：查看差异表达分析的输入文件要求与默认参数
.\biometa.cmd schema deg
```

返回 JSON 包含该工具所需输入槽位（如 `counts`、`groups`）、参数类型、默认值与选项范围。

### 2.3 运行单项工具（`run`）

```powershell
.\biometa.cmd run <tool_id> --input <文件或JSON> [--params <JSON字符串或JSON文件>] --out <空目录>
```

- `--input`：支持直接传文件路径（单输入工具）或 JSON 文件/JSON 对象字符串（多输入工具，如 `{"counts":"counts.csv","groups":"groups.csv"}`）。
- `--params`：可选，传 JSON 字符串或 JSON 文件路径覆盖默认参数（如 `{"control":"Control","treatment":"Treatment","padj":0.05}`）。
- `--out`：**必须是一个不存在或完全为空的目录**，CLI 会加 `.biometa-cli` 锁防并发覆盖。

示例：

```powershell
.\biometa.cmd run deg --input "{\"counts\":\"counts.csv\",\"groups\":\"groups.csv\"}" --params "{\"control\":\"Ctrl\",\"treatment\":\"Treat\"}" --out .\out_deg
```

### 2.4 运行自动化多步流程（`workflow`）

```powershell
.\biometa.cmd workflow <bulk|sc_workflow|metabolomics|preset.json> --input <文件或JSON> [--params <JSON字符串或JSON文件>] --out <流程目录> [--steps <tool1,tool2,...>] [--resume]
```

- `<target>`：支持内置流程 `bulk`、`sc_workflow`、`metabolomics`，或自定义流程预设 JSON 文件路径。
- `--steps`：可选，用逗号指定要执行的部分步骤顺序（例如 `--steps pca,deg,volcano,kegg`）。
- `--resume`：启用断点续算；已记录为 `completed` 的步骤会自动跳过并复用结果（体现在返回 JSON 的 `steps_skipped` 中）。

### 2.5 仅重绘图形（`redraw`）

不重新拟合统计模型，仅复用已完成任务的中间结果调整配色与图像规格：

```powershell
.\biometa.cmd redraw --job <已有任务目录> --out <新空目录> [--palette <预设色板名>] [--dpi <数值>] [--width <英寸>] [--height <英寸>]
```

### 2.6 导出独立复现包（`export`）

从任意已完成任务提取最小函数闭包与输入快照，生成脱离 Shiny 即可运行的 `reproduce.R`（含 8 段式中文注释）、`data/` 与 `reproduce.zip`：

```powershell
.\biometa.cmd export --job <已有任务目录> --out <新空目录>
```

### 2.7 离线参考注释库管理（`db-status` / `db-sync`）

```powershell
# 查看本地 KEGG / GO / Reactome / KEGG 化合物缓存状态
.\biometa.cmd db-status

# 预下载或强制刷新参考库至 app/results/toolbox/references/
.\biometa.cmd db-sync --sources go,kegg,reactome,kegg_compound --species human,mouse
```

---

## 3. 原生 Rust 高速子命令（`biometa-core.exe`）

适合直接对大矩阵、基因编号或网络文件做毫秒级预处理，可用 `--help` 查看各自具体参数：

| 子命令 | 用途说明 | 查看参数 |
| :--- | :--- | :--- |
| `qc-matrix` | 矩阵质控统计（缺失、非负整数检查、样本维度汇总） | `.\biometa.cmd qc-matrix --help` |
| `map-genes` | 基因 ID / Symbol 映射与冲突审计 | `.\biometa.cmd map-genes --help` |
| `matrix-algo` | 方差筛选、行标准化、距离矩阵与 K-means 计算 | `.\biometa.cmd matrix-algo --help` |
| `ppi-filter` | 蛋白质相互作用（PPI）边置信度过滤与拓扑筛选 | `.\biometa.cmd ppi-filter --help` |
| `gmt-filter` | 按成员数阈值与基因交集过滤 GMT 基因集 | `.\biometa.cmd gmt-filter --help` |

---

## 4. 返回结构与常见错误码

- **成功退出**：退出码 `0`，`stdout` 返回单行 JSON（含 `status: "ok"`、`outputs` 文件清单、`metrics` 统计摘要）。
- **失败退出**：非零退出码，`stdout` 返回 `status: "error"` 与 `error_code`：
  - `BW-S01`：启动或参数/权限检查异常；
  - `BW-R03`：缺少 `Rscript.exe` 或必需 R 包（可先运行 `Setup.cmd`）；
  - `BW-I03`：输入表格格式、注释列或数值列校验失败；
  - `BW-O01`：输出目录非空、写入或结果导出阶段失败；
  - `BW-A01`：分析计算阶段失败（具体原因见 `error` 字段与任务日志）。

更多面向 AI Agent 的自动调度约定见 [biometa-skill.md](biometa-skill.md)。
