extends Node2D
## Six editable native geometry scenes. Only the current campus is instantiated.
signal visit(place: Dictionary)
signal moved(position: Vector2)
signal detail_requested(scene_path: String)
const RouteGraph = preload("res://scripts/world/campus_route_graph.gd")
const AtlasCanvas = preload("res://scripts/world/campus_atlas_canvas.gd")
const PlaceLabels = preload("res://scripts/world/place_labels.gd")
@onready var player: CharacterBody2D = $Player
var inventory: Dictionary
var routes_config: Dictionary
var features: Dictionary
var pixel_art: Dictionary
var transit: Dictionary
var viewed_id = ""
var viewed_places: Array = []
var travel_active = false
var station_menu_open = false
var station_root: Control
var station_heading: Label
var station_choices: VBoxContainer
var transit_layer: CanvasLayer
var travel_control: Control
var trip: Dictionary = {}
var trip_committed = false
var last_gate = ""
var song_player: AudioStreamPlayer
var region: Dictionary = {}
var regions: Dictionary = {}
var catalogue: Array = []
var places: Array = []
var roads = RouteGraph.new()
var layout: Dictionary = {}
var paused = false
var map_open = false
var debug_geometry = false
var selected_place: Dictionary = {}
var destination: Dictionary = {}
var route = PackedVector2Array()
var native_world: Node2D
var native_manifest: Dictionary
var ui: Control
var map_layers: Node2D
var labels: Node2D
var atlas: PanelContainer
var canvas: Control
var status: Label
var region_title: Label
var atlas_title: Label
var detail: Label
var search: LineEdit
var scope: OptionButton
var category: OptionButton
var results: ItemList
var filtered: Array = []
var navigate_button: Button
var detail_button: Button
var campus_buttons: Dictionary = {}
var save_timer = 0.0
var last_progress = Vector2.ZERO
var progress_timer = 0.0

func _ready() -> void:
	inventory = _read("res://data/reconstruction/campus_inventory.json")
	routes_config = _read("res://data/reconstruction/full_campus_routes.json")
	features = _read("res://data/reconstruction/full_campus_features.json")
	pixel_art = _read("res://data/reconstruction/pixel_campuses.json")
	transit = _read("res://data/reconstruction/campus_transit.json")
	native_manifest = _read("res://data/reconstruction/native_manifest.json")
	y_sort_enabled=true
	layout = Game.config.get("campus_layout",{})
	for r in inventory.regions:
		regions[r.id] = r
		for poi in r.pois:
			var place: Dictionary = poi.duplicate(true)
			place["region"] = r.id
			place["evidence"] = "official_poi"
			_register_place(place,r)
	for marker in features.game_markers:
		_register_place(marker.duplicate(true),regions[marker.region])
	for id in regions:
		var transport: Dictionary = transit.regions[id]
		var station: Dictionary = transport.station.duplicate(true)
		station["transport"]="bus"
		_register_transport(station,id)
		for gate in transport.gates:
			var marker: Dictionary = gate.duplicate(true)
			marker["transport"]="gate"
			_register_transport(marker,id)
	# Use SOURCE-unit body height, never image dimensions or the current camera zoom.
	# Replacement sprite sheets therefore cannot turn the character into a giant.
	var frame_height = float(player.sprite.texture.get_height())/player.sprite.vframes
	player.sprite.scale = Vector2.ONE*(18.0/maxf(frame_height,1.0))
	player.move_speed = float(routes_config.scale.walk_speed)
	player.road_graph = roads
	var shape = RectangleShape2D.new()
	shape.size = Vector2(6,4)
	player.get_node("Collision").shape = shape
	player.get_node("Collision").position = Vector2(0,-2)
	_build_ui()
	_build_transit_ui()
	var saved_region = str(Game.state.get("full_campus_region","east"))
	switch_region(saved_region if regions.has(saved_region) else "east",false)
	set_atlas(true)

func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _register_place(place: Dictionary, r: Dictionary) -> void:
	var source = Vector2(place.source_position[0],place.source_position[1])
	place["local_position"] = source-Vector2(r.origin[0],r.origin[1])
	place["in_bounds"] = Rect2(Vector2.ZERO,Vector2(r.width,r.height)*float(r.units_per_pixel)).has_point(place.local_position)
	place.merge(features.bindings.get(place.id,{}),true)
	if place.has("interaction_overview"):
		place["nav_position"]=_overview_point(place.interaction_overview,r.id)
	catalogue.append(place)

func _overview_point(p: Array, id: String) -> Vector2:
	var r: Dictionary = regions[id]
	var factor = float(r.units_per_pixel)/minf(1280.0/r.width,760.0/r.height)
	return Vector2(p[0],p[1])*factor

