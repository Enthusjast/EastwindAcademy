extends Node2D
## A registered, reviewable reconstruction chunk. No changes to legacy-map save positions.
signal visit(place: Dictionary)
signal moved(position: Vector2)
const Ground = preload("res://scripts/world/native_route_overlay.gd")
const CELL = 8
@onready var player: CharacterBody2D = $Player
var data: Dictionary
var layout: Dictionary
var paused = false
var map_open = false
var ground: Node2D
var astar = AStarGrid2D.new()
var polygons: Array[PackedVector2Array] = []
var boundary = PackedVector2Array()
var water_polygons: Array[PackedVector2Array] = []
var tree_bases: Array[Vector2] = []
var trees: Array[Node2D] = []
var reference: Sprite2D
var building_slices: Array[Node2D] = []
var entrance: Vector2
var pending_visit = false
var auto_gate = false
var ui: Control
var status: Label
var reference_mode = false
var debug_geometry = false
var save_timer = 0.0
var route_clock = 0.0
var last_route_position = Vector2.ZERO
var native_world: Node2D

func to_points(raw: Array) -> PackedVector2Array:
	var result = PackedVector2Array()
	for p in raw: result.append(Vector2(p[0],p[1]))
	return result

func _ready() -> void:
	y_sort_enabled = true
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/reconstruction/d201.json"))
	# Retain the location catalogue for the existing integration/feature router.
	layout = Game.config.get("campus_layout",{})
	if layout.is_empty():
		layout = JSON.parse_string(FileAccess.get_file_as_string("res://data/campus_layout.json"))
	boundary = to_points(data.walk_boundary)
	entrance = Vector2(data.building.entrance[0],data.building.entrance[1])
	ground = Ground.new()
	ground.z_index = -1
	add_child(ground)
	_setup_building()
	_setup_boundaries()
	_setup_navigation()
	# Trees are independent editable geometry instances in the baked scene.
	for child in native_world.get_children():
		if child.name.begins_with("Tree_"):
			trees.append(child)
			tree_bases.append(child.position)
			var id=Vector2i(child.position/CELL)
			for dx in range(-2,3):
				for dy in range(-2,3):
					var at=id+Vector2i(dx,dy)
					if astar.is_in_boundsv(at) and astar.get_point_position(at).distance_to(child.position)<14: astar.set_point_solid(at)
	player.sprite.scale = Vector2.ONE * (18.0/(float(player.sprite.texture.get_height())/player.sprite.vframes))
	player.move_speed = float(data.scale.walk_speed)
	player.world_bounds = Rect2(0,0,data.world[0],data.world[1])
	var shape = RectangleShape2D.new()
	shape.size = Vector2(8,5)
	player.get_node("Collision").shape = shape
	player.get_node("Collision").position = Vector2(0,-2)
	player.camera.limit_right = int(data.world[0])
	player.camera.limit_bottom = int(data.world[1])
	player.camera.zoom = Vector2.ONE*float(data.scale.zoom)
	var saved: Array = Game.state.get("reconstruction_positions",{}).get(data.id,data.spawn)
	player.position = safe_point(Vector2(saved[0],saved[1]))
	player.camera.reset_smoothing()
	_build_ui()

func _setup_building() -> void:
	native_world=load("res://scenes/native_campuses/d201.tscn").instantiate()
	add_child(native_world)
	var b: Dictionary = data.building
	var image_origin = Vector2(b.rect[0],b.rect[1])
	var image_scale = Vector2(float(b.rect[2])/b.texture_size[0],float(b.rect[3])/b.texture_size[1])
	for raw in b.ground_polygons_texture_px:
		var polygon = PackedVector2Array()
		for p in raw: polygon.append(image_origin+Vector2(p[0],p[1])*image_scale)
		polygons.append(polygon)
	for pond in data.water:
		var polygon = to_points(pond.points)
		water_polygons.append(polygon)

func _profile_depth(x: float, profile: Array) -> float:
	for i in range(1,profile.size()):
		if x>=float(profile[i-1][0]) and x<=float(profile[i][0]):
			return lerpf(float(profile[i-1][1]),float(profile[i][1]),(x-float(profile[i-1][0]))/(float(profile[i][0])-float(profile[i-1][0])))
	return float(profile[-1][1])

func _add_collision(polygon: PackedVector2Array) -> void:
	var body = StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape = CollisionPolygon2D.new()
	shape.polygon = polygon
	body.add_child(shape)
	add_child(body)

func _setup_boundaries() -> void:
	for i in range(boundary.size()):
		var a = boundary[i]
		var b = boundary[(i+1)%boundary.size()]
		var normal = (b-a).normalized().orthogonal()*5
		_add_collision(PackedVector2Array([a+normal,b+normal,b-normal,a-normal]))

func near_edge(point: Vector2, polygon: PackedVector2Array, margin: float) -> bool:
	for i in range(polygon.size()):
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point,polygon[i],polygon[(i+1)%polygon.size()]))<margin: return true
	return false

