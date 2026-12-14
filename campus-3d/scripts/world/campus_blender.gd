extends Node2D
## Playable adapter over the same independently authored meshes used by art QA.
## Legacy positions stay in their original coordinate system and are not reused.
signal visit(place: Dictionary)
signal moved(position: Vector3)

const FIELD_THEME := preload("res://scripts/world/campus_pixel_theme.gd")
const CONFIG = "res://data/blender_models/campus_gameplay.json"
const CINEMATIC = preload("res://scripts/world/campus_travel_cinematic.gd")
var config: Dictionary
var regions: Dictionary
var transit: Dictionary
var region: Dictionary = {}
var preview: Control
var player: CharacterBody3D
var markers: Array = []
var paused = false
var map_open = true
var travel_active = false
var station_menu_open = false
var trip: Dictionary = {}
var trip_committed = false
var last_gate = ""
var active_marker: Dictionary = {}
var selected_marker: Dictionary = {}
var directory = preload("res://scripts/world/campus_atlas_directory.gd").new()
var guide = preload("res://scripts/world/campus_wayfinder.gd").new()
const PAGE_SIZE = 8
var directory_mode = "marker"
var directory_page = 0
var results: Array[Dictionary] = []
var experiment_approached = false
var save_timer = 0.0
var ui: Control
var title: Label
var status: Label
var atlas: PanelContainer
var atlas_list: VBoxContainer
var atlas_scroll: ScrollContainer
var atlas_search: LineEdit
var atlas_count: Label
var atlas_trip: Label
var atlas_pages: HBoxContainer
var prev_page: Button
var next_page: Button
var atlas_clear: Button
var atlas_inspect: Button
var building_tab: Button
var marker_tab: Button
var map_dots: Control
var lens_selector: OptionButton
var view_toggle: Button
var orbit_hint: Label
var orbit_dragging := false
var route_ribbon
var station_root: Control
var station_choices: VBoxContainer
var transit_layer: CanvasLayer
var travel_control: Control
var song_player: AudioStreamPlayer

func _ready() -> void:
	config = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	regions = config.regions
	transit = JSON.parse_string(FileAccess.get_file_as_string("res://data/reconstruction/campus_transit.json"))
	directory.configure(regions,transit.bus_routes)
	_build_ui()
	get_viewport().size_changed.connect(_resize_view)
	var saved = str(Game.state.get("blender_campus_region",Game.state.get("full_campus_region","east")))
	switch_region(saved if regions.has(saved) else "east",false)
	set_atlas(true)

func source_to_world(raw: Array) -> Vector3:
	var p: Dictionary = preview.data.reference_projection
	var x = (float(raw[0])-float(p.origin[0]))*float(p.unit)
	var y = (float(raw[1])-float(p.origin[1]))*float(p.unit)
	var r: Array = p.right
	var u: Array = p.up
	var det = float(r[0])*-float(u[1])-float(r[1])*-float(u[0])
	return Vector3((-float(u[1])*x-float(r[1])*y)/det,0,-(float(u[0])*x+float(r[0])*y)/det)

func _point_in_polygon(point: Vector2, raw: Array) -> bool:
	var polygon = PackedVector2Array()
	for p in raw: polygon.append(Vector2(p[0],p[1]))
	return Geometry2D.is_point_in_polygon(point,polygon)

func _edge_distance(point: Vector2, raw: Array) -> float:
	var closest = INF
	for i in range(raw.size()):
		var a = Vector2(raw[i][0],raw[i][1])
		var b = Vector2(raw[(i+1)%raw.size()][0],raw[(i+1)%raw.size()][1])
		closest = minf(closest,point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b)))
	return closest

func is_walkable(at: Vector3) -> bool:
	if not at.is_finite(): return false
	var point = Vector2(at.x,-at.z)
	if not _point_in_polygon(point,preview.data.ground_polygon): return false
	if _edge_distance(point,preview.data.ground_polygon) < .65: return false
	if preview.tunnel != null and preview.tunnel.blocks(at): return false
	if preview.FIELD_FIXTURES.blocks(preview.data.get("sports_obstacles",[]),at): return false
	for part in preview.data.parts:
		if _point_in_polygon(point,part.polygon) or _edge_distance(point,part.polygon) < .65: return false
	for water in preview.data.get("water",[]):
		if not _point_in_polygon(point,water.polygon) and _edge_distance(point,water.polygon) >= .65: continue
		var on_bridge = false
		for bridge in preview.data.get("water_crossings",[]):
			if _point_in_polygon(point,bridge): on_bridge = true
		if not on_bridge: return false
	for tree in preview.data.trees:
		if point.distance_to(Vector2(tree[0],tree[1])) < 0.8: return false
	for marker in regions[region.id].markers:
		if marker.get("mode","") == "tunnel" or marker.kind=="avenue": continue
		var local = at-source_to_world(marker.position)
		if absf(local.x-.9) < .875 and absf(local.z) < .31: return false
		if marker.kind == "bus":
			if absf(local.x)<1.85 and absf(local.z+2.1)<.5: return false
			for offset in [-2.2,2.2]:
				if absf(local.x-offset)<.315 and absf(local.z+1.8)<.315: return false
	return true