func _register_transport(marker: Dictionary, id: String) -> void:
	var source = _overview_point(marker.position,id)+Vector2(regions[id].origin[0],regions[id].origin[1])
	marker["source_position"]=[source.x,source.y]
	marker["region"]=id
	marker["poitype"]=0
	marker["evidence"]=marker.get("evidence","game_transport_connection")
	_register_place(marker,regions[id])

func _route_config(id: String) -> Dictionary:
	var config: Dictionary = routes_config.regions[id].duplicate(true)
	config.paths.append_array(transit.regions[id].extra_paths)
	return config

func switch_region(id: String, save_current = true, arrival = Vector2.INF) -> bool:
	if not regions.has(id) or paused: return false
	var region_asset: Dictionary=native_manifest.regions.get(id,{})
	var scene_path=str(region_asset.get("runtime_scene",region_asset.get("scene","")))
	if not ResourceLoader.exists(scene_path):
		Game.notice("该校区独立模型场景缺失，暂不能进入。")
		return false
	var target_scene=load(scene_path) as PackedScene
	if target_scene==null:
		Game.notice("该校区模型尚未加载成功，保留当前校区。")
		return false
	if save_current and not region.is_empty(): _save_position()
	region = regions[id]
	places = catalogue.filter(func(p): return p.region==id)
	selected_place = {}
	destination = {}
	route.clear()
	player.cancel_path()
	roads.configure(region,_route_config(id),float(routes_config.scale.corridor_width_source))
	roads.configure_boundary(transit.regions[id])
	if is_instance_valid(native_world):
		remove_child(native_world)
		native_world.queue_free()
	# Every building is a separate scene resource. Dormitories and tree instances
	# share only an explicitly authored prototype; no POI-based shape generation.
	native_world=target_scene.instantiate()
	add_child(native_world)
	# 五层瓦片地图作为地面基底：Ground/Buildings/Decor/Collision/Events
	_attach_map_layers(id)
	_hide_native_ground(native_world)
	var actual_obstacles: Array[PackedVector2Array]=[]
	_collect_obstacles(native_world,actual_obstacles)
	roads.configure_obstacles(actual_obstacles)
	var dimensions = Vector2(region.width,region.height)*float(region.units_per_pixel)
	player.world_bounds = Rect2(Vector2.ZERO,dimensions)
	player.camera.limit_right = int(dimensions.x)
	player.camera.limit_bottom = int(dimensions.y)
	player.camera.zoom = Vector2.ONE*float(routes_config.scale.zoom)
	var spawn_raw: Array = routes_config.regions[id].spawn
	var spawn = Vector2(spawn_raw[0],spawn_raw[1])*roads.preview_to_world
	var saved = Game.state.get("full_campus_positions",{}).get(id,[spawn.x,spawn.y])
	# Reject corrupt/very old positions instead of trusting another coordinate space.
	var desired = spawn
	if saved is Array and saved.size()==2 and (saved[0] is float or saved[0] is int) and (saved[1] is float or saved[1] is int):
		var candidate = Vector2(saved[0],saved[1])
		if candidate.is_finite() and roads.nearest(candidate).distance<100.0: desired=candidate
	player.position = roads.nearest(desired).point
	if arrival != Vector2.INF: player.position=roads.nearest(arrival).point
	if not roads.is_walkable(player.position): player.position=roads.nearest(spawn).point
	player.camera.reset_smoothing()
	last_gate=""
	for gate in transit.regions[id].gates:
		if player.position.distance_to(_overview_point(gate.position,id))<100: last_gate=gate.id
	Game.state["full_campus_region"] = id
	region_title.text = region.label+" · 原生像素场景"
	status.text = "独立楼体 / 树木 / 湖 / 道路 / 围栏 · %d 栋" % native_world.get_meta("building_count",0)
	_refresh_preview(id)
	if labels != null:
		labels.setup(places)
	_update_lock()
	queue_redraw()
	return true

func _collect_obstacles(node: Node, output: Array[PackedVector2Array]) -> void:
	if node is CollisionPolygon2D and not node.disabled:
		var polygon=PackedVector2Array()
		for p in node.polygon: polygon.append(native_world.to_local(node.to_global(p)))
		output.append(polygon)
	for child in node.get_children(): _collect_obstacles(child,output)

func preview_region(id: String) -> bool:
	if paused or is_transit_busy() or not regions.has(id): return false
	_refresh_preview(id)
	return true

