# Singer

**为 macOS 打造的原生 `sing-box` 代理客户端 —— Surge 5 质感界面 + 小白无脑导入节点。**

- 纯 **Swift + SwiftUI** 原生开发（零 Electron / 零 Flutter 体积膨胀，秒开低内存）
- 内置 **`sing-box`** 高性能内核（支持 VLESS Reality/Vision、Hysteria2、TUIC、Trojan、VMess、Shadowsocks、SOCKS5）
- 支持 **HTTP/SOCKS5 系统代理** 与 **TUN 透明代理**（接管终端、`curl`、Git、Docker 等全部应用流量）
- 开源协议：**GPL-3.0**

---

## 核心功能

1. **小白无脑导入（全格式自动识别）**
   - 直接粘贴机场订阅链接（支持解析流量与到期时间）
   - 直接粘贴单条/多条节点分享链接（`vless://`、`hysteria2://`、`hy2://`、`vmess://`、`trojan://`、`ss://`、`tuic://`）
   - 支持 Base64 订阅、Clash YAML 配置文件、sing-box JSON 配置文件
   - 支持**一键从剪贴板导入**、文件选择器、以及直接**拖入文件/文本**
2. **开箱即用傻瓜分流（默认 4 项全开启）**
   - **国内直连 + 国外自动代理**：`geosite-cn` + `geoip-cn` + 防 DNS 泄漏
   - **AI 工具专属分组**：自动分流 ChatGPT / OpenAI、Claude、Gemini、Perplexity、Grok、Cursor、Copilot 等域名至专属 `AI` 策略组
   - **苹果服务 & 局域网强制直连**：确保 AirDrop 隔空投送、iCloud、App Store 与局域网打印机正常使用
   - **基础广告与隐私追踪拦截**：基于官方规则集在网络层直接屏蔽
3. **Surge 5 风格交互**
   - 顶部菜单栏常驻图标 + 实时网速显示 + 快捷控制面板
   - 主控台大开关、60 秒实时上下行流量曲线、一键全部节点延迟测速
   - 实时连接监控（可查看每个软件命中的规则与策略链，支持断开连接）
   - 实时内核日志面板、生成配置预览

---

## 方式 A：在 Windows 上推送到 GitHub，云端自动打包 `.dmg`（推荐）

> **Mac mini M4 (16GB + 256GB) 零配置、零占用硬盘**：利用 GitHub 免费提供的云端 macOS 服务器自动编译并打好 `Singer-macOS-arm64.dmg` 安装包，Mac 上什么开发工具都不用装！

### 第 1 步：在 GitHub 新建一个公开仓库
打开 GitHub 网页，新建一个空的 **Public（公开）** 仓库（例如名字叫 `Singer`，不要勾选 README/License，保持完全空白）。

### 第 2 步：在 Windows 推送代码
在 Windows 终端（PowerShell）进入本 `Singer` 文件夹，把下面的仓库地址换成你自己的并执行：
```powershell
git remote add origin https://github.com/你的用户名/Singer.git
git push -u origin main
```
如果需要直接发布一个带版本号的 **GitHub Release**，再推一个标签：
```powershell
git tag v1.0.0
git push origin v1.0.0
```

### 第 3 步：下载成品并在 Mac mini M4 上安装
1. 推送后等约 2～3 分钟，打开你的 GitHub 仓库页面：
   * 点击 **Actions** ➔ 最新完成的构建 ➔ 下载 `Singer-macOS-arm64`；
   * 如果推送了 `v1.0.0` 标签（或在 Actions 页面手动点击 **Run workflow**），可直接去仓库右侧 **Releases** 页面下载 `Singer-macOS-arm64.dmg`。
2. 在 Mac mini 上打开 `.dmg`，把 `Singer.app` 拖进旁边的 **Applications（应用程序）** 文件夹。
3. 因开源版未使用付费 Apple 开发者证书签名，首次打开前在 Mac「终端」运行一行命令解除隔离即可双击启动：
   ```bash
   xattr -cr /Applications/Singer.app
   ```

---

## 方式 B：直接在 Mac mini M4 本机三步编译运行

> **256GB 硬盘省空间提示**：你**不需要**安装 15GB+ 的完整版 Xcode！只需要苹果官方仅约 800MB 的命令行编译工具（Command Line Tools）即可完成编译。

1. 把本 `Singer` 文件夹拷贝到 Mac 上（例如 `~/Desktop/Singer`）。
2. 打开 Mac「终端」，安装轻量编译工具（仅首次需要）：
   ```bash
   xcode-select --install
   ```
3. 运行一键编译脚本：
   ```bash
   cd ~/Desktop/Singer
   chmod +x scripts/*.sh && ./scripts/build_and_run.sh
   ```
   脚本会自动下载最新 Apple Silicon (`darwin-arm64`) 版 `sing-box` 内核、生成图标、编译 `Singer.app` 并自动放入 `/Applications` 且打开！

---

## 日常使用说明

1. **导入节点**：打开 Singer，点击右上角 **「+ 快速导入节点」** 或直接把机场订阅链接复制到剪贴板后点 **「一键从剪贴板导入」**。
2. **开启代理**：点击主面板 **「立即开启」**（默认开启 HTTP/SOCKS5 系统代理，无需输密码）。
3. **开启透明代理（增强模式 TUN）**：
   - 当你需要让终端（`git` / `brew` / `curl` / `pip` / Claude Code）或全系统不走系统代理的 App 也走代理时，打开 **「透明代理 (TUN)」** 开关。
   - **首次开启** 会弹出一次 macOS 密码框用于安装轻量级后台授权助手（`/Library/Application Support/Singer/bin/singer-ctl`），授权后以后切换模式、开关机均**不再弹窗**。
   - 如不再需要，可在「设置」里点击 **「卸载授权」** 一键清理。

---

## 常见问题排查

- **提示 `未找到 sing-box 内核`**：
  请打开「设置」页点击 **「一键下载内核」**，或在 Mac 终端执行 `./scripts/setup_core.sh`（内置国内加速镜像兜底）。
- **开启透明代理后某款公司内网 VPN 或本地服务冲突**：
  可在「分流规则」页面底部添加自定义直连规则，或临时切回纯 HTTP 系统代理模式。
- **如何运行单元测试**：
  ```bash
  swift test
  ```
