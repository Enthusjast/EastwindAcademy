extends Node2D
## Configuration owns tiles, collision geometry, entrances and first-visit triggers.
## PNG atlases are decoded at runtime; program art remains the explicit fallback.
signal place_entered(place: Dictionary)
signal position_saved(position: Vector2)
signal tile_art_changed

const TILE := 32
const GRID := Vector2i(64, 48)
const MAP_SIZE := Vector2(2048, 1536)
const SPEED := 220.0
var paused: bool = false
var content: Dictionary
var spawn: Vector2
var player: CharacterBody2D
var places: Array = []
var event_states: Dictionary = {}
var auto_fired: Dictionary = {}
var last_saved := Vector2.ZERO
var save_elapsed := 0.0
var nearest: Dictionary = {}
var hint: Label
var map_font: Font
var definition: Dictionary = {}
var tile_layers: Dictionary = {}
var layer_definitions: Dictionary = {}
var layer_cells: Dictionary = {}
var loaded_art: Dictionary = {}
var collision_rects: Array[Rect2] = []
var event_rects: Dictionary = {}
var interaction_radius := 88.0

class PaintLayer extends Node2D:
	var campus: Node2D
	var kind: String
	func _draw() -> void:
		campus.paint_layer(self, kind)

class PlayerActor extends CharacterBody2D:
	var walking := false
	var animation_time := 0.0
	var frames: SpriteFrames
	var facing := "down"
	var anchor := Vector2(32,64)
	func _process(delta: float) -> void:
		animation_time += delta
		queue_redraw()
	func _draw() -> void:
		if frames != null:
			var action := ("walk_" if walking else "idle_") + facing
			if frames.has_animation(action):
				var count := frames.get_frame_count(action)
				if count > 0:
					var index := int(animation_time * frames.get_animation_speed(action)) % count
					draw_texture(frames.get_frame_texture(action,index), -anchor)
					return
		var stride := sin(animation_time * 14.0) * 3.0 if walking else 0.0
		draw_ellipse_shadow()
		draw_rect(Rect2(-9, -20, 18, 15), Color("355782"))
		draw_rect(Rect2(-7, -31, 14, 13), Color("edc7a0"))
		draw_rect(Rect2(-8, -33, 16, 5), Color("26394e"))
		draw_rect(Rect2(-7, -5, 5, 8 + stride), Color("293e58"))
		draw_rect(Rect2(2, -5, 5, 8 - stride), Color("293e58"))
	func draw_ellipse_shadow() -> void:
		draw_circle(Vector2(0, 2), 11, Color(0.1, 0.2, 0.12, 0.3))

func _init(map_content: Dictionary = {}, position_on_map: Vector2 = Vector2.INF) -> void:
	content = map_content
	spawn = position_on_map

func _ready() -> void:
	places = content.get("places", [])
	map_font = load("res://assets/font.ttc") if ResourceLoader.exists("res://assets/font.ttc") else ThemeDB.fallback_font
	_configure_input()
	definition = content.get("map", {})
	for spec in definition.get("layers", []):
		if spec.kind == "tiles":
			var layer := TileMapLayer.new()
			layer.name = str(spec.layerId).capitalize()
			layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			add_child(layer)
			tile_layers[spec.layerId] = layer
			layer_definitions[spec.layerId] = spec
			layer_cells[spec.layerId] = _tile_cells(spec)
			var fallback := PaintLayer.new()
			fallback.name = "Fallback"
			fallback.campus = self
			fallback.kind = spec.layerId
			layer.add_child(fallback)
		elif spec.kind == "collision":
			for rect in spec.regions:
				collision_rects.append(_rect(rect))
		elif spec.kind == "events":
			interaction_radius = float(spec.interactionRadius)
			for rect in spec.regions:
				event_rects[rect.placeId] = _rect(rect)
	var labels := PaintLayer.new()
	labels.name = "Labels"
	labels.campus = self
	labels.kind = "labels"
	labels.z_index = 1
	add_child(labels)
	var collisions := Node2D.new()
	collisions.name = "Collisions"
	add_child(collisions)
	for place in places:
		collision_rects.append(_rect(place))
	for rect in collision_rects:
		_add_collision(collisions, rect)
	_add_collision(collisions, Rect2(-32, -32, 2112, 32))
	_add_collision(collisions, Rect2(-32, 1536, 2112, 32))
	_add_collision(collisions, Rect2(-32, 0, 32, 1536))
	_add_collision(collisions, Rect2(2048, 0, 32, 1536))
	var regions := Node2D.new()
	regions.name = "EventRegions"
	add_child(regions)
	for place_id in event_rects:
		var rect: Rect2 = event_rects[place_id]
		var region := Area2D.new()
		region.name = place_id
		region.position = rect.get_center()
		region.collision_layer = 0
		region.collision_mask = 1
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = rect.size
		shape.shape = box
		region.add_child(shape)
		regions.add_child(region)
	player = PlayerActor.new()
	player.name = "Player"
	var configured_spawn: Dictionary = definition.get("spawn", {"x":1024,"y":1184})
	player.position = spawn if is_walkable(spawn) else Vector2(float(configured_spawn.x), float(configured_spawn.y))
	player.collision_layer = 1
	player.collision_mask = 1
	var player_shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 10
	player_shape.shape = circle
	player.add_child(player_shape)
	add_child(player)
	var camera := Camera2D.new()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(MAP_SIZE.x)
	camera.limit_bottom = int(MAP_SIZE.y)
	camera.position_smoothing_enabled = false
	player.add_child(camera)
	hint = Label.new()
	hint.position = Vector2(-160, 32)
	hint.size = Vector2(320, 36)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color("1e2a23"))
	hint.add_theme_color_override("font_shadow_color", Color("ffffff"))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	player.add_child(hint)
	last_saved = player.position
	update_events(content.get("eventStates", []))

