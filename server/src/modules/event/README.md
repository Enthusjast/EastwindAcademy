# 校园事件模块

事件 ID 固定为 `tunnel`、`youth`、`pendulum`。GET 返回未发现状态但不创建实例；首次 `start` 在账号与事件的唯一键下创建实例。所有写请求使用调用方的 UUID `operationId`，重复编号回读原结果；已经完成的事件永久只读，复习在客户端独立进行，不覆盖首次成绩。

`pendulum` 使用以下动作：

- `start`：开始引导；带 `length` 时实际设置 0.4、0.6、0.8 米中的一组并启动或继续。换组前先暂停。
- `pause`：携带动画当前的 `modelTime`，保存进度并停止模型时钟。
- `record`：携带当前 `length` 和完整十周期的 `modelTime`。服务端用注入的 clock 校验可用的四倍模型时间，并按同一理想公式保存总时间、周期与计算重力加速度。
- `answer`：携带 0 起始 `question` 与 `answer`，返回正确与否及固定解析，答错后可以重答。
- `complete`：仅在三组测量和三题全对后写入 `experiments` 中的固定 3.3；无星石、经验或流水奖励。

`data.records`、`data.answers`、`data.feedback`、`data.length`、`data.modelTime`、`data.running` 为客户端恢复字段。`startedAt` 只用于限制客户端上报的时间，动画与数据始终使用模型时间。重登时先显示校园，再从第一教学楼恢复暂停进度。

隧道只有播放成功或玩家明确选择暂不播放才调用 `complete`。缺歌显示“校歌音源待配置”，不以其他音频代替。少年班对白关闭时调用 `complete`，原文与标点保留在 `YOUTH_DIALOGUE`。

验证：`pnpm exec vitest run server/test/event-rules.test.ts server/test/event-service.test.ts`。Godot 4.7 可运行 `--headless --path godot --script world/campus_smoke.gd` 与 `--headless --path godot --script events/event_smoke.gd`；后者为明确标注的内存 API 面板冒烟，真实 HTTP 与迁移由 Vitest 集成测试覆盖。正式地图、NPC、美术、校歌音源及 Windows 设备专项验收仍需实际资料与设备，临时程序绘图不计作正式美术。