func switch_region(id: String, save_current = true, arrival_id = "") -> bool:
	if not regions.has(id) or paused: return false
	var scene = load(str(regions[id].scene)) as PackedScene
	if scene == null: return false
	var candidate = scene.instantiate()
	if save_current and is_instance_valid(preview): _save_position()
	var old = preview
	preview = candidate
	add_child(preview)
	move_child(preview,0)
	# A Control below a Node2D has no parent rectangle for full-rect anchors.
	# Size it from the actual window; otherwise the imported world renders at 0x0.
	preview.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_resize_view()
	preview.get_node("PreviewControls").hide()
	_setup_walk_lens()
	preview.set_process_unhandled_key_input(false)
	# The adapter supplies interactions; it does not run the preview's E handler.
	preview.hint.hide()
	player = preview.character
	route_ribbon = preload("res://scripts/world/campus_ground_route.gd").new()
	preview.world.add_child(route_ribbon)
	region = {"id":id,"label":regions[id].label}
	markers = regions[id].markers.duplicate(true)
	active_marker = {}
	selected_marker = {}
	last_gate = ""
	experiment_approached = false
	var desired = _entry_platform(preview.design_position(preview.data.spawn))
	var saved = Game.state.get("blender_campus_positions",{}).get(id,[])
	if saved is Array and saved.size()==2 and (saved[0] is float or saved[0] is int) and (saved[1] is float or saved[1] is int):
		var value = Vector3(float(saved[0]),0,float(saved[1]))
		if is_walkable(value):
			desired = value
			# Loading a save on the slope must not initiate a second trip.
			if preview.tunnel != null and not preview.tunnel.cleared_entry(value,config.tunnel_entry):
				last_gate = preview.tunnel.gate_id
	if not arrival_id.is_empty():
		for marker in markers:
			if marker.id != arrival_id: continue
			desired = marker_position(marker)
			if marker.kind=="bus": desired=_entry_platform(desired)
			if marker.has("arrival_toward"):
				var offset = float(config.tunnel_entry.arrival_offset) if marker.get("mode","") == "tunnel" else 4.5
				desired = desired.move_toward(source_to_world(marker.arrival_toward),offset)
			last_gate = arrival_id
			break
	if not is_walkable(desired): desired = _entry_platform(preview.design_position(preview.data.spawn))
	if preview.tunnel != null: desired.y = preview.tunnel.foot_height(desired)
	player.position = desired+Vector3.UP*0.2
	player.velocity = Vector3.ZERO
	preview.previous_position = player.position
	_build_marker_models()
	_frame_entry(desired,arrival_id)
	if is_instance_valid(old):
		remove_child(old)
		old.queue_free()
	title.text = region.label+" · "+str(preview.data.buildings.size())+" 栋建筑"
	guide.prepare(self)
	selected_marker = guide.leg
	atlas_search.clear()
	directory_page = 0
	_refresh_atlas()
	# Restore the new campus framing, not the previous campus close-up.
	preview.set_overview(map_open)
	_sync_guidance()
	_update_lock()
	return true

func _entry_platform(base: Vector3) -> Vector3:
	# The sign is the interaction target, not the place a passenger stands.
	# Offset a fresh spawn only if it coincides with this exact station. Saved
	# player positions, building entrances and tunnel exits are left alone.
	var station:=_station()
	if station.is_empty() or base.distance_to(marker_position(station))>.5: return base
	for offset in config.get("station_alighting_offsets_xz",[]):
		var candidate:=base+Vector3(float(offset[0]),0,float(offset[1]))
		if candidate.distance_to(marker_position(station))<float(config.interaction_radius) and is_walkable(candidate):
			return candidate
	return base

