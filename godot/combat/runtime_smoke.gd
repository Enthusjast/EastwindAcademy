extends SceneTree
## Run against: node server/test/battle-godot-server.ts
## xvfb-run -a Godot --path godot --script res://combat/runtime_smoke.gd
const Api = preload("res://scripts/api.gd")
const BattlePanel = preload("res://combat/battle_panel.gd")
const GachaPanel = preload("res://recruitment/gacha_panel.gd")
const PixelActor = preload("res://characters/pixel_actor.gd")
const AssetCache = preload("res://scripts/asset_cache.gd")

class SmokeHost extends Control:
	var api: Node
	var assets: Node
	var save_data: Dictionary = {}
	var content: Dictionary = {}
	var reduced_motion = false
	var overlay: ScrollContainer
	func open_panel(title: String, _background_mode: String = "campus") -> VBoxContainer:
		close_panel()
		overlay = ScrollContainer.new()
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(overlay)
		var body = VBoxContainer.new()
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		overlay.add_child(body)
		label(title, body)
		return body
	func close_panel() -> void:
		if is_instance_valid(overlay): overlay.queue_free()
	func label(text: String, parent: Node) -> Label:
		var item = Label.new()
		item.text = text
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		parent.add_child(item)
		return item
	func button(text: String, parent: Node, callback: Callable) -> Button:
		var item = Button.new()
		item.text = text
		item.pressed.connect(callback)
		parent.add_child(item)
		return item
	func notify(text: String) -> void: print("SMOKE_NOTICE: " + text)
	func refresh_save() -> void:
		var response: Dictionary = await api.call_api("save")
		assert(response.ok, str(response.error))
		save_data = response.data

var host: SmokeHost

func _initialize() -> void: _run.call_deferred()

func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition

func _capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://../.local/validation"))
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.local/validation/" + name + ".png"))