func geometrically_walkable(point: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(point,boundary) or near_edge(point,boundary,12): return false
	for polygon in polygons+water_polygons:
		if Geometry2D.is_point_in_polygon(point,polygon) or near_edge(point,polygon,10): return false
	return true

func _setup_navigation() -> void:
	astar.region = Rect2i(0,0,int(data.world[0])/CELL,int(data.world[1])/CELL)
	astar.cell_size = Vector2(CELL,CELL)
	astar.offset = Vector2(CELL/2,CELL/2)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in range(astar.region.size.y):
		for x in range(astar.region.size.x):
			var id = Vector2i(x,y)
			astar.set_point_solid(id,not geometrically_walkable(astar.get_point_position(id)))
	# Prefer the traced paths without making the courtyard an impassable rectangle.
	for road in data.roads:
		var path = to_points(road.points)
		for i in range(path.size()-1):
			var steps = maxi(1,ceili(path[i].distance_to(path[i+1])/4))
			for step in range(steps+1):
				var id = Vector2i(path[i].lerp(path[i+1],float(step)/steps)/CELL)
				for dx in range(-1,2):
					for dy in range(-1,2):
						var at = id+Vector2i(dx,dy)
						if astar.is_in_boundsv(at) and not astar.is_point_solid(at): astar.set_point_weight_scale(at,0.65)

func is_walkable(point: Vector2) -> bool:
	var id = Vector2i(point/CELL)
	return astar.is_in_boundsv(id) and not astar.is_point_solid(id)

func safe_point(point: Vector2) -> Vector2:
	if is_walkable(point): return astar.get_point_position(Vector2i(point/CELL))
	var id = Vector2i(point/CELL)
	for radius in range(1,70):
		for y in range(-radius,radius+1):
			for x in range(-radius,radius+1):
				if absi(x)!=radius and absi(y)!=radius: continue
				var next = id+Vector2i(x,y)
				if astar.is_in_boundsv(next) and not astar.is_point_solid(next): return astar.get_point_position(next)
	return Vector2(data.spawn[0],data.spawn[1])

func _add_tree(point: Vector2, height: float, palette: String) -> void:
	if not is_walkable(point) and point.y>820: return
	if point.distance_to(entrance)<52: return
	for road in data.roads:
		var line = to_points(road.points)
		for i in range(line.size()-1):
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point,line[i],line[i+1]))<float(road.width)/2+5: return
	var sprite = Sprite2D.new()
	sprite.texture = preload("res://assets/sprites/tree.png")
	sprite.position = point.round()
	sprite.offset = Vector2(0,-26)
	sprite.scale = Vector2.ONE*(height/56)
	sprite.modulate = Color("cab0b1") if palette=="pink" else Color("b3c09e")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	trees.append(sprite)
	tree_bases.append(point)
	var body = StaticBody2D.new()
	body.position = point
	body.collision_layer = 1
	body.collision_mask = 0
	var collision = CollisionShape2D.new()
	var circle = CircleShape2D.new()
	circle.radius = 3.5
	collision.shape = circle
	body.add_child(collision)
	add_child(body)
	var id = Vector2i(point/CELL)
	for dx in range(-2,3):
		for dy in range(-2,3):
			var at = id+Vector2i(dx,dy)
			if astar.is_in_boundsv(at) and astar.get_point_position(at).distance_to(point)<14: astar.set_point_solid(at)

func _add_trees() -> void:
	for row in data.tree_rows:
		var points = to_points(row.points)
		for i in range(points.size()-1):
			var length = points[i].distance_to(points[i+1])
			for step in range(0,int(length),int(row.spacing)):
				_add_tree(points[i].lerp(points[i+1],float(step)/length),float(row.height),row.palette)
	for grove in data.groves:
		var polygon = to_points(grove.boundary)
		var bounds = Rect2(polygon[0],Vector2.ZERO)
		for p in polygon: bounds = bounds.expand(p)
		var row = 0
		for y in range(int(bounds.position.y),int(bounds.end.y),int(grove.spacing)):
			row+=1
			for x in range(int(bounds.position.x)+(row%2)*int(grove.spacing)/2,int(bounds.end.x),int(grove.spacing)):
				var point = Vector2(x,y)
				if Geometry2D.is_point_in_polygon(point,polygon): _add_tree(point,float(grove.height),"green")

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
	var col = AppUI.column(4)
	badge.add_child(col)
	col.add_child(AppUI.label("教一 · 原生楼体与庭院",20,AppUI.GOLD))
	col.add_child(AppUI.label("独立墙面 / 屋顶 / 树木 / 湖岸 · 非整张建筑贴图",12,AppUI.MUTED))
	status = AppUI.label("沿院内步道前往第一教学楼入口",13,AppUI.INK)
	col.add_child(status)
	var bar = PanelContainer.new()
	bar.add_theme_stylebox_override("panel",AppUI.box(Color("172b3a"),8))
	ui.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bar.offset_left = 24
	bar.offset_top = -112
	bar.offset_bottom = -20
	var column = AppUI.column(6)
	bar.add_child(column)
	var buttons = AppUI.row(6)
	column.add_child(buttons)
	buttons.add_child(AppUI.button("前往教一入口",func(): route_to(data.building)))
	buttons.add_child(AppUI.button("C 轮廓校验",toggle_geometry))
	column.add_child(AppUI.label("WASD 移动 · Shift 跑步 · 点击寻路 · E 进入 · M 区域全览 · 滚轮缩放",12,AppUI.MUTED))

