extends RefCounted
const MeteorStage = preload("res://recruitment/meteor_stage.gd")
const PosterCard = preload("res://characters/poster_card.gd")
const PendingOperation = preload("res://characters/pending_operation.gd")
const QUALITY_NAMES = {"blue": "蓝色", "purple": "紫色", "gold": "金色"}
var host: Variant
var requests: RefCounted
var box: VBoxContainer
var active = false
var busy = false
var generation = 0
var draw_buttons: Array[Button] = []
var stage: Control
var owner_scope: String

func _init(owner_host: Variant) -> void:
	host = owner_host
	owner_scope = host.api.storage_scope()
	requests = PendingOperation.new(host, "gacha")

func open() -> void:
	if not _same_owner(): return
	generation += 1
	var opening = generation
	active = true
	if requests.pending.is_empty(): busy = false
	box = host.open_panel("肥西路 · 常驻伙伴招募")
	box.tree_exiting.connect(func():
		if generation == opening:
			active = false
			busy = false)
	host.label("免费游戏星石招募 · 无现金充值 · 每名同品质伙伴等概率", box)
	var config: Dictionary = host.content.rules.gacha
	var probabilities: Dictionary = config.probabilities
	var price = int(config.price)
	host.label("基础概率：金色%.2f%% / 紫色%.2f%% / 蓝色%.2f%%。此处是基础概率，保底会改变长期统计分布；未将基础概率表述为综合概率。" % [float(probabilities.gold) * 100, float(probabilities.purple) * 100, float(probabilities.blue) * 100], box)
	host.label("最多%d抽出现紫色或金色；第%d抽保留%.2f%%金色，其余%.2f%%紫色。最多%d抽必出金色，优先于紫色保底。无软保底；十连逐抽结算。" % [config.purplePity, config.purplePity, float(probabilities.gold) * 100, (1 - float(probabilities.gold)) * 100, config.goldPity], box)
	if not requests.pending.is_empty():
		host.label("有一次招募等待服务器确认。结果确认前不可再次扣费。", box)
		host.button("查询 / 重试原招募", box, _recover)
		host.button("查看招募历史", box, _history)
		return
	var balance = int(host.save_data.get("balance", 0))
	var pity: Dictionary = host.save_data.get("pity", {"purple": 0, "gold": 0})
	host.label("星石 %d    ·    距紫色或以上最多%d抽    ·    距金色最多%d抽" % [balance, maxi(1, int(config.purplePity) - int(pity.purple)), maxi(1, int(config.goldPity) - int(pity.gold))], box)
	var row = HBoxContainer.new()
	box.add_child(row)
	draw_buttons.clear()
	draw_buttons.append(host.button("招募一次 · %d星石" % price, row, func(): await _draw(1)))
	draw_buttons.append(host.button("招募十次 · %d星石" % (price * 10), row, func(): await _draw(10)))
	for i in range(draw_buttons.size()): draw_buttons[i].disabled = busy or balance < price * (1 if i == 0 else 10)
	if balance < price:
		var rewards: Dictionary = host.content.rules.rewards
		if int(rewards.courseDailyLimit) == 0 and int(rewards.dragonDailyLimit) == 0:
			host.label("星石不足。当前课程与恶龙每日奖励均已关闭。", box)
		else:
			host.label("星石不足。可通过当前开放的每日学习与挑战奖励获得星石。", box)
	host.button("概率、保底与近期招募历史", row, _history)
	host.label("当前常驻卡池：重复伙伴转为该角色%d枚碎片；3碎片升1星，最多3星，满星后继续保留碎片。" % int(config.duplicateFragments), box)
	var grid = GridContainer.new()
	grid.columns = 3
	box.add_child(grid)
	for character in host.content.get("characters", []):
		if not str(character.characterId) in config.characterIds: continue
		var card_box = VBoxContainer.new()
		card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card_box)
		var card = PosterCard.new()
		card.character_name = str(character.name)
		card.quality = str(character.quality)
		card_box.add_child(card)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_load_poster(card, str(character.characterId))
		host.label(_skill_text(str(character.skillId)), card_box)

