extends Control

signal closed

class PendulumView extends Control:
	signal measurement_done(seconds: float)
	var length_m := 0.4
	var gravity := 9.8
	var angle_deg := 5.0
	var target_cycles := 10
	var speed := 4.0
	var running := false
	var clock := 0.0
	var period := 1.0
	var preview_time := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		period = TAU * sqrt(length_m / gravity)

	func begin(value: float, acceleration: float) -> void:
		length_m = value
		speed = acceleration
		period = TAU * sqrt(length_m / gravity)
		clock = 0
		running = true
		queue_redraw()

	func _process(delta: float) -> void:
		preview_time += delta
		if running:
			clock = minf(clock + delta * speed, period * target_cycles)
			if clock >= period * target_cycles:
				running = false
				measurement_done.emit(clock)
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		draw_rect(Rect2(Vector2.ZERO, size), Color("122533"))
		for x in range(20, int(size.x), 24):
			draw_line(Vector2(x, 58), Vector2(x, size.y - 50), Color("1d3341"), 1)
		for y in range(58, int(size.y - 30), 24):
			draw_line(Vector2(20, y), Vector2(size.x - 20, y), Color("1d3341"), 1)
		draw_string(font, Vector2(20, 30), "单摆 · 小角度理想模型", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("c8dfdd"))
		var pivot := Vector2(size.x * 0.50, 85)
		var pixel_length := minf(size.y - 190, 315) * length_m / 0.8
		pixel_length = maxf(70, pixel_length)
		var angle := deg_to_rad(angle_deg) * cos(TAU * clock / period)
		var bob := pivot + Vector2(sin(angle), cos(angle)) * pixel_length
		draw_line(pivot, pivot + Vector2(0, minf(size.y - 155, 340)), Color("4c6670"), 1)
		draw_rect(Rect2(pivot.x - 57, pivot.y - 9, 114, 10), Color("819893"))
		draw_rect(Rect2(pivot.x + 49, pivot.y, 9, size.y - pivot.y - 65), Color("506b70"))
		draw_rect(Rect2(pivot.x + 18, size.y - 65, 78, 9), Color("819893"))
		draw_line(pivot, bob, Color("c6d6c4"), 3)
		draw_circle(pivot, 5, Color("f2cc79"))
		draw_circle(bob + Vector2(2, 3), 15, Color("203d45"))
		draw_circle(bob, 13, Color("f2cc79"))
		draw_circle(bob + Vector2(-4, -4), 4, Color("ffe3a7"))
		draw_string(font, Vector2(24, size.y - 76), "L = %.2f m   θ₀ = %.0f°   g = %.1f m/s²" % [length_m, angle_deg, gravity], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("b6cdc4"))
		var cycles := mini(target_cycles, int(floor(clock / period + 0.00001)))
		draw_string(font, Vector2(24, size.y - 45), "完整周期：%d / %d    模拟计时：%.3f s" % [cycles, target_cycles, clock], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("75e1b1"))
		draw_string(font, Vector2(24, size.y - 20), "显示加速 ×%.0f；记录的是模拟时间，不是现实时间。" % speed, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("91aab1"))

