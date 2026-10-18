# 校园事件模块

事件定义来自 `Context.content.events`，唯一正文来源是 `content/game.json` 的 `events`。新增事件使用新的稳定 `eventId`，配置 `version`、`kind`、`title`、`trigger`、`steps`、`completionFlag`、`repeat` 与 `autoplayOnFirstVisit`；共享契约限制三种预定义机制与白名单步骤，不执行任意脚本。规则函数通过参数注入定义与时间，不读取文件、HTTP 或数据库。

GET 返回未发现状态但不创建实例；首次 `start` 在账号与事件的唯一键下创建实例，并将完整定义快照存入 `data.definition`。后续读取优先使用快照，发布新版标题、对白或步骤不会重排进行中的剧情。旧存档首次读取时补上定义，保留原状态、步骤、测量与 GPA；旧单段对白使用存档已有 `data.dialogue` 原文。无快照的旧实验仍沿用固定六阶段机制。历史配置不在旧存档中，无法恢复旧档未曾保存的历史说明文字。

所有写请求使用调用方 UUID `operationId`，重复编号回读原结果。完成后永久只读，复习在客户端独立进行；不会覆盖首次成绩或重复发奖。

对白可配置多段 `dialogue`，`start` 从第 1 段开始，`next` 推进一段，仅最后一段允许 `complete`。中途关闭下次继续，最后一段关闭写入探索日志；已完成对白从第一段本地回看。Godot 从服务端快照读取逐字文本、标题与步骤，不再硬编码默认对白。

音频事件包含一个 `audio` 步骤，其 `audioKey: schoolSong` 解析到 `content.audio.schoolSong`。支持 Godot `res://` 音频资源与资源清单中的 audio ID（WAV、OGG、MP3）。首次发现且有音源时只自动尝试一次，之后主动重听。播放确认成功或明确选择暂不播放才调用 `complete`；缺音源、无输出、下载失败、无法解码均明确提示且保持未完成。暂停、音量与退出淡出独立于进度；新播放器会先停止旧播放器。每段异步流程绑定面板代次、事件 ID 与 API 会话，晚返回不会启动旧歌或修改替换后的事件。

实验事件由 `scene(pendulum)`、四个 `experiment` 和一个 `complete` 构成，文字来自配置，物理机制与审核题固定：

- `start`：开始引导；带 `length` 时实际设置 0.4、0.6、0.8 米中的一组并启动或继续。换组前先暂停。
- `pause`：携带动画当前 `modelTime`，保存进度并停止模型时钟。
- `record`：携带当前 `length` 与完整十周期 `modelTime`。服务端用注入 clock 校验可用的四倍模型时间，按同一理想公式保存总时间、周期与计算重力加速度。
- `answer`：携带 0 起始 `question` 与 `answer`，返回固定题的正确与否及解析，允许重答。
- `complete`：仅在三组测量与三题全对后写入固定 3.3；唯一键防止重复成绩，无星石、经验或流水奖励。新增同类事件 ID 使用同一机制。

恢复字段为 `data.records`、`answers`、`feedback`、`length`、`modelTime`、`running`；`startedAt` 只限制客户端上报时间。动画和数据始终使用同一模型时间。

验证：`pnpm exec vitest run server/test/event-rules.test.ts server/test/event-service.test.ts server/test/event-config.test.ts`；Godot 4.7 使用 `--headless --path godot --script events/event_smoke.gd`。Godot smoke 使用内存 API、明确的输出适配器及 `events/fixtures/test_tone.tres` 测试资源，覆盖自动尝试、主动重访、播放成功、缺资源/设备/下载/解码失败、暂停保存、复习、重试与异步面板/会话隔离。测试音调不作为正式校歌；headless 不证明实际设备可听。正式校歌、地图/NPC 美术及 Windows 设备验收仍需真实素材与设备。
