extends RefCounted
const BattleStage = preload("res://combat/battle_stage.gd")
const PendingOperation = preload("res://characters/pending_operation.gd")
var host: Variant
var requests: RefCounted
var state: Dictionary = {}
var box: VBoxContainer
var stage: Control
var status_label: Label
var buttons: Array[Button] = []
var active = false
var busy = false
var automatic = false
var fast = false
var event_cursor = 0
var resume_path: String
var generation = 0

func _init(owner_host: Variant) -> void:
	host = owner_host
	requests = PendingOperation.new(host, "battle")
	resume_path = "user://battle_%s_resume.cfg" % str(host.save_data.get("userId", "guest")).sha256_text()
	var config = ConfigFile.new()
	if config.load(resume_path) == OK: state = {"battleId": str(config.get_value("battle", "id", ""))}

func open() -> void:
	generation += 1
	var opening = generation
	automatic = false
	active = true
	if requests.pending.is_empty(): busy = false
	box = host.open_panel("恶龙挑战 · 三人小队")
	box.tree_exiting.connect(func():
		if generation == opening:
			active = false
			automatic = false
			busy = false)
	var rewards: Dictionary = host.content.rules.rewards
	host.label("教学挑战免费且不发资源；标准恶龙每日首次胜利：%d星石，出战每人%d经验。失败无损失。" % [rewards.dragonStones, rewards.dragonXp], box)
	if not requests.pending.is_empty():
		host.label("发现未确认的战斗操作。请先查询服务器；将复用原操作编号。", box)
		host.button("查询 / 重试原操作", box, _recover)
		return
	if not str(state.get("battleId", "")).is_empty():
		var response: Dictionary = await host.api.call_api("battleGet", {}, {"battleId": state.battleId})
		if not active: return
		if response.ok:
			state = response.data
			event_cursor = state.events.size()
			_build_fight()
			return
		if int(response.get("status", 0)) != 404:
			host.label(str(response.error), box)
			host.button("重新读取战斗", box, open)
			return
		state = {}
	_select_difficulty()

func _select_difficulty() -> void:
	host.label("默认蓝色1级队伍按自动策略可完成标准挑战。第3、6、9轮全体吐息，前一轮会预警。", box)
	var row = HBoxContainer.new()
	box.add_child(row)
	host.button("教学恶龙 · %d生命" % int(host.content.rules.dragons.tutorial.hp), row, func(): await _start("tutorial"))
	host.button("标准恶龙 · %d生命" % int(host.content.rules.dragons.standard.hp), row, func(): await _start("standard"))

func _start(difficulty: String) -> void:
	if busy: return
	busy = true
	var requesting_generation = generation
	var response: Dictionary = await requests.perform("battleStart", {"difficulty": difficulty})
	busy = false
	if response.ok:
		state = response.data
		event_cursor = 0
		_remember()
		if active and generation == requesting_generation:
			await open()
			if is_instance_valid(stage): stage.walk_in()
	elif active and generation == requesting_generation:
		host.notify(str(response.error))
		if not requests.pending.is_empty(): await open()

func _recover() -> void:
	if busy: return
	busy = true
	var response: Dictionary = await requests.recover()
	busy = false
	if response.ok:
		if not response.get("empty", false):
			state = response.data
			_remember()
		await host.refresh_save()
		if active: await open()
	elif active: host.notify(str(response.error))

