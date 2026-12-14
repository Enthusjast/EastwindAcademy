extends Control
## 答题战斗（按原计划）：答对→魔法击中恶龙；答错→恶龙攻击角色。
## 三属性：体力（超时扣）/ 血量（答错扣）/ 智力（高低影响难度与奖励）。

signal closed

const HERO_SHEET := "res://assets/battle/hero.png"
const DRAGON_SHEET := "res://assets/battle/dragon.png"
const HERO_FRAME := Vector2i(64, 64)
const DRAGON_FRAME := Vector2i(192, 192)

const HERO_ANIM := {
	"idle": [4, 6, true], "cast": [6, 10, false], "hit": [3, 10, false],
	"down": [4, 4, false], "victory": [6, 8, true],
}
const DRAGON_ANIM := {"idle": [4, 4, true], "hit": [2, 8, false], "down": [5, 6, false]}

var tutorial := false
var cfg: Dictionary = {}

# 三属性
var stamina := 100.0
var stamina_max := 100.0
var hp := 100
var hp_max := 100
var intel := 10
var intel_max := 30
var intel_min := 1

# 恶龙
var dragon_hp := 100
var dragon_max := 100
var dragon_name := "恶龙"

# 答题
var questions: Array = []
var q_index := 0
var current: Dictionary = {}
var answered := false
var correct_count := 0
var wrong_count := 0
var combo := 0
var best_combo := 0
var time_left := 60.0
var overtime := 0.0
var started := false
var ended := false

# 节点
var hero_node: AnimatedSprite2D
var dragon_node: AnimatedSprite2D
var stamina_bar: ProgressBar
var hp_bar: ProgressBar
var intel_bar: ProgressBar
var dragon_bar: ProgressBar
var stamina_label: Label
var hp_label: Label
var intel_label: Label
var dragon_label: Label
var timer_label: Label
var question_label: Label
var option_buttons: Array = []
var status_label: Label
var feedback_label: Label
var combo_label: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	cfg = Game.config.get("combat", {})
	_load_stats()
	_load_questions()
	_build_ui()
	_next_question(true)

func _load_stats() -> void:
	stamina_max = float(cfg.get("stamina_max", 100))
	hp_max = int(cfg.get("hp_max", 100))
	intel_max = int(cfg.get("intel_max", 30))
	intel_min = int(cfg.get("intel_min", 1))
	stamina = stamina_max
	hp = hp_max
	# 智力：以存档智力为起点（越高题越简单）
	intel = clampi(int(Game.state.get("intel", cfg.get("intel_start", 10))), intel_min, intel_max)
	var spec: Dictionary = cfg.get("tutorial" if tutorial else "standard", {})
	dragon_max = int(spec.get("hp", 100))
	dragon_hp = dragon_max
	dragon_name = str(spec.get("name", "恶龙"))

func _load_questions() -> void:
	var pool: Array = []
	# 1) 课程题库
	var quiz_cfg: Dictionary = Game.config.get("battle_quiz", {})
	var course_ids: Array = quiz_cfg.get("course_ids", ["physics", "math", "coding"])
	for cid in course_ids:
		var course: Dictionary = Game.course(str(cid))
		if course.is_empty():
			continue
		for q in course.get("questions", []):
			pool.append(q.duplicate(true))
	# 2) 纪要题（若存在）
	if bool(quiz_cfg.get("use_memo_questions", true)):
		for m in Game.state.get("memo_questions", []):
			pool.append(m.duplicate(true))
	# 3) 兜底：没有题库时用内置常识题
	if pool.is_empty():
		pool = [
			{"question": "小角度单摆周期取决于？", "options": ["摆长与重力加速度", "摆球颜色", "温度", "绳色"], "answer": 0, "explanation": "T=2π√(L/g)"},
			{"question": "x² 的导数是？", "options": ["x", "2x", "x³", "2"], "answer": 1, "explanation": "幂函数求导"},
			{"question": "栈的顺序是？", "options": ["先进先出", "后进先出", "随机", "排序"], "answer": 1, "explanation": "LIFO"},
		]
	# 打乱
	pool.shuffle()
	questions = pool

