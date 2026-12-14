extends Node2D
## 场景内地点名牌 + 返回指引（规划书「地点有标签和返回指引」）。
##
## - 只给关键地点挂名字：major 标记的楼、课程/剧情/奇遇/交通口。
## - 名牌放在世界坐标里，按相机缩放反向缩放，屏幕上大小稳定。
## - 目标在视口内时标在建筑上方；被推出视口时贴到屏幕边缘并显示距离（米），
##   起到「往哪个方向走、还有多远」的指引作用。

const SHOW_RADIUS := 560.0      # 视口内显示范围（场景单位）
const GUIDE_RADIUS := 1600.0    # 视口外仍显示方向指引的范围
const MAX_LABELS := 6           # 同时最多显示几个，避免刷屏
const MAX_GUIDES := 3           # 贴边指引最多几条（否则会糊成一片）
const GUIDE_STEP := 26.0        # 贴边指引的错开间距（像素）
const UNITS_PER_METRE := 10.3333

const KEY_KINDS := ["course", "dialogue", "tunnel", "recruit", "battle", "notes", "experiment"]

var font: Font
var _items: Array = []
var _zoom := 1.0
var _player := Vector2.ZERO


func setup(places: Array) -> void:
	for child in get_children():
		child.queue_free()
	_items.clear()
	for place in places:
		var kind := str(place.get("kind", ""))
		var major := _truthy(place.get("major", false))
		var transport := _truthy(place.get("transport", false))
		var key: bool = major or kind in KEY_KINDS or transport
		if not key:
			continue
		var pos: Vector2 = place.get("local_position", Vector2.ZERO)
		var duplicated := false
		for item in _items:
			if item["pos"].distance_to(pos) < 90.0:
				duplicated = true
				break
		if duplicated:
			continue
		var label := Label.new()
		label.name = "Label_" + str(place.get("id", "x"))
		label.text = str(place.get("label", ""))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", Color("#f3f8f1"))
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		label.add_theme_constant_override("outline_size", 5)
		if font != null:
			label.add_theme_font_override("font", font)
		label.size = Vector2(180, 20)
		label.z_index = 60
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.set_meta("base_text", label.text)
		add_child(label)
		_items.append({"node": label, "pos": pos, "kind": kind, "key": key, "dot": null})

	# 关键地点脚下的落点标记
	for item in _items:
		var dot := Polygon2D.new()
		dot.name = "Dot_" + str(item["node"].name)
		dot.polygon = PackedVector2Array([
			Vector2(0, -5), Vector2(5, 0), Vector2(0, 5), Vector2(-5, 0)])
		dot.color = Color("#f2cc79") if item["kind"] in ["course", "dialogue", "recruit", "battle"] \
			else Color("#8fe0c4")
		dot.position = item["pos"]
		dot.z_index = 59
		add_child(dot)
		item["dot"] = dot
	update_player(_player, _zoom)


## 每帧由地图调用：刷新名牌位置、贴边与距离。
func update_player(pos: Vector2, zoom: float) -> void:
	_player = pos
	_zoom = maxf(zoom, 0.05)
	var inv := 1.0 / _zoom
	var viewport := get_viewport_rect().size
	var centre := viewport * 0.5
	# 底部留出操作栏的高度，右侧留出边距
	var margin := Vector2(150.0, 64.0)
	var bottom := viewport.y - 120.0
	var ranked := _items.duplicate()
	ranked.sort_custom(func(a, b): return a["pos"].distance_to(pos) < b["pos"].distance_to(pos))
	var used := 0
	var guides := 0
	for item in ranked:
		var node: Label = item["node"]
		var dot: Polygon2D = item["dot"]
		var at: Vector2 = item["pos"]
		var offset := at - pos
		var dist := offset.length()
		var screen := centre + offset * _zoom
		var inside := screen.x > margin.x and screen.x < viewport.x - margin.x \
			and screen.y > margin.y and screen.y < bottom
		var show := dist <= SHOW_RADIUS and used < MAX_LABELS
		var guided := false
		if not show and item["key"] and dist <= GUIDE_RADIUS \
				and used < MAX_LABELS and guides < MAX_GUIDES:
			show = true
			guided = true
		if not show:
			node.visible = false
			dot.visible = false
			continue
		used += 1
		var target := screen
		if guided or not inside:
			target = Vector2(
				clampf(screen.x, margin.x, viewport.x - margin.x),
				clampf(screen.y, margin.y, bottom))
		if guided:
			# 贴边的几条沿竖直方向错开，避免叠成一团
			target.y -= GUIDE_STEP * float(guides) / _zoom
			guides += 1
		# 从屏幕坐标反算回世界坐标（相机以玩家为中心）
		var world_at := pos + (target - centre) / _zoom
		node.visible = true
		node.scale = Vector2(inv, inv)
		node.position = world_at + Vector2(-90, -20) * inv
		var base := str(node.get_meta("base_text", ""))
		node.text = "%s  %d m" % [base, int(dist / UNITS_PER_METRE)] if guided else base
		dot.visible = not guided
		dot.scale = Vector2(inv, inv)


func set_visible_all(value: bool) -> void:
	visible = value


## 数据里 major 可能是 bool、字符串或缺失，统一判断。
func _truthy(raw: Variant) -> bool:
	if raw is bool:
		return raw
	if raw is int or raw is float:
		return float(raw) != 0.0
	return str(raw).strip_edges().to_lower() in ["true", "1", "yes"]
