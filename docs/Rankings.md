[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/Rankings.md)

# Model rankings

Open **Rankings** in the standalone window. Start with the question you want to answer. A model can do well on structured tests and still lose a head-to-head vote.

| Question | Default source | What the last column means |
| --- | --- | --- |
| How well does the model perform across benchmarks? | [Epoch Capabilities Index](https://epoch.ai/eci?tab=leaderboard) | Model release date |
| How well does it handle coding tasks or agent sessions? | [Arena Coding](https://arena.ai/leaderboard/agent/code) and [Agent](https://arena.ai/leaderboard/agent) | Session count |
| Which answer did people prefer? | [Arena Chat](https://arena.ai/leaderboard/chat/text) and its category boards | Vote count |

![The preview uses fictional model names, organizations, scores, and rankings.](images/v3/rankings.jpg)

Both **Overall** and **Coding** let you switch to answer preferences. Web development, hard prompts, Chinese, math, and vision also use preference data. A math score tells you which replies voters preferred. You can’t infer the percentage of problems solved from that score.

## Reading a row

The dot marks the score and the line shows the interval supplied by the source. When the source omits an interval, you’ll see just the dot. The scale adjusts to the visible rows. Check the reasoning setting, sample size, and overlap between intervals before interpreting a small difference in rank. Scores on different boards use different scales.

Select a model to see its original rank and interval. The source link at the bottom opens the corresponding board. Orbit shows the date it checked Epoch because the CSV has no publication date for the board. Arena supplies its own snapshot date.

## Sources and filters

- **Epoch AI.** Orbit reads [the ECI export](https://epoch.ai/data/eci_scores.csv), sorts by `eci`, shares ranks across ties, and uses `eci_ci_low` and `eci_ci_high` for the range. The open-weights filter uses `Accessibility group` before taking the first 100 rows. `Model accessibility` describes access terms. To filter by a specific license, switch to Arena.
- **Arena.** Orbit queries the `latest` split of [Arena’s dataset](https://huggingface.co/datasets/lmarena-ai/leaderboard-dataset) through the [Hugging Face filter API](https://huggingface.co/docs/dataset-viewer/filter). It preserves source order for the top 100 even when displayed scores round to the same value. Session boards use `index_score`, its confidence bounds, and `session_count`. Preference boards use `rating`, its bounds, and `vote_count`. See the [methodology](https://arena.ai/leaderboard/methodology).
- **Licenses.** Filtered Arena results start with the first 100 nonproprietary entries by source rank. **Open weights** can include community or research restrictions. **Open license** accepts MIT, Apache 2.0, and two- or three-clause BSD. The license field says nothing about whether training data or code is public. Filtered results show position within the group.

| Arena category | Dataset configuration | Subset |
| --- | --- | --- |
| [Coding sessions](https://arena.ai/leaderboard/agent/code) and [all agent sessions](https://arena.ai/leaderboard/agent) | `agent_capability` | `code` or `overall` |
| [Chat](https://arena.ai/leaderboard/chat/text), [coding answers](https://arena.ai/leaderboard/chat/text/coding), [hard prompts](https://arena.ai/leaderboard/chat/text/hard-prompts), [Chinese](https://arena.ai/leaderboard/chat/text/chinese), [math](https://arena.ai/leaderboard/chat/text/math) | `text_style_control` | `overall`, `coding`, `hard_prompts`, `chinese`, `math` |
| [Web development](https://arena.ai/leaderboard/code/webdev) | `webdev` | `overall` |
| [Vision](https://arena.ai/leaderboard/chat/vision) | `vision_style_control` | `overall` |

## Refresh and privacy

Orbit displays the last valid result immediately and refreshes it when it’s over an hour old. While the view is open, it checks hourly. Manual refresh has a 15-second cooldown per query. A transient failure gets one quick retry. If that fails, the previous result and date stay visible and Orbit tries again in ten minutes. Leaving the view cancels requests and timers.

Only the selected source receives a request. The network session is ephemeral and sends no local usage, account information, project data, or chats. Each response is capped at 128 KiB, with one cached result per query. Orbit validates CSV fields and intervals, and checks Arena’s row counts, dates, category, and rank order. It rejects mixed or older Arena snapshots.

Data attribution for the app, recorded January 1, 2027 — [Epoch AI, Epoch Capabilities Index](https://epoch.ai/eci) and [Arena, Leaderboard Dataset](https://huggingface.co/datasets/lmarena-ai/leaderboard-dataset), both under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Orbit selects, filters, sorts, renumbers, translates, and visualizes the data. The illustration above uses synthetic data throughout.

[Data handling](../Sources/RankingStore.swift) · [Interface](../Sources/RankingView.swift) · [Tests](../Tests/RankingTests.swift)