func _build_ui() -> void:
	var bg := TextureRect.new()
	bg.texture = load("res://assets/battle/arena_bg.png")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(bg)

	# ---- 顶部三属性 ----
	var top := HBoxContainer.new()
	top.position = Vector2(24, 16)
	top.size = Vector2(size.x - 48, 70)
	top.add_theme_constant_override("separation", 16)
	add_child(top)

	var stamina_box := _stat_box("体力", Color("43e97b"), true)
	stamina_bar = stamina_box[0]
	stamina_label = stamina_box[1]
	top.add_child(stamina_box[2])

	var hp_box := _stat_box("血量", Color("ff5d5d"), true)
	hp_bar = hp_box[0]
	hp_label = hp_box[1]
	top.add_child(hp_box[2])

	var intel_box := _stat_box("智力", Color("7c9cf5"), false)
	intel_bar = intel_box[0]
	intel_label = intel_box[1]
	top.add_child(intel_box[2])

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)

	var back := Button.new()
	back.text = "撤退"
	back.custom_minimum_size = Vector2(84, 34)
	back.pressed.connect(func() -> void: closed.emit())
	top.add_child(back)

	# ---- 战斗舞台 ----
	var stage := Control.new()
	stage.position = Vector2(0, 96)
	stage.size = Vector2(size.x, 250)
	add_child(stage)

	hero_node = _make_anim(load(HERO_SHEET), HERO_FRAME, HERO_ANIM)
	hero_node.position = Vector2(200, 240)
	hero_node.scale = Vector2(2.0, 2.0)
	stage.add_child(hero_node)
	hero_node.play("idle")

	dragon_node = _make_anim(load(DRAGON_SHEET), DRAGON_FRAME, DRAGON_ANIM)
	dragon_node.position = Vector2(900, 240)
	dragon_node.scale = Vector2(0.8, 0.8)
	stage.add_child(dragon_node)
	dragon_node.play("idle")

	# 恶龙血条
	dragon_label = Label.new()
	dragon_label.text = dragon_name
	dragon_label.position = Vector2(830, 24)
	dragon_label.add_theme_font_size_override("font_size", 16)
	add_child(dragon_label)

	dragon_bar = ProgressBar.new()
	dragon_bar.position = Vector2(830, 48)
	dragon_bar.size = Vector2(300, 16)
	dragon_bar.max_value = dragon_max
	dragon_bar.value = dragon_hp
	dragon_bar.show_percentage = false
	add_child(dragon_bar)

	# ---- 计时 ----
	timer_label = Label.new()
	timer_label.position = Vector2(size.x * 0.5 - 60, 210)
	timer_label.size = Vector2(120, 40)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 28)
	add_child(timer_label)

	# ---- 答题面板 ----
	var panel := PanelContainer.new()
	panel.position = Vector2(60, 360)
	panel.size = Vector2(size.x - 120, 400)
	panel.add_theme_stylebox_override("panel", AppUI.box(Color("16283a"), 12))
	add_child(panel)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	combo_label = Label.new()
	combo_label.add_theme_font_size_override("font_size", 15)
	combo_label.add_theme_color_override("font_color", Color("ffd166"))
	col.add_child(combo_label)

	question_label = Label.new()
	question_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	question_label.add_theme_font_size_override("font_size", 19)
	question_label.custom_minimum_size.y = 70
	col.add_child(question_label)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	col.add_child(grid)

	for i in range(4):
		var b := Button.new()
		b.custom_minimum_size = Vector2((size.x - 200) / 2.0, 54)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(func() -> void: _answer(i))
		grid.add_child(b)
		option_buttons.append(b)

	feedback_label = Label.new()
	feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback_label.add_theme_font_size_override("font_size", 15)
	feedback_label.custom_minimum_size.y = 46
	col.add_child(feedback_label)

	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color("9fb5c9"))
	col.add_child(status_label)

	_refresh_bars()

func _stat_box(title: String, color: Color, show_value: bool) -> Array:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(190, 0)
	box.add_theme_constant_override("separation", 2)

	var head := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = title
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", color)
	head.add_child(name_label)

	var value_label := Label.new()
	value_label.add_theme_font_size_override("font_size", 14)
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(value_label)
	box.add_child(head)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(190, 14)
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill)
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color("1b2c3d")
	bg_style.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg_style)
	box.add_child(bar)

	return [bar, value_label, box]

func _make_anim(sheet: Texture2D, frame_size: Vector2i, anim_def: Dictionary) -> AnimatedSprite2D:
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	var row := 0
	for name in anim_def.keys():
		var c: Array = anim_def[name]
		sf.add_animation(name)
		sf.set_animation_speed(name, float(c[1]))
		sf.set_animation_loop(name, bool(c[2]))
		for i in range(int(c[0])):
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(i * frame_size.x, row * frame_size.y, frame_size.x, frame_size.y)
			sf.add_frame(name, atlas)
		row += 1
	var anim := AnimatedSprite2D.new()
	anim.sprite_frames = sf
	anim.animation = "idle"
	anim.offset = Vector2(0, -frame_size.y * 0.5)
	return anim