func _skill_text(skill_id: String) -> String:
	for skill in host.content.get("skills", []):
		if str(skill.skillId) != skill_id: continue
		var descriptions: Array[String] = []
		for effect in skill.effects:
			match str(effect.type):
				"damage": descriptions.append("%s倍伤害" % str(effect.multiplier))
				"shield": descriptions.append("存活队友护盾%d" % int(effect.amount))
				"heal": descriptions.append("最低生命比例队友恢复%d" % int(effect.amount))
		return " / ".join(descriptions) + "；冷却%d次自身行动" % int(skill.cooldown)
	return "技能配置待同步"

func _draw(count: int) -> void:
	if busy or not active or not _same_owner(): return
	if int(host.save_data.get("balance", 0)) < count * int(host.content.rules.gacha.price):
		host.notify("星石不足，本次未招募。")
		return
	busy = true
	var requesting_generation = generation
	var requesting_session: String = host.api.session_key()
	var requesting_panel: VBoxContainer = box
	for button_item in draw_buttons: if is_instance_valid(button_item): button_item.disabled = true
	var response: Dictionary = await requests.perform("gacha", {"count": count})
	if requesting_session != host.api.session_key() or not _same_owner():
		busy = false
		return
	if response.ok:
		await host.refresh_save()
		if _panel_current(requesting_generation, requesting_session, requesting_panel): await _reveal(response.data)
	else:
		if _panel_current(requesting_generation, requesting_session, requesting_panel): host.notify(str(response.error))
		busy = false
		if _panel_current(requesting_generation, requesting_session, requesting_panel): await open()
	busy = false

func _recover() -> void:
	if busy or not active or not _same_owner(): return
	busy = true
	var requesting_generation = generation
	var requesting_session: String = host.api.session_key()
	var requesting_panel: VBoxContainer = box
	var response: Dictionary = await requests.recover()
	if requesting_session != host.api.session_key() or not _same_owner():
		busy = false
		return
	if response.ok:
		await host.refresh_save()
		if _panel_current(requesting_generation, requesting_session, requesting_panel):
			if not response.get("empty", false): _show_results(response.data)
			else: await open()
	elif _panel_current(requesting_generation, requesting_session, requesting_panel): host.notify(str(response.error))
	busy = false

func _result_panel(title: String) -> void:
	generation += 1
	var opening = generation
	active = true
	box = host.open_panel(title)
	box.tree_exiting.connect(func():
		if generation == opening:
			active = false
			busy = false)

func _reveal(result: Dictionary) -> void:
	if not _same_owner(): return
	_result_panel("肥西路 · 星轨相遇")
	var revealing_generation = generation
	var revealing_session: String = host.api.session_key()
	var revealing_panel: VBoxContainer = box
	host.label("服务器已完成扣费和入库。五秒演出可跳过；关闭后可在历史中查询全部结果。", box)
	stage = MeteorStage.new()
	var revealing_stage: Control = stage
	stage.reduced_motion = host.reduced_motion
	box.add_child(stage)
	host.button("跳过演出 · 立即查看结果", box, func():
		if is_instance_valid(stage): stage.skipped = true)
	stage.play(result.results)
	while _panel_current(revealing_generation, revealing_session, revealing_panel) and is_instance_valid(revealing_stage) and revealing_stage.running:
		await host.get_tree().process_frame
	if _panel_current(revealing_generation, revealing_session, revealing_panel): _show_results(result)