## 挂载引擎生成的五层 TileMap 场景，放在最底层当地面。
func _attach_map_layers(id: String) -> void:
	if is_instance_valid(map_layers):
		remove_child(map_layers)
		map_layers.queue_free()
	map_layers = null
	var path := "res://scenes/map/CampusMap_%s.tscn" % id
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	if scene == null:
		return
	map_layers = scene.instantiate()
	map_layers.z_index = -30
	map_layers.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(map_layers)
	move_child(map_layers, 0)
	# 场景里自带的相机不能抢主视角
	for child in map_layers.get_children():
		if child is Camera2D:
			(child as Camera2D).enabled = false
	# 碰撞层默认不显形，只提供物理；用水面/建筑瓦片挡住人物
	var collision_layer_node := map_layers.get_node_or_null("Collision")
	if collision_layer_node is TileMapLayer:
		collision_layer_node.visible = false


## 瓦片地面接管后，把原生场景里的整块地面多边形隐藏，避免两层叠色。
func _hide_native_ground(root: Node) -> void:
	for child in root.get_children():
		var node_name := str(child.name)
		if node_name == "Outside" or node_name == "CampusGround" or node_name.begins_with("Lawn_"):
			if child is CanvasItem:
				(child as CanvasItem).visible = false


func _refresh_preview(id: String) -> void:
	viewed_id=id
	viewed_places=catalogue.filter(func(p): return p.region==id)
	selected_place={}
	var r: Dictionary=regions[id]
	canvas.texture=null
	# 预览直接读运行时装配出的几何，避免和已烘焙清单不一致
	var live: Node2D = native_world if (is_instance_valid(native_world) and str(region.id) == id) else null
	var shapes: Array = []
	var water: Array = []
	if live != null:
		shapes = live.get_meta("footprint_preview", [])
		water = live.get_meta("lake_preview", [])
	else:
		shapes = native_manifest.regions[id].get("footprints", [])
		water = native_manifest.regions[id].get("water", [])
	canvas.building_shapes=shapes
	canvas.water_shapes=water
	var built := int(native_manifest.regions[id].get("buildings",0))
	canvas.world_size=Vector2(r.width,r.height)*float(r.units_per_pixel)
	canvas.places=viewed_places
	var preview_roads=RouteGraph.new()
	preview_roads.configure(r,_route_config(id),float(routes_config.scale.corridor_width_source))
	preview_roads.configure_boundary(transit.regions[id])
	canvas.roads=preview_roads.lines
	canvas.boundary=preview_roads.boundary
	canvas.player_position=player.position
	canvas.show_player=id==region.id
	canvas.selected_id=""
	canvas.queue_redraw()
	for key in campus_buttons: campus_buttons[key].button_pressed=key==id
	atlas_title.text="%s · 模型分布图　｜　你在%s" % [r.label,region.label]
	detail.text="棕色：楼体　蓝点：官网地点\n金点：交通口　青点：人物\n\n本区 %d 栋参考描摹建筑。\n宿舍同型复用，其余独立模型。\n层数 / 立面 / 树位仍待现场复核。\n西区↔肥西路↔中区↔隧道↔东区\n北 / 南 / 高新区乘校车抵达。" % built
	navigate_button.disabled=true
	detail_button.visible=false
	_filter_results()