# ---------------- 题目 ----------------
func _difficulty_tier() -> String:
	# 智力越高题目越简单
	if intel >= 20:
		return "easy"
	elif intel >= 10:
		return "medium"
	return "hard"

func _next_question(first: bool = false) -> void:
	if ended:
		return
	if q_index >= questions.size():
		# 题库用完则重新洗牌
		questions.shuffle()
		q_index = 0
	current = questions[q_index]
	q_index += 1
	answered = false
	time_left = float(cfg.get("time_per_question", 60))
	overtime = 0.0
	started = true

	var tier: String = _difficulty_tier()
	var tag: String = {"easy": "简单", "medium": "中等", "hard": "困难"}[tier]
	question_label.text = "[%s] %s" % [tag, str(current.get("question", ""))]

	var opts: Array = current.get("options", [])
	for i in range(4):
		var b: Button = option_buttons[i]
		if i < opts.size():
			b.visible = true
			b.text = "%s. %s" % [["A", "B", "C", "D"][i], str(opts[i])]
			b.disabled = false
			b.modulate = Color.WHITE
		else:
			b.visible = false
	feedback_label.text = ""
	status_label.text = "智力 %d：题目难度 %s。答对伤龙，答错受伤。" % [intel, tag]
	combo_label.text = ("连对 ×%d（伤害 +%d%%）" % [combo, int(combo * 5)]) if combo > 0 else ""
	_refresh_bars()

func _answer(index: int) -> void:
	if answered or ended:
		return
	answered = true
	for b in option_buttons:
		b.disabled = true

	var correct: int = int(current.get("answer", 0))
	var right: bool = index == correct
	option_buttons[correct].modulate = Color(0.5, 1.4, 0.7)

	if right:
		option_buttons[index].modulate = Color(0.5, 1.5, 0.7)
		correct_count += 1
		combo = mini(combo + 1, int(cfg.get("combo_cap", 5)))
		best_combo = maxi(best_combo, combo)
		intel = mini(intel + int(cfg.get("intel_right_gain", 1)), intel_max)
		var dmg: int = int(int(cfg.get("dragon_damage_on_right", 25)) * (1.0 + combo * float(cfg.get("combo_bonus", 0.05))))
		dmg = int(round(dmg))
		dragon_hp = maxi(0, dragon_hp - dmg)
		hero_node.play("cast")
		dragon_node.play("hit")
		dragon_node.modulate = Color(2.2, 1.3, 1.3)
		_show_damage(dmg, true)
		feedback_label.text = "答对！魔法命中恶龙，造成 %d 伤害。%s" % [dmg, str(current.get("explanation", ""))]
		feedback_label.add_theme_color_override("font_color", Color("75e1b1"))
		status_label.text = "连对 ×%d　智力 +1 → %d" % [combo, intel]
	else:
		option_buttons[index].modulate = Color(1.5, 0.5, 0.5)
		wrong_count += 1
		combo = 0
		intel = maxi(intel - int(cfg.get("intel_wrong_penalty", 2)), intel_min)
		var dmg: int = int(cfg.get("hero_damage_on_wrong", 15))
		hp = maxi(0, hp - dmg)
		hero_node.play("hit")
		hero_node.modulate = Color(1.8, 0.7, 0.7)
		dragon_node.play("idle")
		_show_damage(dmg, false)
		feedback_label.text = "答错！恶龙反击，你受到 %d 伤害。正确答案：%s" % [dmg, str(current.get("options", ["?"])[correct])]
		feedback_label.add_theme_color_override("font_color", Color("ff8a8a"))
		status_label.text = "智力 -2 → %d（题目变难）" % intel

	_refresh_bars()
	await get_tree().create_timer(1.4).timeout
	hero_node.modulate = Color.WHITE
	dragon_node.modulate = Color.WHITE
	if dragon_hp <= 0:
		_finish(true)
	elif hp <= 0:
		_finish(false)
	elif intel <= intel_min and wrong_count >= 5:
		_finish(false)
	else:
		_next_question()