func _run() -> void:
	get_root().size = Vector2i(1280, 900)
	host = SmokeHost.new()
	get_root().add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var theme = Theme.new()
	theme.default_font = load("res://assets/font.ttc")
	theme.default_font_size = 18
	host.theme = theme
	host.content = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	host.api = Api.new()
	host.add_child(host.api)
	host.api.base_url = "http://127.0.0.1:18787"
	var login: Dictionary = await host.api.call_api("login", {"username": "runtime_smoke", "password": "RuntimeSmokeOnly_42"})
	if not _check(login.ok, "Local smoke fixture login failed: " + str(login.get("error", ""))): return
	host.api.token = login.data.accessToken
	host.api.user_id = login.data.userId
	host.assets = AssetCache.new(host.api)
	host.add_child(host.assets)
	await host.assets.refresh()
	await host.refresh_save()
	var battle = BattlePanel.new(host)
	await battle.open()
	await battle._start("standard")
	if not _check(battle.state.get("status", "") == "active", "Battle start did not reach active state"): return
	for action in ["idle", "walk", "attack", "skill", "hit", "guard", "down", "victory"]:
		battle.stage._animate(str(battle.state.actors[0].characterId), action, .08)
		await process_frame
	for action in ["idle", "charge", "claw", "breath", "hit", "down"]:
		battle.stage._animate("dragon", action, .08)
		await process_frame
	battle.stage.load_state(battle.state)
	await _capture("battle-start")
	var action_count = 0
	while battle.state.status == "active" and action_count < 35:
		battle.fast = true
		battle.stage.animation_speed = 1000.0
		await battle._act("auto")
		action_count += 1
		if battle.state.round == 3: await _capture("battle-charge")
	if not _check(battle.state.status == "won" and int(battle.state.round) == 9, "Default blue team failed 9-round baseline"): return
	if not _check(host.save_data.balance == 2050, "Standard victory balance mismatch"): return
	await _capture("battle-victory")
	# Reopening while the previous panel is freed must not invalidate the new panel.
	await battle.open()
	await process_frame
	if not _check(battle.active, "Reopened battle panel became inactive"): return
	var gacha = GachaPanel.new(host)
	await gacha.open()
	await process_frame
	if not _check(gacha.active, "Recruitment panel did not stay active"): return
	var begin = Time.get_ticks_msec()
	await gacha._draw(10)
	if not _check(Time.get_ticks_msec() - begin >= 4800, "Unskipped recruitment did not last five seconds"): return
	if not _check(host.save_data.balance == 1050, "Ten-draw settlement mismatch"): return
	await _capture("gacha-ten-results")
	await gacha._history()
	await _capture("gacha-history")
	var history: Dictionary = await host.api.call_api("gachaHistory")
	if not _check(history.ok and history.data.history[0].results.size() == 10, "Ten-draw history missing results"): return
	var qualities: Array = history.data.history[0].results.map(func(r): return r.quality)
	if not _check("blue" in qualities and "purple" in qualities and "gold" in qualities, "Smoke fixture did not exercise all three qualities"): return
	await gacha.open()
	_skip_gacha.call_deferred(gacha)
	begin = Time.get_ticks_msec()
	await gacha._draw(1)
	if not _check(Time.get_ticks_msec() - begin < 2200, "Skip did not accelerate presentation"): return
	if not _check(host.save_data.balance == 950, "Skipping changed recruitment cost"): return
	await gacha.open()
	_close_gacha.call_deferred(gacha)
	gacha._draw(1)
	await create_timer(.7).timeout
	await gacha.open()
	await process_frame
	if not _check(not gacha.busy and gacha.active, "Closing an animation locked future recruitment"): return
	if not _check(host.save_data.balance == 850, "Closing animation changed settled recruitment cost"): return
	battle.state = {}
	await battle.open()
	await battle._start("tutorial")
	_close_battle.call_deferred()
	battle._act("attack")
	await create_timer(.7).timeout
	await battle.open()
	await process_frame
	if not _check(battle.active and not battle.busy and int(battle.state.turn) == 1, "Closing attack changed combat progress or locked actions"): return
	# Changed server content must also change UI labels and the balance gate.
	host.content.rules.gacha.merge({"price": 7, "probabilities": {"gold": .4, "purple": .1, "blue": .5}, "purplePity": 2, "goldPity": 3}, true)
	host.save_data.balance = 14
	await gacha.open()
	if not _check("7星石" in gacha.draw_buttons[0].text and not gacha.draw_buttons[0].disabled and gacha.draw_buttons[1].disabled, "Recruitment UI ignored configured price in labels or balance gate"): return
	if not _check("金色40.00%" in _all_labels(gacha.box), "Recruitment probability label ignored content"): return
	host.content.rules.rewards.dragonStones = 17
	host.content.rules.rewards.dragonXp = 9
	host.content.rules.dragons.standard.hp = 70
	battle.state = {}
	await battle.open()
	if not _check("17星石" in _all_labels(battle.box) and "9经验" in _all_labels(battle.box), "Battle reward label ignored content"): return
	if not _check(host.api.pending.is_empty(), "Successful operations left pending request IDs"): return
	print("COMBAT_GACHA_RUNTIME_OK: 8 character actions, 6 dragon actions, 9-round win, five-second ten-draw, three qualities, history, skip, close/reopen, configurable UI")
	host.close_panel()
	await process_frame
	await process_frame
	quit(0)

func _all_labels(node: Node) -> String:
	var text = ""
	if node is Label: text = node.text
	for child in node.get_children(): text += _all_labels(child)
	return text

func _skip_gacha(panel: RefCounted) -> void:
	while not is_instance_valid(panel.stage) or not panel.stage.running: await process_frame
	panel.stage.skipped = true

func _close_gacha(panel: RefCounted) -> void:
	while not is_instance_valid(panel.stage) or not panel.stage.running: await process_frame
	await create_timer(.08).timeout
	host.close_panel()

func _close_battle() -> void:
	await create_timer(.08).timeout
	host.close_panel()
