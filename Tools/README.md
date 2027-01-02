[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Report a task from another app

[orbit-task](orbit-task.swift) is a small command-line client bundled with Agent Orbit. If a client doesn’t produce readable task events, call it from that client’s lifecycle hooks.

Use one random ID throughout a task. Report `running` at the start, optionally send `permission` or `question` while waiting (pass `--wait` and `--option "..."` to pause until the user clicks Allow, Deny, or an inline reply directly in Agent Orbit), then resume with `running`. Finish once with `done`, `failed`, or `cancelled`. Include the whole task’s token count only when you know it.

[Example, supported services, and exit codes](../docs/Tasks.md#report-events-from-your-own-client) · [Receiving port](../Sources/TaskPort.swift)

## 简体中文

[orbit-task](orbit-task.swift) 随主应用打包，适用于没有原生任务事件的客户端。每次任务使用一个随机编号，传入 `--wait` 与 `--option` 可在等待授权或选择题回复时阻塞，直至用户在 Agent Orbit 面板原地点击决定；结束时可以上报整轮 Token 总数。详见[接入示例、服务与返回码](../docs/zh-CN/Tasks.md#给自建-agent-或-api-客户端接入任务事件)。