func _frame_entry(at: Vector3, arrival_id: String = "") -> void:
	# One initial heading only. Do not steer the orbit as the player walks.
	# Face a campus landmark/exit instead of using the illustration projection
	# (the latter points out of several campuses and through the dining facade).
	var local: Dictionary = regions[region.id]
	var focus: Array = local.get("entry_look_toward",[])
	var station := _station()
	var at_station := not station.is_empty() and at.distance_to(marker_position(station))<float(config.interaction_radius)
	if at_station: focus=local.get("station_look_toward",focus)
	for marker in markers:
		if not arrival_id.is_empty() and marker.id==arrival_id and marker.has("arrival_toward"):
			focus=marker.arrival_toward
	if focus.size()!=2: return
	var towards: Vector3 = source_to_world(focus)-at
	towards.y=0
	if towards.length_squared()<.01: return
	towards=towards.normalized()
	# Search a small fan around the landmark. Use the real shelter geometry's
	# footprint (including its canopy above the benches) as a framing exclusion,
	# not as an invisible obstacle for the student.
	var best_dir:=towards
	var best_score:=-INF
	preview.follow.entry_choices.clear()
	preview.follow.entry_origin=at
	var angles: Array=[0,-25,25,-50,50,-75,75,-105,105,-140,140,180]
	if at_station:
		# A narrow diagonal can be the only route that clears both the sign
		# at the player's shoulder and the bench behind it.
		angles=[0]
		for i in range(1,12): angles.append_array([-15*i,15*i])
		angles.append(180)
	for degrees in angles:
		var dir:=towards.rotated(Vector3.UP,deg_to_rad(float(degrees)))
		var score:=4.0*dir.dot(towards)
		if not is_walkable(at+dir*1.15): score-=8
		for step in [1.0,2.0,3.0,4.0,4.7]:
			var back: Vector3=at-dir*float(step)
			if not is_walkable(back): score-=3
			if at_station:
				var near_shelter: Vector3=back-marker_position(station)
				if absf(near_shelter.x)<2.85 and near_shelter.z> -3.2 and near_shelter.z< -.55: score-=6
		if score>best_score:
			best_score=score
			best_dir=dir
		preview.follow.entry_choices.append({"dir":dir,"score":score,"station_exit":at_station})
	preview.student_body.face(best_dir)
	preview.follow.recenter(preview.student_body)

func marker_position(marker: Dictionary) -> Vector3:
	return source_to_world(marker.position)

func _resize_view() -> void:
	var window_size = get_viewport_rect().size
	if is_instance_valid(preview):
		preview.position = Vector2.ZERO
		preview.size = window_size
	if is_instance_valid(ui): ui.size = window_size
	if is_instance_valid(atlas_scroll):
		atlas_scroll.custom_minimum_size.y = clampf(window_size.y-568,90,320)
	_layout_display()

func _layout_display() -> void:
	if not is_instance_valid(preview): return
	var display: TextureRect = preview.get_node("NearestPixelDisplay")
	display.offset_left = 384 if map_open else 0
	display.offset_top = 66 if map_open else 0
	if is_instance_valid(map_dots):
		var rect = display.get_global_rect()
		var render_size = Vector2(preview.viewport.size)
		var drawn = render_size*minf(rect.size.x/render_size.x,rect.size.y/render_size.y)
		map_dots.position = rect.get_center()-drawn*.5-ui.global_position
		map_dots.size = drawn
		map_dots.queue_redraw()

func _contact(parent: Node3D, at: Vector3, dimensions: Vector3) -> void:
	var body:=StaticBody3D.new()
	var collider:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=dimensions
	collider.shape=shape
	body.position=at
	body.add_child(collider)
	parent.add_child(body)

func _fixture(parent: Node3D, id: String, at:=Vector3.ZERO) -> void:
	var item:=MeshInstance3D.new()
	item.mesh=preview.spring.meshes[id]
	item.name=id
	item.position=at
	parent.add_child(item)

func _lettering(parent: Node3D, words: String, at: Vector3, reverse: bool, size_m: float) -> void:
	var lettering:=Label3D.new()
	lettering.text=words
	lettering.font_size=60
	lettering.outline_size=0
	lettering.modulate=Color("fff4d6")
	lettering.pixel_size=size_m/60.0
	lettering.position=at
	lettering.double_sided=false
	lettering.rotation.y=PI if reverse else 0.0
	lettering.visibility_range_end=50
	parent.add_child(lettering)

func _build_marker_models() -> void:
	for marker in markers:
		if marker.get("mode","")=="tunnel" or marker.kind=="avenue": continue
		var root:=Node3D.new()
		root.name="GameplayApproach_"+str(marker.id)
		root.position=marker_position(marker)
		preview.world.add_child(root)
		_fixture(root,"Wayfinder",Vector3(.9,0,0))
		_contact(root,Vector3(.9,.8,0),Vector3(.14,1.6,.14))
		_contact(root,Vector3(.9,1.65,0),Vector3(1.25,.6,.12))
		var title_text:=str(marker.label).get_slice("·",0).strip_edges()
		for dir in [-1,1]:
			_lettering(root,title_text,Vector3(.9,1.721,.060*dir),dir<0,minf(.16,1.08/title_text.length()))
			_lettering(root,"USTC    /    "+str(region.label),Vector3(.9,1.532,.062*dir),dir<0,.081)
		if marker.kind=="bus":
			_fixture(root,"WaitingPavilion")
			for offset in [-2.2,2.2]:
				_contact(root,Vector3(offset,1.25,-1.8),Vector3(.13,2.5,.13))
			_contact(root,Vector3(0,.265,-2.1),Vector3(3.2,.53,.5))
			for dir in [-1,1]:
				_lettering(root,"科大校车    /    CAMPUS SHUTTLE",Vector3(0,2.469,-1.8+1.19*dir),dir<0,.116)

