extends Control
signal position_save_finished(session: String)

const Api = preload("res://scripts/api.gd")
const ServiceUrl = preload("res://scripts/service_url.gd")
const AssetCache = preload("res://scripts/asset_cache.gd")
const Campus = preload("res://world/campus.gd")
const StudyPanel = preload("res://study/study_panel.gd")
const EventPanel = preload("res://events/event_panel.gd")
const BattlePanel = preload("res://combat/battle_panel.gd")
const GachaPanel = preload("res://recruitment/gacha_panel.gd")
const PosterCard = preload("res://characters/poster_card.gd")
const Music = preload("res://scripts/music.gd")
var api: Node
var assets: Node
var music: Node
var content: Dictionary = {}
var save_data: Dictionary = {}
var reduced_motion := false
var map: Node2D
var hud: CanvasLayer
var overlay: PanelContainer
var panel_body: VBoxContainer
var balance_label: Label
var toast: Label
var team_label: Label
var art_label: Label
var study: RefCounted
var events: RefCounted
var combat: RefCounted
var recruitment: RefCounted
var settings := ConfigFile.new()
var pending_position := Vector2.ZERO
var save_timer: Timer
var _refreshing_session := ""
var _saving_position_session := ""
var _logout_session := ""
var _exit_dialog: ConfirmationDialog
var _exit_requested := false
var _exit_busy := false
var _exit_generation := 0
var _exit_map_was_paused := false

func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_request_close)
	focus_mode = Control.FOCUS_ALL
	var version := Engine.get_version_info()
	if version.major != 4 or version.minor != 7:
		push_warning("工程锁定 Godot 4.7，当前版本 " + str(version.string))
	content = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	api = Api.new()
	add_child(api)
	api.network_changed.connect(func(value: bool): notify("当前离线：只可无奖励复习，余额与进度来自上次同步。" if value else "已恢复连接；可查询未完成操作。"))
	settings.load("user://settings.cfg")
	music = Music.new()
	add_child(music)
	music.set_muted(not bool(settings.get_value("audio","music_enabled",true)))
	reduced_motion = bool(settings.get_value("audio", "reduced_motion", false))
	AudioServer.set_bus_volume_db(0, linear_to_db(float(settings.get_value("audio", "volume", 0.65))))
	_setup_inputs()
	var theme_data := Theme.new()
	theme_data.default_font_size = 19
	if ResourceLoader.exists("res://assets/font.ttc"):
		theme_data.default_font = load("res://assets/font.ttc")
	for kind in ["Button", "LineEdit", "TextEdit", "OptionButton"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("244c47") if kind == "Button" else Color("102c2b")
		style.border_color = Color("72998a")
		style.set_border_width_all(1)
		style.set_corner_radius_all(5)
		style.content_margin_left = 14
		style.content_margin_right = 14
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		theme_data.set_stylebox("normal", kind, style)
		var focus := style.duplicate()
		focus.border_color = Color("f2cc85")
		focus.set_border_width_all(3)
		theme_data.set_stylebox("focus", kind, focus)
		theme_data.set_color("font_color", kind, Color("f4eddb"))
		theme_data.set_color("font_hover_color", kind, Color("ffe0a0"))
	theme_data.set_color("font_color", "Label", Color("eee9db"))
	theme_data.set_constant("separation", "VBoxContainer", 12)
	theme_data.set_constant("separation", "HBoxContainer", 10)
	theme = theme_data
	hud = CanvasLayer.new()
	add_child(hud)
	var background := ColorRect.new()
	background.color = Color("102c2b")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	move_child(background, 0)
	_login()

func _setup_inputs() -> void:
	var keys := {"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT], "move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN], "interact": [KEY_E], "back": [KEY_ESCAPE]}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in keys[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)

func label(text: String, parent: Node) -> Label:
	var item := Label.new()
	item.text = text
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(item)
	return item

