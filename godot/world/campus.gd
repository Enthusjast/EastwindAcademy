extends Node2D
## Temporary program-drawn campus: 64 x 48 tiles at 32 px, schematic layout.
## Five semantic layers remain separate so approved tiles can replace the drawings.
signal place_entered(place: Dictionary)
signal position_saved(position: Vector2)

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

func _init(map_content: Dictionary = {}, position_on_map: Vector2 = Vector2(1024, 1184)) -> void:
	content = map_content
	spawn = position_on_map

func _ready() -> void:
	places = content.get("places", [])
	map_font = load("res://assets/font.ttc") if ResourceLoader.exists("res://assets/font.ttc") else ThemeDB.fallback_font
	_configure_input()
	for kind in ["Ground", "Buildings", "Decorations"]:
		var layer := PaintLayer.new()
		layer.name = kind
		layer.campus = self
		layer.kind = kind
		add_child(layer)
	var collisions := Node2D.new()
	collisions.name = "Collisions"
	add_child(collisions)
	for place in places:
		_add_collision(collisions, Rect2(float(place.x), float(place.y), float(place.width), float(place.height)))
	_add_collision(collisions, Rect2(-32, -32, 2112, 32))
	_add_collision(collisions, Rect2(-32, 1536, 2112, 32))
	_add_collision(collisions, Rect2(-32, 0, 32, 1536))
	_add_collision(collisions, Rect2(2048, 0, 32, 1536))
	var regions := Node2D.new()
	regions.name = "EventRegions"
	add_child(regions)
	for place in places:
		var region := Area2D.new()
		region.name = str(place.placeId)
		region.position = Vector2(float(place.entranceX), float(place.entranceY))
		region.collision_layer = 0
		region.collision_mask = 1
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 72
		shape.shape = circle
		region.add_child(shape)
		regions.add_child(region)
	player = PlayerActor.new()
	player.name = "Player"
	player.position = spawn if is_walkable(spawn) else Vector2(1024, 1184)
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
	var distance := 88.0
	for place in places:
		var candidate := player.position.distance_to(Vector2(float(place.entranceX), float(place.entranceY)))
		if candidate < distance:
			distance = candidate
			nearest = place
	if nearest.is_empty():
		hint.text = ""
		return
	hint.text = "E / 点击 · " + str(nearest.name)
	var event_id: String = str(nearest.get("eventId", ""))
	if not event_id.is_empty() and distance < 60 and not auto_fired.has(event_id) and event_states.get(event_id, "undiscovered") != "completed":
		auto_fired[event_id] = true
		_enter(nearest)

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

func flush_position() -> void:
	if is_instance_valid(player) and is_walkable(player.position) and player.position.distance_to(last_saved) >= 4:
		last_saved = player.position
		position_saved.emit(last_saved)

func is_walkable(point: Vector2) -> bool:
	if point.x < 12 or point.y < 12 or point.x > MAP_SIZE.x - 12 or point.y > MAP_SIZE.y - 12:
		return false
	for place in places:
		if Rect2(float(place.x) - 10, float(place.y) - 10, float(place.width) + 20, float(place.height) + 20).has_point(point):
			return false
	return true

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
	if kind == "Ground":
		canvas.draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), Color("b4c59b"))
		for y in range(GRID.y):
			for x in range(GRID.x):
				if (x * 7 + y * 11) % 13 == 0:
					canvas.draw_rect(Rect2(x * TILE + 8, y * TILE + 12, 3, 4), Color("98af85"))
		for road in [Rect2(64, 448, 1920, 112), Rect2(64, 912, 1920, 176), Rect2(944, 448, 128, 768), Rect2(416, 448, 96, 608), Rect2(1504, 448, 96, 608), Rect2(288, 944, 288, 96), Rect2(832, 1120, 384, 96)]:
			canvas.draw_rect(road, Color("d8d0b9"))
	elif kind == "Buildings":
		for place in places:
			var rect := Rect2(float(place.x), float(place.y), float(place.width), float(place.height))
			var color := Color("718b86") if place.kind != "battle" else Color("756078")
			canvas.draw_rect(Rect2(rect.position + Vector2(8, 10), rect.size), Color(0.15, 0.2, 0.14, 0.22))
			canvas.draw_rect(rect, color)
			canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 20)), color.darkened(0.25))
			for wx in range(int(rect.position.x) + 24, int(rect.end.x) - 16, 48):
				for wy in range(int(rect.position.y) + 40, int(rect.end.y) - 32, 40):
					canvas.draw_rect(Rect2(wx, wy, 20, 18), Color("c5dfcf"))
			canvas.draw_rect(Rect2(rect.get_center().x - 14, rect.end.y - 30, 28, 30), Color("334945"))
			canvas.draw_string(font, rect.position + Vector2(10, -12), str(place.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color("283a30"))
	else:
		for place in places:
			var entrance := Vector2(float(place.entranceX), float(place.entranceY))
			canvas.draw_circle(entrance, 16, Color("4c7162"))
			canvas.draw_string(font, entrance + Vector2(-6, 6), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
			if place.kind == "dialogue":
				canvas.draw_rect(Rect2(entrance + Vector2(23, -20), Vector2(16, 22)), Color("946b53"))
				canvas.draw_rect(Rect2(entrance + Vector2(25, -31), Vector2(12, 12)), Color("edc7a0"))
		for tree in [Vector2(192, 608), Vector2(704, 320), Vector2(1280, 320), Vector2(1856, 608), Vector2(640, 1136), Vector2(1344, 1168), Vector2(256, 1280)]:
			canvas.draw_rect(Rect2(tree + Vector2(-5, 0), Vector2(10, 22)), Color("725a43"))
			canvas.draw_rect(Rect2(tree + Vector2(-22, -30), Vector2(44, 42)), Color("638c68"))
		canvas.draw_string(font, Vector2(736, 1160), "校园出生点 · WASD / 方向键移动", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("304c3c"))
		canvas.draw_string(font, Vector2(64, 1456), "临时程序绘图 · 校园主题示意图，不用于真实导航 · 全部地点可从道路抵达", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("3e5846"))

func set_leader_frames(frames: SpriteFrames, anchor: Dictionary = {"x":32,"y":64}) -> void:
	if is_instance_valid(player):
		player.frames = frames
		player.anchor = Vector2(float(anchor.x),float(anchor.y))