func _build_ui() -> void:
	ui = Control.new()
	ui.theme = FIELD_THEME.create()
	ui.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	map_dots = preload("res://scripts/world/campus_blender_markers.gd").new()
	map_dots.campus = self
	ui.add_child(map_dots)
	var panel = PanelContainer.new()
	panel.position = Vector2(24,66)
	panel.custom_minimum_size.x = 350
	panel.add_theme_stylebox_override("panel",FIELD_THEME.panel())
	ui.add_child(panel)
	var col = AppUI.column(5)
	panel.add_child(col)
	title = AppUI.label("校园",20,Color("ffd182"))
	col.add_child(title)
	status = AppUI.label("WASD / 方向键移动 · Shift 奔跑 · E 互动 · M 全图",14,Color("d4ede6"))
	col.add_child(status)
	var row = AppUI.row(8)
	col.add_child(row)
	row.add_child(AppUI.button("全图 / 步行 M",func(): set_atlas(not map_open)))
	row.add_child(AppUI.button("寻找校车站",func():
		set_atlas(true)
		for marker in markers:
			if marker.kind == "bus": _select_marker(marker)))
	row.add_child(AppUI.button("回本区起点",return_home))
	view_toggle = AppUI.button("视角：俯视 · C 切换",func(): _choose_perspective(not preview.third_person))
	view_toggle.focus_mode = Control.FOCUS_NONE
	col.add_child(view_toggle)
	orbit_hint = AppUI.label("右键拖动或 J / L 环顾 · 滚轮远近 · R 回正",13,Color("a9dcd2"))
	col.add_child(orbit_hint)
	lens_selector = OptionButton.new()
	lens_selector.name = "WalkingViewDistance"
	lens_selector.focus_mode = Control.FOCUS_NONE
	lens_selector.tooltip_text = "滚轮调远近，或按 V 循环切换。仅改变镜头，不改变人物大小。"
	lens_selector.item_selected.connect(_choose_walk_lens)
	col.add_child(lens_selector)
	atlas = PanelContainer.new()
	atlas.position = Vector2(24,196)
	atlas.custom_minimum_size = Vector2(350,0)
	atlas.add_theme_stylebox_override("panel",FIELD_THEME.panel())
	ui.add_child(atlas)
	var stack = AppUI.column(7)
	atlas.add_child(stack)
	stack.add_child(AppUI.label("校园导览",19,Color("ffd182")))
	atlas_search = LineEdit.new()
	atlas_search.name = "CampusDirectorySearch"
	atlas_search.placeholder_text = "搜索六校区：楼名、楼号、校车站…"
	atlas_search.clear_button_enabled = true
	atlas_search.custom_minimum_size.y = 36
	atlas_search.text_changed.connect(func(_text):
		directory_page = 0
		_refresh_atlas())
	atlas_search.text_submitted.connect(func(_text):
		if not results.is_empty(): _choose_entry(results[directory_page*PAGE_SIZE]))
	stack.add_child(atlas_search)
	var filters = AppUI.row(6)
	stack.add_child(filters)
	marker_tab = AppUI.button("本区互动",func(): _directory_filter("marker"))
	building_tab = AppUI.button("本区建筑",func(): _directory_filter("building"))
	for tab in [marker_tab,building_tab]:
		tab.custom_minimum_size.y = 32
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filters.add_child(tab)
	atlas_count = AppUI.label("",13,Color("a9dcd2"))
	stack.add_child(atlas_count)
	atlas_scroll = ScrollContainer.new()
	atlas_scroll.custom_minimum_size = Vector2(318,200)
	atlas_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(atlas_scroll)
	atlas_list = AppUI.column(6)
	atlas_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atlas_scroll.add_child(atlas_list)
	atlas_pages = AppUI.row(7)
	stack.add_child(atlas_pages)
	prev_page = AppUI.button("上一页",func(): _directory_turn(-1))
	next_page = AppUI.button("下一页",func(): _directory_turn(1))
	for button in [prev_page,next_page]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 30
		atlas_pages.add_child(button)
	atlas_trip = AppUI.paragraph("",13,Color("c3e2d9"))
	stack.add_child(atlas_trip)
	var actions = AppUI.row(6)
	stack.add_child(actions)
	var depart:=AppUI.button("开始步行 · M",func(): set_atlas(false))
	depart.add_theme_stylebox_override("normal",FIELD_THEME.frame(Color("21645f"),Color("57a995")))
	actions.add_child(depart)
	atlas_inspect = AppUI.button("查看楼体",_inspect_guide_building)
	actions.add_child(atlas_inspect)
	atlas_clear = AppUI.button("取消指引",_clear_guide)
	actions.add_child(atlas_clear)
	transit_layer = CanvasLayer.new()
	transit_layer.layer = 20
	add_child(transit_layer)
	station_root = Control.new()
	station_root.theme = ui.theme
	station_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	transit_layer.add_child(station_root)
	var dim = ColorRect.new()
	dim.color = Color(0.02,0.05,0.07,0.88)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	station_root.add_child(dim)
	var center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	station_root.add_child(center)
	var card = PanelContainer.new()
	card.custom_minimum_size = Vector2(520,0)
	center.add_child(card)
	var station_col = AppUI.column(12)
	card.add_child(station_col)
	station_col.add_child(AppUI.label("校车站 · 选择目的地",26,AppUI.GOLD))
	station_choices = AppUI.column(10)
	station_col.add_child(station_choices)
	station_col.add_child(AppUI.paragraph("免费游戏线路 · 乘车后播放校车过场\n东、中、西区之间经肥西路或地下通道步行。",14,AppUI.MUTED))
	station_col.add_child(AppUI.button("暂不上车 · Esc",close_station_menu))
	station_root.hide()

