extends Control
signal closed
var selected_id := ""
var list_column: VBoxContainer
var details: Label
var team_label: Label
var portrait: TextureRect
var join_button: Button
var star_button: Button
var level_button: Button
var slot_picker: OptionButton

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background := ColorRect.new()
	background.color = Color("101d2a")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "同行者 · 我的队伍"
	title.add_theme_font_size_override("font_size", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(_button("返回校园", func(): closed.emit()))
	team_label = Label.new()
	team_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(team_label)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 240
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	list_column = VBoxContainer.new()
	list_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_column.add_theme_constant_override("separation", 12)
	scroll.add_child(list_column)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(170, 240)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(portrait)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	details = Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(details)
	slot_picker = OptionButton.new()
	for index in range(3):
		slot_picker.add_item("替换队伍第 %d 位" % (index + 1))
	slot_picker.custom_minimum_size.y = 45
	right.add_child(slot_picker)
	join_button = _button("编入队伍", _join)
	level_button = _button("使用已有经验升级", _level_up)
	star_button = _button("升星 · 消耗 3 碎片", _star_up)
	right.add_child(join_button)
	right.add_child(level_button)
	right.add_child(star_button)
	var hint := Label.new()
	hint.text = "学习与每日试炼为出战队员提供经验；重复招募获得碎片。满级 10，满星 3。\n手绘精灵与二次元海报可在「素材管理」中分别导入，角色 ID 与养成进度保持不变。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 14)
	column.add_child(hint)
	var owned: Dictionary = Game.state.get("roster", {})
	if not owned.is_empty():
		selected_id = str(owned.keys()[0])
	_refresh()

func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 48
	button.pressed.connect(callback)
	return button

func _refresh() -> void:
	for child in list_column.get_children():
		child.queue_free()
	var names: Array[String] = []
	for id in Game.state.get("team", []):
		names.append(str(Game.character(str(id)).get("name", id)))
	team_label.text = "出战队伍　" + "  /  ".join(names)
	for id in Game.state.get("roster", {}).keys():
		var character: Dictionary = Game.character(str(id))
		var record: Dictionary = Game.state.roster[id]
		var character_id := str(id)
		var button := _button("%s　Lv.%d\n%s" % [character.get("name", id), int(record.get("level", 1)), "已出战" if Game.state.team.has(id) else "待命"], func(): selected_id = character_id; _show_character())
		button.custom_minimum_size.y = 76
		button.add_theme_color_override("font_color", Game.rarity_color(str(character.get("rarity", "blue"))))
		list_column.add_child(button)
	_show_character()

func _show_character() -> void:
	if selected_id.is_empty() or not Game.state.roster.has(selected_id):
		details.text = "暂无角色。"
		join_button.disabled = true
		level_button.disabled = true
		star_button.disabled = true
		return
	var character: Dictionary = Game.character(selected_id)
	var record: Dictionary = Game.state.roster[selected_id]
	var stat: Dictionary = Game.stats(selected_id)
	var level := int(record.get("level", 1))
	var cost := 40 + 20 * (level - 1)
	var skills := {"strike": "强力一击：蓝色 1.6 倍、紫色 1.8 倍攻击，冷却两个自身回合。", "shield": "星光护盾：全队各获 18 点护盾，不叠加，至施法者下次行动，冷却两个自身回合。", "heal_strike": "星辉斩：1.8 倍攻击，并为血量比例最低的存活队友恢复至多 12 HP，冷却两个自身回合。"}
	details.text = "%s　%s\n\n等级 %d / 10　　星级 %d / 3\n生命 %d　攻击 %d　防御 %d\n经验 %d / %d　碎片 %d\n\n%s\n\n%s" % [character.get("name", selected_id), character.get("role", "校园伙伴"), level, int(record.get("star", 0)), int(stat.get("hp", 0)), int(stat.get("atk", 0)), int(stat.get("def", 0)), int(record.get("xp", 0)), cost, int(record.get("shards", 0)), skills.get(str(character.get("skill", "strike")), "普通攻击"), "已在出战队伍中" if Game.state.team.has(selected_id) else "可选择一个队伍位置替换"]
	join_button.disabled = Game.state.team.has(selected_id)
	level_button.disabled = level >= 10 or int(record.get("xp", 0)) < cost
	star_button.disabled = int(record.get("star", 0)) >= 3 or int(record.get("shards", 0)) < 3
	var asset: Dictionary = Game.state.get("assets", {}).get(selected_id, {})
	var path := str(asset.get("poster", ""))
	if path.is_empty():
		path = AssetDB.poster_path(str(character.get("id", "")))
	if path.is_empty():
		path = str(character.get("poster", ""))
	portrait.texture = null
	if not path.is_empty() and FileAccess.file_exists(path):
		var loaded_image := Image.load_from_file(path)
		if loaded_image != null and not loaded_image.is_empty():
			portrait.texture = ImageTexture.create_from_image(loaded_image)
	if portrait.texture == null:
		details.text += "\n\n二次元角色海报待上传（非最终美术）"

func _join() -> void:
	if selected_id.is_empty() or Game.state.team.has(selected_id):
		return
	var slot := clampi(slot_picker.selected, 0, 2)
	if slot < Game.state.team.size():
		Game.state.team[slot] = selected_id
	else:
		Game.state.team.append(selected_id)
	Game.save()
	_refresh()

func _level_up() -> void:
	if not Game.state.roster.has(selected_id):
		return
	var record: Dictionary = Game.state.roster[selected_id]
	var level := int(record.get("level", 1))
	var cost := 40 + 20 * (level - 1)
	if level < 10 and int(record.get("xp", 0)) >= cost:
		record.xp = int(record.xp) - cost
		record.level = level + 1
		Game.save()
		_refresh()

func _star_up() -> void:
	if not Game.state.roster.has(selected_id):
		return
	var record: Dictionary = Game.state.roster[selected_id]
	if int(record.get("star", 0)) < 3 and int(record.get("shards", 0)) >= 3:
		record.shards = int(record.shards) - 3
		record.star = int(record.get("star", 0)) + 1
		Game.save()
		_refresh()