func button(text: String, parent: Node, callback: Callable) -> Button:
	var item := Button.new()
	item.text = text
	item.custom_minimum_size.y = 44
	item.pressed.connect(callback)
	parent.add_child(item)
	return item

func _login(notice: String = "登录凭据仅保留在本次运行内。") -> void:
	if is_instance_valid(music): music.stop()
	api.base_url = str(settings.get_value("network", "url", api.base_url))
	for child in hud.get_children():
		child.queue_free()
	overlay = null
	var center := CenterContainer.new()
	center.theme = theme
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(500, 550)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("173b38")
	style.set_content_margin_all(30)
	style.set_border_width_all(2)
	style.border_color = Color("94b8a7")
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)
	var box := VBoxContainer.new()
	card.add_child(box)
	var title := label("东风学园", box)
	title.add_theme_font_size_override("font_size", 42)
	label("EASTWIND ACADEMY   /   校园冒险", box)
	label("从一堂课出发，探索你的校园故事。\n校园主题虚构游戏 · 非学校官方产品", box)
	var username := LineEdit.new()
	username.placeholder_text = "用户名（3–32字）"
	box.add_child(username)
	var password := LineEdit.new()
	password.placeholder_text = "密码（至少10字）"
	password.secret = true
	box.add_child(password)
	var result_label := label(notice, box)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	var auth_callback := func(operation: String):
		result_label.text = "正在连接校园…"
		for b in actions.get_children():
			b.disabled = true
		var response: Dictionary = await api.call_api(operation, {"username": username.text.strip_edges(), "password": password.text})
		if response.ok:
			api.token = response.data.accessToken
			api.user_id = response.data.userId
			await _enter_campus()
		else:
			result_label.text = response.error
			for b in actions.get_children():
				b.disabled = false
	button("登录", actions, func(): await auth_callback.call("login"))
	button("创建账号", actions, func(): await auth_callback.call("register"))
	button("服务地址与设置", box, _settings)
	username.grab_focus()

func _enter_campus() -> void:
	var entering_session: String = api.session_key()
	await api.recover_pending()
	if api.session_key() != entering_session: return
	var response: Dictionary = await api.call_api("save")
	if api.session_key() != entering_session: return
	if not response.ok:
		_login()
		return
	save_data = response.data
	pending_position = Vector2.ZERO
	var content_result: Dictionary = await api.call_api("content")
	if api.session_key() != entering_session: return
	if content_result.ok:
		content = content_result.data
	if not is_instance_valid(assets):
		assets = AssetCache.new(api)
		add_child(assets)
	await assets.refresh()
	if api.session_key() != entering_session: return
	for child in hud.get_children():
		child.queue_free()
	overlay = null
	map = Campus.new(content, Vector2(save_data.position.x, save_data.position.y))
	add_child(map)
	map.place_entered.connect(_place)
	map.position_saved.connect(_position_changed)
	map.update_events(save_data.events)
	if study != null: study.dispose()
	study = StudyPanel.new(self)
	events = EventPanel.new(self)
	combat = BattlePanel.new(self)
	recruitment = GachaPanel.new(self)
	_build_hud()
	music.begin_session(api,assets,content.audio.music)
	save_timer = Timer.new()
	save_timer.wait_time = 2.0
	save_timer.timeout.connect(_save_position)
	add_child(save_timer)
	save_timer.start()
	notify("WASD / 方向键移动 · E 或点击地点交互 · Esc 返回")
	_load_map_assets()
	await _load_leader()

func _hud_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("173b38")
	style.set_content_margin_all(12)
	return style

