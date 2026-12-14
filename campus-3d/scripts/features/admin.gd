extends Control
## 管理员素材导入工具（Godot 原生界面）
## 流程：选角色 → 导入海报/精灵 → 校验 → 动作预览 → 保存草稿 → 发布 / 回退
## 权限：本地管理工具；正式环境需服务端鉴权（当前为单机本地工具）。

signal closed

const FRAME := 64
const ACTION_ORDER := ["idle", "walk", "attack", "skill", "hit", "guard", "down", "victory"]
const ACTION_NAMES := {
	"idle": "待机", "walk": "行走", "attack": "攻击", "skill": "技能",
	"hit": "受击", "guard": "防御", "down": "倒下", "victory": "胜利",
}

var role_list: VBoxContainer
var detail: VBoxContainer
var status: Label
var preview: TextureRect
var preview_name: Label
var action_select: OptionButton
var frame_slider: HSlider
var frame_label: Label
var sprite_info: Label
var selected_id := ""
var preview_frames: Array = []
var preview_index := 0
var playing := false
var preview_timer := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color("0e1a24")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var title := AppUI.label("管理员 · 素材导入与发布", 24, AppUI.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var ver := AppUI.label("内容版本 v%d" % AssetDB.version(), 14, AppUI.MUTED)
	header.add_child(ver)
	header.add_child(AppUI.button("关闭", func(): closed.emit()))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	# 左：角色列表
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	body.add_child(left)
	var lcol := AppUI.column(8)
	left.add_child(lcol)
	lcol.add_child(AppUI.label("角色列表", 16, AppUI.INK))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lcol.add_child(scroll)
	role_list = AppUI.column(6)
	scroll.add_child(role_list)

	# 右：详情
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	var rcol := AppUI.column(10)
	right.add_child(rcol)

	preview_name = AppUI.label("请选择角色", 18, AppUI.INK)
	rcol.add_child(preview_name)

	# 预览区
	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 12)
	rcol.add_child(preview_row)

	var pv_box := PanelContainer.new()
	pv_box.custom_minimum_size = Vector2(280, 280)
	preview_row.add_child(pv_box)
	preview = TextureRect.new()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pv_box.add_child(preview)

	var ctrl := AppUI.column(6)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_row.add_child(ctrl)

	ctrl.add_child(AppUI.label("动作预览", 14, AppUI.MUTED))
	action_select = OptionButton.new()
	for a in ACTION_ORDER:
		action_select.add_item(ACTION_NAMES[a])
	action_select.selected = 0
	action_select.item_selected.connect(func(_i: int):
		_play_action(ACTION_ORDER[action_select.selected])
	)
	ctrl.add_child(action_select)

	frame_label = AppUI.label("帧 1 / 1", 13, AppUI.MUTED)
	ctrl.add_child(frame_label)
	frame_slider = HSlider.new()
	frame_slider.min_value = 0
	frame_slider.max_value = 0
	frame_slider.step = 1
	frame_slider.value_changed.connect(func(v: float):
		preview_index = int(v)
		_show_frame()
	)
	ctrl.add_child(frame_slider)

	var play_btn := AppUI.button("播放动作", func():
		playing = not playing
	)
	ctrl.add_child(play_btn)

	sprite_info = AppUI.label("未导入精灵", 12, AppUI.MUTED)
	sprite_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ctrl.add_child(sprite_info)

	detail = AppUI.column(8)
	rcol.add_child(detail)

	status = AppUI.label("", 13, AppUI.MUTED)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(status)

	_build_role_list()
	status.text = "选择左侧角色开始。素材写入 user://content/，不修改安装目录。"

