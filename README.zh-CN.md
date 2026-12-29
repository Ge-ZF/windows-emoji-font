# windows-emoji-font

[English](./README.md) · 简体中文

DeepSeek Harness（DSH）的 **Windows 11** emoji 美化 skill：把系统默认显示的 `CN`、`JP` 这类两字母缩写，变成彩色的国旗和 Apple / Google 风格表情。改的是整套 emoji 家族，不只是国旗。

<p align="center">
  <img src="./assets/readme/xhs-02.png" width="32%" alt="换字体前后对比：左侧 Windows 默认显示 CN JP 缩写，右侧 Apple 风格彩色国旗与表情" />
  <img src="./assets/readme/xhs-01.png" width="32%" alt="封面：Windows 11 国旗不再显示缩写" />
  <img src="./assets/readme/xhs-03.png" width="32%" alt="安装流程：五个动作" />
  <img src="./assets/readme/xhs-04.png" width="32%" alt="为什么重定向注册表而不是只装字体" />
</p>

## 解决什么问题

Windows 11 把国旗 emoji 显示成两字母区域指示符（`CN`、`JP`……），因为 `Segoe UI Emoji` 里没有国旗字形。本 skill 把系统 emoji 家族重定向到彩色字体，浏览器、输入法、微信/飞书等聊天窗口默认就会显示彩色国旗和表情。

- **不只是国旗**：整套 emoji 都会跟着换——表情、肤色、ZWJ 组合、国旗。
- **两种风格**：Apple Color Emoji（iOS 风格）或 Noto Color Emoji（Google 风格，覆盖最全）。
- **可回滚**：原版 `C:\Windows\Fonts\seguiemj.ttf` 从不动；`-Uninstall` 一键恢复。

## 安装

把本 skill 复制到 DSH 的 skills 目录：

```powershell
git clone https://github.com/Ge-ZF/windows-emoji-font.git
Copy-Item .\windows-emoji-font "$env:USERPROFILE\.dsh\skills\" -Recurse -Force
```

> 不用 DSH 也能用。本 skill 只是说明文档 + PowerShell 5.1 脚本，任何能跑 PowerShell 或读 `SKILL.md` 的 agent 都能用，详见下方「其他 agent」。

## 用法

脚本会自己请求管理员权限（弹出 UAC 点“是”）。下面假定 skill 位于 `~\.dsh\skills\windows-emoji-font`：

```powershell
$s = "$env:USERPROFILE\.dsh\skills\windows-emoji-font\scripts\Install-EmojiFont.ps1"

# 查看当前状态（只读）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Status

# 安装 Apple 风格（默认）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style apple

# 安装 Noto 风格（Google 风格）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style noto

# 回滚到 Windows 原始 Segoe UI Emoji
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Uninstall
```

**字体不随本仓库分发**。安装器优先用已校验的本机缓存，否则从上游 GitHub 仓库下载，核对固定的大小 + SHA-256 后再安装；装完会尽量联网检查更新。

完整用法、参数和限制见 [`SKILL.md`](./SKILL.md)。

## 工作原理

<p align="center">
  <img src="./assets/readme/xhs-03.png" width="55%" alt="五个动作：提权、取字体、重定向、刷新、回滚" />
</p>

1. **Elevate** — 未提权时通过 UAC 重新启动自己。
2. **Fetch** — 优先用已校验缓存，否则从上游下载并校验大小 + SHA-256。
3. **Redirect** — 以独立文件名复制字体，把注册表 `Segoe UI Emoji (TrueType)` 指向它。
4. **Refresh** — `AddFontResourceEx` + `WM_FONTCHANGE` + 重启 `FontCache`。
5. **Rollback** — 一条命令恢复原始注册表并删除替换字体。

## 其他 agent

本 skill 为 **DeepSeek Harness** 制作，但**不只限于 DSH 使用**：它就是说明文档加一个 PowerShell 5.1 安装器，任何能执行 shell 命令、或能按 `SKILL.md` 执行的 agent 都可以试试——Codex、Claude Code、Cursor 等都可以把这个目录当作 skill 加载；也可以由人直接运行脚本。

## 字体与许可

本仓库只包含说明、脚本与图片，**不含任何字体文件**：

| 字体 | 上游项目 | 许可 |
| --- | --- | --- |
| Apple Color Emoji（macOS 26 构建） | [`samuelngs/apple-emoji-ttf`](https://github.com/samuelngs/apple-emoji-ttf) | 代码 MIT；字体资产归 Apple Inc. |
| Noto Color Emoji（Windows 兼容版） | [`googlefonts/noto-emoji`](https://github.com/googlefonts/noto-emoji) | SIL Open Font License 1.1 |

使用、分发或商用前请自行确认许可条款。详见 [`references/sources-and-licensing.md`](./references/sources-and-licensing.md)。

## 仓库结构

```text
.
├── SKILL.md                      # skill 说明
├── scripts/Install-EmojiFont.ps1 # 安装器
├── references/sources-and-licensing.md
└── assets/
    ├── verify-apple.png          # 安装后的实测截图
    └── readme/xhs-01..04.png     # README 配图
```
