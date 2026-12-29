---
name: windows-emoji-font
description: "解决 Windows 11 默认把国旗 emoji 显示成两字母缩写（CN、JP 等）的问题：通过本 skill 把系统 emoji 家族自动映射为 Apple Color Emoji 或 Google（Noto）风格的彩色 emoji，不只是国旗，整套表情、肤色、ZWJ 组合都会跟着换。字体不随包分发，安装时从上游 GitHub 仓库下载并校验，需要联网；仅本机已有通过校验的缓存时才可跳过下载。当用户说国旗显示成字母/缩写、emoji 变黑白、想要 iOS 或 Google 风格表情、或在新 Windows 电脑上重装时使用。脚本自动提权、校验哈希、可回滚。"
---

# Windows Emoji 字体安装（Apple Color Emoji / Noto Color Emoji）

把系统 emoji 家族（`Segoe UI Emoji`）重定向到一份彩色字体：浏览器默认回退、输入法、微信/飞书/聊天窗口等都会使用它。**不改动**原版 `C:\Windows\Fonts\seguiemj.ttf`，完全可回滚。

**字体不随 skill 分发**：Apple 字体约 245 MB、Noto 约 10 MB，都直接从各自的上游 GitHub 仓库下载。安装时从上游下载并用固定的大小 + SHA-256 校验后才安装（需要联网）；只有本机之前安装过、已通过校验的缓存副本才可跳过下载。安装成功后还会尽量联网检查上游是否有更新版，有的话自动下载、校验并升级。版权许可见 `references/sources-and-licensing.md`。

## 什么时候用

- Windows 11 默认把国旗 emoji 显示成 `CN` `JP` 这样的两字母缩写（Segoe UI Emoji 不画国旗）。
- 不只国旗：整套 emoji 都想统一成 Apple 或 Google（Noto）的彩色风格，肤色、ZWJ 组合表情也一起生效。
- 装了 Noto 但普通文字/输入法仍是字母（只有显式指定字体的网页才生效）。
- 想统一换成 iOS/Apple 风格，或想换回 Noto 风格。
- 换机器、重装系统，或 Windows 大版本更新后设置被重置。

## 用法（一步到位）

脚本会自己请求管理员权限（弹出 UAC 点“是”），无需手动提权。

```powershell
$s = "$env:USERPROFILE\.dsh\skills\windows-emoji-font\scripts\Install-EmojiFont.ps1"

# 查看当前状态（只读，不需要管理员）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Status

# 安装 Apple Color Emoji（iOS 风格，默认）—— 从上游 GitHub 下载并校验后安装
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style apple

# 安装 Noto Color Emoji（Google 风格）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style noto

# 安装后不检查更新（安装本身仍需联网下载字体，除非本机已有通过校验的缓存）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style apple -NoUpdateCheck

# 只检查 GitHub 上有没有新版（只读，不需要管理员）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -CheckUpdate -Style apple

# 手动更新到 GitHub 最新版（下载→校验→安装→刷新本机缓存）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Update -Style apple

# 回滚：恢复 Windows 原始 Segoe UI Emoji 并删除替换字体
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Uninstall
```

