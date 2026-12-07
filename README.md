# HiSilicon 扩展组件安装工具（Debian 12 / 13 ARM64）

本仓库提供适用于 **Debian 12（bookworm）与 Debian 13（trixie）ARM64** 的扩展组件离线校验与安装工具，覆盖：

- **HiVXE FFmpeg 9.1**（`hivxe-ffmpeg`、`hivxe-ffprobe`、配套私有库 `/usr/local/lib/hivxe-ffmpeg` 及 `hivxe-transcode`）
- **OSCam（HiSTB 版）**（启用 `DVB API`、`TONGFANG`、内置 `SCI`、`PCSC` 与 `libusb`，兼容 SCR3310 等 USB 读卡器）

> 本仓库 Git 代码树**不存放预编译二进制**；预编译压缩包与对应校验值请前往本仓库 [Releases](https://github.com/HiSilicon-Development/extra/releases) 下载，或使用公开构建脚本自行编译。

## 1. 下载准备

在机顶盒上获取本安装脚本仓库，并从 [Releases](https://github.com/HiSilicon-Development/extra/releases) 下载所需压缩包（同时记录对应 Release 页面公布的 SHA-256 校验值）：

```bash
git clone https://github.com/HiSilicon-Development/extra.git
cd extra
sha256sum -c SHA256SUMS
```

## 2. 安装 HiVXE FFmpeg 9.1

解压下载的 `hivxe-ffmpeg-9.1-arm64-*.tar.gz` 后，先执行 `--check` 只读校验，再执行 `--install` 安装（将 `<FFMPEG_SUMS_SHA256>` 替换为 Release 页面给出的 `SHA256SUMS` 哈希值）：

```bash
tar -xzf hivxe-ffmpeg-9.1-arm64-*.tar.gz

# 只读校验（不需要 root，不执行二进制）
bash install.sh --check \
  --ffmpeg-dir ./hivxe-ffmpeg-9.1-arm64-* \
  --ffmpeg-sums-sha256 <FFMPEG_SUMS_SHA256>

# 校验通过后执行安装
sudo bash install.sh --install \
  --ffmpeg-dir ./hivxe-ffmpeg-9.1-arm64-* \
  --ffmpeg-sums-sha256 <FFMPEG_SUMS_SHA256>
```

安装完成后可执行 `hivxe-ffmpeg -version` 确认版本与编解码器支持；配套说明参见 [HiVXE-2.0](https://github.com/HiSilicon-Development/HiVXE-2.0)。

## 3. 安装 OSCam（支持 SCI + PCSC + libusb）

解压下载的 `oscam-arm64-*.tar.gz` 后，先校验 `oscam` 二进制 SHA-256 再安装（将 `<OSCAM_BIN_SHA256>` 替换为 Release 页面给出的 `oscam` 文件哈希值）：

```bash
tar -xzf oscam-arm64-*.tar.gz

# 只读校验
bash install.sh --check \
  --oscam-bin ./oscam-arm64-*/oscam \
  --oscam-sha256 <OSCAM_BIN_SHA256>

# 校验通过后执行安装
sudo bash install.sh --install \
  --oscam-bin ./oscam-arm64-*/oscam \
  --oscam-sha256 <OSCAM_BIN_SHA256>
```

### 安装后说明

- 安装器会自动补齐运行库依赖 `libpcsclite1` 与 `libusb-1.0-0`。
- 如需使用 **SCR3310** 等 CCID/PC/SC USB 智能卡读卡器，请额外安装守护进程与驱动：
  ```bash
  sudo apt-get update && sudo apt-get install -y pcscd libccid
  sudo systemctl enable --now pcscd.socket
  ```
- 安装器**不会覆盖**已有 `/usr/local/etc/oscam.*` 配置与 `oscam.service`，也不会自动启动服务；全新部署的默认配置关闭 WebUI 且不含通用口令。确认配置后手动启动：
  ```bash
  sudo systemctl enable --now oscam.service
  ```

## 4. 同时安装 FFmpeg 与 OSCam

可在同一条命令中同时传入两组参数：

```bash
sudo bash install.sh --install \
  --ffmpeg-dir ./hivxe-ffmpeg-9.1-arm64-* --ffmpeg-sums-sha256 <FFMPEG_SUMS_SHA256> \
  --oscam-bin ./oscam-arm64-*/oscam --oscam-sha256 <OSCAM_BIN_SHA256>
```

## 许可说明

对外分发 FFmpeg 或 OSCam 二进制时，须遵循对应 GPL/LGPL 许可证（详见 `licenses/` 目录）并提供对应源码与构建脚本。本仓库 `SHA256SUMS` 仅校验安装脚本、配置模板与许可文件，不替代发布压缩包的独立 SHA-256 校验。