func _build_hud() -> void:
	var top := PanelContainer.new()
	top.theme = theme
	top.add_theme_stylebox_override("panel", _hud_style())
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 108
	hud.add_child(top)
	var box := VBoxContainer.new()
	top.add_child(box)
	var row := HBoxContainer.new()
	box.add_child(row)
	label("东风学园  /  校园", row)
	balance_label = label("星石 %d" % save_data.balance, row)
	button("课程", row, _courses)
	button("课堂纪要", row, func(): study.open_minutes())
	button("角色与编队", row, _characters)
	button("探索日志", row, _journal)
	button("设置", row, _settings)
	team_label = label("", box)
	_update_hud()
	var bottom := PanelContainer.new()
	bottom.theme = theme
	bottom.add_theme_stylebox_override("panel", _hud_style())
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -75
	hud.add_child(bottom)
	var b := VBoxContainer.new()
	bottom.add_child(b)
	art_label = label(map.art_notice(), b)
	map.tile_art_changed.connect(func():
		if is_instance_valid(art_label) and is_instance_valid(map): art_label.text = map.art_notice())
	toast = label("", b)

func _update_hud() -> void:
	if not is_instance_valid(balance_label):
		return
	balance_label.text = "星石 %d" % save_data.balance
	var names: Array[String] = []
	for cid in save_data.team:
		for c in save_data.characters:
			if c.characterId == cid:
				names.append("%s Lv.%d" % [c.name, c.level])
	var task := "探索校园，挑战恶龙"
	if not save_data.onboarding:
		task = "新手任务：阅读一份示例纪要并通过一次课程答题（奖励%d星石）" % int(content.rules.rewards.onboardingStones)
	for event in save_data.events:
		var definition := _event_definition(str(event.eventId))
		if definition.get("kind", "") == "experiment" and event.status == "in_progress":
			task = str(definition.title) + "：继续未完成的实验"
	team_label.text = "编队：%s    |    %s" % [" / ".join(names), task]

func refresh_save() -> void:
	if api.token.is_empty(): return
	var refreshing_session: String = api.session_key()
	if _refreshing_session == refreshing_session:
		return
	_refreshing_session = refreshing_session
	var response: Dictionary = await api.call_api("save")
	if _refreshing_session == refreshing_session: _refreshing_session = ""
	if api.session_key() != refreshing_session: return
	if response.ok:
		save_data = response.data
		_update_hud()
		if is_instance_valid(map):
			map.update_events(save_data.events)
			await _load_leader()
	else:
		notify(response.error)

func notify(text: String) -> void:
	if is_instance_valid(toast):
		toast.text = text
	else:
		print(text)

func open_panel(title: String, background_mode: String = "campus") -> VBoxContainer:
	close_panel(false)
	if is_instance_valid(music): music.set_mode(background_mode)
	if is_instance_valid(map):
		map.paused = true
	overlay = PanelContainer.new()
	overlay.theme = theme
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.offset_left = 70
	overlay.offset_top = 110
	overlay.offset_right = -70
	overlay.offset_bottom = -42
	var style := StyleBoxFlat.new()
	style.bg_color = Color("102e2d")
	style.border_color = Color("94b8a7")
	style.set_border_width_all(2)
	style.set_content_margin_all(20)
	overlay.add_theme_stylebox_override("panel", style)
	hud.add_child(overlay)
	var outer := VBoxContainer.new()
	overlay.add_child(outer)
	var heading := HBoxContainer.new()
	outer.add_child(heading)
	var title_label := label(title, heading)
	title_label.add_theme_font_size_override("font_size", 26)
	button("返回校园  Esc", heading, close_panel)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	panel_body = VBoxContainer.new()
	panel_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel_body)
	return panel_body

func close_panel(restore_music: bool = true) -> void:
	if restore_music and is_instance_valid(music): music.set_mode("campus")
	if is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null
	if is_instance_valid(map):
		map.paused = false
	grab_focus()