func _configure_input() -> void:
	var actions := {"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT], "move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN], "interact": [KEY_E]}
	for action in actions:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in actions[action]:
			var input := InputEventKey.new()
			input.physical_keycode = key
			if not InputMap.action_has_event(action, input):
				InputMap.action_add_event(action, input)

func update_events(events: Array) -> void:
	for event in events:
		event_states[str(event.eventId)] = str(event.status)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	var direction := Vector2.ZERO if paused else Input.get_vector("move_left", "move_right", "move_up", "move_down")
	player.velocity = direction * SPEED
	player.walking = direction.length_squared() > 0
	if direction != Vector2.ZERO:
		player.facing = ("right" if direction.x > 0 else "left") if absf(direction.x) > absf(direction.y) else ("down" if direction.y > 0 else "up")
	player.move_and_slide()
	save_elapsed += delta
	if save_elapsed >= 1.25:
		save_elapsed = 0
		flush_position()
	if paused:
		hint.text = ""
		return
	nearest = {}
	var distance := interaction_radius
	for place in places:
		var candidate := player.position.distance_to(Vector2(float(place.entranceX), float(place.entranceY)))
		if candidate < distance and event_rects.get(str(place.placeId), Rect2()).has_point(player.position):
			distance = candidate
			nearest = place
	if nearest.is_empty():
		hint.text = ""
		return
	hint.text = "E / 点击 · " + str(nearest.name)
	var event_id: String = str(nearest.get("eventId", ""))
	for event in content.get("events", []):
		if event.eventId == event_id and event.trigger.mode == "first_enter" and distance < float(event.trigger.radius) and not auto_fired.has(event_id) and event_states.get(event_id, "undiscovered") != "completed":
			auto_fired[event_id] = true
			_enter(nearest)
			break

func _unhandled_input(event: InputEvent) -> void:
	if paused or nearest.is_empty():
		return
	if event.is_action_pressed("interact"):
		_enter(nearest)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var entrance := Vector2(float(nearest.entranceX), float(nearest.entranceY))
		var building := Rect2(float(nearest.x), float(nearest.y), float(nearest.width), float(nearest.height))
		if entrance.distance_to(get_global_mouse_position()) <= 64 or building.has_point(get_global_mouse_position()):
			_enter(nearest)
			get_viewport().set_input_as_handled()

func _enter(place: Dictionary) -> void:
	flush_position()
	place_entered.emit(place)

func flush_position(force: bool = false) -> void:
	if is_instance_valid(player) and is_walkable(player.position) and player.position.distance_to(last_saved) >= (0.001 if force else 4.0):
		last_saved = player.position
		position_saved.emit(last_saved)

func is_walkable(point: Vector2) -> bool:
	if not point.is_finite() or point.x < 10 or point.y < 10 or point.x > MAP_SIZE.x - 10 or point.y > MAP_SIZE.y - 10:
		return false
	for rectangle in collision_rects:
		if rectangle.grow(10).has_point(point):
			return false
	return true

func _rect(spec: Dictionary) -> Rect2:
	return Rect2(float(spec.x), float(spec.y), float(spec.width), float(spec.height))

func _tile_cells(spec: Dictionary) -> Dictionary:
	var cells: Dictionary = {}
	if int(spec.fill) >= 0:
		for y in range(GRID.y):
			for x in range(GRID.x):
				cells[Vector2i(x,y)] = int(spec.fill)
	for stamp in spec.stamps:
		for y in range(int(stamp.y), int(stamp.y + stamp.height)):
			for x in range(int(stamp.x), int(stamp.x + stamp.width)):
				_set_tile(cells, Vector2i(x,y), int(stamp.tile))
	for cell in spec.cells:
		_set_tile(cells, Vector2i(int(cell.x),int(cell.y)), int(cell.tile))
	return cells

