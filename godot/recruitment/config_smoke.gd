extends SceneTree
## Isolated UI/configuration and delayed-response regression checks; no HTTP server required.
const GachaPanel = preload("res://recruitment/gacha_panel.gd")
const BattlePanel = preload("res://combat/battle_panel.gd")
const PosterCard = preload("res://characters/poster_card.gd")

class Gate extends RefCounted:
	signal completed(response: Dictionary)

class FakeApi extends Node:
	var base_url = "http://127.0.0.1:18787"
	var user_id = ""
	var token = "token-a"
	var delayed: Array[String] = []
	var waiting: Array[Dictionary] = []
	func storage_scope() -> String:
		return (base_url.strip_edges().trim_suffix("/") + "\n" + user_id).sha256_text()
	func session_key() -> String:
		return (base_url + "\n" + user_id + "\n" + token).sha256_text()
	func new_operation_id() -> String:
		return "b8ba70c4-500b-4167-88d9-1046d3eef030"
	func call_api(operation: String, _body: Dictionary = {}, _params: Dictionary = {}) -> Dictionary:
		if operation in delayed:
			var gate = Gate.new()
			waiting.append({"operation": operation, "gate": gate})
			return await gate.completed
		if operation == "gachaHistory": return {"ok": true, "data": {"history": []}}
		return {"ok": false, "status": 404, "error": "test missing record"}

class Recovery extends RefCounted:
	signal completed(response: Dictionary)
	var pending = {"body": {"operationId": "b8ba70c4-500b-4167-88d9-1046d3eef030"}}
	func recover() -> Dictionary: return await completed

class Host extends Control:
	var api: Node
	var assets: Node = null
	var save_data: Dictionary = {}
	var content: Dictionary = {}
	var reduced_motion = true
	var overlay: Control
	var notices: Array[String] = []
	var refresh_count = 0
	func open_panel(title: String, _background_mode: String = "campus") -> VBoxContainer:
		close_panel()
		overlay = Control.new()
		add_child(overlay)
		var body = VBoxContainer.new()
		overlay.add_child(body)
		label(title, body)
		return body
	func close_panel() -> void:
		if is_instance_valid(overlay): overlay.queue_free()
	func label(text: String, parent: Node) -> Label:
		var value = Label.new()
		value.text = text
		parent.add_child(value)
		return value
	func button(text: String, parent: Node, callback: Callable) -> Button:
		var value = Button.new()
		value.text = text
		value.pressed.connect(callback)
		parent.add_child(value)
		return value
	func refresh_save() -> void: refresh_count += 1
	func notify(text: String) -> void: notices.append(text)

var host: Host
var api: FakeApi
var files: Array[String] = []

func _initialize() -> void: _run.call_deferred()

func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition

func _labels(node: Node) -> String:
	var value = node.text if node is Label else ""
	for child in node.get_children(): value += "\n" + _labels(child)
	return value

func _posters(node: Node) -> Array[String]:
	var names: Array[String] = []
	if node.get_script() == PosterCard: names.append(str(node.character_name))
	for child in node.get_children(): names.append_array(_posters(child))
	return names

func _take(operation: String) -> Gate:
	for i in range(api.waiting.size()):
		if api.waiting[i].operation == operation:
			var entry: Dictionary = api.waiting.pop_at(i)
			return entry.gate
	return null

func _wait_request() -> void:
	for i in range(20):
		if not api.waiting.is_empty(): return
		await process_frame
	_check(false, "Delayed test request was not issued")

func _frames() -> void:
	await process_frame
	await process_frame