func _place(place: Dictionary) -> void:
	match place.kind:
		"course":
			var event_id := str(place.get("eventId", ""))
			var definition := _event_definition(event_id)
			if not event_id.is_empty():
				var completed := false
				for event in save_data.events:
					if event.eventId == event_id and event.status == "completed":
						completed = true
				if not completed:
					events.open(event_id)
					return
			if not definition.is_empty():
				var choices := open_panel(str(place.get("name", definition.title)))
				label("事件已完成。选择日常课程或无奖励回顾。", choices)
				button("每日课程", choices, func(): study.open(place.courseId))
				button(str(definition.title) + " · 回顾", choices, func(): events.open(event_id))
			else:
				study.open(place.courseId)
		"gacha": recruitment.open()
		"tunnel", "dialogue": events.open(str(place.eventId))
		"battle": combat.open()

func _event_definition(event_id: String) -> Dictionary:
	for progress in save_data.get("events", []):
		if progress.eventId == event_id and progress.get("data", {}).get("definition", {}) is Dictionary and not progress.get("data", {}).get("definition", {}).is_empty():
			return progress.data.definition
	for definition in content.get("events", []):
		if definition.eventId == event_id: return definition
	return {}

func _course_place(course_id: String) -> void:
	for place in content.places:
		if place.get("courseId", "") == course_id:
			_place(place)
			return
	study.open(course_id)

func _courses() -> void:
	var box := open_panel("学习课程")
	label("每日北京时间零点刷新；每课最多一次奖励，失败可重试。", box)
	var response: Dictionary = await api.call_api("courses")
	if not is_instance_valid(box):
		return
	if not response.ok:
		label(response.error, box)
		return
	for course in response.data.courses:
		button("%s  ·  %s  ·  游戏成绩 %s" % [course.name, "今日已通过" if course.todayCompleted else "待学习", str(course.gpa) if course.gpa != null else "待复习"], box, func(): _course_place(str(course.courseId)))
	for definition in content.get("events", []):
		if definition.kind == "experiment":
			button(str(definition.title) + " · 复习 / 继续", box, func(): events.open(str(definition.eventId)))

func _characters() -> void:
	var box := open_panel("角色与编队")
	label("等级上限10；三枚同角色碎片升一星。选择三名不同角色保存编队。", box)
	var selected: Array = save_data.team.duplicate()
	for c in save_data.characters:
		var row := HBoxContainer.new()
		box.add_child(row)
		var check := CheckBox.new()
		check.text = "%s  %s  Lv.%d  %d星" % [c.name, {"blue":"蓝","purple":"紫","gold":"金"}[c.quality], c.level, c.stars]
		check.button_pressed = c.characterId in selected
		row.add_child(check)
		check.toggled.connect(func(on: bool):
			if on and not c.characterId in selected:
				selected.append(c.characterId)
			elif not on:
				selected.erase(c.characterId))
		label("生命 %d / 攻击 %d / 防御 %d / 经验 %d / 碎片 %d" % [c.hp,c.attack,c.defense,c.xp,c.fragments], row)
		button("角色详情", row, func(): _character_details(str(c.characterId)))
		button("升星", row, func():
			var result: Dictionary = await api.call_api("star", {"operationId":api.new_operation_id(),"characterId":c.characterId})
			if result.ok:
				await refresh_save()
				_characters()
			else:
				notify(result.error))
	button("保存三人编队", box, func():
		var result: Dictionary = await api.call_api("team", {"team":selected})
		if result.ok:
			await refresh_save()
			close_panel()
		else:
			notify(result.error))
	label("角色详情显示海报与资源状态；临时素材不计正式画质验收。", box)

