# biometa / BioMethod (Beta) 安装

版本：**0.2.1**（`v0.2.1`）。面向 Windows 本机使用。ZIP 发行包与 Git 仓库提供同一套程序、公开示例、界面翻译、Rust 原生工具（`app/bin/biometa-core.exe`）与 R 安装资源。

## 下载

[下载 ZIP](https://github.com/Aniyasama-hub/Biometa/archive/refs/heads/main.zip)，完整解压到可写目录；也可克隆仓库：

```powershell
git clone https://github.com/Aniyasama-hub/Biometa.git
cd Biometa
```

不要在压缩包内直接运行。普通完整克隆即可，无须 Git LFS。

## 一键安装与环境配置（`Setup.cmd`）

首次使用建议双击项目根目录的 `Setup.cmd`（调用 `launcher/setup.ps1`）。安装程序优先读取已保存的 R 路径，否则自动探测本机 R，并引导选择已有 `Rscript.exe` 或通过内置安装包 / 国内 CRAN 镜像安装。Python 为可选环境，仅记录探测结果。

当默认 R 包库不可写时，程序自动创建工作站专用库 `app/results/toolbox/libraries/R-<version>`，并将路径和 R 版本写入本机 `app/results/toolbox/settings.json`。必需 R 包通过国内 CRAN/Bioconductor 镜像安装，完成后在项目目录生成 `biometa.lnk`，双击即可启动。

可选高级单细胞包包括 `Rtsne`、`Seurat`、`harmony`、`slingshot` 和 `monocle3`。安装时可按提示选择，也可在命令行使用以下参数：

```powershell
.\Setup.cmd -WithOptional
.\Setup.cmd -NonInteractive
.\Setup.cmd -CheckOnly -NonInteractive
```

- `-NonInteractive`：使用已保存或探测到的 R，默认仅安装必需包。
- `-CheckOnly`：只检查环境与必需包，不写入设置、不安装包、不生成快捷方式。
- `-Rscript`：显式指定已有 `Rscript.exe` 的绝对路径。
- 单独补充可选包时，可在手动安装命令后添加 `--optional=monocle3` 等参数。可选包缺失不影响工作站正常启动。

## 首次与日常启动

双击 `biometa.lnk` 或 `Start.cmd`。脚本按 PATH、Windows 注册表和常见安装目录查找 R：

- 发现一套可运行的 R 时自动保存并使用；发现多套时列出版本与路径供选择，也可手动浏览 `Rscript.exe`。
- 未发现 R 时询问是否运行内置的 R 4.6.2 安装包（分卷保存在 `installers/`，启动器自动合并并校验 SHA256，来源与校验值见 [安装资源](installers/README.md)），或从国内 CRAN 镜像下载安装。
- 缺少必需 R 包时会先询问再安装并显示实时日志。R 安装包可离线使用；R 包和首次使用的公共注释仍需联网下载。

日常启动后，程序自动打开本机浏览器（默认 `http://127.0.0.1:7878`，端口占用时自动顺延）并隐藏到系统托盘。关闭浏览器标签页不会停止正在执行的分析任务；重复启动同一目录不会重复创建服务，而是直接打开已运行的工作站地址。

## 托盘菜单与 R 包后台更新

右键系统托盘图标可执行以下操作：

- **打开工作站** / **刷新整个工作站** / **退出**（有运行中任务时会先提示确认）。
- **检查更新**：直接打开工作站的 **设置 → R 软件包** 并触发兼容版本检查。
- **报告问题**：直接打开工作站内嵌的 GitHub Issue 报错提交窗口。
- **任务快捷直达**：动态显示全部**运行中 / 排队中**任务及最近 **3 个已完成**任务，点击直接跳转对应任务详情页。

在 **设置 → R 软件包** 中点击更新后，工作站会在独立库目录执行**后台静默升级**，期间可关闭设置窗口继续操作；右上角会逐包弹出绿色（更新完成）或红色（更新失败）的自动淡化提示窗。更新完成后重启工作站即可加载新版本包。

## 手动检查与控制台排错

需要查看启动阶段命令行日志时，可使用控制台入口 `launch.ps1`：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\launch.ps1 -Rscript '你的R安装目录\bin\Rscript.exe'
```

在项目目录用选定的 R 手动检查或安装依赖：

```powershell
& '你的R安装目录\bin\Rscript.exe' --vanilla app/tools/bootstrap.R --check
& '你的R安装目录\bin\Rscript.exe' --vanilla app/tools/bootstrap.R --install
```

本地启动日志位于 `logs/`，任务日志与个人设置保存在 `app/results/`（均不随源码或发行包分发）。不同 R / Bioconductor 版本的包兼容性以实际安装结果为准；当前已内置可选原生 Rust 可执行程序 `app/bin/biometa-core.exe`，缺失或禁用时会自动回退纯 R 实现。
