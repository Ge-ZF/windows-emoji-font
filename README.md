# dsh-beautify-skills

DeepSeek Harness（DSH）**美化类** skill 合集。每个 skill 放在独立目录中，一个仓库可以持续收录更多美化类 skill。

A collection of **beautification skills** for DeepSeek Harness (DSH). Each skill lives in its own directory, so more skills of this category can be added over time.

## Skills

| Skill | 说明 | Description |
| --- | --- | --- |
| [`windows-emoji-font`](skills/windows-emoji-font/) | 在 Windows 上安装/修复系统级彩色 emoji 字体：浏览器、输入法、聊天软件默认显示彩色国旗与 iOS（Apple）或 Noto 风格表情；自动提权、校验哈希、可回滚。 | Install/fix system-wide color emoji fonts on Windows so browsers, input methods and chat apps show color flags and Apple or Noto style emoji. Self-elevating, hash-verified, reversible. |

## 目录结构 / Repository layout

```text
.
├── README.md
└── skills/
    └── windows-emoji-font/
        ├── SKILL.md                      # skill 说明 / skill instructions
        ├── scripts/
        │   └── Install-EmojiFont.ps1     # 安装器 / installer
        ├── references/
        │   └── sources-and-licensing.md  # 字体来源、版本哈希与许可 / font sources, hashes, licenses
        └── assets/
            └── verify-apple.png          # 实测截图 / verification screenshot
```

约定 / Convention:

- `skills/<skill-name>/` 是一个 skill 的根目录，`<skill-name>` 使用英文小写与连字符，如 `windows-emoji-font`。
- 每个 skill 根目录必须有 `SKILL.md`，其 YAML front matter 包含 `name`（与目录名一致）与 `description`。
- **本仓库不存放字体等有版权的二进制文件**；字体由 skill 脚本从上游 GitHub 仓库下载并校验。

## 安装 / Install

把想要的 skill 目录复制到 DSH 的 skills 目录（Windows：`%USERPROFILE%\.dsh\skills\`）：

Copy the skill directory into your DSH skills folder (`%USERPROFILE%\.dsh\skills\` on Windows):

```powershell
git clone https://github.com/Ge-ZF/dsh-beautify-skills.git
Copy-Item .\dsh-beautify-skills\skills\windows-emoji-font "$env:USERPROFILE\.dsh\skills\" -Recurse -Force
```

如果 DSH 装在别的位置（另一个 profile 或另一个用户），复制到对应的 `<DSH_HOME>\skills\` 即可。

If DSH uses another location (another profile or user), copy it to that `<DSH_HOME>\skills\` instead.

## 用法 / Usage

### windows-emoji-font

脚本会自己请求管理员权限（弹出 UAC 点“是”），无需手动提权。下面假定 skill 位于 `~\.dsh\skills\windows-emoji-font`：

The script requests elevation itself (accept the UAC prompt). Paths below assume the skill is at `~\.dsh\skills\windows-emoji-font`:

```powershell
$s = "$env:USERPROFILE\.dsh\skills\windows-emoji-font\scripts\Install-EmojiFont.ps1"

# 查看状态 / show status（只读 / read-only）
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Status

# 安装 Apple 风格（默认）/ install Apple style (default)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style apple

# 安装 Noto 风格 / install Noto style
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style noto

# 回滚 / roll back
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Uninstall
```

字体默认从上游 GitHub 仓库下载并校验大小与 SHA-256；安装成功后会尽量联网检查更新。完整说明见 [`skills/windows-emoji-font/SKILL.md`](skills/windows-emoji-font/SKILL.md)。

The fonts are downloaded from their upstream GitHub repositories and verified by size and SHA-256 by default; a best-effort update check runs after a successful install. See [`skills/windows-emoji-font/SKILL.md`](skills/windows-emoji-font/SKILL.md) for details.

## 字体与许可 / Fonts & Licensing

本仓库只包含 skill 的说明、脚本与文档，**不包含任何字体文件**。安装器会引导用户从以下上游项目获取字体：

This repository contains only skill instructions, scripts and documentation — **no font files**. The installer fetches fonts from these upstream projects:

| 字体 / Font | 上游项目 / Upstream | 许可 / License |
| --- | --- | --- |
| Apple Color Emoji（macOS 26 构建 / build） | [`samuelngs/apple-emoji-ttf`](https://github.com/samuelngs/apple-emoji-ttf) | 代码 MIT；字体资产归 Apple Inc.，个人自用为主 / code MIT, font assets belong to Apple Inc. |
| Noto Color Emoji（Windows compatible） | [`googlefonts/noto-emoji`](https://github.com/googlefonts/noto-emoji) | SIL Open Font License 1.1 |

请在使用、分发或商用前自行确认字体的许可条款。详见 [`skills/windows-emoji-font/references/sources-and-licensing.md`](skills/windows-emoji-font/references/sources-and-licensing.md)。

Check the font licenses yourself before use, redistribution or commercial use.

## 新增一个 skill / Adding a skill

1. 在 `skills/` 下新建一个英文小写、连字符命名的目录，例如 `skills/my-skill/`。
2. 目录内放置 `SKILL.md`（含 `name`、`description` 的 YAML front matter）以及脚本、参考资料等。
3. 不要提交有版权的二进制文件（`.gitignore` 已忽略常见字体格式）。
4. 在本 README 的 Skills 表格中加一行，然后提交一个 commit。

1. Create an English kebab-case folder under `skills/`, e.g. `skills/my-skill/`.
2. Put `SKILL.md` (with `name` and `description` front matter) plus scripts/references inside.
3. Do not commit copyrighted binaries (`.gitignore` ignores common font formats).
4. Add a row to the Skills table above and commit.