func _refresh_atlas() -> void:
	for node in atlas_list.get_children():
		atlas_list.remove_child(node)
		node.queue_free()
	var query = atlas_search.text.strip_edges()
	results = directory.find_entries(region.id,query,directory_mode)
	var pages = maxi(1,ceili(float(results.size())/PAGE_SIZE))
	directory_page = clampi(directory_page,0,pages-1)
	marker_tab.disabled = query.is_empty() and directory_mode == "marker"
	building_tab.disabled = query.is_empty() and directory_mode == "building"
	atlas_count.text = ("%s · %d 项" % ["全校搜索" if not query.is_empty() else str(region.label),results.size()])
	if pages > 1: atlas_count.text += "　%d / %d 页"%[directory_page+1,pages]
	atlas_pages.visible = pages > 1
	prev_page.disabled = directory_page == 0
	next_page.disabled = directory_page+1 >= pages
	atlas_scroll.scroll_vertical = 0
	for i in range(directory_page*PAGE_SIZE,mini(results.size(),(directory_page+1)*PAGE_SIZE)):
		var entry = results[i]
		var text: String = entry.label
		if not query.is_empty():
			text = str(regions[entry.region].label)+" · "+text
		var button = AppUI.button(text, _choose_entry.bind(entry))
		button.clip_text = true
		button.tooltip_text = text+("（建筑外观）" if entry.type == "building" else "（互动地点）")
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_stylebox_override("normal",FIELD_THEME.frame(Color("1c3c4b"),Color("254855"),10,4))
		button.custom_minimum_size.y = 33
		atlas_list.add_child(button)
	if results.is_empty():
		atlas_list.add_child(AppUI.paragraph("没有匹配的地点。可以试试「食堂」或「校车站」。",14,Color("ebdfc6")))

func _directory_filter(mode: String) -> void:
	directory_mode = mode
	directory_page = 0
	atlas_search.clear()
	_refresh_atlas()

func _directory_turn(step: int) -> void:
	directory_page += step
	_refresh_atlas()

func _choose_entry(entry: Dictionary) -> void:
	if paused or is_transit_busy(): return
	guide.destination = entry
	guide.prepare(self)
	selected_marker = guide.leg
	atlas_search.release_focus()
	_frame_guide()
	_sync_guidance()

func _clear_guide() -> void:
	guide.clear()
	selected_marker = {}
	set_atlas(true)

func _sync_guidance() -> void:
	route_ribbon.rebuild(self)
	var local_building = ""
	if not guide.destination.is_empty() and guide.destination.region == region.id:
		for building in preview.data.buildings:
			if building.id == guide.destination.id:
				local_building = str(building.id)
				break
	map_dots.highlight_building(local_building)
	map_dots.queue_redraw()
	atlas_inspect.disabled = local_building.is_empty()
	atlas_inspect.text = "查看楼体"
	atlas_clear.disabled = guide.destination.is_empty()
	if guide.destination.is_empty():
		atlas_trip.text = "蓝点是你，金点可互动。选择地点后显示步行路线。"
		status.text = "选择地点查看路线" if map_open else "WASD / 方向键移动 · Shift 奔跑 · E 互动 · M 全图"
		return
	var target = str(regions[guide.destination.region].label)+" · "+str(guide.destination.label)
	var next = guide.hint(self)
	if not guide.next_region.is_empty():
		next = ("去校车站乘车 → " if guide.leg.kind == "bus" else "走连接通道 → ")+str(regions[guide.next_region].label)
	if guide.points.is_empty(): next = "没有已核实的可走路线"
	atlas_trip.text = "目的地："+target+"\n"+next
	if guide.leg.get("kind","") == "building" and not guide.points.is_empty():
		atlas_trip.text += "（楼外落点，不代表楼门）"
	status.text = ("已选择目的地 · 青线为当前步行段" if not guide.points.is_empty() else "暂未找到路线 · 请移到开阔处") if map_open else guide.hint(self)

func _inspect_guide_building() -> void:
	if not map_open or atlas_inspect.disabled: return
	if atlas_inspect.text == "查看楼体":
		preview._focus_building(str(guide.destination.id))
		atlas_inspect.text = "查看路线"
	else:
		_frame_guide()
		atlas_inspect.text = "查看楼体"
	route_ribbon.rebuild(self)
	map_dots.queue_redraw()