func _build_ui() -> void:
	var layer = CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	ui = Control.new()
	ui.theme = AppUI.theme()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	var badge = PanelContainer.new()
	badge.position = Vector2(24,70)
	badge.add_theme_stylebox_override("panel",AppUI.box(Color("172b3a"),8))
	ui.add_child(badge)
	var column = AppUI.column(5)
	badge.add_child(column)
	region_title = AppUI.label("",19,AppUI.GOLD)
	column.add_child(region_title)
	status = AppUI.label("",13,AppUI.INK)
	column.add_child(status)
	var bar = PanelContainer.new()
	bar.add_theme_stylebox_override("panel",AppUI.box(Color("172b3a"),8))
	ui.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bar.offset_left=24; bar.offset_top=-108; bar.offset_bottom=-20
	var col = AppUI.column(6)
	bar.add_child(col)
	var row = AppUI.row(6)
	col.add_child(row)
	row.add_child(AppUI.button("M 六校区地图",func(): set_atlas(true)))
	row.add_child(AppUI.button("C 道路校验",toggle_geometry))
	row.add_child(AppUI.button("前往校车站",route_to_station))
	row.add_child(AppUI.button("回本区起点",return_home))
	col.add_child(AppUI.label("WASD 行走 · Shift 跑步 · 点击任意空地寻路 · E 地点互动 · 滚轮缩放",12,AppUI.MUTED))
	# 场景内地点名牌（世界坐标，随相机缩放反算屏幕大小）
	labels = PlaceLabels.new()
	labels.name = "PlaceLabels"
	labels.z_index = 55
	labels.font = ui.theme.default_font if ui.theme != null else null
	add_child(labels)
	atlas = PanelContainer.new()
	ui.add_child(atlas)
	atlas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atlas.offset_left=20; atlas.offset_top=68; atlas.offset_right=-20; atlas.offset_bottom=-20
	atlas.add_theme_stylebox_override("panel",AppUI.box(Color("142936"),12))
	var pad = MarginContainer.new()
	for side in ["left","right","top","bottom"]: pad.add_theme_constant_override("margin_"+side,16)
	atlas.add_child(pad)
	var stack = AppUI.column(10)
	pad.add_child(stack)
	var heading = AppUI.row(8)
	stack.add_child(heading)
	atlas_title = AppUI.label("六校区",23,AppUI.GOLD)
	atlas_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading.add_child(atlas_title)
	heading.add_child(AppUI.button("定位教一",focus_d201))
	heading.add_child(AppUI.button("进入步行 / Esc",func(): set_atlas(false)))
	var tabs = AppUI.row(8)
	stack.add_child(tabs)
	for id in regions:
		var button = AppUI.button(regions[id].label,func(): preview_region(id))
		button.toggle_mode = true
		button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		tabs.add_child(button)
		campus_buttons[id] = button
	var split = HBoxContainer.new()
	split.size_flags_vertical=Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation",16)
	stack.add_child(split)
	canvas = AtlasCanvas.new()
	canvas.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical=Control.SIZE_EXPAND_FILL
	canvas.selected.connect(select_place)
	split.add_child(canvas)
	var sidebar = AppUI.column(8)
	sidebar.custom_minimum_size.x=300
	split.add_child(sidebar)
	search = LineEdit.new()
	search.placeholder_text="搜索楼名 / D201 / 少年班…"
	search.text_changed.connect(func(_text): _filter_results())
	sidebar.add_child(search)
	var filters = AppUI.row(6)
	sidebar.add_child(filters)
	scope = OptionButton.new()
	scope.add_item("当前校区"); scope.add_item("全校搜索")
	scope.item_selected.connect(func(_i): _filter_results())
	filters.add_child(scope)
	category = OptionButton.new()
	for label in ["全部地点","建筑与景观","课程与奇遇","校车与通行口"]: category.add_item(label)
	category.item_selected.connect(func(_i): _filter_results())
	filters.add_child(category)
	results = ItemList.new()
	results.custom_minimum_size=Vector2(300,150)
	results.size_flags_vertical=Control.SIZE_EXPAND_FILL
	results.item_selected.connect(func(index): select_place(filtered[index]))
	results.item_activated.connect(func(index): select_place(filtered[index]); _navigate_selected())
	sidebar.add_child(results)
	detail = AppUI.paragraph("",13,AppUI.MUTED)
	detail.custom_minimum_size=Vector2(300,142)
	sidebar.add_child(detail)
	navigate_button = AppUI.button("步行至附近道路",_navigate_selected)
	sidebar.add_child(navigate_button)
	detail_button = AppUI.button("进入该地点精修区",_open_detail)
	sidebar.add_child(detail_button)
	stack.add_child(AppUI.label("地图仅供查看 · 校园边界不可穿越 · 跨区需经肥西路 / 隧道 / 校车站 · 站点和路线为游戏设计，非现实出行指南",12,AppUI.MUTED))

func _filter_results() -> void:
	if not is_instance_valid(results) or region.is_empty(): return
	results.clear()
	filtered.clear()
	var query = search.text.strip_edges().to_lower()
	if query=="教一" or query=="第一教学楼": query="d201"
	var source: Array = catalogue if scope.selected==1 else viewed_places
	for place in source:
		if not query.is_empty() and not (str(place.label).to_lower()+" "+str(place.id)).contains(query): continue
		if category.selected==1 and int(place.get("poitype",0))!=0: continue
		if category.selected==2 and not place.has("kind"): continue
		if category.selected==3 and not place.has("transport"): continue
		filtered.append(place)
	filtered.sort_custom(func(a,b): return str(a.label).naturalnocasecmp_to(str(b.label))<0)
	for place in filtered:
		var suffix = " · "+str(regions[place.region].label) if scope.selected==1 else ""
		results.add_item(str(place.label)+suffix)
		results.set_item_tooltip(results.item_count-1,str(place.label)+"\n"+str(place.get("source_address","游戏地点")))

