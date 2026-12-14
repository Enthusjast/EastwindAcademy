extends Node

signal changed
signal notification(text: String)

var config: Dictionary = {}
var state: Dictionary = {}
var profile_path = ""
var rng = RandomNumberGenerator.new()

func _ready() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/game.json"))
	if parsed is Dictionary:
		config = parsed
	# 校园布局数据统一来自 data/game.json（world / buildings / roads / terrain）
	rng.randomize()

func load_remote_state(remote: Dictionary) -> void:
	# 服务端存档为正式依据：整体覆盖本地，仅保留本地 settings 中的显示偏好
	var keep_settings = state.get("settings", {})
	state = remote.duplicate(true)
	if not state.has("settings"):
		state["settings"] = keep_settings
	# 兼容旧字段
	if not state.has("position"):
		state["position"] = [1024, 976]
	if not state.has("pity_gold"):
		state["pity_gold"] = 0
	if not state.has("pity_purple"):
		state["pity_purple"] = 0
	if not state.has("history"):
		state["history"] = []
	if not state.has("notes"):
		state["notes"] = []
	if not state.has("assets"):
		state["assets"] = {}
	profile_path = "user://profiles/remote_" + str(state.get("name", "player")).sha256_text().substr(0, 16) + ".json"
	save()
	notice("已从服务器载入存档")

func _spawn_array() -> Array:
	var sp = config.get("spawn")
	if sp is Array and sp.size() >= 2:
		return [float(sp[0]) * 32.0 + 16.0, float(sp[1]) * 32.0 + 32.0]
	var w = config.get("world", [64, 48])
	return [int(w[0]) * 16.0, int(w[1]) * 16.0]

func login(profile: String) -> bool:
	profile = profile.strip_edges()
	if profile.is_empty() or profile.length() > 24:
		notice("请输入 1–24 字的本地档案名。")
		return false
	var key = profile.sha256_text().substr(0, 24)
	DirAccess.make_dir_recursive_absolute("user://profiles")
	profile_path = "user://profiles/" + key + ".json"
	state = {"version":1,"name":profile,"stars":0,"team":["lin","chen","xu"],"roster":{},"pity_gold":0,"pity_purple":0,"history":[],"daily":{},"events":{},"experiment":{"step":0,"records":[],"answers":[],"completed":false},"position":_spawn_array(),"notes":[],"onboarding":false,"guided":false,"settings":{"reduce_motion":false},"assets":{}}
	for id in state.team:
		state.roster[id] = {"level":1,"xp":0,"star":0,"shards":0}
	if FileAccess.file_exists(profile_path):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(profile_path))
		if not saved is Dictionary or not saved.get("roster") is Dictionary:
			notice("存档读取失败，原文件已保留。请换一个档案名或恢复 .bak 备份。")
			return false
		state.merge(saved, true)
	save()
	return true

func save() -> void:
	if profile_path.is_empty():
		return
	var file = FileAccess.open(profile_path + ".tmp", FileAccess.WRITE)
	if file == null:
		notice("存档写入失败：" + error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(state, "\t"))
	file.close()
	if FileAccess.file_exists(profile_path):
		DirAccess.copy_absolute(profile_path, profile_path + ".bak")
	var err = DirAccess.rename_absolute(profile_path + ".tmp", profile_path)
	if err != OK:
		notice("存档替换失败：" + error_string(err))
	changed.emit()

func notice(text: String) -> void:
	notification.emit(text)

func course(id: String) -> Dictionary:
	for c in config.get("courses", []):
		if c.id == id:
			return c
	return {}

func character(id: String) -> Dictionary:
	for c in config.get("characters", []):
		if c.id == id:
			return c
	return {}

func stats(id: String) -> Dictionary:
	var c = character(id)
	var r = state.roster.get(id, {"level":1,"star":0})
	var level = int(r.level) - 1
	var bonus = 1.0 + float(r.star) * 0.05
	return {"hp":roundi((float(c.get("hp",120)) + level*8)*bonus), "atk":roundi((float(c.get("atk",24))+level*2)*bonus), "def":int(c.get("def",10))+level}