func _frame_guide() -> void:
	if not map_open or guide.leg.is_empty(): return
	if guide.points.is_empty():
		if guide.leg.kind == "building": preview._focus_building(guide.leg.id)
		else:
			var at = marker_position(guide.leg)
			preview.style.overview_focus = [at.x,0,at.z]
			preview.style.overview_size = 65.0
			preview.set_overview(true)
		return
	var right: Vector3 = preview.projection_axis
	var up: Vector3 = preview.look_direction.cross(right).normalized()
	var center: Vector3 = (guide.points[0]+guide.points[-1])*.5
	var horizontal = 0.0
	var vertical = 0.0
	for p in guide.points:
		horizontal = maxf(horizontal,absf((p-center).dot(right)))
		vertical = maxf(vertical,absf((p-center).dot(up)))
	preview.style.overview_focus = [center.x,0,center.z]
	preview.style.overview_size = maxf(65,maxf(horizontal/1.6,vertical)*2.35+10)
	preview.set_overview(true)

func _select_marker(marker: Dictionary) -> void:
	_choose_entry({"region":region.id,"type":"marker","id":marker.id,"label":marker.label})

func _setup_walk_lens() -> void:
	var prefs = Game.state.get("settings",{})
	var saved = str(prefs.get("campus_walk_lens","")) if prefs is Dictionary else ""
	preview.set_walk_lens(saved)
	preview.set_third_person(prefs is Dictionary and prefs.get("campus_view_mode","overhead")=="follow")
	lens_selector.clear()
	for lens in preview.walk_lenses.lenses:
		lens_selector.add_item("步行镜头：%s　· V / 滚轮"%lens.label)
		var i = lens_selector.item_count-1
		lens_selector.set_item_metadata(i,lens.id)
		if lens.id == preview.walk_lens_id: lens_selector.select(i)
	_refresh_view_controls()

func _refresh_view_controls() -> void:
	orbit_dragging = false
	view_toggle.visible = not map_open
	view_toggle.text = "视角：第三人称 · C 切换" if preview.third_person else "视角：俯视 · C 切换"
	lens_selector.visible = not map_open and not preview.third_person
	orbit_hint.visible = not map_open and preview.third_person

func _choose_perspective(following: bool) -> void:
	if map_open or paused or is_transit_busy() or not is_instance_valid(preview): return
	preview.set_third_person(following)
	_refresh_view_controls()
	if not Game.state.get("settings") is Dictionary: Game.state["settings"] = {}
	Game.state.settings["campus_view_mode"] = "follow" if following else "overhead"
	Game.save()

func _choose_walk_lens(index: int) -> void:
	if map_open or paused or is_transit_busy() or preview.third_person or index < 0 or index >= lens_selector.item_count: return
	var id = str(lens_selector.get_item_metadata(index))
	if preview.walk_lens_id == id: return
	preview.set_walk_lens(id)
	lens_selector.select(index)
	if not Game.state.get("settings") is Dictionary: Game.state["settings"] = {}
	Game.state.settings["campus_walk_lens"] = id
	Game.save()

func set_atlas(value: bool) -> void:
	if paused or is_transit_busy() or not is_instance_valid(preview): return
	map_open = value
	_refresh_view_controls()
	atlas.visible = value
	if not value: atlas_search.release_focus()
	if value:
		preview.style.overview_focus = preview.campus_focus.duplicate()
		preview.style.overview_size = preview.campus_overview_size
	preview.set_overview(value)
	_sync_guidance()
	_layout_display()
	_update_lock()

func set_paused(value: bool) -> void:
	paused = value
	ui.visible = not value
	_update_lock()

func _update_lock() -> void:
	if not is_instance_valid(preview): return
	preview.input_enabled = not (paused or map_open or is_transit_busy())
	preview.set_physics_process(preview.input_enabled)
	if not preview.input_enabled:
		orbit_dragging = false
		player.velocity = Vector3.ZERO

func is_transit_busy() -> bool:
	return travel_active or station_menu_open

func return_home() -> void:
	if paused or is_transit_busy(): return
	set_atlas(false)
	player.position = _entry_platform(preview.design_position(preview.data.spawn))+Vector3.UP*0.2
	player.velocity = Vector3.ZERO
	preview.previous_position = player.position
	_frame_entry(player.position)
	if not guide.destination.is_empty(): guide.prepare(self)
	_save_position()

func focus_d201() -> void:
	if paused or is_transit_busy(): return
	set_atlas(true)
	if region.id != "east":
		Game.notice("教一位于东区，请先经通道或校车抵达东区。")
		return
	for marker in markers:
		if marker.id == "p10620": _select_marker(marker)