func select_place(place: Dictionary) -> void:
	if paused or is_transit_busy(): return
	if str(place.region)!=viewed_id: preview_region(place.region)
	selected_place = place
	canvas.selected_id = place.id
	canvas.queue_redraw()
	var reachable = can_route_to(place)
	var origin_label = "官网公开地点" if place.get("evidence","")=="official_poi" else "游戏奇遇标记（非真实设施）"
	var readiness = "可沿已描道路走到附近；不是已核准楼门。" if reachable else "此地点附近路线尚未连通/校准，可查看位置。"
	if place.region!=region.id: readiness="你在"+region.label+"。请先通过通行口或校车抵达此校区。"
	if not place.in_bounds: readiness="该点位超出当前底图范围，等待资料核对。"
	var modeled=place.region==region.id and str(place.id) in native_world.get_meta("modeled_poi_ids",[])
	detail.text = "%s\n%s · %s\n\n%s\n%s" % [place.label,regions[place.region].label,origin_label,readiness,"独立楼体已建；外形和层数仍需复核。" if modeled else "此处仅保留定位，尚未逐栋完成建模。"]
	navigate_button.disabled = not reachable
	detail_button.visible = place.has("detail_scene")
	detail_button.disabled = not can_enter_detail(str(place.get("detail_scene","")))
	queue_redraw()

func can_route_to(place: Dictionary) -> bool:
	if not place.get("in_bounds",false) or str(place.get("region",""))!=str(region.id): return false
	var anchor = _place_anchor(place)
	if anchor.distance>float(routes_config.scale.poi_snap_limit_source): return false
	# 楼前空地也算可达：只要脚下站得住、能走过去即可，不再要求正好落在描摹道路上
	if roads.is_walkable(anchor.point): return true
	return not roads.path_between(player.position,anchor.point).is_empty()

func _place_anchor(place: Dictionary) -> Dictionary:
	return roads.nearest(place.get("nav_position",place.local_position))

func can_enter_detail(path: String) -> bool:
	if is_transit_busy() or paused or path.is_empty(): return false
	for place in places:
		if place.get("detail_scene","")==path:
			return can_route_to(place) and player.position.distance_to(_place_anchor(place).point)<40.0
	return false

func focus_d201() -> void:
	if paused or is_transit_busy(): return
	set_atlas(true)
	for place in catalogue:
		if place.id=="p10620": select_place(place); return

func _navigate_selected() -> void:
	if selected_place.is_empty(): return
	var target = selected_place
	set_atlas(false)
	if not route_to(target): set_atlas(true)

func route_to(place: Dictionary) -> bool:
	if paused or map_open or is_transit_busy(): return false
	var target = place
	if not target.has("local_position"):
		for p in places:
			if str(p.id)==str(place.get("id","")): target=p; break
	if not can_route_to(target):
		Game.notice("这里还没有连通的校验路线；可在地图中查看位置。")
		return false
	selected_place = target
	destination = target
	return walk_to(_place_anchor(target).point,true)

func walk_to(point: Vector2, keep_destination = false) -> bool:
	if paused or map_open or is_transit_busy(): return false
	if not roads.is_walkable(point):
		Game.notice("那里是楼体、水面或校区外，走不过去。")
		return false
	var path = roads.path_between(player.position,point)
	if path.is_empty():
		Game.notice("这一路被楼或水挡住了，换个方向试试。")
		return false
	if not keep_destination: destination={}
	route = path
	player.follow_path(path)
	last_progress=player.position
	progress_timer=0
	queue_redraw()
	return true

func _open_detail() -> void:
	if not selected_place.has("detail_scene") or not can_enter_detail(selected_place.detail_scene): return
	detail_requested.emit(selected_place.detail_scene)

func _interact() -> void:
	if paused or map_open or is_transit_busy(): return
	if near_station(player.position):
		open_station_menu()
		return
	for gate in transit.regions[region.id].gates:
		if player.position.distance_to(_overview_point(gate.position,region.id))<float(transit.interaction_radius_source):
			request_gate(gate.id)
			return
	if destination.is_empty(): return
	if player.position.distance_to(_place_anchor(destination).point)>28: return
	player.cancel_path()
	if destination.has("detail_scene"):
		detail_requested.emit(destination.detail_scene)
	else: visit.emit(destination)

func set_atlas(value: bool) -> void:
	if labels != null: labels.visible = not value
	if paused or is_transit_busy(): return
	map_open=value
	atlas.visible=value
	if value:
		player.cancel_path()
		route.clear()
		_refresh_preview(region.id)
	_update_lock()
	queue_redraw()