func toggle_geometry() -> void:
	debug_geometry = not debug_geometry
	queue_redraw()

func route_to(place: Dictionary) -> bool:
	if str(place.get("id",""))!="p10620":
		Game.notice("请从顶部六校区地图中选择此地点。")
		return false
	return walk_to(entrance,place)

func walk_to(point: Vector2, place: Dictionary = {}) -> bool:
	if paused or reference_mode: return false
	if not Geometry2D.is_point_in_polygon(point,boundary):
		Game.notice("这里尚未完成复刻；当前可游玩教一及其院落。")
		return false
	var start = safe_point(player.position)
	var finish = safe_point(point)
	var path = astar.get_point_path(Vector2i(start/CELL),Vector2i(finish/CELL))
	if path.is_empty(): return false
	player.follow_path(path)
	ground.route = path
	ground.queue_redraw()
	pending_visit = not place.is_empty()
	last_route_position = player.position
	route_clock = 0
	return true

func _interact() -> void:
	if paused or reference_mode: return
	player.cancel_path()
	pending_visit = false
	auto_gate = true
	ground.route = PackedVector2Array()
	ground.queue_redraw()
	visit.emit(data.building)

func _process(delta: float) -> void:
	if not is_instance_valid(player) or data.is_empty(): return
	for i in range(trees.size()):
		trees[i].modulate.a = 0.45 if player.position.distance_to(tree_bases[i]+Vector2(0,-28))<29 else 1.0
	if paused or reference_mode: return
	save_timer+=delta
	if save_timer>3:
		save_timer=0
		_save_position()
	var distance = player.position.distance_to(entrance)
	if distance<36: status.text = "第一教学楼 · 按 E 进入大学物理实验"
	elif near_edge(player.position,boundary,32): status.text = "精修区边界 · 从顶部返回六校区地图"
	else: status.text = "教一院落 · 人物与门高同比例校准（非测绘尺寸）"
	if distance>60: auto_gate=false
	var first = not Game.state.get("experiment",{}).get("completed",false)
	if distance<20 and not auto_gate and first: _interact()
	elif pending_visit and player.path_finished() and distance<34: _interact()
	if not player.route.is_empty():
		route_clock+=delta
		if route_clock>2:
			if player.position.distance_to(last_route_position)<5:
				player.cancel_path()
				pending_visit=false
				Game.notice("路线被遮挡，请换一个落脚点。")
			last_route_position=player.position
			route_clock=0
	if player.path_finished() and not ground.route.is_empty():
		ground.route=PackedVector2Array()
		ground.queue_redraw()
	moved.emit(player.position)
	queue_redraw()

func _draw() -> void:
	if data.is_empty(): return
	# Entrance marker lives on the walkable ground, not the middle of the roof.
	draw_arc(entrance,12,0,TAU,16,Color("f2d384"),2,false)
	draw_line(entrance+Vector2(-4,0),entrance+Vector2(4,0),Color("fff0bd"),2)
	if debug_geometry:
		for polygon in polygons:
			draw_colored_polygon(polygon,Color(1.0,0.2,0.3,0.3))
			var closed = polygon.duplicate()
			closed.append(closed[0])
			draw_polyline(closed,Color("ff637b"),2,false)
		var closed = boundary.duplicate()
		closed.append(closed[0])
		draw_polyline(closed,Color("f4d78b"),3,false)

func _unhandled_input(event: InputEvent) -> void:
	if paused: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C: toggle_geometry()
			KEY_E:
				if player.position.distance_to(entrance)<36: _interact()
			KEY_M:
				player.camera.zoom = Vector2.ONE*(float(data.scale.zoom) if player.camera.zoom.x<0.8 else 0.65)
	if reference_mode: return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var increment = 0.1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -0.1
			player.camera.zoom = Vector2.ONE*clampf(player.camera.zoom.x+increment,0.65,2.0)
		elif event.button_index==MOUSE_BUTTON_LEFT:
			var point = get_global_mouse_position()
			for polygon in polygons:
				if Geometry2D.is_point_in_polygon(point,polygon):
					route_to(data.building)
					return
			walk_to(point)

func set_paused(value: bool) -> void:
	paused = value
	player.set_locked(value or reference_mode)
	if value: player.cancel_path()
	if is_instance_valid(ui): ui.visible = not value

func _save_position() -> void:
	if not Game.state.has("reconstruction_positions"): Game.state["reconstruction_positions"]={}
	Game.state.reconstruction_positions[data.id]=[player.position.x,player.position.y]
	Game.save()

func return_home() -> void:
	player.cancel_path()
	player.position=safe_point(Vector2(data.spawn[0],data.spawn[1]))
	player.camera.reset_smoothing()
	pending_visit=false
	_save_position()