func _build_role_list() -> void:
	for c in role_list.get_children():
		c.queue_free()
	for ch in Game.config.get("characters", []):
		var rid := str(ch.get("id", ""))
		var b := Button.new()
		var mark := "● " if AssetDB.has_entry(rid) else "○ "
		b.text = "%s%s（%s）" % [mark, str(ch.get("name", rid)), str(ch.get("rarity", ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _select(rid))
		role_list.add_child(b)

func _select(rid: String) -> void:
	selected_id = rid
	playing = false
	preview_frames = []
	preview_index = 0
	preview.texture = null
	for c in detail.get_children():
		c.queue_free()

	var ch := Game.character(rid)
	var shown := AssetDB.apply_override(ch)
	preview_name.text = "%s　%s" % [str(shown.get("name", rid)), str(ch.get("rarity", ""))]

	var e := AssetDB.entry(rid)
	var info := "配置名：%s\n素材库版本：%s\n" % [
		str(ch.get("name", rid)),
		("v%d" % int(e.get("version", 0))) if not e.is_empty() else "未发布",
	]
	detail.add_child(AppUI.paragraph(info, 13, AppUI.MUTED))

	# 海报
	var poster_path := AssetDB.poster_path(rid)
	if poster_path == "":
		poster_path = str(ch.get("poster", ""))
	detail.add_child(AppUI.label("海报：%s" % ("已加载" if poster_path != "" and FileAccess.file_exists(poster_path) else "未配置"), 13, AppUI.INK))

	# 精灵
	var sprite_path := AssetDB.sprite_path(rid)
	if sprite_path == "":
		sprite_path = str(ch.get("sprite", ""))
	if sprite_path != "" and FileAccess.file_exists(sprite_path):
		_load_sprite(sprite_path)
	else:
		sprite_info.text = "未导入精灵（使用内置默认动画）"
		_play_action("idle")

	# 操作按钮
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	detail.add_child(row1)
	row1.add_child(AppUI.button("导入海报…", func(): _pick("poster")))
	row1.add_child(AppUI.button("导入精灵…", func(): _pick("sprite")))

	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "展示名称（可留空）"
	var d := AssetDB.get_draft(rid)
	name_edit.text = str(d.get("display_name", ""))
	detail.add_child(name_edit)

	var mult_edit := LineEdit.new()
	mult_edit.placeholder_text = "技能倍率（如 1.6，可留空）"
	mult_edit.text = str(d.get("skill_mult", ""))
	detail.add_child(mult_edit)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	detail.add_child(row2)
	row2.add_child(AppUI.button("保存草稿", func():
		AssetDB.set_draft(rid, "display_name", name_edit.text.strip_edges())
		var m := mult_edit.text.strip_edges()
		if m != "" and m.is_valid_float():
			AssetDB.set_draft(rid, "skill_mult", float(m))
		status.text = "草稿已保存（%s）。发布后生效。" % rid
	))
	row2.add_child(AppUI.button("发布", func():
		AssetDB.set_draft(rid, "display_name", name_edit.text.strip_edges())
		var m2 := mult_edit.text.strip_edges()
		if m2 != "" and m2.is_valid_float():
			AssetDB.set_draft(rid, "skill_mult", float(m2))
		var r := AssetDB.publish(rid, name_edit.text.strip_edges(), float(m2) if m2.is_valid_float() else 0.0)
		if r.get("ok", false):
			status.text = "发布成功：v%d。重新登录后生效。" % int(r.get("version", 0))
			_build_role_list()
			_select(rid)
		else:
			status.text = "发布失败：" + str(r.get("error", "未知错误"))
	))

	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 8)
	detail.add_child(row3)
	row3.add_child(AppUI.button("回退上一版本", func():
		var r := AssetDB.rollback()
		if r.get("ok", false):
			status.text = "已回退到 v%d。" % int(r.get("version", 0))
			_build_role_list()
			_select(rid)
		else:
			status.text = "回退失败：" + str(r.get("error", ""))
	))
	row3.add_child(AppUI.button("清空草稿", func():
		AssetDB.clear_draft(rid)
		status.text = "已清空草稿。"
		_select(rid)
	))

func _pick(field: String) -> void:
	if selected_id == "":
		return
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.use_native_dialog = false
	dlg.filters = PackedStringArray(["*.png ; PNG"] if field == "sprite" else ["*.png, *.jpg, *.jpeg, *.webp ; 图片"])
	dlg.file_selected.connect(func(path: String) -> void:
		if field == "sprite":
			var v := AssetDB.validate_sprite(path)
			if not v.get("ok", false):
				status.text = "校验失败：" + str(v.get("error", ""))
				return
			status.text = "精灵校验通过：%d×%d（%d 列 × %d 行）" % [v.width, v.height, v.cols, v.rows]
		else:
			var v2 := AssetDB.validate_image(path)
			if not v2.get("ok", false):
				status.text = "校验失败：" + str(v2.get("error", ""))
				return
			status.text = "海报校验通过：%d×%d" % [v2.width, v2.height]
		AssetDB.set_draft(selected_id, field, path)
		status.text += "　已加入草稿"
		if field == "sprite":
			_load_sprite(path)
		_select(selected_id)
	)
	add_child(dlg)
	dlg.popup_centered_ratio(0.7)

func _load_sprite(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		sprite_info.text = "精灵加载失败"
		return
	var tex := ImageTexture.create_from_image(img)
	preview_frames = []
	var cols := img.get_width() / FRAME
	var rows := img.get_height() / FRAME
	sprite_info.text = "精灵：%d×%d（%d 列 × %d 行）\n每帧 64×64" % [img.get_width(), img.get_height(), cols, rows]
	_sprite_tex = tex
	_sprite_cols = cols
	_sprite_rows = rows
	_play_action(ACTION_ORDER[action_select.selected])

var _sprite_tex: Texture2D = null
var _sprite_cols := 0
var _sprite_rows := 0

func _play_action(action: String) -> void:
	if _sprite_tex == null:
		preview.texture = null
		frame_slider.max_value = 0
		frame_label.text = "无预览"
		return
	var row := ACTION_ORDER.find(action)
	if row < 0 or row >= _sprite_rows:
		row = 0
	var count := int(AssetDB.SPRITE_ACTIONS.get(action, 4))
	count = mini(count, _sprite_cols)
	preview_frames = []
	for i in range(count):
		var at := AtlasTexture.new()
		at.atlas = _sprite_tex
		at.region = Rect2(i * FRAME, row * FRAME, FRAME, FRAME)
		preview_frames.append(at)
	preview_index = 0
	frame_slider.max_value = maxi(0, count - 1)
	frame_slider.value = 0
	_show_frame()

func _show_frame() -> void:
	if preview_frames.is_empty():
		return
	preview_index = clampi(preview_index, 0, preview_frames.size() - 1)
	preview.texture = preview_frames[preview_index]
	frame_label.text = "帧 %d / %d" % [preview_index + 1, preview_frames.size()]

func _process(delta: float) -> void:
	if not playing or preview_frames.is_empty():
		return
	preview_timer += delta
	if preview_timer >= 0.12:
		preview_timer = 0.0
		preview_index = (preview_index + 1) % preview_frames.size()
		frame_slider.value = preview_index
		_show_frame()
