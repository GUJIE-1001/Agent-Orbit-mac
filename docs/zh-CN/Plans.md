[English](../Plans.md) · **简体中文**

[← 返回 Agent Orbit](../../README.zh-CN.md)

# 连接 AI 服务并查看剩余额度

在「概览」顶部点 **＋**，或进入「设置 → 服务与用量」，选择服务和数据来源。启用后点右侧刷新箭头，检查各周期的已用量、剩余比例和恢复时间。点「固定刘海」可持续关注剩余比例最低的主额度。智谱的 MCP 工具额度单独列在详情里。

查看[本机用量与缓存](LocalUsage.md)或[十二家服务的来源与限制](ProviderComparison.md)。套餐按其自身的请求次数、积分或百分比计量。Token 页只汇总有用量来源的记录。部分普通聊天按真实额度变化换算，具体见下表。

## 概览显示哪些服务

- 星轨检查本机运行中的桌面应用、已安装的应用和常用目录中的专用命令行工具。仅有浏览器、通用云工具或卸载后的残留文件不会自动生成卡片。非标准目录的客户端可能需要手动连接。
- 检测到支持本机记录的客户端时自动读取历史。其他客户端可点「连接服务」选择来源。若只用网页、API 或导入用量，连接成功或有用量后也会显示。打开管理页不会自动连接所有服务。可以从服务详情隐藏尚未连接的客户端，或停用已连接的服务。
- 概览按进行中的任务、运行中的客户端、其余历史服务分组。组内按最近操作或会话时间排序。退出图形客户端不会抹去记录，也不会打断仍在进行的命令行、API 或网页任务。手动滑到后面查看时保持卡片稳定，重新进入概览时显示新顺序的前三项。服务使用时间保存在本机偏好设置中。
- 在卡片区拖动鼠标、滚动滚轮或用触控板双指滑动，卡片松手后自动对齐。在 Token 页右侧列表中也可以滚动切换服务。

## 任务完成提醒

在「任务」页查看进行中、等待授权、等待回答和最近结束的任务。完成与异常分别提醒，主动取消只进日志。单次 Token 缺失时显示横线。详情见[各客户端的支持范围与接入说明](Tasks.md)。

Kimi Work、Kimi Code、Qwen Code、MiniMax Code、Grok Build、智谱 ZCode 和 DeepSeek Harness 的本机任务独立于额度来源。桌面客户端需要可识别的辅助功能控件。网页任务提醒需使用 Chrome 组件，并在聊天页另外确认。只授权订阅页不会开启聊天页观察。

Harness 主会话可生成任务记录和提醒。[可确认的分支新增用量](LocalUsage.md)只计入 Token。腾讯 AI 的 CodeBuddy 和 WorkBuddy 按可用的本机任务信号提醒。

**先确认自己用的是哪个产品。** 例如，在豆包 App 内购买的会员请选择「订阅网页」。通过火山方舟购买的 Agent Plan 请选择「套餐 / API」。两个产品的额度彼此独立。

## ChatGPT、Claude 和 Gemini

| 服务 | 额度与重置 | 用量 |
|---|---|---|
| ChatGPT / Codex | 使用已登录的 Codex 额度窗口。ChatGPT Pro 概览隐藏 5 小时额度 | 历史优先用账户日记录，今天与单次任务取本机记录。账户汇总缺少缓存分项，命中率仅取日期匹配的本机样本 |
| Claude | 读取桌面端有效的额度窗口。部分账号只能识别会员类型 | Claude Code 与桌面端保留的 Code 会话按日志计数。普通聊天在可用时按周额度变化换算，扣除同期已计入的 Code 消耗 |
| Gemini | [桌面端与 Chrome 组件](Gemini.md)读取用量，Antigravity 另查已登录的 `agy` | 普通聊天按已确认档位与周额度换算，Gemini CLI 和 Antigravity 取本机记录。Token 页合并三者 |

## 自动识别桌面额度

已授权 macOS 辅助功能且星轨正在观察受支持的客户端时，点击该客户端自己的套餐或用量入口，可让星轨识别已有按钮、进度条或状态栏上的额度。需要明确的周期、方向和百分比，或明确标有货币的余额。没有识别到的字段留空。普通聊天内容和输入框不会用于识别额度。

在「本机记录」中自动启用。「套餐 / API」缺少 Key 或 CLI 时也可回退到可见控件。不同窗口、不同账号的额度不能直接相加。桌面读数只在内存中保留，连续五分钟没有重新识别会过期。没有可信额度时，累计 Token 仍可在 Token 页查看。

## 套餐 / API

