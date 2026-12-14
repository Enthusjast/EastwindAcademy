extends Control
## 主控（集成层）：登录 → 校园地图（原生场景） → 功能面板。

const CampusScene = preload("res://scenes/CampusBlender.tscn")
const FIELD_THEME = preload("res://scripts/world/campus_pixel_theme.gd")
const LegacyCampusScene = preload("res://scenes/CampusFull.tscn")
const Battle = preload("res://scripts/features/battle.gd")
const Recruit = preload("res://scripts/features/recruit.gd")
const Roster = preload("res://scripts/features/roster.gd")
const Course = preload("res://scripts/features/course.gd")
const Notes = preload("res://scripts/features/notes.gd")
const Experiment = preload("res://scripts/world/experiment.gd")
const Admin = preload("res://scripts/features/admin.gd")
const SchoolSong = preload("res://scripts/core/school_song.gd")

var ui_layer: CanvasLayer
var campus: Node2D
var overlay: Control = null
var hud: Control
var login_layer: Control
var toast_layer: Control
var labels := {}
var legacy_campus = false
var map_mode_button: Button

func _ready() -> void:
	# UI 必须放在 CanvasLayer，避免被 Camera2D 变换
	ui_layer = CanvasLayer.new()
	ui_layer.name = "UI"
	ui_layer.layer = 10
	add_child(ui_layer)
	theme = AppUI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Game.changed.connect(_refresh_hud)
	Game.notification.connect(_toast)
	_build_login()

# ---------------- 登录 ----------------
func _show_courtyard(host: Control) -> void:
	# A direct campus entry can discard the form in this same frame.
	# In that case never allocate a GPU sky that won't be drawn.
	if not is_instance_valid(host) or host!=login_layer or host.is_queued_for_deletion(): return
	var bg := preload("res://scripts/world/campus_title.gd").new()
	bg.name = "LiveCourtyard"
	host.add_child(bg)
	host.move_child(bg,0)