var view: PendulumView
var right: VBoxContainer
var status_label: Label
var record_label: Label
var start_button: Button
var length_picker: OptionButton
var acceleration: CheckButton
var question_box: VBoxContainer
var progress_label: Label
var data: Dictionary
var lengths: Array = [0.4, 0.6, 0.8]
var questions: Array = [
	{"q": "1. 摆长 L 增大为原来的 4 倍，理想小角度单摆的周期怎样变化？", "options": ["变为原来的 2 倍", "变为原来的 4 倍", "保持不变"], "answer": 0, "explain": "T = 2π√(L/g)，周期与摆长的平方根成正比。"},
	{"q": "2. 摆长 0.60 m、g = 9.8 m/s² 时，10 个完整周期约需多久？", "options": ["约 1.55 s", "约 15.55 s", "约 60.00 s"], "answer": 1, "explain": "T ≈ 1.555 s，因此 10T ≈ 15.547 s。界面的 ×4 加速不会改变记录的模拟时间。"},
	{"q": "3. 为什么实验测量 10 个完整周期再除以 10？", "options": ["使重力加速度变小", "让摆球质量不再影响周期", "降低人工计时反应误差对单周期结果的相对影响"], "answer": 2, "explain": "在真实实验中，累积多个周期可降低起止计时误差的相对影响。理想小角度公式本就与质量无关。"}
]

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	data = Game.state.get("experiment", {})
	if not data.has("records"):
		data["records"] = []
	if not data.has("answers"):
		data["answers"] = []
	if not data.has("completed"):
		data["completed"] = false
	var settings: Dictionary = Game.config.get("experiment", {})
	lengths = settings.get("lengths", [0.4, 0.6, 0.8])
	var bg := ColorRect.new()
	bg.color = Color("101d2a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := _label("第一教学楼  /  大学物理实验", 25, Color("f2cc79"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var exit_button := _button("保存并返回校园")
	exit_button.pressed.connect(_leave)
	header.add_child(exit_button)
	column.add_child(_label("必经奇遇 · 完成三组测量与三道题，获得本次剧情 GPA 3.3。可随时离开，下次继续。", 14, Color("a2bec2")))
	progress_label = _label("", 15, Color("75e1b1"))
	column.add_child(progress_label)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	view = PendulumView.new()
	view.custom_minimum_size = Vector2(385, 400)
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.size_flags_stretch_ratio = 0.9
	view.gravity = float(settings.get("gravity", 9.8))
	view.angle_deg = float(settings.get("angle", 5.0))
	view.target_cycles = int(settings.get("cycles", 10))
	view.measurement_done.connect(_record_measurement)
	body.add_child(view)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.1
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	scroll.add_child(right)
	right.add_child(_label("实验任务", 21, Color("e3ebe2")))
	right.add_child(_label("改变摆长，观察单摆运动。每组从同一最大偏角开始，累计 10 个完整周期，计算 T = t / 10。这里使用理想仿真数据，不是假装真实测量。", 15))
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 12)
	right.add_child(controls)
	length_picker = OptionButton.new()
	length_picker.custom_minimum_size = Vector2(150, 40)
	for value in lengths:
		length_picker.add_item("摆长 %.2f m" % float(value))
	length_picker.item_selected.connect(_length_changed)
	controls.add_child(length_picker)
	acceleration = CheckButton.new()
	acceleration.text = "×4 演示加速"
	acceleration.button_pressed = true
	acceleration.toggled.connect(func(on: bool) -> void: view.speed = 4.0 if on else 1.0)
	controls.add_child(acceleration)
	start_button = _button("开始测量 10 个周期")
	start_button.pressed.connect(_start_measurement)
	right.add_child(start_button)
	status_label = _label("请选择摆长，然后开始测量。", 14, Color("f2cc79"))
	right.add_child(status_label)
	right.add_child(_label("实验记录", 19, Color("dce9df")))
	record_label = _label("", 15, Color("a5c6c8"))
	right.add_child(record_label)
	question_box = VBoxContainer.new()
	question_box.add_theme_constant_override("separation", 10)
	right.add_child(question_box)
	_refresh()
	_select_unmeasured()

func _label(text_value: String, font_size: int = 15, tint: Color = Color("c1d2d7")) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _button(text_value: String) -> Button:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size.y = 43
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button

func _length_changed(index: int) -> void:
	if not view.running:
		view.length_m = float(lengths[index])
		view.period = TAU * sqrt(view.length_m / view.gravity)
		view.clock = 0

func _has_record(length_value: float) -> bool:
	for entry in data["records"]:
		if is_equal_approx(float(entry.get("length", 0)), length_value):
			return true
	return false

func _select_unmeasured() -> void:
	for i in range(lengths.size()):
		if not _has_record(float(lengths[i])):
			length_picker.select(i)
			_length_changed(i)
			return

func _start_measurement() -> void:
	if view.running:
		return
	var length_value := float(lengths[length_picker.selected])
	if _has_record(length_value):
		status_label.text = "这组摆长已有记录，请选择尚未测量的一组。"
		return
	length_picker.disabled = true
	acceleration.disabled = true
	start_button.disabled = true
	status_label.text = "测量进行中… 共需 %.2f 秒模拟时间。" % (TAU * sqrt(length_value / view.gravity) * view.target_cycles)
	view.begin(length_value, 4.0 if acceleration.button_pressed else 1.0)