func _character_details(character_id: String) -> void:
	var owned: Dictionary = {}
	var definition: Dictionary = {}
	for character in save_data.get("characters", []):
		if character.characterId == character_id: owned = character
	for character in content.get("characters", []):
		if character.characterId == character_id: definition = character
	if owned.is_empty() or definition.is_empty(): return
	var box := open_panel(str(owned.name) + " · 角色详情")
	var row := HBoxContainer.new()
	box.add_child(row)
	var card := PosterCard.new()
	card.name = "CharacterPoster"
	card.character_name = str(owned.name)
	card.quality = str(owned.quality)
	row.add_child(card)
	card.custom_minimum_size = Vector2(272,408)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(details)
	var qualities := {"blue":"蓝色","purple":"紫色","gold":"金色"}
	label("%s伙伴 · Lv.%d · %d星" % [qualities.get(str(owned.quality),str(owned.quality)),owned.level,owned.stars], details)
	label("生命 %d · 攻击 %d · 防御 %d" % [owned.hp,owned.attack,owned.defense], details)
	label("累计经验 %d / 1080 · 碎片 %d" % [owned.xp,owned.fragments], details)
	label("每级成长：生命+%d、攻击+%d、防御+%d。星级对成长后的生命和攻击分别增加5%%，最多3星。" % [definition.growth.hp,definition.growth.attack,definition.growth.defense], details)
	for skill in content.skills:
		if skill.skillId != definition.skillId: continue
		label("主动技能 · 冷却%d次自身行动" % int(skill.cooldown), details)
		for effect in skill.effects:
			match str(effect.type):
				"damage": label("造成%s倍攻击伤害。" % str(effect.multiplier), details)
				"shield": label("每名存活队友获得%d护盾；不叠加，至施法者下次行动开始。" % int(effect.amount), details)
				"heal": label("为生命比例最低的存活队友恢复%d生命，不超过上限。" % int(effect.amount), details)
	label("海报与招募揭晓共用资源；临时展示卡或临时海报会明确标记。", box)
	button("返回角色与编队", box, _characters)
	_load_character_poster(card, str(definition.posterId))

func _load_character_poster(card: Control, poster_id: String) -> void:
	if not is_instance_valid(assets): return
	var loading_session: String = api.session_key()
	var metadata: Dictionary = assets.definition(poster_id).duplicate(true)
	var texture: Texture2D = await assets.get_texture(poster_id)
	if texture == null or api.session_key() != loading_session or not is_instance_valid(card): return
	var ancestor: Node = card
	while is_instance_valid(ancestor):
		if ancestor.is_queued_for_deletion(): return
		ancestor = ancestor.get_parent()
	card.poster_texture = texture
	card.temporary = bool(metadata.get("temporary", true))
	card.queue_redraw()

func _journal() -> void:
	var box := open_panel("探索日志与游戏成绩")
	label("此处均为游戏记录，不代表学校课程成绩。", box)
	for event in save_data.events:
		var definition := _event_definition(str(event.eventId))
		if definition.is_empty():
			label("%s · %s" % ["入门引导" if event.eventId == "minutes_guide" else event.eventId, event.status], box)
		else:
			button("%s · %s" % [definition.title, event.status], box, func(): events.open(event.eventId))
	button("查询断线前的操作", box, func():
		var recovered: Array = await api.recover_pending()
		notify("已找到 %d 个已提交操作。" % recovered.size())
		await refresh_save())

func _settings() -> void:
	var box := open_panel("设置")
	var music_enabled := CheckBox.new()
	music_enabled.text = "背景音乐"
	music_enabled.button_pressed = not music.muted
	box.add_child(music_enabled)
	music_enabled.toggled.connect(func(value: bool):
		music.set_muted(not value)
		settings.set_value("audio","music_enabled",value)
		settings.save("user://settings.cfg"))
	label(("开发原创配乐 · 听感待确认。" if bool(music.config.get("temporary",true)) else "已配置背景配乐。") + "校歌使用单独配置的音源。",box)
	label("总音量", box)
	var volume := HSlider.new()
	volume.min_value = 0
	volume.max_value = 1
	volume.step = 0.01
	volume.value = db_to_linear(AudioServer.get_bus_volume_db(0))
	box.add_child(volume)
	volume.value_changed.connect(func(value: float):
		AudioServer.set_bus_volume_db(0, linear_to_db(value))
		settings.set_value("audio", "volume", value)
		settings.save("user://settings.cfg"))
	var motion := CheckBox.new()
	motion.text = "减少动态效果、震屏与闪光"
	motion.button_pressed = reduced_motion
	box.add_child(motion)
	motion.toggled.connect(func(value: bool):
		reduced_motion = value
		settings.set_value("audio", "reduced_motion", value)
		settings.save("user://settings.cfg"))
	button("切换全屏 / 窗口", box, func(): DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN))
	var url := LineEdit.new()
	url.text = api.base_url
	box.add_child(url)
	button("保存服务地址（重登后生效）", box, func():
		var target := url.text.strip_edges().trim_suffix("/")
		if not ServiceUrl.allowed(target):
			notify("服务地址无效：远程使用 HTTPS，本机可使用回环 HTTP；请移除登录信息、查询参数和片段。")
			return
		settings.set_value("network", "url", target)
		settings.save("user://settings.cfg")
		if api.token.is_empty(): api.base_url = target
		notify("服务地址已保存，将在下次登录时使用。"))
	if not api.token.is_empty():
		button("退出登录", box, _logout)
	label("服务端音频默认保留7天；纪要可在课堂纪要中主动删除。\n版本0.1.0 · 开发版 · 正式音源、美术和Windows设备验收待完成", box)