func _show_damage(dmg: int, to_dragon: bool) -> void:
	var lbl := Label.new()
	lbl.text = "-%d" % dmg
	lbl.add_theme_font_size_override("font_size", 40)
	lbl.add_theme_color_override("font_color", Color("ffd166") if to_dragon else Color("ff6b6b"))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 7)
	var base: Vector2 = dragon_node.position if to_dragon else hero_node.position
	lbl.position = base + Vector2(-24, -150)
	add_child(lbl)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 70, 0.8)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.8)
	tw.chain().tween_callback(lbl.queue_free)

func _refresh_bars() -> void:
	if stamina_bar:
		stamina_bar.max_value = stamina_max
		stamina_bar.value = stamina
		stamina_label.text = "%d / %d" % [int(stamina), int(stamina_max)]
	if hp_bar:
		hp_bar.max_value = hp_max
		hp_bar.value = hp
		hp_label.text = "%d / %d" % [hp, hp_max]
	if intel_bar:
		intel_bar.max_value = intel_max
		intel_bar.value = intel
		intel_label.text = "%d" % intel
	if dragon_bar:
		dragon_bar.max_value = dragon_max
		dragon_bar.value = dragon_hp
	if dragon_label:
		dragon_label.text = "%s　HP %d / %d" % [dragon_name, dragon_hp, dragon_max]

# ---------------- 计时 ----------------
func _process(delta: float) -> void:
	if not started or answered or ended:
		return
	time_left -= delta
	if time_left > 0:
		timer_label.text = "%d" % int(ceil(time_left))
		timer_label.add_theme_color_override("font_color", Color("ffd166") if time_left <= 10 else Color("dbe8f0"))
	else:
		# 超时：体力按分钟流失
		overtime += delta
		var drain_every := 60.0
		var drained: int = int(overtime / drain_every)
		if drained > 0:
			overtime -= drained * drain_every
			stamina = maxf(0.0, stamina - drained * float(cfg.get("stamina_drain_per_minute", 1)))
			_refresh_bars()
			if stamina <= 0:
				_finish(false)
				return
		timer_label.text = "超时"
		timer_label.add_theme_color_override("font_color", Color("ff5d5d"))
		if not answered and stamina < stamina_max:
			status_label.text = "已超时：体力正在流失（体力 %d）" % int(stamina)

# ---------------- 结算 ----------------
func _finish(won: bool) -> void:
	if ended:
		return
	ended = true
	started = false
	for b in option_buttons:
		b.disabled = true
	if won:
		dragon_node.play("down")
		dragon_node.modulate = Color(1, 1, 1, 0.8)
		hero_node.play("victory")
	else:
		hero_node.play("down")
		timer_label.text = ""

	# 奖励：智力越高奖励越多
	var stars: int = 0
	var base_reward: int = int(cfg.get("reward_stars_win", 50))
	if won:
		stars = int(round(base_reward * (1.0 + intel / 20.0)))
	# 同步智力到存档
	Game.state["intel"] = intel
	var result: Dictionary = Game.finish_battle(won, tutorial)
	Game.state["stars"] = int(Game.state.get("stars", 0)) + maxi(0, stars - int(result.get("stars", 0)))
	Game.save()

	await get_tree().create_timer(0.8).timeout
	_show_result(won, stars)

func _show_result(won: bool, stars: int) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	card.add_theme_stylebox_override("panel", AppUI.box(Color("172b3a"), 12))
	center.add_child(card)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 26)
	card.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	col.add_child(AppUI.label("讨伐成功！" if won else "讨伐失败", 30, AppUI.GOLD if won else Color("e08a8a")))
	col.add_child(AppUI.paragraph(
		"答对 %d 题　答错 %d 题　最高连对 ×%d\n智力结算 %d\n获得星石 %d（智力加成 %d%%）" % [
			correct_count, wrong_count, best_combo, intel, stars, int(intel / 20.0 * 100)
		], 15, AppUI.INK))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var again := AppUI.button("再来一局")
	again.pressed.connect(func() -> void:
		dim.queue_free()
		center.queue_free()
		_restart()
	)
	row.add_child(again)
	var back := AppUI.button("返回校园")
	back.pressed.connect(func() -> void:
		dim.queue_free()
		center.queue_free()
		closed.emit()
	)
	row.add_child(back)

func _restart() -> void:
	ended = false
	started = false
	correct_count = 0
	wrong_count = 0
	combo = 0
	best_combo = 0
	answered = false
	q_index = 0
	questions.shuffle()
	_load_stats()
	_refresh_bars()
	if hero_node:
		hero_node.play("idle")
		hero_node.modulate = Color.WHITE
	if dragon_node:
		dragon_node.play("idle")
		dragon_node.modulate = Color.WHITE
	_next_question(true)
