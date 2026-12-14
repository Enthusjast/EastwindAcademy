extends CharacterBody2D
## 玩家（Godot 原生 CharacterBody2D）
## 用 move_and_slide() 做碰撞，Camera2D 跟随。

const SPEED := 200.0
const DIR_ROW := {"down": 0, "left": 1, "right": 2, "up": 3}
var move_speed: float = SPEED
var world_bounds: Rect2 = Rect2()

@onready var sprite: Sprite2D = $Sprite
@onready var camera: Camera2D = $Camera

var facing := "down"
var frames := ["idle", "idle"]
var anim_time := 0.0
var step_index := 0
var input_locked := false
var avatar: Node2D
var previous_visual_position=Vector2.ZERO
var motion_config: Dictionary={}

func _ready() -> void:
	add_to_group("player")
	_apply_frame()
	motion_config=JSON.parse_string(FileAccess.get_file_as_string("res://data/overworld_avatar.json"))
	avatar=preload("res://scripts/world/overworld_avatar.gd").new()
	avatar.name="NativeAvatar"
	add_child(avatar)
	sprite.visible=false
	previous_visual_position=global_position
	if camera:
		camera.limit_left = 0
		camera.limit_top = 0
		var w: Array = Game.config.get("world", [64, 48])
		camera.limit_right = int(w[0]) * 32
		camera.limit_bottom = int(w[1]) * 32

func _physics_process(delta: float) -> void:
	if input_locked:
		velocity = Vector2.ZERO
		move_and_slide()
		return

	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		cancel_path()
	elif not route.is_empty():
		if route_index < route.size() and global_position.distance_to(route[route_index]) < 8:
			route_index += 1
		if route_index < route.size():
			waypoint = route[route_index]
		else:
			cancel_path()

	# 点击寻路（由 campus 设置 waypoint）
	if dir == Vector2.ZERO and waypoint != Vector2.INF:
		var to := waypoint - global_position
		if to.length() < 8.0:
			waypoint = Vector2.INF
		else:
			dir = to.normalized()

	var target_velocity=dir.normalized()*move_speed*(1.6 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	var response=float(motion_config.get("acceleration",850)) if dir!=Vector2.ZERO else float(motion_config.get("deceleration",1100))
	velocity=velocity.move_toward(target_velocity,response*delta)
	move_and_slide()
	var world: Array = Game.config.get("world",[64,48])
	var bounds := world_bounds if world_bounds.has_area() else Rect2(0,0,float(world[0])*32,float(world[1])*32)
	global_position.x=clampf(global_position.x,bounds.position.x+8,bounds.end.x-8)
	global_position.y=clampf(global_position.y,bounds.position.y+8,bounds.end.y-8)

	if dir != Vector2.ZERO:
		_update_facing(dir)
		anim_time += delta
		if anim_time >= 0.13:
			anim_time = 0.0
			step_index = 1 - step_index
			_apply_frame()
	else:
		step_index = 0
		_apply_frame()
		anim_time = 0.0

func _process(delta: float) -> void:
	if not is_instance_valid(avatar): return
	var displacement=global_position-previous_visual_position
	# Teleport/loading is not a stride. Animate actual post-collision travel, not input.
	if displacement.length()>move_speed*maxf(delta,0.05)*3 or input_locked: displacement=Vector2.ZERO
	avatar.animate(displacement,delta,Input.is_physical_key_pressed(KEY_SHIFT),velocity.length())
	previous_visual_position=global_position

var waypoint := Vector2.INF
var route = PackedVector2Array()
var route_index = 0

func follow_path(points: PackedVector2Array) -> void:
	route=points
	route_index=0
	waypoint=points[0] if not points.is_empty() else Vector2.INF

func cancel_path() -> void:
	route=PackedVector2Array()
	route_index=0
	waypoint=Vector2.INF

func path_finished() -> bool:
	return route.is_empty() and waypoint==Vector2.INF

func _update_facing(dir: Vector2) -> void:
	if absf(dir.x) > absf(dir.y):
		facing = "right" if dir.x > 0 else "left"
	else:
		facing = "down" if dir.y > 0 else "up"

func _apply_frame() -> void:
	if not sprite:
		return
	sprite.frame = int(DIR_ROW.get(facing, 0)) * 2 + step_index

func set_locked(value: bool) -> void:
	input_locked = value
	if value:
		velocity = Vector2.ZERO

func walk_to(target: Vector2) -> void:
	waypoint = target