func _set_tile(cells: Dictionary, point: Vector2i, tile: int) -> void:
	if tile < 0:
		cells.erase(point)
	else:
		cells[point] = tile

func apply_tile_layer(layer_id: String, texture: Texture2D, asset: Dictionary) -> bool:
	# Validate the entire atlas before replacing any visible cells. No imported scripts/resources.
	if not tile_layers.has(layer_id) or texture == null or asset.get("type", "") != "tile":
		return false
	var spec: Dictionary = layer_definitions[layer_id]
	if spec.get("assetId") == null or str(spec.assetId) != str(asset.get("assetId", "")):
		return false
	var width := texture.get_width()
	var height := texture.get_height()
	if width < TILE or height < TILE or width > 4096 or height > 4096 or width % TILE != 0 or height % TILE != 0 or width != int(asset.get("width",0)) or height != int(asset.get("height",0)):
		return false
	var columns := width / TILE
	var count := columns * (height / TILE)
	var cells: Dictionary = layer_cells[layer_id]
	var used: Dictionary = {}
	for value in cells.values():
		var index := int(value)
		if index < 0 or index >= count:
			return false
		used[index] = true
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(TILE,TILE)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = texture
	atlas.texture_region_size = Vector2i(TILE,TILE)
	for index in used:
		atlas.create_tile(Vector2i(int(index) % int(columns), int(index) / int(columns)))
	tiles.add_source(atlas,0)
	var layer: TileMapLayer = tile_layers[layer_id]
	layer.clear()
	layer.tile_set = tiles
	for point in cells:
		var index: int = cells[point]
		layer.set_cell(point, 0, Vector2i(index % int(columns), index / int(columns)))
	layer.get_node("Fallback").hide()
	loaded_art[layer_id] = asset.duplicate(true)
	tile_art_changed.emit()
	return true

func art_notice() -> String:
	var temporary := bool(definition.get("temporary", true))
	for layer_id in tile_layers:
		temporary = temporary or not loaded_art.has(layer_id) or bool(layer_definitions[layer_id].temporary) or bool(loaded_art.get(layer_id, {}).get("temporary", true))
	return "简化示意地图 · 临时美术 · 不作真实导航" if temporary else "校园主题地图 · 不作真实导航"

func _add_collision(parent: Node2D, rectangle: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rectangle.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rectangle.size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)

func paint_layer(canvas: Node2D, kind: String) -> void:
	var font := map_font
	if kind == "labels":
		for place in places:
			var rect := _rect(place)
			canvas.draw_string(font, rect.position + Vector2(10,-12), str(place.name), HORIZONTAL_ALIGNMENT_LEFT,-1,19,Color("283a30"))
			var entrance := Vector2(float(place.entranceX), float(place.entranceY))
			canvas.draw_circle(entrance, 16, Color("4c7162"))
			canvas.draw_string(font, entrance + Vector2(-6,6), "E", HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color.WHITE)
		var origin: Dictionary = definition.get("spawn", {"x":1024,"y":1184})
		canvas.draw_string(font, Vector2(float(origin.x)-280,float(origin.y)-24), "校园出生点 · WASD / 方向键移动", HORIZONTAL_ALIGNMENT_LEFT,-1,20,Color("304c3c"))
		return
	var cells: Dictionary = layer_cells.get(kind,{})
	for point in cells:
		var rect := Rect2(Vector2(point * TILE), Vector2(TILE,TILE))
		match int(cells[point]):
			0:
				canvas.draw_rect(rect,Color("b4c59b"))
				if (point.x * 7 + point.y * 11) % 13 == 0:
					canvas.draw_rect(Rect2(rect.position+Vector2(8,12),Vector2(3,4)),Color("98af85"))
			1: canvas.draw_rect(rect,Color("d8d0b9"))
			2:
				canvas.draw_rect(rect,Color("718b86"))
				canvas.draw_rect(Rect2(rect.position+Vector2(8,8),Vector2(16,16)),Color("c5dfcf"))
			3:
				canvas.draw_rect(Rect2(rect.position+Vector2(13,14),Vector2(6,18)),Color("725a43"))
				canvas.draw_rect(Rect2(rect.position+Vector2(2,0),Vector2(28,24)),Color("638c68"))
			4:
				canvas.draw_rect(Rect2(rect.position+Vector2(8,12),Vector2(16,20)),Color("946b53"))
				canvas.draw_rect(Rect2(rect.position+Vector2(10,0),Vector2(12,12)),Color("edc7a0"))
			_: canvas.draw_rect(rect, Color("718b86"))

func set_leader_frames(frames: SpriteFrames, anchor: Dictionary = {"x":32,"y":64}) -> void:
	if is_instance_valid(player):
		player.frames = frames
		player.anchor = Vector2(float(anchor.x),float(anchor.y))