func _build_login() -> void:
	if login_layer:
		login_layer.queue_free()
	login_layer = Control.new()
	login_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(login_layer)

	login_layer.theme = FIELD_THEME.create()
	_show_courtyard.call_deferred(login_layer)

	var margin := AppUI.margin(login_layer, 60)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_SHRINK_END
	margin.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(536, 0)
	card.add_theme_stylebox_override("panel", FIELD_THEME.panel())
	center.add_child(card)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 34)
	card.add_child(pad)

	var col := AppUI.column(16)
	pad.add_child(col)

	var title := AppUI.label(Game.config.get("title", "科大 · 星轨"), 38, Color("ffda88"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var sub := AppUI.paragraph("课堂纪要　·　校园奇遇　·　星轨招募　·　恶龙试炼", 15, Color("b0dfce"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)

	col.add_child(HSeparator.new())

	var tip := AppUI.paragraph("本地原型：数据仅保存在本机。输入档案名即可开始或继续。", 13, Color("8fb0b6"))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(tip)

	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "档案名（1-24 字）"
	name_edit.text = "星轨旅人"
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.custom_minimum_size.y = 46
	col.add_child(name_edit)

	var err := AppUI.label("", 13, Color("e08a8a"))
	err.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(err)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	col.add_child(mode_row)
	var local_btn := Button.new()
	local_btn.text = "本地存档"
	local_btn.toggle_mode = true
	local_btn.button_pressed = true
	mode_row.add_child(local_btn)
	var online_btn := Button.new()
	online_btn.text = "联机账号"
	online_btn.toggle_mode = true
	mode_row.add_child(online_btn)
	var mode := {"online": false}

	var pwd_edit := LineEdit.new()
	pwd_edit.placeholder_text = "密码（联机模式需要，至少 6 位）"
	pwd_edit.secret = true
	pwd_edit.visible = false
	pwd_edit.custom_minimum_size.y = 42
	col.add_child(pwd_edit)

	var status_line := AppUI.label("", 12, Color("8fb0b6"))
	status_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(status_line)


	var go := AppUI.button("进入校园 ➤")
	go.add_theme_stylebox_override("normal",FIELD_THEME.frame(Color("23655e"),Color("67b699"),12,8))
	col.add_child(go)

	local_btn.pressed.connect(func() -> void:
		mode.online = false
		local_btn.button_pressed = true
		online_btn.button_pressed = false
		pwd_edit.visible = false
		status_line.text = ""
	)
	online_btn.pressed.connect(func() -> void:
		mode.online = true
		online_btn.button_pressed = true
		local_btn.button_pressed = false
		pwd_edit.visible = true
		status_line.text = "联机模式：需要后端已启动（127.0.0.1:8766）"
		Backend.probe()
	)

	var do_login := func() -> void:
		if not is_instance_valid(login_layer) or name_edit.is_queued_for_deletion() or not login_layer.is_ancestor_of(name_edit): return
		err.text = ""
		if not mode.online:
			if Game.login(name_edit.text):
				_enter_campus()
			else:
				err.text = "无法进入：请检查档案名。"
			return
		var username := name_edit.text.strip_edges()
		var password := pwd_edit.text
		if username.is_empty() or password.length() < 6:
			err.text = "联机模式需要用户名和至少 6 位密码。"
			return
		go.disabled = true
		go.text = "连接中…"
		var done := func(ok: bool, data: Dictionary) -> void:
			go.disabled = false
			go.text = "进入校园 ➤"
			if ok and data.has("state"):
				Game.load_remote_state(data["state"])
				Game.state["name"] = username
				Game.save()
				_enter_campus()
			else:
				err.text = str(data.get("detail", "登录失败"))
		Backend.login(username, password, func(ok: bool, data: Dictionary) -> void:
			if ok:
				done.call(true, data)
			else:
				# 账号不存在则自动注册
				Backend.register(username, password, func(ok2: bool, data2: Dictionary) -> void:
					done.call(ok2, data2)
				)
		)
	go.pressed.connect(do_login)
	name_edit.text_submitted.connect(func(_t): do_login.call())

	name_edit.grab_focus()

# ---------------- 校园 ----------------
func _enter_campus() -> void:
	if login_layer:
		login_layer.queue_free()
		login_layer = null
	if not campus:
		legacy_campus = str(Game.state.get("campus_render_mode","blender")) == "legacy"
		campus = (LegacyCampusScene if legacy_campus else CampusScene).instantiate()
		campus.visit.connect(_on_visit)
		if campus.has_signal("detail_requested"):
			campus.detail_requested.connect(_show_campus_detail)
		add_child(campus)
	_build_hud()
	if hud:
		hud.visible = true
		hud.z_index = 10
	_refresh_hud()
	if not Game.state.get("guided", false):
		_show_guide()

func _build_hud() -> void:
	if hud:
		return
	hud = Control.new()
	hud.theme = FIELD_THEME.create()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(hud)

	var bar := HBoxContainer.new()
	bar.position = Vector2(24, 14)
	bar.add_theme_constant_override("separation", 10)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_child(bar)

	labels.name = _chip(bar, "旅人")
	labels.stars = _chip(bar, "星石 0")
	labels.levels = _chip(bar, "队伍 Lv.1")

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	for item in [["队伍", _open_roster], ["纪要", _open_notes], ["菜单", _open_menu]]:
		var b := AppUI.button(item[0])
		b.custom_minimum_size = Vector2(78, 36)
		b.pressed.connect(item[1])
		bar.add_child(b)
	map_mode_button = AppUI.button("校园地图 M",_toggle_campus_mode)
	map_mode_button.custom_minimum_size = Vector2(120,36)
	bar.add_child(map_mode_button)
	bar.add_child(AppUI.button("教一位置",func():
		if campus.has_method("focus_d201"): campus.focus_d201()
	))

	toast_layer = Control.new()
	toast_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(toast_layer)

func _toggle_campus_mode() -> void:
	if _overlay_valid(): return
	if campus and campus.has_method("is_transit_busy") and campus.is_transit_busy(): return
	if campus.has_method("set_atlas"):
		campus.set_atlas(true)
	else:
		_replace_campus(CampusScene,false)

func _show_campus_detail(scene_path: String) -> void:
	if _overlay_valid(): return
	if campus and campus.has_method("can_enter_detail") and not campus.can_enter_detail(scene_path):
		Game.notice("请先抵达东区，并步行到教一入口；地图按钮不能跨校区传送。")
		campus.focus_d201()
		return
	if not ResourceLoader.exists(scene_path):
		Game.notice("这个精修区域尚未安装。")
		return
	var detail_scene = load(scene_path)
	if detail_scene is PackedScene:
		_replace_campus(detail_scene,false)
		map_mode_button.text="返回六校区地图"

func _replace_campus(scene: PackedScene, is_legacy: bool) -> void:
	if campus:
		if campus.has_method("_save_position"): campus._save_position()
		else:
			Game.state.position=[campus.player.position.x,campus.player.position.y]
			Game.save()
		remove_child(campus)
		campus.queue_free()
	legacy_campus=is_legacy
	campus=scene.instantiate()
	campus.visit.connect(_on_visit)
	if campus.has_signal("detail_requested"):
		campus.detail_requested.connect(_show_campus_detail)
	add_child(campus)
	map_mode_button.text="校园地图 M"

func _chip(parent: Control, text: String) -> Label:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", FIELD_THEME.frame(Color("152f40"),Color("315762"),14,8))
	parent.add_child(p)
	var l := AppUI.label(text, 14, Color("cfe4dd"))
	l.custom_minimum_size.x = 104
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return l

func _refresh_hud() -> void:
	if labels.is_empty():
		return
	labels.name.text = str(Game.state.get("name", "旅人"))
	labels.stars.text = "星石 %d" % int(Game.state.get("stars", 0))
	var best := 1
	for id in Game.state.get("team", []):
		best = maxi(best, int(Game.state.get("roster", {}).get(id, {}).get("level", 1)))
	labels.levels.text = "队伍 Lv.%d" % best

func _toast(text: String) -> void:
	if not toast_layer:
		return
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", AppUI.box(Color("243a2f"), 8))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := AppUI.label(text, 14, Color("e8f4ec"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 460
	p.add_child(l)
	toast_layer.add_child(p)
	p.position = Vector2((size.x - 500) * 0.5, size.y - 96)
	p.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.18)
	tw.tween_interval(2.4)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)

# ---------------- 面板管理 ----------------
func _overlay_valid() -> bool:
	return overlay != null and is_instance_valid(overlay)

func _open_panel(node: Control) -> void:
	# 清理已释放但引用残留的遮罩（引导、对话等自行关闭的面板）
	if overlay != null and not is_instance_valid(overlay):
		overlay = null
	if _overlay_valid():
		return
	if campus:
		campus.set_paused(true)
	overlay = node
	# 面板层级高于地图 HUD，避免互相遮挡
	overlay.z_index = 100
	ui_layer.add_child(overlay)
	if overlay.has_signal("closed"):
		overlay.closed.connect(_close_overlay)
	# 面板被自身逻辑释放时兜底清理
	overlay.tree_exiting.connect(func() -> void:
		if overlay == node:
			overlay = null
			if campus:
				campus.set_paused(false)
	)

func _close_overlay() -> void:
	if _overlay_valid():
		overlay.queue_free()
	overlay = null
	if campus:
		campus.set_paused(false)
	_refresh_hud()

func _open_battle(tutorial: bool = false) -> void:
	var b := Battle.new()
	b.tutorial = tutorial
	_open_panel(b)

func _open_recruit() -> void:
	_open_panel(Recruit.new())

func _open_roster() -> void:
	_open_panel(Roster.new())

func _open_notes() -> void:
	var n := Notes.new()
	n.course_id = "physics"
	_open_panel(n)

func _open_course(course_id: String) -> void:
	var c := Course.new()
	c.course_id = course_id
	_open_panel(c)

func _open_experiment() -> void:
	_open_panel(Experiment.new())

# ---------------- 地点路由 ----------------
func _on_visit(place: Dictionary) -> void:
	var kind := str(place.get("kind", ""))
	if campus:
		campus.set_paused(true)
	match kind:
		"course":
			var cid := str(place.get("course", "physics"))
			if cid == "physics" and not bool(Game.state.get("experiment", {}).get("completed", false)):
				_experiment_intro()
			else:
				_open_course(cid)
		"notes":
			_open_notes()
		"experiment":
			_experiment_intro()
		"recruit":
			_open_recruit()
		"battle":
			_battle_intro()
		"dialogue":
			_youth_dialogue()
		"song", "tunnel":
			_song_event()
		_:
			_unknown(place)

func _unknown(place: Dictionary) -> void:
	var label := str(place.get("label", "地点"))
	var detail := "该地点暂未绑定课程或奇遇，可继续探索校园。"
	if place.get("evidence", "") == "official_poi":
		detail += "\n\n位置参考：中国科学技术大学官方校园地图公开点位。整校底图沿用官网布局；本次停靠点是附近道路，不代表已核准的真实楼门。"
	_open_panel(_simple_card(label, detail, func(): pass, "好"))

# ---------------- 奇遇 ----------------
func _youth_dialogue() -> void:
	var seen := bool(Game.state.get("events", {}).get("youth", false))
	Game.state["events"]["youth"] = true
	Game.save()
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_open_panel(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_top = -280
	box.offset_bottom = -80
	box.offset_left = 60
	box.offset_right = -60
	root.add_child(box)
	var col := AppUI.column(10)
	box.add_child(col)
	col.add_child(AppUI.label("少年班学院", 18, AppUI.GOLD))
	var line := AppUI.label("", 20, AppUI.INK)
	col.add_child(line)
	if not seen:
		col.add_child(AppUI.paragraph("（首访记录已写入探索日志）", 12, AppUI.MUTED))
	var row := AppUI.row(10)
	col.add_child(row)
	var text := str(Game.config.get("dialogue", ""))
	var shown := {"n": 0}
	var next := AppUI.button("继续")
	row.add_child(next)
	row.add_child(AppUI.button("关闭", func(): _dismiss_panel(root)))

	var tw := root.create_tween()
	tw.tween_method(func(v: int):
		shown.n = v
		line.text = text.substr(0, v)
	, 0, text.length(), 0.04 * text.length() + 0.2)
	next.pressed.connect(func():
		if shown.n < text.length():
			tw.kill()
			line.text = text
			shown.n = text.length()
		else:
			_dismiss_panel(root)
	)

func _song_event() -> void:
	var seen := bool(Game.state.get("events", {}).get("tunnel", false))
	Game.state["events"]["tunnel"] = true
	Game.save()
	var path := str(Game.config.get("school_song", ""))
	var msg := "校歌 ·《永恒的东风》\n\n"
	if SchoolSong.resolve(path) != null:
		msg += "音源已配置，可播放。"
	else:
		msg += "尚无可用音源。在菜单中选择你有权使用的《永恒的东风》本地录音，下次穿过隧道时就会播放。"
	msg += "\n\n" + ("首次到访已记录。" if not seen else "欢迎再次经过隧道。")
	_open_panel(_simple_card("东区与中区连接隧道", msg, func(): pass, "离开"))

func _experiment_intro() -> void:
	var done := bool(Game.state.get("experiment", {}).get("completed", false))
	if done:
		_open_panel(_simple_card("第一教学楼", "你已完成过单摆实验。\n\n可选择复习实验，或前往课程答题。", func():
			_open_experiment()
		, "复习实验", func():
			_open_course("physics")
		, "进入物理课"))
		return
	_open_panel(_simple_card("第一教学楼", "你路过第一教学楼，被助教一把拉进实验室：\n「正好缺个人，帮我做单摆测重力！」\n\n完成三组数据与三道思考题后，记录游戏内实验成绩 3.3。", func():
		_open_experiment()
	))

func _battle_intro() -> void:
	_open_panel(_simple_card("星轨试炼（虚构场景）", "三人小队对战恶龙。胜利可获星石与经验（每日首胜）。失败不扣星石，可重试。\n\n请选择难度：", func():
		_open_battle(true)
	, "教学战", func():
		_open_battle(false)
	, "标准战"))

# ---------------- 菜单 ----------------
func _open_menu() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_open_panel(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(420, 0)
	center.add_child(card)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(460,minf(660,get_viewport_rect().size.y-48))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(scroll)
	var col := AppUI.column(12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	col.add_child(AppUI.label("菜单", 24, AppUI.GOLD))
	col.add_child(AppUI.label("档案：%s" % str(Game.state.get("name", "")), 14, AppUI.MUTED))
	col.add_child(AppUI.label("星石：%d" % int(Game.state.get("stars", 0)), 14, AppUI.MUTED))

	var reduce := CheckButton.new()
	reduce.text = "减少动态效果"
	reduce.button_pressed = bool(Game.state.get("settings", {}).get("reduce_motion", false))
	reduce.toggled.connect(func(v: bool):
		Game.state["settings"]["reduce_motion"] = v
		Game.save()
	)
	col.add_child(reduce)

	var vol := HSlider.new()
	vol.min_value = 0
	vol.max_value = 100
	vol.value = 70
	col.add_child(AppUI.label("音量", 14, AppUI.MUTED))
	col.add_child(vol)
	vol.value_changed.connect(func(v: float): AudioServer.set_bus_volume_db(0, linear_to_db(clampf(v / 100.0, 0.0001, 1.0))))
	col.add_child(AppUI.button("选择校歌音源 ·《永恒的东风》",func():
		var picker := FileDialog.new()
		picker.title = "选择你有权使用的校歌录音（不上传；保留原文件位置）"
		picker.access = FileDialog.ACCESS_FILESYSTEM
		picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		picker.filters = PackedStringArray(["*.mp3,*.ogg,*.wav ; 校歌录音"])
		root.add_child(picker)
		picker.file_selected.connect(func(file: String):
			if SchoolSong.select(file): Game.notice("校歌已设置；下次穿过地下通道时播放。")
			else: Game.notice("无法读取该音源。请选择有效的 MP3、Ogg Vorbis 或 WAV（不超过 48 MiB）。")
			picker.queue_free())
		picker.canceled.connect(picker.queue_free)
		picker.popup_centered_ratio(.72)
	))
	col.add_child(AppUI.button("进入 Blender 立体校园" if legacy_campus else "切换到旧版校园（回退）",func():
		_dismiss_panel(root)
		var target_legacy = not legacy_campus
		Game.state["campus_render_mode"] = "legacy" if target_legacy else "blender"
		_replace_campus(LegacyCampusScene if target_legacy else CampusScene,target_legacy)
		Game.save()
	))
	col.add_child(AppUI.button("Blender 像素风 · 一教样板", func():
		_dismiss_panel(root)
		_open_blender_preview()
	))
	col.add_child(AppUI.button("Blender 像素风 · 中区三馆", func():
		_dismiss_panel(root)
		_open_blender_preview("middle_sports")
	))
	col.add_child(AppUI.button("Blender 像素风 · 高新生活区", func():
		_dismiss_panel(root)
		_open_blender_preview("hightech_living")
	))
	col.add_child(AppUI.button("Blender 像素风 · 高新完整校区", func():
		_dismiss_panel(root)
		_open_blender_preview("hightech_campus")
	))
	col.add_child(AppUI.button("Blender 像素风 · 中区完整校区", func():
		_dismiss_panel(root)
		_open_blender_preview("middle_campus")
	))
	col.add_child(AppUI.button("Blender 像素风 · 西区建筑与地景", func():
		_dismiss_panel(root)
		_open_blender_preview("west_campus")
	))
	col.add_child(AppUI.button("Blender 像素风 · 南区建筑与地景", func():
		_dismiss_panel(root)
		_open_blender_preview("south_campus")
	))
	col.add_child(AppUI.button("Blender 像素风 · 北区建筑与地景", func():
		_dismiss_panel(root)
		_open_blender_preview("north_campus")
	))
	col.add_child(AppUI.button("Blender 像素风 · 东区建筑与地景", func():
		_dismiss_panel(root)
		_open_blender_preview("east_campus")
	))
	col.add_child(AppUI.button("太湖路园区 · 运动场地样板", func():
		_dismiss_panel(root)
		_open_blender_preview("taihu_athletics")
	))
	col.add_child(AppUI.button("太湖路园区 · 化学材料 C 楼", func():
		_dismiss_panel(root)
		_open_blender_preview("taihu_chem_c")
	))

	col.add_child(AppUI.button("管理员 · 素材导入", func():
		_dismiss_panel(root)
		_open_panel(Admin.new())
	))
	col.add_child(AppUI.button("返回出生点", func():
		_dismiss_panel(root)
		if campus:
			campus.return_home()
	))
	col.add_child(AppUI.button("退出登录", func():
		_dismiss_panel(root)
		if campus:
			if campus.has_method("_save_position"): campus._save_position()
			campus.queue_free()
			campus = null
		if hud:
			hud.queue_free()
			hud = null
			labels.clear()
		_build_login()
	))
	col.add_child(AppUI.button("关闭", func(): _dismiss_panel(root)))

func _open_blender_preview(kind = "d201") -> void:
	if _overlay_valid(): return
	var scene = preload("res://scenes/BlenderSportsPreview.tscn") if kind == "middle_sports" else preload("res://scenes/BlenderPixelPreview.tscn")
	if kind == "hightech_living": scene = preload("res://scenes/BlenderHightechPreview.tscn")
	if kind == "hightech_campus": scene = preload("res://scenes/BlenderHightechCampus.tscn")
	if kind == "middle_campus": scene = preload("res://scenes/BlenderMiddleCampus.tscn")
	if kind == "west_campus": scene = preload("res://scenes/BlenderWestCampus.tscn")
	if kind == "south_campus": scene = preload("res://scenes/BlenderSouthCampus.tscn")
	if kind == "north_campus": scene = preload("res://scenes/BlenderNorthCampus.tscn")
	if kind == "east_campus": scene = preload("res://scenes/BlenderEastCampus.tscn")
	if kind == "taihu_athletics": scene = load("res://scenes/BlenderTaihuAthletics.tscn")
	if kind == "taihu_chem_c": scene = load("res://scenes/BlenderTaihuChemC.tscn")
	var preview = scene.instantiate()
	_open_panel(preview)

func _simple_card(title: String, body: String, on_ok: Callable, ok_text: String = "开始", on_alt: Callable = Callable(), alt_text: String = "") -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(600, 0)
	center.add_child(card)
	var col := AppUI.column(14)
	card.add_child(col)
	col.add_child(AppUI.label(title, 24, AppUI.GOLD))
	col.add_child(AppUI.paragraph(body, 15, AppUI.INK))
	var row := AppUI.row(12)
	col.add_child(row)
	if on_alt.is_valid() and not alt_text.is_empty():
		var alt_btn := AppUI.button(alt_text)
		alt_btn.pressed.connect(func() -> void:
			_dismiss_panel(root)
			on_alt.call()
		)
		row.add_child(alt_btn)
	var ok_btn := AppUI.button(ok_text)
	ok_btn.pressed.connect(func() -> void:
		_dismiss_panel(root)
		on_ok.call()
	)
	row.add_child(ok_btn)
	var close_btn := AppUI.button("关闭")
	close_btn.pressed.connect(func() -> void: _dismiss_panel(root))
	row.add_child(close_btn)
	return root

func _dismiss_panel(root: Control) -> void:
	if is_instance_valid(root):
		root.queue_free()
	if overlay == root:
		overlay = null
	if campus:
		campus.set_paused(false)

# ---------------- 新手引导 ----------------
func _show_guide() -> void:
	_open_panel(_simple_card(
		"欢迎来到校园",
		"· 默认进入六校区立体像素校园，按 M 在全图与步行之间切换\n· WASD / 方向键移动，Shift 奔跑；靠近路牌按 E 互动\n· 教学楼课程、纪要、少年班奇遇、肥西路招募和恶龙试炼已接入\n· 西区⟷中区走肥西路，中区⟷东区走地下通道\n· 北区 / 南区 / 高新区到校车站乘校车（含过场与黑屏抵达）\n\n校园仍在按官方插画细化，未逐栋现场测绘。\n新手任务：完成纪要引导与一次答题，可领 1000 星石。",
		func():
			Game.state["guided"] = true
			Game.save()
	,
		"开始探索"))

func _unhandled_input(event: InputEvent) -> void:
	if campus and campus.has_method("is_transit_busy") and campus.is_transit_busy(): return
	if event.is_action_pressed("ui_cancel"):
		if campus and campus.has_method("set_atlas") and campus.map_open and not _overlay_valid():
			campus.set_atlas(false)
			get_viewport().set_input_as_handled()
			return
		if overlay:
			_close_overlay()
		else:
			_open_menu()