func _record_measurement(seconds: float) -> void:
	if not _has_record(view.length_m):
		data["records"].append({"length": view.length_m, "time": seconds, "period": seconds / view.target_cycles, "cycles": view.target_cycles, "model": "ideal_small_angle"})
	length_picker.disabled = false
	acceleration.disabled = false
	start_button.disabled = false
	status_label.text = "已保存：L = %.2f m，t = %.3f s，T = %.3f s。" % [view.length_m, seconds, seconds / view.target_cycles]
	_save()
	_refresh()
	_select_unmeasured()

func _refresh() -> void:
	var count: int = data["records"].size()
	var answers: int = data["answers"].size()
	progress_label.text = "测量 %d / %d    知识检验 %d / 3    %s" % [count, lengths.size(), answers, "已结课 · GPA 3.3" if data.get("completed", false) else "实验进行中"]
	var rows: PackedStringArray = []
	for entry in data["records"]:
		rows.append("L = %.2f m    10T = %.3f s    T = %.3f s" % [float(entry["length"]), float(entry["time"]), float(entry["period"])])
	record_label.text = "还没有记录。请依次完成三个不同摆长的测量。" if rows.is_empty() else "\n".join(rows)
	for node in question_box.get_children():
		node.queue_free()
	if data.get("completed", false):
		start_button.disabled = true
		question_box.add_child(_label("实验结课  /  GPA 3.3", 25, Color("f2cc79")))
		question_box.add_child(_label("你完成了单摆实验。记住：保持小角度、测量多个完整周期，并区分理想模型与真实实验误差。\n成绩仅属于游戏剧情，不代表学校真实成绩；重复进入不会重复结算。", 15))
		var back := _button("返回校园，继续探索")
		back.pressed.connect(_leave)
		question_box.add_child(back)
	elif count >= lengths.size():
		start_button.disabled = true
		_show_question()
	else:
		question_box.add_child(_label("测完三组数据后解锁知识检验。\n理论关系：T = 2π√(L/g)。摆长越长，周期越长。", 15, Color("92abae")))

func _show_question() -> void:
	var index: int = data["answers"].size()
	if index >= questions.size():
		_finish()
		return
	var question: Dictionary = questions[index]
	question_box.add_child(_label("知识检验", 20, Color("75e1b1")))
	question_box.add_child(_label(str(question["q"]), 17, Color("e1e9df")))
	var feedback := _label("选择一个答案；答错可根据解析重试。", 14, Color("a5bac1"))
	for i in range(question["options"].size()):
		var option := _button("%s. %s" % [char(65 + i), str(question["options"][i])])
		option.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		option.alignment = HORIZONTAL_ALIGNMENT_LEFT
		option.pressed.connect(_answer.bind(index, i, feedback))
		question_box.add_child(option)
	question_box.add_child(feedback)

func _answer(index: int, selected: int, feedback: Label) -> void:
	# Late clicks from a queued UI frame cannot append a second answer.
	if index != data["answers"].size() or data.get("completed", false):
		return
	var question: Dictionary = questions[index]
	feedback.text = str(question["explain"])
	if selected != int(question["answer"]):
		feedback.text = "再想一想：" + feedback.text
		feedback.add_theme_color_override("font_color", Color("edba91"))
		return
	data["answers"].append({"question": index, "answer": selected, "correct": true})
	_save()
	if data["answers"].size() == questions.size():
		_finish()
	else:
		Game.notice("回答正确。" + str(question["explain"]))
		_refresh()

func _finish() -> void:
	if data.get("completed", false):
		return
	data["completed"] = true
	data["gpa"] = 3.3
	data["completed_at"] = Time.get_datetime_string_from_system()
	Game.state["events"]["experiment_completed"] = true
	Game.state["events"]["experiment_gpa"] = 3.3
	_save()
	Game.notice("单摆实验完成！本次剧情 GPA：3.3。")
	_refresh()

func _save() -> void:
	data["step"] = data["records"].size() + data["answers"].size()
	Game.state["experiment"] = data
	Game.save()

func _leave() -> void:
	view.running = false
	_save()
	closed.emit()
