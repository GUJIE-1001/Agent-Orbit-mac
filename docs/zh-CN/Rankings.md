[English](../Rankings.md) · **简体中文**

[← 返回星轨](../../README.zh-CN.md) · [各 Agent 的数据能力](AgentCapabilities.md)

# 模型排行榜

独立窗口左侧打开「排行榜」。综合默认展示 Epoch AI 的跨基准能力指数，编程默认展示 Arena 的编程任务表现。两个入口都可以切到 Arena 的对话偏好榜。点左下角来源可打开当前原榜，点模型行可在底部查看原榜位置和评分区间。

## 如何读榜

- **综合能力**　[Epoch Capabilities Index](https://epoch.ai/eci) 汇总 50 多项基准。各模型参加的评测可能不同，Epoch 要求每个模型至少有四项成绩。表内没有票数，最后一列是模型发布日期。右上角标星轨查询日，因为[原始 CSV](https://epoch.ai/data/eci_scores.csv) 没有榜单发布日期字段。
- **编程任务与 Agent**　[Arena 的方法说明](https://arena.ai/leaderboard/methodology) 描述了如何随机分配模型，结合任务完成、用户反馈、纠偏与工具使用等九个信号给会话评分。编程任务只取编程会话，Agent 覆盖总体任务。最后一列显示会话数。
- **对话、前端、复杂问题、中文、数学、视觉**　采用 Arena 用户对比投票。数学榜衡量用户对数学回答的偏好，分数不能解读为答题正确率。文本和视觉使用风格校正版本。最后一列显示票数，右上角标来源发布日。

同名模型的推理配置、参评样本和指标可能不同。比较前先看括号内的配置，再看样本量和区间。圆点是评分，短线是原榜区间，图表范围随可见行调整。区间大幅重叠时，名次差距本身不足以判断谁更强。不同榜的分值不合并、不相互换算。

## 榜单、字段和样例

下表记录 2027 年 1 月 1 日核对的「全部模型」快照，供复查。Arena 前端发布于 2026 年 12 月 29 日，其余 Arena 榜发布于 12 月 28 日。星轨每次读取最新数据，名次会变动。

| 入口与原榜 | 来自上游的字段或子集 / 分类 | Claude Fable 5.2 | Claude Opus 5.6 |
|---|---|---|---|
| [综合 · Epoch ECI](https://epoch.ai/eci?tab=leaderboard) | `eci_scores.csv` / `eci` | 4 | 2 |
| [综合 · Arena 对话](https://arena.ai/leaderboard/chat/text) | `text_style_control` / `overall` | 7 Max | 17 Medium |
| [编程 · 编程任务](https://arena.ai/leaderboard/agent/code) | `agent_capability` / `code` | 1 Max | 2 High |
| [编程 · 回答偏好](https://arena.ai/leaderboard/chat/text/coding) | `text_style_control` / `coding` | 33 Max | 22 Medium |
| [前端](https://arena.ai/leaderboard/code/webdev) | `webdev` / `overall` | 5 xHigh | 2 Max、3 High |
| [复杂问题](https://arena.ai/leaderboard/chat/text/hard-prompts) | `text_style_control` / `hard_prompts` | 12 Max | 11 Medium |
| [Agent](https://arena.ai/leaderboard/agent) | `agent_capability` / `overall` | 1 Max | 4 High |
| [中文](https://arena.ai/leaderboard/chat/text/chinese) | `text_style_control` / `chinese` | 18 Max | 17 Medium |
| [数学](https://arena.ai/leaderboard/chat/text/math) | `text_style_control` / `math` | 13 Max | 未收录 |
| [视觉](https://arena.ai/leaderboard/chat/vision) | `vision_style_control` / `overall` | 4 Max | 未收录 |

上表中「编程任务」的 Fable Max 和 Opus High 分别有 4,837 和 6,094 次会话。「回答偏好」的 Fable Max 和 Opus Medium 分别有 1,720 和 781 票，评分区间为 1513.6–1542.8 和 1512.4–1556.8。数学和视觉榜当期的 Anthropic 全量记录未列出 Opus 5.6。

## 名次与范围

- **Epoch AI**　[官方 CSV](https://epoch.ai/data/eci_scores.csv) 提供 `eci` 和区间 `eci_ci_low`、`eci_ci_high`。星轨按 ECI 降序排列，相同分数并列，缺失区间只显示圆点。「开放权重」使用 `Accessibility group` 的 `Open weights`。先筛选再展示前 100 条。原表用 `Model accessibility` 表示访问方式，没有逐项许可。选择「开源许可」后可主动切到 Arena 同类榜。
- **Arena**　通过 [Hugging Face 公开筛选接口](https://huggingface.co/docs/dataset-viewer/filter) 读取 [Arena 官方数据集](https://huggingface.co/datasets/lmarena-ai/leaderboard-dataset) 的 `latest` 分区。会话榜用 `index_score`、`index_score_ci_lower/upper`、`session_count`。投票榜用 `rating`、`rating_lower/upper`、`vote_count`。按官方 `rank` 取前 100 条。显示分数四舍五入到一位小数，保留原始排序。
- **Arena 许可筛选**　先按原榜名次取前 100 条非专有记录。「开放权重」保留识别到的许可，含带有额外限制的社区和研究许可。「开源许可」只保留 MIT、Apache 2.0、BSD 二条款或三条款。这是按许可字段筛选，无法说明训练代码或数据是否公开。筛选后展示组内顺序，选中行可查原榜名次。

## 更新、缓存与隐私

打开时先读上次成功结果，超过一小时就向来源查询。保持榜单页打开时每小时复查，右上角可手动刷新，同一查询有 15 秒冷却期。超时、连接中断或临时网关错误会短暂等待并重试一次。请求失败时保留上次有效结果及日期，十分钟后再尝试。关闭排行榜后取消请求和定时器。

只访问当前选中的数据源，使用临时网络会话，无需登录或填写密钥。不上传本机用量、账号、项目或对话。每份响应上限 128 KiB，每个查询只保留一份缓存。Arena 会检查预期行数、榜单日期、类别、排名顺序，拒绝日期倒退或同一响应混合日期。ECI 检查字段、CSV 格式以及数值区间。

数据来自 Epoch AI 的 [Epoch Capabilities Index](https://epoch.ai/eci) 和 Arena 的 [Leaderboard Dataset](https://huggingface.co/datasets/lmarena-ai/leaderboard-dataset)，均按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 使用，访问日期为 2027 年 1 月 1 日。星轨做了限量读取、筛选、排序、编号、翻译与可视化。参见[数据实现](../../Sources/RankingStore.swift)、[界面](../../Sources/RankingView.swift)和[测试](../../Tests/RankingTests.swift)。