func _position_changed(value: Vector2) -> void:
	pending_position = value

func _save_position() -> bool:
	var saving_session: String = api.session_key()
	if _saving_position_session == saving_session or pending_position == Vector2.ZERO or api.token.is_empty():
		return pending_position == Vector2.ZERO and _saving_position_session != saving_session
	_saving_position_session = saving_session
	var position := pending_position
	pending_position = Vector2.ZERO
	var result: Dictionary = await api.call_api("position", {"x":position.x,"y":position.y})
	if _saving_position_session == saving_session: _saving_position_session = ""
	var same_session: bool = api.session_key() == saving_session
	if same_session and not result.ok and pending_position == Vector2.ZERO:
		pending_position = position
	position_save_finished.emit(saving_session)
	return same_session and result.ok

func _flush_position(session: String) -> bool:
	if is_instance_valid(map): map.flush_position(true)
	while _saving_position_session == session and api.session_key() == session:
		await position_save_finished
	while api.session_key() == session and pending_position != Vector2.ZERO:
		if not await _save_position(): return false
	return api.session_key() == session

func _logout() -> void:
	var leaving_session: String = api.session_key()
	if _logout_session == leaving_session: return
	_logout_session = leaving_session
	if is_instance_valid(map): map.paused = true
	if study != null: study.checkpoint_local()
	if combat != null: combat.automatic = false
	var event_confirmed: bool = await events.checkpoint() if events != null else true
	var position_confirmed := await _flush_position(leaving_session)
	if api.session_key() != leaving_session: return
	await api.call_api("logout")
	if api.session_key() != leaving_session: return
	if study != null: study.dispose()
	if is_instance_valid(music): music.stop()
	api.token = ""
	api.user_id = ""
	if is_instance_valid(map):
		map.queue_free()
	if is_instance_valid(save_timer):
		save_timer.queue_free()
	save_data = {}
	pending_position = Vector2.ZERO
	_logout_session = ""
	if not event_confirmed:
		_login("已退出登录。最近实验进度未确认同步，下次登录以服务端进度为准。")
	elif position_confirmed:
		_login()
	else:
		_login("已退出登录。最近位置未确认同步，下次登录以服务端位置为准。")