func toggle_geometry() -> void:
	debug_geometry=not debug_geometry
	queue_redraw()

func _update_lock() -> void:
	player.set_locked(paused or map_open or is_transit_busy())

func set_paused(value: bool) -> void:
	paused=value
	if value: player.cancel_path()
	ui.visible=not value
	_update_lock()

func is_walkable(point: Vector2) -> bool:
	return roads.is_walkable(point)

func return_home() -> void:
	if paused or map_open or is_transit_busy(): return
	var p = routes_config.regions[region.id].spawn
	player.position=roads.nearest(Vector2(p[0],p[1])*roads.preview_to_world).point
	player.cancel_path()
	player.camera.reset_smoothing()
	destination={}
	route.clear()
	_save_position()
	queue_redraw()

func _save_position() -> void:
	if region.is_empty(): return
	if not Game.state.has("full_campus_positions"): Game.state["full_campus_positions"]={}
	Game.state.full_campus_positions[region.id]=[player.position.x,player.position.y]
	Game.state["full_campus_region"]=region.id
	Game.save()

func _process(delta: float) -> void:
	if region.is_empty() or paused or is_transit_busy(): return
	if map_open: return
	if labels != null and player != null:
		labels.update_player(player.position, player.camera.zoom.x)
	save_timer+=delta
	if save_timer>3.0: save_timer=0; _save_position()
	status.text="%s · 空地均可走，楼体与水面不可穿越 · M 全图与地点" % region.label
	if not destination.is_empty():
		var remaining = player.position.distance_to(_place_anchor(destination).point)
		status.text=destination.label+ (" · 按 E 互动（附近道路）" if remaining<28 else " · 正沿已描道路前往附近")
	if not player.route.is_empty():
		progress_timer+=delta
		if progress_timer>2.0:
			if player.position.distance_to(last_progress)<4:
				player.cancel_path()
				Game.notice("路线受阻，已停止；请回起点或选择另一段道路。")
			last_progress=player.position
			progress_timer=0
	elif not route.is_empty(): route.clear()
	if near_station(player.position):
		status.text=transit.regions[region.id].station.label+" · 按 E 选择目的地"
	for gate in transit.regions[region.id].gates:
		var distance=player.position.distance_to(_overview_point(gate.position,region.id))
		if last_gate==gate.id:
			if distance>100: last_gate=""
			continue
		if distance<64: status.text=gate.label+" · 走入通道或按 E"
		if distance<float(transit.gate_trigger_radius_source):
			request_gate(gate.id)
			return
	moved.emit(player.position)
	queue_redraw()

func _draw() -> void:
	if region.is_empty(): return
	# The baked independent native fence already renders the perimeter.
	# Transport is modeled in native_world; these rings only indicate interaction.
	if debug_geometry:
		for line in roads.lines:
			draw_polyline(line,Color(0.96,0.75,0.3,0.22),roads.half_width*2,false)
			draw_polyline(line,Color("f2ce7e"),2,false)
	if route.size()>1: draw_polyline(route,Color(0.96,0.81,0.50,0.8),2,false)
	if not selected_place.is_empty() and selected_place.in_bounds and selected_place.region==region.id:
		draw_arc(selected_place.local_position,16,0,TAU,24,Color("f2ce7e"),2)
		if not destination.is_empty():
			var anchor = _place_anchor(destination).point
			draw_arc(anchor,10,0,TAU,16,Color("6fe3ce"),2)

func _unhandled_input(event: InputEvent) -> void:
	if travel_active:
		get_viewport().set_input_as_handled()
		return
	if station_menu_open:
		if event.is_action_pressed("ui_cancel"): close_station_menu()
		get_viewport().set_input_as_handled()
		return
	if paused: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_M: set_atlas(not map_open); get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if map_open: set_atlas(false); get_viewport().set_input_as_handled()
			KEY_C: toggle_geometry()
			KEY_E: _interact()
	if map_open: return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_LEFT: walk_to(get_global_mouse_position())
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var change = 0.2 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -0.2
			player.camera.zoom=Vector2.ONE*clampf(player.camera.zoom.x+change,0.8,3.0)

# ---------------- Boundary and transport ----------------
func is_transit_busy() -> bool:
	return travel_active or station_menu_open

func station_position(id: String = "") -> Vector2:
	var key = str(region.id) if id.is_empty() else id
	return _overview_point(transit.regions[key].station.position,key)

## 站台是一组设施（候车亭 20..88 + 站牌 + 长椅），不是一个质点。
## 只按中心点算距离会让"站在亭子边上"判不到，所以改成到站台矩形的最短距离。
func _station_rect(id: String = "") -> Rect2:
	var at := station_position(id)
	return Rect2(at+Vector2(-20,-44),Vector2(116,54))

