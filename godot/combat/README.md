# 战斗、角色与招募模块

战斗服务位于 `server/src/modules/battle/`，招募服务位于 `server/src/modules/gacha/`。两个模块的路由均导出 `createHandlers(ctx)`。唯一公开数据契约为 `shared/src/index.ts`；模块没有修改共享表或依赖。

## 规则与配置

角色基础值、技能冷却及 `damage` / `shield` / `heal` 效果组合来自 `content/game.json`。例如配置 `effects: [{"type":"damage","multiplier":1.8},{"type":"heal","amount":12}]` 即可组合伤害和最低生命比例存活队友治疗，无角色专用判断。等级与星数的最终属性由共享 `db/rewards.ts` 计算。

开始战斗冻结三人最终属性与技能配置，保存在 `battles.state_json`；额外的技能快照与护盾施法者索引仅服务内部使用。一次 `battleAction` 处理当前一名角色行动；三人行动完自动结算恶龙。`auto` 同样只处理一次角色行动，客户端循环调用。每次服务操作先保存确定结果，随后客户端消费事件。动画、快进、跳过、重载不参与数值计算。

伤害四舍五入且至少为1；防御对下一次恶龙攻击减半后向上取整，先减伤再消耗护盾。护盾取较大值，按施法者下次行动开始过期。治疗不复活且不超过上限。技能施放后接下来两次自身行动不可用。标准恶龙第3、6、9轮全体吐息，第2、5、8轮显示预警；全体攻击不推进普通攻击的轮转指针。

标准战首胜以服务器北京时间日期发放50星石和快照中每名角色20经验，教学战无资源。发奖、经验、战斗状态和操作记录处于同一事务。招募单抽100，十连1000；基础金/紫/蓝为2%/18%/80%，品质内等概率，第10抽保留2%金，其余紫，第50抽金优先，十连逐抽执行。扣费、角色、重复碎片、保底、流水与历史全部同一事务，余额不足在随机抽取前拒绝。

## 客户端与资源

`BattlePanel.new(host).open()` 和 `GachaPanel.new(host).open()` 使用统一 host API。战斗包含手动、自动、4倍快进与跳过当前动作；招募完成服务结算后播放5秒原创流星演出，跳过只加速表现。所有品质同时显示中文文字和颜色。

`pixel_actor.gd` 提供原创临时程序像素角色八动作和恶龙六动作。伤害数字、受击动作与短音效在动作48%处的命中帧触发；普通攻击默认0.75秒，技能默认1.2秒。减少动态效果关闭全屏闪光并降低吐息亮度。原生命令行运行测试不会证明真实设备音效听感。

`host.assets` 存在时按 `spriteId`、`posterId` 和清单中的恶龙资源加载，帧速和锚点来自清单。替换不改变战斗规则。缺失资源回退程序图；临时资源明确标识，不计入正式美术验收。海报占位是排版卡片，正式非像素二次元插画仍由项目方提供。

开放成员、重复碎片数、常驻池稳定编号和日常奖励开关由内容配置维护；新结果记录实际碎片增量，旧记录仍按原规则显示。移出开放池不改变持有记录或原结果。

待确认请求的UUID和原请求写入按服务地址与账号隔离的 `user://` 文件，不含登录凭据。恢复时先查 `operation`，只有服务器确认不存在才重发同一UUID。查询与补发之间再次校验会话，关闭或重开面板后的晚响应不会覆盖新面板。旧版无服务归属文件保留待核对。战斗另保存可恢复的 battleId；招募结果可从最近100次操作历史回看。

## 本地复现

从仓库根目录运行：

```sh
pnpm exec vitest run server/test/battle-rules.test.ts server/test/battle-service.test.ts server/test/gacha-rules.test.ts server/test/gacha-service.test.ts server/test/gacha-http.test.ts
node server/test/battle-baseline.ts
node server/test/battle-godot-server.ts
```

保持最后一个仅本地、内存数据库的测试进程运行，在另一终端运行 Godot 4.7：

```sh
xvfb-run -a .local/toolchain/Godot_v4.7-stable_linux.x86_64 --path godot --script res://combat/runtime_smoke.gd
```

该夹具只监听 `127.0.0.1:18787`，只使用固定测试账号与随机序列，不用于生产。运行测试覆盖实际 HTTP 登录、蓝色队伍9轮获胜、五秒十连、三种品质、历史、面板重开，截图与逐轮日志写到 `.local/validation/`。该结果不替代 Windows 纯净机、正式素材和设备专项验收。
