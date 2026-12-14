extends RefCounted
## A ground-level perspective camera. The orbit is independent of the player's
## animated facing, so walking sideways or backwards cannot spin the camera.
var yaw := 0.0
var pitch := deg_to_rad(9.0)
var distance := 4.6
var current_distance := 4.6
var sphere := SphereShape3D.new()
var probe := PhysicsShapeQueryParameters3D.new()
var atmosphere: Environment
var entry_choices: Array = []
var entry_origin:=Vector3.ZERO

func _init() -> void:
	sphere.radius = .22
	probe.shape = sphere
	probe.margin = .025

func forward() -> Vector3:
	return Vector3(sin(yaw),0,cos(yaw))

func right() -> Vector3:
	return forward().cross(Vector3.UP)

func recenter(actor: Node3D) -> void:
	yaw = actor.rotation.y
	pitch = deg_to_rad(9)

func orbit(dx: float, dy: float) -> void:
	entry_choices.clear()
	yaw = wrapf(yaw-dx*.005,-PI,PI)
	pitch = clampf(pitch+dy*.004,deg_to_rad(-12),deg_to_rad(32))

func zoom(ticks: float) -> void:
	distance = clampf(distance+ticks*.55,2.6,7.0)

func enter(camera: Camera3D) -> void:
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 61
	camera.near = .06
	if atmosphere == null:
		atmosphere = camera.get_world_3d().environment.duplicate()
		var mat:=ShaderMaterial.new()
		mat.shader=preload("res://scripts/world/spring_sky.gdshader")
		atmosphere.sky=Sky.new()
		atmosphere.sky.sky_material=mat
		atmosphere.background_mode=Environment.BG_SKY
		atmosphere.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
		atmosphere.fog_enabled=true
		atmosphere.fog_light_color=Color("b2dcf0")
		atmosphere.fog_light_energy=.94
		atmosphere.fog_density=.0021
		atmosphere.fog_sky_affect=0.
	camera.environment = atmosphere

func place(camera: Camera3D, player: CharacterBody3D, delta: float, sample_world: bool) -> void:
	var pivot := player.global_position+Vector3.UP*1.31
	if not entry_choices.is_empty() and Vector2(player.position.x,player.position.z).distance_to(Vector2(entry_origin.x,entry_origin.z))>1.25:
		entry_choices.clear() # Do not reframe an ordinary toggle away from entry.
	if sample_world and not entry_choices.is_empty():
		var state:=player.get_world_3d().direct_space_state
		var best:=-INF
		var selected:=yaw
		probe.transform=Transform3D(Basis.IDENTITY,pivot)
		probe.exclude=[player.get_rid()]
		# At bus stops test the exact player shape against the actual imported
		# scene. Raise it just off the floor so the sweep measures obstructions
		# ahead, including benches below camera height.
		var exit_probe:=PhysicsShapeQueryParameters3D.new()
		var collider:=player.get_child(0) as CollisionShape3D
		exit_probe.shape=collider.shape
		exit_probe.transform=collider.global_transform.translated(Vector3.UP*.04)
		exit_probe.exclude=[player.get_rid()]
		exit_probe.collision_mask=player.collision_mask
		for choice: Dictionary in entry_choices:
			var direction: Vector3=choice.dir
			probe.motion=(-direction*cos(pitch)+Vector3.UP*sin(pitch))*distance
			var sweep:=state.cast_motion(probe)
			var room:=distance if sweep.is_empty() else float(sweep[0])*distance
			var score:=float(choice.score)-maxf(0,3.9-room)*22
			if choice.get("station_exit",false):
				exit_probe.motion=direction*3.8
				var clear:=state.cast_motion(exit_probe)
				if not clear.is_empty() and clear[0]<.99: score-=100.0*(1.3-clear[0])
			if score>best:
				selected=atan2(direction.x,direction.z)
				best=score
		entry_choices.clear()
		yaw=selected
		var body:=player.get_node_or_null("NativeCampusStudent") as Node3D
		if body!=null: body.rotation.y=yaw
	var arm := -forward()*cos(pitch)+Vector3.UP*sin(pitch)
	if sample_world:
		probe.transform = Transform3D(Basis.IDENTITY,pivot)
		probe.motion = arm*distance
		probe.exclude = [player.get_rid()]
		var state := player.get_world_3d().direct_space_state
		var fraction := state.cast_motion(probe)
		var safe := distance
		if not fraction.is_empty() and fraction[0]<1:
			safe = maxf(.02,distance*fraction[0]-.045)
		# Contract immediately even while turning; ease back out after a corner.
		current_distance = minf(safe,move_toward(current_distance,safe,8.5*delta))
	camera.global_position = pivot+arm*current_distance
	camera.look_at(pivot+Vector3.UP*.11,Vector3.UP)
