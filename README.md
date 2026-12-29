# windows-emoji-font

English · [简体中文](./README.zh-CN.md)

A DeepSeek Harness (DSH) skill for **Windows 11**: make the system show color flags and Apple / Google-style emoji instead of two-letter abbreviations like `CN` or `JP`. It remaps the whole emoji family — not just flags.

<p align="center">
  <img src="./assets/readme/en/xhs-01.png" width="32%" alt="Cover: Windows 11 flags, not abbreviations" />
  <img src="./assets/readme/en/xhs-02.png" width="32%" alt="Before / after: Windows default shows CN JP codes; after install shows color Apple style emoji" />
  <img src="./assets/readme/en/xhs-03.png" width="32%" alt="How it works: one install, five steps" />
  <img src="./assets/readme/en/xhs-04.png" width="32%" alt="Why the registry, not just a font" />
</p>

## What it solves

Windows 11 renders flag emoji as two-letter region indicators (`CN`, `JP`, …) because `Segoe UI Emoji` has no flag glyphs. This skill redirects the system emoji family to a color emoji font, so browsers, input methods and chat apps (WeChat, Feishu, …) all render full-color flags and emoji by default.

- **Not only flags.** The mapping swaps the entire emoji set — faces, skin tones, ZWJ sequences, flags — not just country flags.
- **Two styles.** Apple Color Emoji (iOS look) or Noto Color Emoji (Google look, widest coverage).
- **Reversible.** The original `C:\Windows\Fonts\seguiemj.ttf` is never touched; `-Uninstall` restores everything.

## Install

Copy this skill into your DSH skills folder:

```powershell
git clone https://github.com/Ge-ZF/windows-emoji-font.git
Copy-Item .\windows-emoji-font "$env:USERPROFILE\.dsh\skills\" -Recurse -Force
```

> Not using DSH? It still works. The skill is just instructions + PowerShell 5.1 scripts — any agent that can run PowerShell or read `SKILL.md` can use it. See [Other agents](#other-agents).

## Usage

The installer requests elevation itself (accept the UAC prompt). Paths below assume the skill is at `~\.dsh\skills\windows-emoji-font`:

```powershell
$s = "$env:USERPROFILE\.dsh\skills\windows-emoji-font\scripts\Install-EmojiFont.ps1"

# Show current status (read-only)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Status

# Install Apple style (default)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style apple

# Install Noto style (Google look)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Style noto

# Roll back to the original Segoe UI Emoji
powershell -NoProfile -ExecutionPolicy Bypass -File $s -Uninstall
```

Fonts are **not shipped in this repository**. The installer uses a verified local cache first, otherwise downloads from the upstream GitHub repositories and checks the pinned size + SHA-256 before installing. After installation it does a best-effort online update check.

Full instructions, flags and limits live in [`SKILL.md`](./SKILL.md) (written in Chinese).

## How it works

<p align="center">
  <img src="./assets/readme/en/xhs-03.png" width="55%" alt="Five steps: elevate, fetch, redirect, refresh, rollback" />
</p>

1. **Elevate** — relaunch itself elevated via UAC when needed.
2. **Fetch** — verified cache first, otherwise download from upstream and verify size + SHA-256.
3. **Redirect** — copy the font under its own file name and point the registry value `Segoe UI Emoji (TrueType)` at it.
4. **Refresh** — `AddFontResourceEx` + `WM_FONTCHANGE` + restart `FontCache`.
5. **Rollback** — one command restores the original registration and removes the replacement font.

## Other agents

This skill was built for **DeepSeek Harness**, but it is not tied to it: it is plain instructions plus a PowerShell 5.1 installer, so any agent that can run a shell command or follow a `SKILL.md` can use it. Codex, Claude Code, Cursor and similar agents can load the same folder as a skill; or a human can simply run the script.

## Fonts and licensing

This repository contains only instructions, scripts and images — **no font files**:

| Font | Upstream | License |
| --- | --- | --- |
| Apple Color Emoji (macOS 26 build) | [`samuelngs/apple-emoji-ttf`](https://github.com/samuelngs/apple-emoji-ttf) | code MIT; font assets belong to Apple Inc. |
| Noto Color Emoji (Windows compatible) | [`googlefonts/noto-emoji`](https://github.com/googlefonts/noto-emoji) | SIL Open Font License 1.1 |

Check the licenses yourself before use, redistribution or commercial use. Details: [`references/sources-and-licensing.md`](./references/sources-and-licensing.md).

## Repository layout

```text
.
├── SKILL.md                      # skill instructions (Chinese)
├── scripts/Install-EmojiFont.ps1 # installer
├── references/sources-and-licensing.md
└── assets/
    ├── verify-apple.png          # real screenshot after install
    └── readme/
        ├── xhs-01..04.png        # 中文 README 配图
        └── en/xhs-01..04.png     # English README cards
```