func _build_fight() -> void:
	stage = BattleStage.new()
	stage.reduced_motion = host.reduced_motion
	stage.animation_speed = 4.0 if fast else 1.0
	box.add_child(stage)
	stage.load_state(state)
	var resource_label: Label = host.label(stage.asset_summary, box)
	_load_assets(stage, resource_label)
	status_label = host.label("", box)
	var row = HBoxContainer.new()
	box.add_child(row)
	buttons.clear()
	for choice in [["普通攻击", "attack"], ["主动技能", "skill"], ["防御", "guard"]]:
		var action = str(choice[1])
		buttons.append(host.button(str(choice[0]), row, func(): await _act(action)))
	var auto_button = CheckButton.new()
	auto_button.text = "自动战斗"
	auto_button.button_pressed = automatic
	row.add_child(auto_button)
	auto_button.toggled.connect(func(on: bool):
		automatic = on
		if on and not busy: await _act("auto"))
	var speed_button = CheckButton.new()
	speed_button.text = "4倍快进"
	speed_button.button_pressed = fast
	row.add_child(speed_button)
	speed_button.toggled.connect(func(on: bool):
		fast = on
		if is_instance_valid(stage): stage.animation_speed = 4.0 if on else 1.0)
	host.button("跳过当前动作", row, func():
		if is_instance_valid(stage): stage.animation_speed = 1000.0)
	_update_controls()
	host.label("技能冷却按伙伴技能配置计算；防御抵挡下一次恶龙攻击的一半伤害。护盾不叠加且至施法者下次行动开始。", box)
	if state.status != "active":
		automatic = false
		if state.status == "won": host.label("每日首胜奖励已发放。" if state.rewarded else "本场无资源奖励（教学战或今日已领取）。", box)
		host.button("重新选择难度", box, func():
			state = {}
			_remember()
			await open())
	else:
		host.button("保存进度并返回校园", box, func():
			automatic = false
			host.close_panel())

func _update_controls() -> void:
	if not active or not is_instance_valid(status_label): return
	if state.status == "active":
		var actor: Dictionary = state.actors[int(state.turn)]
		status_label.text = "第%d轮 · %s行动 · 技能剩余%d次自身行动" % [state.round, actor.name, actor.cooldown]
	else: status_label.text = "挑战成功" if state.status == "won" else "挑战结束，可免费重试"
	for i in range(buttons.size()):
		buttons[i].disabled = busy or state.status != "active" or automatic or (i == 1 and int(state.actors[int(state.turn)].cooldown) > 0)

func _act(action: String) -> void:
	if busy or not active or state.get("status", "") != "active": return
	busy = true
	var requesting_generation = generation
	_update_controls()
	var response: Dictionary = await requests.perform("battleAction", {"action": action}, {"battleId": state.battleId})
	if response.ok:
		var next: Dictionary = response.data
		state = next
		_remember()
		if not active or generation != requesting_generation:
			busy = false
			return
		if active and is_instance_valid(stage):
			var acting_stage: Control = stage
			acting_stage.play_events(next.events.slice(event_cursor), next)
			while active and generation == requesting_generation and is_instance_valid(acting_stage) and acting_stage.playing:
				await host.get_tree().process_frame
			if not active or generation != requesting_generation:
				busy = false
				return
			if is_instance_valid(acting_stage): acting_stage.animation_speed = 4.0 if fast else 1.0
		event_cursor = next.events.size()
		if state.status != "active":
			automatic = false
			await host.refresh_save()
			busy = false
			if active: await open()
			return
	else:
		automatic = false
		if active: host.notify(str(response.error))
		if not requests.pending.is_empty():
			busy = false
			if active: await open()
			return
	busy = false
	_update_controls()
	if automatic and active:
		await host.get_tree().process_frame
		await _act("auto")

func _remember() -> void:
	var config = ConfigFile.new()
	config.set_value("battle", "id", str(state.get("battleId", "")))
	config.save(resume_path)

func _load_assets(target_stage: Control, resource_label: Label) -> void:
	var cache: Variant = host.get("assets")
	if cache == null: return
	var targets: Dictionary = {}
	for actor in state.get("actors", []):
		for definition in host.content.get("characters", []):
			if str(definition.characterId) == str(actor.characterId): targets[str(actor.characterId)] = str(definition.spriteId)
	for asset in cache.manifest.get("assets", []):
		if str(asset.get("type", "")) == "dragon":
			targets["dragon"] = str(asset.assetId)
			break
	var frames_by_actor: Dictionary = {}
	var definitions_by_actor: Dictionary = {}
	for actor_id in targets:
		var frames: SpriteFrames = await cache.sprite_frames(str(targets[actor_id]))
		if not is_instance_valid(target_stage) or not is_instance_valid(resource_label): return
		if frames == null: continue
		frames_by_actor[actor_id] = frames
		definitions_by_actor[actor_id] = cache.definition(str(targets[actor_id]))
	if is_instance_valid(resource_label) and is_instance_valid(target_stage):
		target_stage.apply_assets(frames_by_actor, definitions_by_actor)
		resource_label.text = target_stage.asset_summary