func _show_results(result: Dictionary) -> void:
	if not _same_owner(): return
	_result_panel("伙伴招募结果")
	host.label("%s · 本次%d抽 · 本次结算后余额%d · 紫色计数%d / 金色计数%d" % [_pool_label(result), result.results.size(), result.balance, result.pity.purple, result.pity.gold], box)
	var grid = GridContainer.new()
	grid.columns = 5 if result.results.size() > 3 else 3
	box.add_child(grid)
	for outcome in result.results:
		var result_box = VBoxContainer.new()
		result_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(result_box)
		var card = PosterCard.new()
		card.character_name = str(outcome.name)
		card.quality = str(outcome.quality)
		result_box.add_child(card)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_load_poster(card, str(outcome.characterId))
		host.label("第%d抽 · %s\n%s" % [outcome.index, QUALITY_NAMES.get(str(outcome.quality), ""), _fragment_label(outcome)], result_box)
	host.label("临时展示卡与临时海报均明确标注；正式二次元插画可通过资源清单替换。", box)
	host.button("返回常驻招募", box, open)
	host.button("查看招募历史", box, _history)

func _load_poster(card: Control, character_id: String) -> void:
	var loading_generation = generation
	var loading_session: String = host.api.session_key()
	var cache: Variant = host.get("assets")
	if cache == null: return
	for definition in host.content.get("characters", []):
		if str(definition.characterId) != character_id: continue
		var texture: Texture2D = await cache.get_texture(str(definition.posterId))
		if texture == null or not is_instance_valid(card) or loading_session != host.api.session_key() or generation != loading_generation or not _panel_current(loading_generation, loading_session, box): return
		card.poster_texture = texture
		var asset: Dictionary = cache.definition(str(definition.posterId))
		card.temporary = bool(asset.get("temporary", true))
		card.queue_redraw()
		return

func _history() -> void:
	if not _same_owner(): return
	_result_panel("肥西路 · 近期招募历史")
	var requesting_generation = generation
	var requesting_session: String = host.api.session_key()
	var requesting_panel: VBoxContainer = box
	host.label("显示最近100次招募操作；十连按第1至10抽顺序记录。保底跨退出和登录保留。", box)
	var response: Dictionary = await host.api.call_api("gachaHistory")
	if not _panel_current(requesting_generation, requesting_session, requesting_panel): return
	if not response.ok:
		host.label(str(response.error), box)
		host.button("重新读取", box, _history)
		return
	if response.data.history.is_empty(): host.label("暂无招募记录。", box)
	for record in response.data.history:
		host.label("%s · 操作 %s · %d抽 · 结算后余额%d" % [_pool_label(record), record.operationId, record.results.size(), record.balance], box)
		for outcome in record.results:
			host.label("  第%d抽  %s  %s  %s" % [outcome.index, QUALITY_NAMES.get(str(outcome.quality), ""), outcome.name, _fragment_label(outcome)], box)
	host.button("返回常驻招募", box, open)

func _pool_label(result: Dictionary) -> String:
	return "常驻卡池" if str(result.get("poolId", "permanent")) == "permanent" else "卡池 %s" % str(result.poolId)

func _fragment_label(outcome: Dictionary) -> String:
	if not bool(outcome.get("duplicate", false)): return "新伙伴已入库"
	# Old committed results predate fragmentGain and always granted exactly one.
	var gain = int(outcome.get("fragmentGain", 1))
	return "重复 · 碎片+%d（共%d）" % [gain, int(outcome.fragments)]

func _same_owner() -> bool:
	return is_instance_valid(host) and not host.is_queued_for_deletion() and is_instance_valid(host.api) and host.api.storage_scope() == owner_scope

func _panel_current(expected_generation: int, session: String, panel: Variant) -> bool:
	if not _same_owner() or not active or generation != expected_generation or session != host.api.session_key() or not is_instance_valid(panel) or panel != box or not panel.is_inside_tree(): return false
	var ancestor: Node = panel
	while is_instance_valid(ancestor):
		if ancestor.is_queued_for_deletion(): return false
		ancestor = ancestor.get_parent()
	return true