使用命令行工具的服务需要先安装官方客户端，并在本机完成登录或配置默认账号。下表中的命令可在终端自行核对。星轨调用固定的只读命令，不代为登录或购买。标注「管理 Key」的服务可以在星轨中保存对应服务的密钥。

| 服务 | 准备工作 | 可读范围 |
|---|---|---|
| [DeepSeek](DeepSeek.md) | API Key 只查余额，按量计费无重置周期。读取本机历史无需 Key 或 Chrome | 合并 Harness、手动导入的账单与响应、转发及可识别的 Claude Code 调用。旧版平台日记录只读保留，已移除网页用量同步 |
| [Grok](https://docs.grok.com/grok/faq) | 登录 Grok Build，核对 `grok usage --json`，失败时尝试[账单查询](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/extensions/billing.rs) | 识别新旧账单格式，以已用比例或已用量与总额计算剩余比例。周期终点可用时显示倒计时 |
| [Kimi](https://www.kimi.com/code/docs/kimi-code/membership.html) | 在「管理 Key」里选 Kimi Code 或 Moonshot API 及地区 | Code 取 [5 小时、日、周和月窗口](https://github.com/MoonshotAI/kimi-code/blob/main/packages/account/src/managed-usage.ts)，月总量已包含 Code 子项。API 读取[国内人民币](https://platform.kimi.com/docs/api/balance)或[国际美元](https://platform.kimi.ai/docs/api/balance)可用余额 |
| [MiniMax](https://platform.minimax.cn/docs/m-plan/usage-rules) | 添加国内或国际 Key，或登录 CLI 后用 `mmx quota show --output json` | 按同一密钥能读取的字段显示 5 小时、周额度、可用余额和当日消费。旧版保存的密钥继续使用原额度地址，查询钱包需重新选择地区和保存 |
| [智谱 GLM](https://zcode.z.ai/cn/docs/usage-stats) | 添加国内 BigModel 或国际 Z.ai 的 Key | 读取模型额度与可用余额。MCP 工具额度另列。国内套餐可查北京时间今天和昨天的模型用量 |
| [千问 / 阿里云百炼](https://help.aliyun.com/zh/model-studio/cli/usage-quota) | 登录百炼 CLI，核对 `bl usage token-plan --output json` 或 `bl usage coding-plan --output json` | 优先 Token Plan，缺失时尝试 Coding Plan。两者都读不到时可通过国内 CLI 原有登录查询个人额度。只显示一个套餐 |
| [豆包 / 火山方舟](https://github.com/volcengine/ark-cli/blob/main/skills/arkcli-usage/references/arkcli-usage-plan.md) | 配置有个人套餐读取权限的 `arkcli`，核对 `arkcli usage plan --format json` | 优先个人 Agent Plan，显示 AFP 额度及[近七天按小时汇总的 Token](https://github.com/volcengine/ark-cli/blob/main/skills/arkcli-usage/references/arkcli-usage-plan-details.md)，含套餐内外，不含图片计数。忽略读取出错的项目，个人 Coding Plan 只读额度 |
| [腾讯 AI · 混元 / TokenHub](https://cloud.tencent.com/document/api/1823/140967) | 配置腾讯云 CLI 个人套餐查询权限，核对 `tccli tokenhub DescribeTokenPlanPersonalPackage --ProductType personal --output json` | 仅当通用套餐明确未购买时再查混元。多周期总额与单期口径不同时隐藏倒计时。套餐 Token 只在输入和缓存关系明确时展示，不并入本机曲线 |
| [百度千帆](https://cloud.baidu.com/product/codingplan) | 仅提供下方的「订阅网页」 | 需要页面明确显示额度和周期。无法仅据此取得历史 Token 或命中率 |

**腾讯 AI** 的「本机记录」读取 CodeBuddy 和 WorkBuddy 的任务用量，可能包含其他模型。「套餐 / API」默认查询腾讯云 TokenHub。若你持有获准用于个人积分查询的 WorkBuddy 访问令牌，可在「管理 Key」中选择对应地区，改查 [WorkBuddy 个人积分](https://www.codebuddy.cn/docs/workbuddy/Usage)。到期后需更换令牌，删除令牌后恢复 tccli。不同资源包按可用积分汇总，已用尽但仍有效的包保留在总额中。不把积分换算成金额。未接入企业积分或应用内登录凭据。

### 今日 API 消费

同一服务一次使用一个密钥和地区。星轨优先使用平台给出的当日现金总计，其次使用当日累计支出的增量。没有这些字段时，只合计同一凭据、同一币种在本机自然日内相邻两次查询之间的余额下降。没有可核对的读数时不显示金额。不同来源的消费不会相加。每日统计、套餐额度与本机 Token 可能覆盖不同范围。

- [MiniMax](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js) 可读时直接取当日现金汇总，后续更正替换旧值。[智谱](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js) 可用累计支出差值。
- [DeepSeek](DeepSeek.md#查询余额) 和 Moonshot API 按可用余额变化估算。首次查询前的消费、同一间隔内的充值、赠金到期、其他设备的请求都可能造成差异，以平台账单为准。
- 支出只复用已有的套餐刷新，不增加定时请求。偏好设置保存每项服务最近一次读数、时间、币种、当日支出与用于识别凭据变更的摘要。更换密钥、停用服务会清除相关支出基线。

有[本机用量来源](LocalUsage.md)的服务切换套餐模式后仍会查找本机记录。网页和手机端活动可能减少共享额度，未写入本机的请求可能不在图表中。

### 查询方式与隐私

- 密钥存放在这台 Mac 的钥匙串。点「停用」会停止查询，仍保留密钥。要移除，请点「管理 Key」→「删除密钥」。不同平台的 Key 不能互换。
- 在弹窗确认地区和主机。星轨仅用所选地址通过 HTTPS 查询，拒绝重定向，不跨区重试，不保存响应原文。WorkBuddy 按[个人资源请求格式](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js)使用只读 POST，其余密钥接口使用 GET。地区和密钥一起保存在钥匙串。
- Kimi Code 使用 `api.kimi.com` 或 `api.kimi.ai`，Moonshot API 使用 `api.moonshot.cn` 或 `api.moonshot.ai`，MiniMax 使用 `api.minimaxi.com` 或 `api.minimax.io`（老版本密钥仍为 `api.minimax.cn`），智谱使用 `open.bigmodel.cn` 或 `api.z.ai`，WorkBuddy 使用 `copilot.tencent.com` 或 `www.workbuddy.ai`，DeepSeek 使用 `api.deepseek.com`。
- 智谱通过[个人套餐用量接口](https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs)读取额度。另查[模型分项数据](https://github.com/cshdotcom/zcode-custom-api/blob/main/docs/bigmodel-coding-plan-usage-quota.md)，按各小时的命中与未命中输入 Token 计算命中率。缺少分项时尝试只统计模型 Token。返回的积分百分比不参与 Token 和命中率换算。
- 命令行工具使用各自保存的登录状态。星轨不会将钥匙串中的 Key 交给它们。通过应用启动时不会加载终端配置或临时环境变量。请使用默认配置，并将命令安装在 `/opt/homebrew/bin`、`/usr/local/bin` 或 `~/.local/bin` 等常见目录。单次查询超时或返回超过 1 MiB 时会停止读取。

## 订阅网页

以下步骤只授权单个订阅页。[DeepSeek 用量](DeepSeek.md)由主应用处理，不使用此模式。

1. 安装并启用[星轨的 Chrome 组件](Gemini.md)，在「管理服务」中为目标服务选「订阅网页」。
2. 在 Chrome 打开已登录的用量页。例如 [Grok](https://docs.grok.com/grok/faq) 的 Settings → Usage、[Kimi](https://www.kimi.com/help/membership/membership-overview) 的「设置 → 订阅」、[千问](https://terms.alicdn.com/legal-agreement/terms/c_end_product_protocol/20260728154300619/20260728154300619.html) 的「我的订阅」、[豆包](https://lf9-cdn-tos.draftstatic.com/obj/ies-hotsoon-draft/grace_legal/doubao_member_copywrite_for_ai.html) 的「订阅与额度管理」，或[百度千帆](https://cloud.baidu.com/product/codingplan)的个人套餐用量页。
3. 在用量页点击星轨扩展图标，保持该页打开，回到星轨刷新。切换站点、重新打开标签页或重启浏览器后，如提示无法读取，请重新点击。

网页模式只尝试从当前授权页面的可见文字识别周期、已用或剩余百分比和恢复时间。也能识别明确标注方向和单位的用量，例如「本周已使用 12/60 次」。只写「本期」或没有明确周期时，不推算月份。文字不明确、只显示图形或版式发生变化时可能无法读取。只显示日期、没有明确时刻时不推算倒计时。网页模式不查询开发者账号，也不根据会员额度估算 Token。部分服务的短周期限额只有触发后才显示。

## 如何判断读数是否完整

- **横线**表示该来源未报告有效数据。取消授权、套餐到期、临时网络故障、接口或 CLI 版本变化均可能导致无法刷新。
- **滚动窗口**可分批释放额度。显示的下一次恢复时间并不保证整个周期同时回满。
- **缓存命中率**只统计能区分输入命中和未命中的记录。若要检查计算方法与本机记录范围，请查看[本机用量说明](LocalUsage.md)。
- 自动化测试使用模拟响应。各家付费账号的字段、所在地区与实际客户端版本仍需分别核对。