func _save_position(skip_unchanged := false) -> void:
	if region.is_empty() or not is_instance_valid(player): return
	if not Game.state.has("blender_campus_positions"): Game.state["blender_campus_positions"] = {}
	var last = Game.state.blender_campus_positions.get(region.id,[])
	if skip_unchanged and Game.state.get("blender_campus_region","") == region.id and last is Array and last.size()==2:
		if last[0] is float or last[0] is int:
			if last[1] is float or last[1] is int:
				if Vector2(last[0],last[1]).distance_squared_to(Vector2(player.position.x,player.position.z)) < .0001: return
	Game.state.blender_campus_positions[region.id] = [player.position.x,player.position.z]
	Game.state["blender_campus_region"] = region.id
	Game.save()

func _distance(marker: Dictionary) -> float:
	var at = marker_position(marker)
	return Vector2(at.x,at.z).distance_to(Vector2(player.position.x,player.position.z))

func _tunnel_marker(marker: Dictionary) -> bool:
	return marker.get("mode","") == "tunnel"

func _in_reach(marker: Dictionary, automatic: bool) -> bool:
	if _tunnel_marker(marker):
		return preview.tunnel != null and preview.tunnel.may_enter(player.position,automatic,config.tunnel_entry)
	return _distance(marker) < float(config.gate_trigger_radius if automatic else config.interaction_radius)

func _process(delta: float) -> void:
	if not is_instance_valid(player) or paused or map_open or is_transit_busy(): return
	save_timer += delta
	if save_timer >= 3:
		save_timer = 0
		_save_position(true)
	active_marker = {}
	var nearest = INF
	for marker in markers:
		var distance = _distance(marker)
		if distance < nearest and (not _tunnel_marker(marker) or _in_reach(marker,false)):
			nearest = distance
			active_marker = marker
		if marker.id == last_gate:
			if (_tunnel_marker(marker) and preview.tunnel.cleared_entry(player.position,config.tunnel_entry)) or (not _tunnel_marker(marker) and distance > 6):
				last_gate = ""
			continue
		if marker.kind == "gate" and _in_reach(marker,true):
			request_gate(marker.id)
			return
		if marker.id == "p10620" and distance < 2.4 and not experiment_approached and not bool(Game.state.get("experiment",{}).get("completed",false)):
			experiment_approached = true
			visit.emit(marker)
			return
	guide.update(self,delta)
	if not active_marker.is_empty() and _in_reach(active_marker,false):
		status.text = str(active_marker.label)+" · 按 E 互动"
		if guide.leg.get("id","") == active_marker.id and guide.leg.kind == "bus" and not guide.next_region.is_empty():
			status.text = "按 E 乘校车 → "+str(regions[guide.next_region].label)+" · "+str(guide.destination.label)
	elif not guide.destination.is_empty():
		status.text = guide.hint(self)
	else:
		status.text = "WASD / 方向键移动 · Shift 奔跑 · E 互动 · M 全图"
	moved.emit(player.position)

func _interact() -> void:
	if paused or map_open or is_transit_busy(): return
	var marker: Dictionary = {}
	var nearest = INF
	for value in markers:
		var distance = _distance(value)
		if distance < nearest and _in_reach(value,false):
			nearest = distance
			marker = value
	if marker.is_empty(): return
	match str(marker.kind):
		"bus": open_station_menu()
		"gate": request_gate(marker.id)
		"avenue":
			Game.notice(str(marker.description))
			if preview.third_person:
				preview.student_body.face(source_to_world(marker.look_toward)-player.position)
				preview.follow.entry_choices.clear()
				preview.follow.recenter(preview.student_body)
		_:
			if marker.id == "p10620": experiment_approached = true
			_save_position()
			visit.emit(marker)

func _input(event: InputEvent) -> void:
	# GUI controls can consume motion even when they do not consume the click.
	# Start in the 3D play area; then keep tracking until release, also over HUD.
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT:
		orbit_dragging = false
		if not event.pressed or map_open or paused or is_transit_busy() or not is_instance_valid(preview) or not preview.third_person: return
		var hovered: Control = get_viewport().gui_get_hovered_control()
		while hovered != null:
			if hovered is BaseButton or hovered is PanelContainer or hovered is LineEdit or hovered is ScrollContainer: return
			hovered=hovered.get_parent_control()
		orbit_dragging=true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and orbit_dragging:
		if (event.button_mask & MOUSE_BUTTON_MASK_RIGHT)==0:
			orbit_dragging = false
			return
		if not map_open and not paused and not is_transit_busy() and preview.third_person:
			preview.follow.orbit(event.relative.x,event.relative.y)
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if travel_active: return
	if station_menu_open:
		if event.is_action_pressed("ui_cancel"): close_station_menu()
		get_viewport().set_input_as_handled()
		return
	if paused: return
	if not map_open and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var step = -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			if preview.third_person: preview.follow.zoom(step)
			else: _choose_walk_lens(clampi(lens_selector.selected+step,0,lens_selector.item_count-1))
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_M:
			set_atlas(not map_open)
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_E:
			_interact()
			get_viewport().set_input_as_handled()
		elif not map_open and event.physical_keycode == KEY_C:
			_choose_perspective(not preview.third_person)
			get_viewport().set_input_as_handled()
		elif not map_open and preview.third_person and event.physical_keycode == KEY_R:
			preview.follow.recenter(preview.student_body)
			get_viewport().set_input_as_handled()
		elif not map_open and not preview.third_person and event.physical_keycode == KEY_V:
			_choose_walk_lens((lens_selector.selected+1)%lens_selector.item_count)
			get_viewport().set_input_as_handled()

