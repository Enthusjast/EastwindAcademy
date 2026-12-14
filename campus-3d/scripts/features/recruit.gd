extends Control
signal closed
var elapsed := 0.0
var animation_time := 0.0
var drawing := false
var results: Array = []
var current_result := 0
var best_rarity := "blue"
var currency_label: Label
var pity_label: Label
var reveal_label: Label
var result_label: Label
var poster: TextureRect
var one_button: Button
var ten_button: Button
var skip_button: Button
var next_button: Button
var exit_button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "肥西路 · 星轨招募"
	title.add_theme_font_size_override("font_size", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	exit_button = _button("返回校园", func(): closed.emit())
	header.add_child(exit_button)
	currency_label = Label.new()
	column.add_child(currency_label)
	pity_label = Label.new()
	pity_label.add_theme_font_size_override("font_size", 15)
	column.add_child(pity_label)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 30)
	column.add_child(body)
	poster = TextureRect.new()
	poster.custom_minimum_size = Vector2(220, 260)
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(poster)
	var texts := VBoxContainer.new()
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(texts)
	reveal_label = Label.new()
	reveal_label.text = "让星光回应你的愿望"
	reveal_label.add_theme_font_size_override("font_size", 28)
	reveal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texts.add_child(reveal_label)
	result_label = Label.new()
	result_label.text = "课堂积累星砂，在校园遇见新伙伴。\n角色二次元海报等待手绘上传。\n当前为本地原型，不含付费抽卡。"
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texts.add_child(result_label)
	var odds := Label.new()
	odds.text = "金色 2% · 紫色 18% · 蓝色 80%　|　10 次必得紫色或以上，50 次必得金色。\n十连按顺序结算；金色重置双保底。重复角色转为 1 碎片。结果先保存，再播放动画。"
	odds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	odds.add_theme_font_size_override("font_size", 14)
	column.add_child(odds)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	one_button = _button("招募一次 · 100 星砂", func(): _pull(1))
	ten_button = _button("招募十次 · 1000 星砂", func(): _pull(10))
	skip_button = _button("跳过动画", _skip)
	next_button = _button("下一位", _next)
	for button in [one_button, ten_button, skip_button, next_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(button)
	_refresh()

func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 48
	button.pressed.connect(callback)
	return button

func _refresh() -> void:
	currency_label.text = "持有星砂　%d" % int(Game.state.get("stars", 0))
	pity_label.text = "距金色保底最多 %d 次　·　距紫色或以上保底最多 %d 次" % [50 - int(Game.state.get("pity_gold", 0)), 10 - int(Game.state.get("pity_purple", 0))]
	one_button.disabled = drawing or int(Game.state.get("stars", 0)) < 100
	ten_button.disabled = drawing or int(Game.state.get("stars", 0)) < 1000
	skip_button.visible = drawing
	next_button.visible = not drawing and results.size() > 1 and current_result < results.size() - 1

func _pull(count: int) -> void:
	if drawing:
		return
	# 每次点击生成唯一操作编号；网络重试沿用同一编号，服务端/本地都只结算一次。
	var op_id := "%d-%d" % [int(Time.get_unix_time_from_system() * 1000.0), randi()]
	results = Game.recruit(count, op_id)
	if results.is_empty():
		Game.notice("星砂不足，请先完成课程或每日试炼。")
		_refresh()
		return
	current_result = 0
	best_rarity = "blue"
	for result in results:
		if str(result.get("rarity", "blue")) == "gold":
			best_rarity = "gold"
		elif str(result.get("rarity", "blue")) == "purple" and best_rarity != "gold":
			best_rarity = "purple"
	drawing = true
	animation_time = 0.0
	poster.texture = null
	reveal_label.text = "星光正在划过肥西路…"
	reveal_label.modulate = Color.WHITE
	result_label.text = "本次结果已保存，跳过或退出都不会重复扣款。"
	_refresh()
	if bool(Game.state.get("settings", {}).get("reduce_motion", false)):
		_skip()

func _process(delta: float) -> void:
	elapsed += delta
	if drawing:
		animation_time += delta
		if animation_time >= 3.2:
			_skip()
	queue_redraw()

func _skip() -> void:
	if results.is_empty():
		return
	drawing = false
	_show_result()
	_refresh()

func _next() -> void:
	if not drawing and current_result + 1 < results.size():
		current_result += 1
		_show_result()
		_refresh()

func _show_result() -> void:
	var result: Dictionary = results[current_result]
	var id := str(result.get("id", ""))
	var character: Dictionary = Game.character(id)
	var rarity := str(result.get("rarity", "blue"))
	var rarity_text := {"blue": "蓝色 · 同行者", "purple": "紫色 · 闪耀伙伴", "gold": "金色 · 星辉伙伴"}
	reveal_label.text = "%s\n%s" % [rarity_text.get(rarity, "蓝色"), character.get("name", id)]
	reveal_label.modulate = Game.rarity_color(rarity)
	var asset: Dictionary = Game.state.get("assets", {}).get(id, {})
	var path := str(asset.get("poster", ""))
	if path.is_empty():
		path = AssetDB.poster_path(str(character.get("id", "")))
	if path.is_empty():
		path = str(character.get("poster", ""))
	poster.texture = null
	if not path.is_empty() and FileAccess.file_exists(path):
		var loaded_image := Image.load_from_file(path)
		if loaded_image != null and not loaded_image.is_empty():
			poster.texture = ImageTexture.create_from_image(loaded_image)
	var extra := "重复角色 · 已转化为 1 碎片" if bool(result.get("duplicate", false)) else "新伙伴已加入角色库"
	var all_names: Array[String] = []
	for item in results:
		all_names.append(str(Game.character(str(item.get("id", ""))).get("name", item.get("id", ""))))
	result_label.text = "%d / %d　%s\n%s\n\n本次招募：%s" % [current_result + 1, results.size(), extra, "二次元角色海报待上传（非最终美术）" if poster.texture == null else "已加载外部手绘海报", "、".join(all_names)]

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101d2a"))
	for index in range(90):
		var position := Vector2(fmod(float(index * 181 + 23), maxf(size.x, 1)), fmod(float(index * 97 + 41), maxf(size.y, 1)))
		var alpha := 0.15 + absf(sin(elapsed * 0.5 + index)) * 0.3
		draw_circle(position, 1.0 if index % 4 else 2.0, Color(0.7, 0.85, 1.0, alpha))
	var base_y := size.y * 0.71
	for index in range(12):
		var height := float(25 + (index * 37) % 60)
		draw_rect(Rect2(index * size.x / 12.0, base_y - height, size.x / 12.0 - 4, height + 45), Color("172c3b"))
	if drawing:
		var progress := clampf(animation_time / 2.6, 0.0, 1.0)
		var from := Vector2(size.x * 0.88, 90)
		var to := Vector2(size.x * 0.27, size.y * 0.55)
		var head := from.lerp(to, progress)
		var direction := (to - from).normalized()
		var color := Color("b6dfff") if animation_time < 1.5 else Game.rarity_color(best_rarity)
		for index in range(22):
			var tail := head - direction * index * 8
			draw_circle(tail, maxf(1, 8 - index * 0.28), Color(color, (1.0 - index / 22.0) * 0.75))
		draw_circle(head, 7, Color.WHITE)
		if animation_time > 2.5:
			draw_arc(head, (animation_time - 2.5) * 260, 0, TAU, 64, Color(color, maxf(0, 1 - (animation_time - 2.5))), 3)
	elif poster != null and poster.texture == null:
		var center := Vector2(size.x * 0.25, size.y * 0.43)
		var color := Color("657f91") if results.is_empty() else Game.rarity_color(str(results[current_result].get("rarity", "blue")))
		draw_arc(center, 100, 0, TAU, 80, Color(color, 0.25), 2)
		draw_arc(center, 116, -0.4 + elapsed * 0.1, 1.7 + elapsed * 0.1, 40, Color(color, 0.5), 2)
		draw_colored_polygon(PackedVector2Array([center + Vector2(0, -65), center + Vector2(20, -20), center + Vector2(65, 0), center + Vector2(20, 20), center + Vector2(0, 65), center + Vector2(-20, 20), center + Vector2(-65, 0), center + Vector2(-20, -20)]), Color(color, 0.15))
		draw_string(get_theme_default_font(), center + Vector2(-60, 140), "海报待上传", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("a7b9c7"))