func _run() -> void:
	host = Host.new()
	get_root().add_child(host)
	api = FakeApi.new()
	host.api = api
	host.add_child(api)
	api.user_id = "config-smoke-%d" % Time.get_ticks_usec()
	host.save_data = {"userId": api.user_id, "balance": 10000, "pity": {"purple": 0, "gold": 0}}
	host.content = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	var gacha = GachaPanel.new(host)
	var config: Dictionary = host.content.rules.gacha
	config.characterIds.erase("observer")
	config.duplicateFragments = 7
	host.content.skills[0].effects[0].multiplier = 2.125
	await gacha.open()
	if not _check(_posters(gacha.box).size() == 5 and not "星图观测员" in _posters(gacha.box), "Disabled character remained in pool preview"): return
	if not _check("7枚碎片" in _labels(gacha.box) and "2.125倍伤害" in _labels(gacha.box), "Configured fragment gain or exact skill precision was not displayed"): return
	var old_outcome = {"characterId": "observer", "name": "星图观测员", "quality": "purple", "duplicate": true, "fragments": 8, "index": 1}
	var old_result = {"operationId": "b8ba70c4-500b-4167-88d9-1046d3eef030", "balance": 100, "pity": {"purple": 0, "gold": 1}, "results": [old_outcome]}
	if not _check("碎片+1" in gacha._fragment_label(old_outcome), "Legacy record did not keep the old one-fragment rule"): return
	var new_outcome = old_outcome.duplicate(true)
	new_outcome.fragmentGain = 4
	if not _check("碎片+4" in gacha._fragment_label(new_outcome), "Committed gain was replaced by today's configuration"): return
	gacha._show_results(old_result)
	if not _check("星图观测员" in _posters(gacha.box) and "碎片+1" in _labels(gacha.box), "Removed member became unreadable in old results"): return
	# A delayed history read must not append records to a newly opened panel.
	api.delayed = ["gachaHistory"]
	gacha._history()
	await _wait_request()
	var gate = _take("gachaHistory")
	await gacha.open()
	var fresh_box = gacha.box
	gate.completed.emit({"ok": true, "data": {"history": [old_result]}})
	await _frames()
	if not _check(gacha.box == fresh_box and not old_result.operationId in _labels(gacha.box), "Old history response modified a reopened panel"): return
	# Changing session identity also invalidates an in-flight history request.
	gacha._history()
	await _wait_request()
	gate = _take("gachaHistory")
	api.token = "token-b"
	await gacha.open()
	fresh_box = gacha.box
	gate.completed.emit({"ok": true, "data": {"history": [old_result]}})
	await _frames()
	if not _check(gacha.box == fresh_box and not old_result.operationId in _labels(gacha.box), "Old-session history response modified the new session"): return
	# Recovery uses the same generation barrier as an ordinary request.
	var recovery = Recovery.new()
	gacha.requests = recovery
	await gacha.open()
	gacha._recover()
	await process_frame
	await gacha.open()
	fresh_box = gacha.box
	recovery.completed.emit({"ok": true, "data": old_result})
	await _frames()
	if not _check(gacha.box == fresh_box and "等待服务器确认" in _labels(gacha.box), "Old recovery result replaced a new panel"): return
	# close_panel queues the ancestor, before tree_exiting can clear active.
	gacha._recover()
	await process_frame
	var closed_overlay = host.overlay
	var closing_generation = gacha.generation
	host.close_panel()
	recovery.completed.emit({"ok": true, "data": old_result})
	if not _check(host.overlay == closed_overlay and gacha.generation == closing_generation, "Late recovery reopened a panel queued for deletion"): return
	await _frames()
	# An unscoped legacy battle file is preserved, never auto-restored.
	var legacy = "user://battle_%s_resume.cfg" % api.user_id.sha256_text()
	var legacy_config = ConfigFile.new()
	legacy_config.set_value("battle", "id", "legacy-unscoped")
	legacy_config.save(legacy)
	files.append(legacy)
	var battle = BattlePanel.new(host)
	files.append(battle.resume_path)
	if not _check(battle.state.is_empty() and FileAccess.file_exists(legacy), "Legacy unscoped battle was restored or deleted"): return
	if not _check(battle.resume_path.contains(api.storage_scope()) and not host.notices.is_empty(), "Battle resume did not use service-account storage scope"): return
	host.content.rules.rewards.dragonDailyLimit = 0
	await battle.open()
	if not _check("每日奖励已关闭" in _labels(battle.box) and "不发星石与角色经验" in _labels(battle.box), "Disabled dragon rewards were not clearly shown"): return
	api.delayed = ["battleGet"]
	battle.state = {"battleId": "delayed-battle"}
	battle.open()
	await _wait_request()
	gate = _take("battleGet")
	battle.state = {}
	await battle.open()
	fresh_box = battle.box
	gate.completed.emit({"ok": true, "data": {"battleId": "STALE-RESPONSE"}})
	await _frames()
	if not _check(battle.box == fresh_box and battle.state.is_empty(), "Old battleGet result was applied after reopen"): return
	# Same account against a second server must have an independent resume file.
	battle.state = {"battleId": "saved-first-server"}
	battle._remember()
	var first_path = battle.resume_path
	api.base_url = "http://127.0.0.1:18788"
	var second_server = BattlePanel.new(host)
	files.append(second_server.resume_path)
	if not _check(second_server.resume_path != first_path and second_server.state.is_empty(), "Battle resume crossed service boundaries"): return
	api.base_url = "http://127.0.0.1:18787"
	var relogged = BattlePanel.new(host)
	files.append(relogged.resume_path)
	if not _check(relogged.state.get("battleId", "") == "saved-first-server", "Same service/account could not resume after token change"): return
	# A delayed recovery from account A must not save into account B's module.
	var battle_recovery = Recovery.new()
	battle.requests = battle_recovery
	await battle.open()
	battle._recover()
	await process_frame
	api.user_id += "-other"
	host.save_data.userId = api.user_id
	var other_account = BattlePanel.new(host)
	files.append(other_account.resume_path)
	await other_account.open()
	var other_box = other_account.box
	battle_recovery.completed.emit({"ok": true, "data": {"battleId": "STALE-ACCOUNT-RESULT"}})
	await _frames()
	if not _check(other_account.box == other_box and other_account.state.is_empty() and battle.state.get("battleId", "") == "saved-first-server", "Recovery from an old account changed new-account state"): return
	host.close_panel()
	await _frames()
	for path in files:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	print("GACHA_BATTLE_CONFIG_OK: enabled pool, exact multipliers, fragment snapshots/legacy, reward disable, service-account resume, stale read/recovery guards")
	quit(0)