func _station(id: String = "") -> Dictionary:
	for marker in regions[region.id if id.is_empty() else id].markers:
		if marker.kind == "bus": return marker
	return {}

func near_station() -> bool:
	var marker = _station()
	return not marker.is_empty() and _distance(marker) < float(config.interaction_radius)

func open_station_menu() -> bool:
	if paused or map_open or is_transit_busy() or not near_station(): return false
	station_menu_open = true
	station_root.show()
	for child in station_choices.get_children():
		station_choices.remove_child(child)
		child.queue_free()
	for id in transit.bus_routes[region.id]:
		var text = "乘车前往 "+str(regions[id].label)
		if guide.next_region == id: text += "　· 导览推荐"
		station_choices.add_child(AppUI.button(text,func(): request_bus(id)))
	_update_lock()
	return true

func close_station_menu() -> void:
	if travel_active: return
	station_menu_open = false
	station_root.hide()
	_update_lock()

func request_bus(target: String) -> bool:
	if paused or map_open or travel_active or not near_station(): return false
	if not target in transit.bus_routes.get(region.id,[]): return false
	return _begin_transfer({"from":region.id,"to":target,"arrival_id":_station(target).id,"mode":"bus"})

func request_gate(id: String) -> bool:
	if paused or map_open or is_transit_busy(): return false
	for marker in markers:
		if marker.id != id or marker.kind != "gate": continue
		if not _in_reach(marker,false): return false
		for paired in regions[marker.target].markers:
			if paired.id != marker.target_gate or paired.get("target","") != region.id: continue
			var operation = {"from":region.id,"to":marker.target,"arrival_id":paired.id,"mode":marker.mode}
			if marker.mode == "walk":
				trip = operation
				trip_committed = false
				_commit_transfer()
				var success = trip_committed
				trip = {}
				if success: Game.notice("步行经过肥西路，进入"+str(region.label)+"。")
				return success
			return _begin_transfer(operation)
	return false

func _begin_transfer(operation: Dictionary) -> bool:
	if travel_active or not regions.has(operation.to): return false
	if not ResourceLoader.exists(str(regions[operation.to].scene)): return false
	_save_position()
	trip = operation
	trip_committed = false
	station_menu_open = false
	station_root.hide()
	travel_active = true
	ui.hide()
	_update_lock()
	travel_control = CINEMATIC.new()
	travel_control.mode = operation.mode
	travel_control.from_label = region.label
	travel_control.to_label = regions[operation.to].label
	travel_control.reduce_motion = bool(Game.state.get("settings",{}).get("reduce_motion",false))
	travel_control.covered.connect(_commit_transfer)
	travel_control.finished.connect(_finish_transfer)
	transit_layer.add_child(travel_control)
	travel_control.start()
	if operation.mode == "tunnel": _play_tunnel_song()
	return true

func _commit_transfer() -> void:
	if trip_committed or trip.is_empty() or region.id != str(trip.from): return
	if not switch_region(str(trip.to),true,str(trip.arrival_id)):
		Game.notice("目的校区加载失败，保留出发位置。")
		return
	trip_committed = true
	if not Game.state.has("travel_history"): Game.state["travel_history"] = []
	Game.state.travel_history.append({"from":trip.from,"to":region.id,"mode":trip.mode,"at":int(Time.get_unix_time_from_system())})
	while Game.state.travel_history.size() > 32: Game.state.travel_history.pop_front()
	_save_position()

func _finish_transfer() -> void:
	travel_active = false
	if is_instance_valid(travel_control): travel_control.queue_free()
	travel_control = null
	ui.visible = not paused
	_update_lock()
	if trip_committed: Game.notice("已抵达"+str(region.label)+"。")
	trip = {}

func _play_tunnel_song(preference := "user://campus_music.cfg") -> void:
	if not Game.state.has("events"): Game.state["events"] = {}
	Game.state.events["tunnel"] = true
	var stream := preload("res://scripts/core/school_song.gd").resolve(str(Game.config.get("school_song","")),preference)
	if stream == null:
		Game.notice("隧道奇遇已记录。可在菜单选择《永恒的东风》的本地音源。")
		return
	if not is_instance_valid(song_player):
		song_player = AudioStreamPlayer.new()
		add_child(song_player)
	song_player.stream = stream
	song_player.play()

func _exit_tree() -> void:
	_save_position()