func _rect_distance(p: Vector2, r: Rect2) -> float:
	var q := Vector2(clampf(p.x,r.position.x,r.end.x),clampf(p.y,r.position.y,r.end.y))
	return p.distance_to(q)

## 是否在站台可交互范围内（矩形边缘 + 交互半径）。
func near_station(p: Vector2, id: String = "") -> bool:
	return _rect_distance(p,_station_rect(id)) <= float(transit.interaction_radius_source)

func route_to_station() -> void:
	if paused or is_transit_busy(): return
	if map_open: set_atlas(false)
	for place in places:
		if place.get("transport","")=="bus":
			route_to(place)
			return

func _build_transit_ui() -> void:
	transit_layer=CanvasLayer.new()
	transit_layer.layer=20
	add_child(transit_layer)
	station_root=Control.new()
	station_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	station_root.theme=AppUI.theme()
	station_root.mouse_filter=Control.MOUSE_FILTER_STOP
	transit_layer.add_child(station_root)
	var dim=ColorRect.new()
	dim.color=Color(0.02,0.05,0.07,0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	station_root.add_child(dim)
	var center=CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	station_root.add_child(center)
	var panel=AppUI.panel()
	panel.custom_minimum_size=Vector2(520,0)
	center.add_child(panel)
	var stack=AppUI.column(14)
	panel.add_child(stack)
	station_heading=AppUI.label("校车站",26,AppUI.GOLD)
	stack.add_child(station_heading)
	stack.add_child(AppUI.paragraph("请选择目的地。上车后播放校车过场，黑屏期间抵达目的校区。",15,AppUI.INK))
	station_choices=AppUI.column(10)
	stack.add_child(station_choices)
	stack.add_child(AppUI.paragraph("游戏线路 · 免费乘坐 · 非现实班次或站点指南\n东 / 中 / 西区之间请走肥西路或地下通道。",12,AppUI.MUTED))
	stack.add_child(AppUI.button("暂不上车 · Esc",close_station_menu))
	station_root.visible=false

func open_station_menu() -> bool:
	if paused or map_open or is_transit_busy(): return false
	if not near_station(player.position):
		Game.notice("请先走到校车站，再按 E 选择目的地。")
		return false
	player.cancel_path()
	route.clear()
	station_menu_open=true
	station_root.visible=true
	station_heading.text=transit.regions[region.id].station.label+" · 选择目的地"
	for child in station_choices.get_children():
		station_choices.remove_child(child)
		child.queue_free()
	for id in transit.bus_routes[region.id]:
		station_choices.add_child(AppUI.button("乘车前往 "+regions[id].label,func(): request_bus(id)))
	_update_lock()
	return true

func close_station_menu() -> void:
	if travel_active: return
	station_menu_open=false
	station_root.visible=false
	_update_lock()

func request_bus(target: String) -> bool:
	if paused or map_open or travel_active: return false
	if not target in transit.bus_routes.get(region.id,[]): return false
	if not near_station(player.position): return false
	# 校区几何在运行时按数据装配，发车只要求目标校区存在
	if not regions.has(target):
		Game.notice("目的校区资源缺失，本次不发车。")
		return false
	_begin_transfer({"mode":"bus","from":region.id,"to":target,"arrival":station_position(target),"arrival_gate":""})
	return travel_active

func request_gate(gate_id: String) -> bool:
	if paused or map_open or is_transit_busy(): return false
	for gate in transit.regions[region.id].gates:
		if gate.id!=gate_id: continue
		if player.position.distance_to(_overview_point(gate.position,region.id))>float(transit.interaction_radius_source): return false
		for paired in transit.regions[gate.target].gates:
			if paired.id!=gate.target_gate or paired.target!=region.id: continue
			var entry=_overview_point(paired.position,gate.target)
			var toward=_overview_point(paired.arrival_toward,gate.target)
			var arrival=entry.move_toward(toward,minf(float(transit.arrival_clearance_source),entry.distance_to(toward)*0.85))
			var operation={"mode":gate.mode,"from":region.id,"to":gate.target,"arrival":arrival,"arrival_gate":paired.id}
			if gate.mode=="walk":
				# Same physical Feixi crossing, streamed at the seam. No bus/teleport menu.
				trip=operation
				trip_committed=false
				_commit_transfer()
				Game.notice("步行经过肥西路，进入"+region.label+"。")
			else:
				_begin_transfer(operation)
			return true
	return false

func _begin_transfer(operation: Dictionary) -> void:
	if travel_active: return
	var cinematic_path="res://scripts/world/campus_travel_cinematic.gd"
	if not ResourceLoader.exists(cinematic_path):
		Game.notice("过场资源缺失，请稍后再试。")
		return
	_save_position()
	trip=operation
	trip_committed=false
	station_menu_open=false
	station_root.visible=false
	travel_active=true
	player.cancel_path()
	route.clear()
	ui.visible=false
	_update_lock()
	travel_control=load(cinematic_path).new()
	travel_control.mode=operation.mode
	travel_control.from_label=regions[operation.from].label
	travel_control.to_label=regions[operation.to].label
	travel_control.reduce_motion=bool(Game.state.get("settings",{}).get("reduce_motion",false))
	travel_control.covered.connect(_commit_transfer)
	travel_control.finished.connect(_finish_transfer)
	transit_layer.add_child(travel_control)
	travel_control.start()
	if operation.mode=="tunnel": _play_tunnel_song()

func _commit_transfer() -> void:
	if trip_committed or trip.is_empty(): return
	var previous=str(region.id)
	if previous!=str(trip.from): return
	if not switch_region(trip.to,true,trip.arrival):
		Game.notice("目的校区加载失败，已留在出发站。")
		return
	trip_committed=true
	last_gate=str(trip.arrival_gate)
	if not Game.state.has("travel_history"): Game.state["travel_history"]=[]
	Game.state.travel_history.append({"from":previous,"to":region.id,"mode":trip.mode,"at":int(Time.get_unix_time_from_system())})
	while Game.state.travel_history.size()>32: Game.state.travel_history.pop_front()
	_save_position()

func _finish_transfer() -> void:
	travel_active=false
	if is_instance_valid(travel_control): travel_control.queue_free()
	travel_control=null
	ui.visible=not paused
	_update_lock()
	player.camera.reset_smoothing()
	if trip_committed: Game.notice("已抵达"+region.label+"。")
	trip={}
	queue_redraw()

func _play_tunnel_song() -> void:
	if not Game.state.has("events"): Game.state["events"]={}
	Game.state.events["tunnel"]=true
	var stream := preload("res://scripts/core/school_song.gd").resolve(str(Game.config.get("school_song","")))
	if stream != null:
		if not is_instance_valid(song_player):
			song_player=AudioStreamPlayer.new()
			add_child(song_player)
		song_player.stream=stream
		song_player.play()
	else:
		Game.notice("隧道奇遇已记录。可在菜单选择《永恒的东风》的本地音源。")

func _draw_perimeter() -> void:
	var polygon: PackedVector2Array=roads.boundary
	for i in range(polygon.size()):
		var a=polygon[i]
		var b=polygon[(i+1)%polygon.size()]
		var steps=maxi(1,ceili(a.distance_to(b)/36.0))
		for n in range(steps):
			var p=a.lerp(b,float(n)/steps)
			var q=a.lerp(b,float(n+1)/steps)
			var gate_gap=false
			for line in roads.passages:
				for j in range(line.size()-1):
					if p.distance_to(Geometry2D.get_closest_point_to_segment(p,line[j],line[j+1]))<60: gate_gap=true
			if gate_gap: continue
			draw_line(p,q,Color("566158"),3,false)
			draw_line(p+Vector2(0,-5),q+Vector2(0,-5),Color("bbc2aa"),2,false)
			draw_rect(Rect2(p+Vector2(-2,-9),Vector2(4,10)),Color("d8d4b9"))

func _draw_transport() -> void:
	var p=station_position()
	draw_circle(p,13,Color(0.96,0.76,0.38,0.25))
	draw_rect(Rect2(p+Vector2(-1,-26),Vector2(2,26)),Color("d5ddcc"))
	draw_rect(Rect2(p+Vector2(-8,-32),Vector2(16,13)),Color("245968"))
	draw_rect(Rect2(p+Vector2(-5,-29),Vector2(10,5)),Color("f5dfaa"))
	draw_rect(Rect2(p+Vector2(-4,-23),Vector2(2,2)),Color("e8ede0"))
	draw_rect(Rect2(p+Vector2(2,-23),Vector2(2,2)),Color("e8ede0"))
	for gate in transit.regions[region.id].gates:
		var at=_overview_point(gate.position,region.id)
		draw_arc(at,14,0,TAU,16,Color("75d3ba"),2,false)
		draw_line(at+Vector2(-5,0),at+Vector2(5,0),Color("f1d39b"),3,false)
		draw_line(at+Vector2(5,0),at+Vector2(1,-4),Color("f1d39b"),2,false)
