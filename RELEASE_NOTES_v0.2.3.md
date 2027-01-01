# biometa / BioMethod v0.2.3 发布说明 — 2027-01-01

`v0.2.3` 在 `v0.2.2` 的基础上补充了完整的 `biometa` CLI 实战说明文档，并将 GitHub Release 流程调整为**直接以仓库源码树发布版本说明（不再生成额外自定义 `.zip` 附件）**，推荐通过 `git clone` 或 `git pull` 获取最新工作站源码。

- **官方在线门户**：[https://aniyasama.us.ci/](https://aniyasama.us.ci/)
- **工作站在线入口**：[https://aniyasama.us.ci/workstation](https://aniyasama.us.ci/workstation)
- **GitHub 仓库**：[Aniyasama-hub/BioMeta](https://github.com/Aniyasama-hub/BioMeta) · Release Tag：`v0.2.3`

---

## 更新内容

1. **完善 `biometa` CLI 文档（[app/docs/biometa-cli.md](app/docs/biometa-cli.md)）**：
   - 详尽说明 `biometa.cmd` / `biometa.ps1` 的入口路由机制、环境自动探测与流分离（`stdout` 单行 UTF-8 JSON + `stderr` 日志）；
   - 逐一列出 `list`、`schema`、`run`、`workflow`（含 `--steps` 与 `--resume`）、`redraw`、`export`、`db-status`、`db-sync` 等 8 个 R 子命令与 5 个原生 Rust 子命令（`qc-matrix`、`map-genes`、`matrix-algo`、`ppi-filter`、`gmt-filter`）的参数、示例与 `BW-*` 错误码。
2. **Release 不再额外上传自定义压缩包（`.github/workflows/release.yml`）**：
   - 保留对工作站干净目录树的自动化校验（禁止包含 `tests/`、`results/`、`logs/`、`.agents/` 等目录）；
   - 移除 `biometa-<version>.zip` 与 `.sha256` 自定义附件构建，发布页仅保留版本说明正文（GitHub 平台仍会按规则自动附带标签源码归档链接）。

[项目首页](README.md) · [CLI 说明](app/docs/biometa-cli.md) · [v0.2.2 说明](RELEASE_NOTES_v0.2.2.md) · [版本记录](CHANGELOG.md)
