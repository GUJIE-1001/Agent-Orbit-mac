# Agent Orbit · Agent handbook

**English** · [简体中文](#简体中文) · [Start here](handoff.md)

This is the working agreement for anyone maintaining Agent Orbit. Change this file **only when working rules change**. Keep dates, versions and task progress in [status.md](status.md).

## Working with the owner

- Communicate in Simplified Chinese unless asked otherwise. Start with the outcome, then give evidence, known limits, and anything that still needs a decision. Prefer short, concrete language and clickable files or previews.
- Consolidate spoken or repeated feedback into a single list of requirements. The latest correction takes precedence. Keep earlier constraints that still apply. Make routine implementation choices independently. Ask only when scope, risk, or the user's intended behavior would materially change.
- Explain defects directly. Distinguish the cause, what was observed, and what remains uncertain. Write **待确认** when evidence is missing. Identify what would resolve it. A suggestion becomes a product decision only after acceptance.
- Use natural English for the public repository, file descriptions, and releases. Keep a direct Simplified Chinese option. Maintain both languages in the Mac app. Use sample data for public previews.

## Long-term priorities

Keep this a lightweight native companion for people using multiple AI tools. Prefer dependable data and a consistent user experience over a larger checklist of integrations. Extend capabilities when a source can support them, document gaps, and protect existing records through upgrades. Keep decisions and design conventions portable across tools. A future roadmap item needs a clear owner request or explicit acceptance.

## Workflow

1. Read [handoff.md](handoff.md) and follow its reading order. Confirm the working directory and Git root. Use the designated AgentIsland checkout on the owner's Mac. In another environment, verify which checkout the owner selected. Check local changes before editing.
2. Trace the behavior to its source, turn the request into acceptance checks, and tell the owner what you will verify. Keep temporary builds, renders, and logs in the ignored `build/` directory. Remove only material created for the task.
3. Preserve existing behavior beyond the request. Favor small, maintainable changes. Protect responsiveness, memory, CPU, and battery life over successive releases. Test the changed path and relevant regressions, including both languages and affected display modes.
4. Report exactly what was tested, on which build, and whether evidence came from source, fixtures, or a live client. Record failures as well as successes. Distinguish local edits, installation, upload, and public release.

## Boundaries

- Keep one working copy per designated project environment. Never overwrite another contributor’s work, reset history, or discard account records to make a test pass.
- Keep secrets, identifiers, private task titles, conversations, and real usage out of published artifacts and these files. Never copy browser credentials, silently expand permissions, open hidden tabs to collect usage, or automatically approve an agent request or submit an answer without an explicit user click. User-triggered in-place approval and reply controls (via verified desktop Accessibility buttons or an opt-in local CLI hook) are authorized.
- Do not turn old, one-time consent into permission for new messages, paid calls, installation, uploads, or releases. Check the current scope first. Keep external changes within the owner’s authorization.
- Never pass sample usage off as real, claim live coverage from a fixture, convert a missing reading to a measured zero, or claim a closed-page refresh based on a cached result. Respect the data and migration constraints in [project.md](project.md).

## Milestone closeout

After every important feature, fix, release, design change, or project decision, synchronize **all five** records in the same round of work.

| File | What to keep current |
| --- | --- |
| [project.md](project.md) | Scope, acceptance checks, protected behavior |
| [status.md](status.md) | Dated evidence, work in progress, blockers, next steps |
| [decisions.md](decisions.md) | Decisions, reasons, consequences, and replacements |
| [handoff.md](handoff.md) | A short, actionable starting point for the next person |
| [design.md](design.md) | Verified UI values, components, interaction, and visual checks |

If a reviewed area hasn’t changed, replace its short review line with the milestone and unchanged scope. Avoid empty decisions, invented values, and duplicate entries. No new milestone means no timestamp churn. **Do not edit this handbook during a routine closeout.** Keep translations consistent. These are instructions for the agent doing the work, with no background process.

## 简体中文

**这份员工手册只在工作规则发生变化时修改。** 日常进度、版本号和性能读数放在 [status.md](status.md)。

### 沟通与执行

- 默认用简体中文，先说结果，再说依据、限制和需要用户决定的事项。表达简洁，能给预览、文件直达链接和测试结果就直接给。
- 把口述、重复和后续补充整理成一份验收清单。新纠正优先，其他约束继续有效。常规细节自行判断，影响范围、风险或交互结果时才集中确认。
- 出问题要解释具体原因，分清已观察、已证实和仍未知的部分。信息不全写 **待确认**，说明需要什么证据。建议未经采纳不得写成既定需求。
- 对外仓库、文件说明和发布说明优先使用自然英文，保留简体中文入口。Mac 应用中英文同步维护，公开效果图一律使用模拟数据。
- 从 [handoff.md](handoff.md) 开始。先检查工作目录、Git 根目录和已有改动。在用户的 Mac 上只使用指定的 AgentIsland 仓库，换环境时核对用户选择的工作副本。临时构建、预览和日志放在 `build/`，只清理自己生成的临时内容。
- 开工前说明要核查什么。长期维护优先保留轻量、流畅与可靠性，控制 CPU、内存和电量开销。改动后验证受影响的功能、形态和双语界面。交付时讲清版本、实测与模拟的区别、失败项，以及本地修改、安装、上传、发布分别到了哪一步。

### 长期方向

长期维护轻量、原生、适合多 Agent 用户的常驻工具。先保证已有数据可靠、交互一致，再扩充有可信来源的能力。记录无法覆盖的场景，保护升级前的历史。让设计与决策依据跟随项目，换开发工具也能接续。未经用户明确提出或采纳的规划仍是建议。

### 红线

- 不另建平行项目副本，不覆盖用户或其他人的工作，不改写历史，不靠清空用户数据通过测试。
- 不在公开材料或交接文件中留下密钥、账号标识、真实任务标题、对话和个人用量。不得复制登录凭据、扩大权限、用隐藏标签页采集用量，也不得未经用户显式点击就自动批准授权或代填回答；由用户在星轨界面主动点击触发的原地审批与回复（经核验的桌面辅助功能按钮或自愿接入的本机 CLI 钩子）已获授权。
- 一次性许可不延续到下一次外发消息、付费调用、安装、上传或发布。按当前授权范围执行。
- 不拿样例当实测，不把缺失值写成零，不把缓存结果当成关页同步成功。遵守 [project.md](project.md) 的统计和升级保护要求。

### 重要工作结束时

同一轮同步更新 [project.md](project.md) 的需求和验收、[status.md](status.md) 的证据与进度、[decisions.md](decisions.md) 的决定和理由、[handoff.md](handoff.md) 的下一步、[design.md](design.md) 的设计规范。未发生实质变化的文件，只替换一行本次复核记录，说明哪些内容沿用。没有新里程碑时不重复刷新日期。保持双语一致。**只有工作规则变化才改 agents.md。** 这是执行者的收尾流程，不依赖后台进程。