> 如果 skill 不在 `~\.dsh\skills\`（例如装了别的 profile 或别的用户），把 `$s` 换成实际路径即可。

## 字体来源与优先级

1. **GitHub 上游下载**（默认，需要联网）——校验大小 + SHA-256 后才安装：
   - Apple Color Emoji：`samuelngs/apple-emoji-ttf` 的 Release 资产 `AppleColorEmoji-Windows.ttf`
   - Noto Color Emoji：`googlefonts/noto-emoji` 的 `2D/fonts/NotoColorEmoji_WindowsCompatible.ttf`
2. **本机缓存** `C:\ProgramData\EmojiFontInstaller\cache\`——只有之前安装过、文件已存在且通过校验时才直接使用（此时无需联网）。新机器没有缓存，必须先联网下载。

安装完成后（除非 `-NoUpdateCheck`）会做一次**尽力而为的联网检查**：
- GitHub 可访问且线上版本与本地一致 → 记录“已是最新”，不下载。
- 线上有更新版 → 自动下载并用 GitHub 返回的校验值验证（release 的 `sha256` digest；Noto 用 contents API 的 blob SHA-1），然后安装，并把新字体同步进本机缓存、更新 `C:\ProgramData\EmojiFontInstaller\versions.json`，这样以后本机重装也是新版。
- 断网 / 超时（约 12 秒）/ 限流 → 仅记录“跳过检查”，**不影响本次安装成功**。

## 安装后

- **完全退出并重开**仍显示旧样式的应用（Tabbit、Chrome、Edge、DeepSeek Harness、微信等），或直接重启电脑。新启动的进程自动生效。
- 用无头 Chrome 验证（不指定任何字体，应显示彩色国旗/Apple 表情）：

```powershell
$html = '<meta charset="utf-8"><div style="font:64px sans-serif">&#x1F1E8;&#x1F1F3; &#x1F1EF;&#x1F1F5; &#x1F1FA;&#x1F1F8; &#x1F600; &#x1F389; &#x1F354;</div>'
$f = "$env:TEMP\emoji-check.html"; [IO.File]::WriteAllText($f, $html)
$shot = "$env:TEMP\emoji-check.png"
$udd = "$env:TEMP\chrome-emoji-check"
& 'C:\Program Files\Google\Chrome\Application\chrome.exe' --headless=new --disable-gpu --hide-scrollbars --virtual-time-budget=15000 "--user-data-dir=$udd" "--screenshot=$shot" "file:///$($f -replace '\\','/')"
# 用图片查看工具打开 $shot 确认是彩色国旗而非字母
```

（临时 HTML/截图/配置目录用完删掉。）

## 脚本做了什么

1. 未提权则 `Start-Process -Verb RunAs` 重新启动自己（UAC），结束后把提权窗口写的日志回显到当前终端。
2. 选字体源：GitHub 上游下载（默认）→ 本机已有且通过校验的缓存可跳过下载（每步都校验大小与 SHA-256）。
3. 复制到 `C:\Windows\Fonts\` 下独立文件名（Apple=`seguiemjapple.ttf`，Noto=`NotoColorEmoji.ttf`），**从不覆盖** `seguiemj.ttf`。若默认文件名被运行中的进程锁定，会自动改用带版本号的文件名（如 `seguiemjapple-macos-26-….ttf`）。
4. 把 `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts` 的 `Segoe UI Emoji (TrueType)` 指向实际安装的文件。
5. `AddFontResourceEx` + 广播 `WM_FONTCHANGE` + 重启 `FontCache` 服务。
6. 在 `C:\ProgramData\EmojiFontInstaller\` 写入 `state.json`、`registry-original.txt`（真正的原值 `seguiemj.ttf`）、`install.log`。
7. 清理不再使用的旧替换字体；联网检查更新（见上）。

## 为什么必须重定向注册表，而不是只装字体

Windows 11 上 Chromium 默认把 emoji 交给系统 emoji 家族（`Segoe UI Emoji`）；原版 Segoe UI Emoji 没有国旗字形，会显示成区域指示符字母。单纯把 Noto 复制进系统字体目录，它只排在备选位置，普通文本仍走 Segoe，所以看起来“没生效”。把该家族的注册表项指向彩色字体后，默认回退、输入法、应用文本才会一起变。
（还试过 `HKCU\...\FontSubstitutes` 映射，Chrome 不认，无效；直接覆盖被占用的 `seguiemj.ttf` 也会因文件锁定失败，所以用注册表重定向。）

## 已知限制 / 注意

- **Apple 字体（macOS 26 版）**：社区项目 `samuelngs/apple-emoji-ttf` 的 Windows 构建。绝大多数常用 emoji、国旗、肤色、常见 ZWJ（👩‍❤️‍👨 🧑‍💻 🏳️‍🌈 👨‍🍳）都正常；少数多人家庭组合（如 👨‍👩‍👧‍👦、👨‍👦）会显示为黑白剪影，个别不常用的符号可能缺失。这些用不到可忽略。
- **Noto 字体**：Google 开源（SIL OFL），覆盖最全。
- **许可**：本 skill 只包含安装脚本与文档，**不包含任何字体文件**；字体由脚本从上游 GitHub 仓库下载。Apple 字体资产归 Apple Inc.，仅限个人自用场景；Noto 为 SIL OFL 1.1。分发或商用前请自行确认许可。详见 `references/sources-and-licensing.md`。
- **升级/重置**：Windows 大版本功能更新后注册表项可能被改回 `seguiemj.ttf`，再跑一次本 skill 即可。脚本固定了字体哈希，GitHub 上文件更新后需同步更新 `$Catalog` 中的 URL/大小/SHA-256（见 `references/sources-and-licensing.md`）；平时用 `-Update` 或直接重装即可自动跟进已校验的新版。
- **杀软/安全拦截**：若 UAC 被拒或写入注册表失败，脚本会报错退出且不改系统；可手动：右键字体文件 → “为所有用户安装”，或把注册表值改成对应字体文件名。
- **旧文件**：之前手动装过的替换字体（如本机遗留的 `seguiemjnoto.ttf`）可能因被占用删不掉；已登记重启后自动删除，或在重启后手动删。

## 手动替代流程（脚本没法跑时）

1. 手动从上游下载字体并核对大小与 SHA-256（链接和哈希见 `references/sources-and-licensing.md`），或使用 `C:\ProgramData\EmojiFontInstaller\cache\` 里已验证的缓存副本。
2. 以管理员打开 PowerShell：
   ```powershell
   $font = "$env:ProgramData\EmojiFontInstaller\cache\AppleColorEmoji-Windows.ttf"
   Copy-Item $font C:\Windows\Fonts\seguiemjapple.ttf -Force
   Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' -Name 'Segoe UI Emoji (TrueType)' -Value 'seguiemjapple.ttf'
   Restart-Service FontCache -Force
   ```
3. 重启应用/电脑。
4. 恢复原始：把该注册表值改回 `seguiemj.ttf`，删除 `C:\Windows\Fonts\seguiemjapple.ttf`。

## 参考文件

- `references/sources-and-licensing.md`：字体来源、固定版本/哈希、更新方法、许可说明。
- `scripts/Install-EmojiFont.ps1`：安装器（纯 ASCII，PowerShell 5.1+ 兼容）。
- `assets/verify-apple.png`：Apple 风格实测截图。
