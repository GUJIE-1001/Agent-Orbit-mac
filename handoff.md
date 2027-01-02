# Start here · Agent Orbit

**English** · [简体中文](#简体中文)

Reviewed 2027-01-02 · Released v3.1.0 build 33 (`Info.plist`), installed cleanly over `/Applications/Agent Orbit.app`, removed temporary phase1–3 test packages, updated bilingual READMEs & 17 synthetic previews (`docs/images/v3.1/`), packaged `build/releases/v3.1.0/`, and published `main` + Release `v3.1.0` on GitHub.

**Portability** — keep the six root documents together with the project. Some tools look for uppercase instruction filenames. On a case-sensitive filesystem, explicitly ask the agent to read this file and the lowercase [agents.md](agents.md).

The January 2 transfer ZIP is a snapshot. Its `Agent-Orbit/` folder holds these six files. Place them in the project root alongside the source only after comparing any newer copies. The separate `project-handoff/` folder is an optional Codex skill for other projects. For a fresh project, invoke `$project-handoff` in that project's workspace. The skill is independent of Orbit.

## First five minutes

1. Read [agents.md](agents.md) for the owner's workflow and boundaries. Reply in Simplified Chinese.
2. Check [status.md](status.md) for the verified baseline and open questions.
3. Match the user's current request to [project.md](project.md) and its acceptance checks.
4. Read [decisions.md](decisions.md) for the reasons behind existing behavior.
5. Check [design.md](design.md) for UI values, motion, and visual tests. Follow its source links for the component you are changing.

**First action** — verify the intended checkout and preserve existing work before editing.

```sh
pwd
git rev-parse --show-toplevel
git status --short --branch
git log -1 --oneline
```

The designated Mac checkout is `~/Documents/AgentIsland`. On another machine use the owner's selected project root. Compare [Info.plist](Info.plist) and the [Chrome manifest](Browser/GeminiBridge/manifest.json) with [status.md](status.md). If history is unavailable, state that explicitly. Never reset a newer checkout to match this note.

**Current state** — Release **v3.1.0 (Build 33)** is built, verified (`bash test.sh`: 333 unit checks + `bash verify.sh`: 312 PASS = 645 green, 0 compiler warnings; `codesign --verify --deep --strict` passed), installed over `/Applications/Agent Orbit.app` (running live), and published on GitHub (`main` + tag & Release `v3.1.0` with `Agent-Orbit-macOS-arm64.dmg`, `Agent-Orbit-Gemini-macOS-arm64.zip`, and `SHA256SUMS.txt`). Today's temporary local test bundles (`build/Agent-Orbit-phase1-test*`, `phase2-test*`, `phase3-test*`) and stray root binary `main` have been removed. Next step: track live `v3.1.0` feedback from `/Applications/Agent Orbit.app`.

For an assigned change, start with the narrowest applicable check in the [test guide](docs/Development.md). Native UI tests need macOS. Report anything you could not verify. At a milestone, synchronize the five records listed in the [handbook](agents.md#milestone-closeout). Change the handbook only if working rules change.

## 简体中文

2027-01-02 复核 · 新 AI 从本页开始，不需要旧聊天或特定工具。请按下列顺序阅读。

1. [agents.md](agents.md#简体中文) 用户偏好、工作流程和红线。默认简体中文沟通。
2. [status.md](status.md#简体中文) 已完成、正在进行、卡点和待确认项。
3. [project.md](project.md#简体中文) 本次需求对应的目标、验收标准和保护项。
4. [decisions.md](decisions.md#简体中文) 重要决定、原因与被替代的方案。
5. [design.md](design.md#简体中文) 字体、颜色、布局、交互和视觉验收。

**接手第一步**　运行上方四条只读命令，确认工作目录、Git 根目录、现有改动和最新提交。用户原机使用 `~/Documents/AgentIsland`。换环境后以用户指定的项目为准，核对应用和扩展版本。新工作区若有更晚的改动，先核实，不回退。

**当前状态**　**v3.1.0（Build 33）** 已完成全量构建与核验（`bash test.sh` 333 项 + `bash verify.sh` 312 项共 645 项全绿、0 编译警告、`codesign --verify --deep --strict` 通过），已彻底卸载清理今日的 `phase1–3` 临时测试包与残留二进制 `main`，已干净覆盖安装至 `/Applications/Agent Orbit.app` 并启动运行；已更新全新中英文首页 README、17 张模拟预览图（`docs/images/v3.1/`）及全英文源码/能力/开发文档；已推送至 GitHub `main` 并正式发布 `v3.1.0` Release（含 `Agent-Orbit-macOS-arm64.dmg`、`Agent-Orbit-Gemini-macOS-arm64.zip`、`SHA256SUMS.txt`）。下一步为跟进 `/Applications/Agent Orbit.app` 实机体验反馈。

**换环境**　请随项目带走最新六份文件。1 月 2 日的便携包是一次快照。`Agent-Orbit/` 中的六份文件应与目标项目根目录对照合并，请勿覆盖更新的版本。`project-handoff/` 是独立技能，换一台使用 Codex 的电脑时可将该目录放入个人技能目录。新项目在其自己的工作区调用 `$project-handoff`，无需复制星轨的具体决定。部分工具只查找大写的 `AGENTS.md`，区分大小写的环境可能不会自动加载本项目的小写文件。可以直接把下面这段话发给新 AI。

> 先读项目根目录的 handoff.md，按顺序读完另外五份文件。核对当前目录、版本和未提交改动，再处理我这次给你的任务。未知信息标注“待确认”。重要工作完成后同步五份记录，只有工作规则变化才修改 agents.md。
