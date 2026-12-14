# HiSilicon-Development/extra (已迁移至统一 APT 仓库)

本仓库原有的 `HiVXE-FFmpeg`、`OSCam`、`Kodi 22` 手动下载包与安装脚本已全部整合迁移至官方签名 Debian APT 仓库：

- 仓库主页：**https://github.com/HiSilicon-Development/repo**
- APT / Kodi 在线源：**https://hisilicon-development.github.io/repo**

## 一键接入 APT 源

```bash
curl -fsSL https://hisilicon-development.github.io/repo/dvbip-archive-keyring.gpg | sudo tee /usr/share/keyrings/dvbip-archive-keyring.gpg >/dev/null
cat <<'EOF' | sudo tee /etc/apt/sources.list.d/dvbip.sources >/dev/null
Types: deb
URIs: https://hisilicon-development.github.io/repo
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/dvbip-archive-keyring.gpg
EOF
sudo apt update
```

## 常用组件安装

```bash
# 按需安装（后续均支持 apt update && apt upgrade 自动更新）
sudo apt install dvbip-hivxe-ffmpeg
sudo apt install dvbip-oscam
sudo apt install dvbip-kodi22
sudo apt install dvbip-panel
```

内核、固件与 Kodi 22 在线二进制插件源（`pvr.iptvsimple` 等）的使用说明请详见 [HiSilicon-Development/repo](https://github.com/HiSilicon-Development/repo)。
