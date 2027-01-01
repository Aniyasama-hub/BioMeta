# biometa 方案 A 公网托管部署指南（`aniyasama.us.ci`）

本方案采用 **静态官网（Cloudflare Pages）+ 本地算力内网穿透（Cloudflare Tunnel）** 分离架构：

- **`https://aniyasama.us.ci/`**：由 **Cloudflare Pages** 全天候免费托管 `portal/`，本地电脑关机也能稳定浏览介绍页、图鉴与仓库入口。
- **`https://app.aniyasama.us.ci/workstation`**：由本机 `cloudflared` 隧道把工作站实时安全映射到公网，支持点击官网「开始使用」直接进入使用。

---

## 第一步：将域名接入 Cloudflare 托管

1. 登录 [Cloudflare Dashboard](https://dash.cloudflare.com/) → **Add a site** → 输入 `aniyasama.us.ci` → 选择 **Free** 套餐。
2. 复制 Cloudflare 分配给你的 **2 个 Nameserver（`*.ns.cloudflare.com`）**。
3. 打开 [DNSHE 域名管理](https://my.dnshe.com/) → 点击右上角 **`DNS 服务器`** → 替换为 Cloudflare 提供的 2 个 NS 并保存。
4. 回到 Cloudflare 等待站点状态变成 **Active（有效）**。

---

## 第二步：上线官网介绍页（Cloudflare Pages）

### 方式 1（推荐，一键脚本部署，无需在后台翻菜单）

1. 双击根目录下的 **`Deploy-Portal.cmd`**（调用 [deploy-portal.ps1](../../launcher/deploy-portal.ps1)）。
2. 首次运行会自动打开浏览器授权 Cloudflare（点击 Allow 即可），随后自动创建 `biometa-portal` 并上传 `portal/`（57 个文件）至 Cloudflare Pages。
3. 部署完成后，打开 Cloudflare Workers & Pages 总览直达链接，进入 **`biometa-portal` → Custom domains** 添加 `aniyasama.us.ci`（以及可选 `www.aniyasama.us.ci`）：
   - 直达入口：`https://dash.cloudflare.com/?to=/:account/workers-and-pages`

### 方式 2（直接打开网页拖曳上传）

1. 直接点击 Cloudflare 官方直达链接（会自动跳转到你当前账号的 Workers & Pages 页面）：
   - `https://dash.cloudflare.com/?to=/:account/workers-and-pages`
2. 点击 **Create application** → **Get started**（若默认显示 Workers，注意页面里的 Pages 入口，选择 **Drag and drop your files** / 上传文件夹）。
3. 项目名填 `biometa-portal`，将 `C:\Users\86135\Desktop\BioWorkbench\portal` 整个文件夹拖入上传并部署。
4. 部署后在项目内进入 **Custom domains（自定义域）** 添加 `aniyasama.us.ci`（以及可选 `www.aniyasama.us.ci`）。

---

## 第三步：一键打通本地工作站隧道（`Start-Tunnel.cmd`）

1. 在项目根目录双击 **`Start-Tunnel.cmd`**（调用 [cloudflare-tunnel.ps1](../../launcher/cloudflare-tunnel.ps1)）。
2. 首次运行会自动弹出浏览器执行 `cloudflared tunnel login`，点击选择 `aniyasama.us.ci` 授权。
3. 授权完成后脚本会自动完成以下工作：
   - 创建固定隧道 `biometa-workstation` 并生成 `~/.cloudflared/biometa-tunnel.yml`；
   - 自动添加 `app.aniyasama.us.ci` 的 CNAME 解析记录；
   - 检测本地 `biometa` 服务（未运行则自动拉起托盘服务并读取实际端口）；
   - 开启持续隧道转发（窗口保持打开期间，`https://aniyasama.us.ci/workstation.html` 会通过 `/api/health` 探测为绿色「工作站在线」）。

---

## 第四步（强烈建议）：为工作站开启免费登录验证

由于本地工作站可操作本机工作目录与分析任务，公开映射前建议在 Cloudflare 开启免费保护：

1. Cloudflare 左侧菜单 → **Zero Trust** → **Access** → **Applications** → **Add an application** → **Self-hosted**。
2. 域名填写 `app.aniyasama.us.ci`（Path 留空，保护整个子域）。
3. Policy 规则选择 `Allow`，Include 选择 `Emails`（填入你自己的常用邮箱）或允许的协作者邮箱，登录方式选 **One-time PIN（一次性邮箱验证码）**。
4. 保存后，外网访问 `https://app.aniyasama.us.ci/workstation` 时只有收到验证码的授权邮箱才能进入工作站。
