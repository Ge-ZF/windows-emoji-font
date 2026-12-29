# 字体来源、版本与许可

**本 skill 不包含任何字体文件**。字体由安装器从以下上游 GitHub 仓库获取：
- `AppleColorEmoji-Windows.ttf`（约 245 MB），来自 `samuelngs/apple-emoji-ttf` 的 Release
- `NotoColorEmoji_WindowsCompatible.ttf`（约 10 MB），来自 `googlefonts/noto-emoji`

安装时优先用 `C:\ProgramData\EmojiFontInstaller\cache\` 里通过校验的缓存（仅当本机已有该缓存时可离线安装），否则从上游下载并校验大小 + SHA-256 —— 这时需要联网。安装成功后（除非 `-NoUpdateCheck`）会尽力联网检查上游最新版：若比本地新且能通过 GitHub 返回的校验值（release 的 `sha256` digest / Noto 的 blob SHA-1），就自动下载、安装并刷新本机缓存，同时更新 `C:\ProgramData\EmojiFontInstaller\versions.json`；断网、超时或限流时仅跳过检查，不影响安装。

下表是编写本 skill 时锁定的上游版本。只要 GitHub 上的文件没变，校验就会通过；若上游更新导致下载文件哈希不符，脚本会中止并提示，不会写入未经验证的文件。

## Apple Color Emoji（`-Style apple`，默认）

| 项目 | 值 |
|---|---|
| 项目 | `samuelngs/apple-emoji-ttf`（代码 MIT；字体资产归 Apple Inc.） |
| 版本 | Release `macos-26-20260722-484daf4e`（macOS 26，2026-07-22） |
| 文件 | `AppleColorEmoji-Windows.ttf` |
| 大小 | 256,391,076 字节 |
| SHA-256 | `18E48F1785564FBF511241E0963B265057BFE742036D8543406C6CE07E48EC0B` |
| 下载 | https://github.com/samuelngs/apple-emoji-ttf/releases/download/macos-26-20260722-484daf4e/AppleColorEmoji-Windows.ttf |
| 安装文件名 | `C:\Windows\Fonts\seguiemjapple.ttf` |
| 本机缓存 | `C:\ProgramData\EmojiFontInstaller\cache\AppleColorEmoji-Windows.ttf` |

格式：CBDT/CBLC 彩色位图 TTF，内部 name 表即 `Segoe UI Emoji`，专为 Windows 替换设计。

**已知问题**（社区项目）：少数多人家庭 ZWJ 组合显示为黑白剪影；不常用的部分符号可能缺失。2026-02 的旧版（50 MB 级）问题更多（国旗退化、ZWJ 拆分），不要用旧版。

## Noto Color Emoji（`-Style noto`）

| 项目 | 值 |
|---|---|
| 项目 | `googlefonts/noto-emoji`（SIL OFL 1.1） |
| 版本 | `main` 分支，2026-12 时的 2.057 构建 |
| 文件 | `2D/fonts/NotoColorEmoji_WindowsCompatible.ttf`（旧链接 `fonts/...` 已 404，勿用） |
| 大小 | 10,739,048 字节 |
| SHA-256 | `2C7EDE2F5438F9C1DA098778BD681535933A345334008BB03FC51119F6B1CD72` |
| 下载 | https://github.com/googlefonts/noto-emoji/raw/main/2D/fonts/NotoColorEmoji_WindowsCompatible.ttf |
| 安装文件名 | `C:\Windows\Fonts\NotoColorEmoji.ttf` |
| 本机缓存 | `C:\ProgramData\EmojiFontInstaller\cache\NotoColorEmoji_WindowsCompatible.ttf` |

## 许可说明

- Noto Color Emoji 采用 SIL Open Font License 1.1，可自由使用。
- Apple Color Emoji 的图形资产属于 Apple Inc.；社区仓库代码是 MIT，但字体本身不适用 MIT。本项目通过脚本引导用户从上游仓库获取字体，不在本仓库中分发字体文件。个人自用替换表情字体属于个人使用；下载、分发或商用前请自行确认 Apple 的许可条款。

## 上游更新后如何更新脚本

1. 打开 https://github.com/samuelngs/apple-emoji-ttf/releases 找新版本，记下 `AppleColorEmoji-Windows.ttf` 的下载链接。
2. 下载后算大小与哈希：
   ```powershell
   $f = "$env:TEMP\AppleColorEmoji-Windows.ttf"
   curl.exe -sSL -o $f "<新链接>"
   (Get-Item $f).Length
   (Get-FileHash $f -Algorithm SHA256).Hash
   ```
3. 修改 `scripts/Install-EmojiFont.ps1` 顶部 `$Catalog.apple` 的 `Release`、`Url`、`Size`、`Sha256`。
4. 删除旧缓存 `C:\ProgramData\EmojiFontInstaller\cache\AppleColorEmoji-Windows.ttf`，重新运行安装（会自动从新链接下载并刷新缓存）。

**注意**：不要把非 ASCII 字符写进 `.ps1`（PowerShell 5.1 会按 GBK 误读无 BOM 的 UTF-8，可能报语法错误）。注释/字符串请用英文。