func add_xp(amount: int) -> void:
	for id in state.team:
		var r = state.roster[id]
		r.xp += amount
		while int(r.level) < 10 and int(r.xp) >= 40 + 20*(int(r.level)-1):
			r.xp -= 40 + 20*(int(r.level)-1)
			r.level += 1
		if int(r.level) >= 10:
			r.xp = 0

func _day() -> String:
	# Local prototype only. Production must use authenticated server time.
	return Time.get_datetime_string_from_unix_time(int(Time.get_unix_time_from_system()) + 28800).substr(0,10)

func complete_quiz(course_id: String, score: int) -> Dictionary:
	var allowed = false
	for c in config.courses:
		if c.id == course_id:
			allowed = true
	if not allowed or score not in [0,20,40,60,80,100]:
		return {"stars":0,"message":"课程或成绩无效。"}
	var key = _day() + ":" + course_id
	var old = state.daily.get(key, {"score":0,"rewarded":false})
	old.score = maxi(int(old.score), score)
	var earned = 0
	if score >= 60 and not old.rewarded:
		old.rewarded = true
		earned = int(config.economy.course_stars)
		add_xp(int(config.economy.course_xp))
		if state.guided and not state.onboarding:
			earned += int(config.economy.onboarding_stars)
			state.onboarding = true
	state.stars += earned
	state.daily[key] = old
	save()
	return {"stars":earned,"score":score,"gpa":{60:2.0,80:3.3,100:4.0}.get(score,0.0),"message":"本地学习成绩已保存"}

func finish_battle(won: bool, tutorial: bool) -> Dictionary:
	var earned: int = 0
	var key: String = _day() + ":dragon"
	var first: bool = won and not tutorial and not state.daily.has(key)
	if first:
		state.daily[key] = {"rewarded": true}
		earned = int(config.economy.dragon_stars)
		state.stars += earned
		add_xp(int(config.economy.dragon_xp))
	save()
	if first:
		notice("首胜奖励：星石 +%d，出战角色经验 +%d" % [earned, int(config.economy.dragon_xp)])
	return {"stars": earned, "won": won, "first": first}

func recruit(count: int, op_id: String = "") -> Array:
	# 同一操作编号只结算一次：重试/连点返回上次结果，不重复扣费或入库。
	if not op_id.is_empty():
		var ops: Dictionary = state.get("recruit_ops", {})
		if ops.has(op_id):
			return ops[op_id].duplicate(true)
	if count not in [1,10] or int(state.stars) < count*int(config.gacha.cost):
		notice("星石不足。完成纪要引导与一次答题，可领新手 1000 星石。")
		return []
	var results: Array = []
	for i in range(count):
		state.pity_gold += 1
		state.pity_purple += 1
		var rarity = "blue"
		var roll = rng.randf()
		if int(state.pity_gold) >= int(config.gacha.gold_pity) or roll < float(config.gacha.gold_rate):
			rarity = "gold"
		elif int(state.pity_purple) >= int(config.gacha.purple_pity) or roll < float(config.gacha.gold_rate) + float(config.gacha.purple_rate):
			rarity = "purple"
		if rarity == "gold":
			state.pity_gold = 0
		if rarity != "blue":
			state.pity_purple = 0
		var pool: Array = []
		for c in config.characters:
			if c.rarity == rarity:
				pool.append(c)
		var picked = pool[rng.randi_range(0,pool.size()-1)]
		var dup = state.roster.has(picked.id)
		if dup:
			state.roster[picked.id].shards += 1
		else:
			state.roster[picked.id] = {"level":1,"xp":0,"star":0,"shards":0}
		results.append({"id":picked.id,"rarity":rarity,"duplicate":dup})
	state.stars -= count*int(config.gacha.cost)
	state.history.push_front({"time":Time.get_datetime_string_from_system(),"results":results.duplicate(true)})
	if state.history.size() > 200:
		state.history.resize(200)
	if not op_id.is_empty():
		var ops: Dictionary = state.get("recruit_ops", {})
		ops[op_id] = results.duplicate(true)
		while ops.size() > 32:
			ops.erase(ops.keys()[0])
		state["recruit_ops"] = ops
	save()
	return results

func rarity_color(rarity: String) -> Color:
	return {"blue":Color("73b8f3"),"purple":Color("bd91ed"),"gold":Color("f4ce76")}.get(rarity, Color.WHITE)