func _request_close() -> void:
	if _exit_requested:
		_exit_dialog.popup_centered(Vector2i(720,220))
		return
	_exit_requested = true
	_exit_generation += 1
	_exit_map_was_paused = is_instance_valid(map) and map.paused
	if is_instance_valid(map): map.paused = true
	if is_instance_valid(save_timer): save_timer.stop()
	if study != null: study.checkpoint_local()
	if combat != null: combat.automatic = false
	if is_instance_valid(music): music.suspend("application-exit")
	if not is_instance_valid(_exit_dialog):
		_exit_dialog = ConfirmationDialog.new()
		_exit_dialog.title = "退出东风学园"
		_exit_dialog.theme = theme
		_exit_dialog.transient = true
		_exit_dialog.exclusive = true
		_exit_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_exit_dialog.get_ok_button().text = "重试保存并退出"
		_exit_dialog.get_cancel_button().text = "返回游戏"
		_exit_dialog.add_button("直接退出",true,"force_exit")
		_exit_dialog.canceled.connect(_cancel_close)
		_exit_dialog.confirmed.connect(_attempt_close)
		_exit_dialog.custom_action.connect(func(action: String):
			if action == "force_exit" and _exit_requested: _quit_application())
		add_child(_exit_dialog)
	_show_close_progress()
	_attempt_close()

func _show_close_progress() -> void:
	_exit_dialog.dialog_text = "正在保存位置和实验进度…\n录音已停止；尚未提交的录音仍保留在本机。直接退出可能丢失未同步进度。"
	_exit_dialog.get_ok_button().disabled = true
	_exit_dialog.popup_centered(Vector2i(720,220))

func _attempt_close() -> void:
	if not _exit_requested or _exit_busy: return
	_show_close_progress()
	_exit_busy = true
	var attempt := _exit_generation
	var session: String = api.session_key()
	var event_confirmed := true
	var position_confirmed := true
	if not api.token.is_empty():
		event_confirmed = await events.checkpoint() if events != null else true
		position_confirmed = await _flush_position(session)
	_exit_busy = false
	if attempt != _exit_generation:
		if _exit_requested: _attempt_close()
		return
	if not _exit_requested: return
	if event_confirmed and position_confirmed and api.session_key() == session:
		_quit_application()
	else:
		_exit_dialog.dialog_text = "进度尚未确认保存。请恢复连接后重试，或返回游戏。\n直接退出将使用最后确认的服务端进度，本机录音不会自动上传。"
		_exit_dialog.get_ok_button().disabled = false
		_exit_dialog.popup_centered(Vector2i(720,220))

func _cancel_close() -> void:
	if not _exit_requested: return
	_exit_requested = false
	_exit_generation += 1
	_exit_dialog.hide()
	if is_instance_valid(map): map.paused = _exit_map_was_paused
	if is_instance_valid(save_timer): save_timer.start()
	if is_instance_valid(music): music.release("application-exit")
	notify("已返回游戏。实验和录音保持暂停，可主动继续。")

func _quit_application() -> void:
	if study != null: study.dispose()
	get_tree().quit()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("back") and is_instance_valid(overlay):
		close_panel()
		get_viewport().set_input_as_handled()

func _load_leader() -> void:
	if not is_instance_valid(map) or not is_instance_valid(assets) or save_data.get("team", []).is_empty():
		return
	var leader: String = save_data.team[0]
	var loading_session: String = api.session_key()
	var loading_map: Node2D = map
	for character in content.characters:
		if character.characterId == leader:
			var frames: SpriteFrames = await assets.sprite_frames(character.spriteId)
			if is_instance_valid(map) and map == loading_map and api.session_key() == loading_session:
				map.set_leader_frames(frames, assets.definition(character.spriteId).get("anchor", {"x":32,"y":64}))
			return

func _load_map_assets() -> void:
	if not is_instance_valid(map) or not is_instance_valid(assets): return
	var loading_session: String = api.session_key()
	var loading_map: Node2D = map
	for layer in content.map.layers:
		if layer.kind != "tiles" or layer.assetId == null: continue
		var metadata: Dictionary = assets.definition(str(layer.assetId)).duplicate(true)
		var texture: Texture2D = await assets.get_texture(str(layer.assetId))
		if api.session_key() != loading_session or not is_instance_valid(loading_map) or loading_map != map: return
		if not loading_map.apply_tile_layer(str(layer.layerId), texture, metadata):
			notify("地图素材暂不可用，使用临时示意图。可恢复连接后重新登录加载。")
