extends Node
## Engine regression only; visual fidelity is checked by review_blender_pixel.tscn.
## No login, no remote backend call, and profile_path is empty throughout.
const PREVIEW = preload("res://scenes/BlenderPixelPreview.tscn")
var checks = 0
var failures = 0
var preview: Control
var closed_received = false

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BLENDER_PIXEL: " + description)

func read_json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func descendants(node: Node, kind: String) -> Array:
	var result: Array = []
	if node.is_class(kind): result.append(node)
	for child in node.get_children(): result.append_array(descendants(child, kind))
	return result

func profile_snapshot() -> Dictionary:
	var result: Dictionary = {}
	if not DirAccess.dir_exists_absolute("user://profiles"): return result
	for name_value in DirAccess.get_files_at("user://profiles"):
		var path = "user://profiles/" + name_value
		result[name_value] = FileAccess.get_sha256(path)
	return result

func key(code: int, pressed: bool) -> void:
	var event = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func frames(count: int) -> void:
	for i in range(count): await get_tree().physics_frame

func _ready() -> void:
	Game.profile_path = ""
	Game.state = {"assets": {}, "events": {}, "test_sentinel": "do_not_mutate"}
	var before_state = Game.state.duplicate(true)
	var before_profiles = profile_snapshot()
	var data = read_json("res://data/blender_models/d201.json")
	var style = read_json("res://data/art_direction/blender_pixel.json")
	var report = read_json("res://assets/blender_campus/d201/build_report.json")
	check(FileAccess.file_exists("res://art/blender/d201/d201_pixel_courtyard.blend"), "editable .blend source retained")
	check(FileAccess.file_exists("res://assets/blender_campus/d201/d201_building.glb"), "independent building GLB exported")
	check(FileAccess.file_exists("res://assets/blender_campus/d201/d201_courtyard.glb"), "courtyard GLB exported")
	check(int(report.image_textures) == 0, "Blender source has no image texture nodes")
	check(int(report.building_mesh_objects) >= 22, "independent architectural shell, facade and roof components exported")
	check(data.parts.size() == 7, "seven named architecture parts specified")
	preview = PREVIEW.instantiate()
	add_child(preview)
	preview.input_enabled = false
	await frames(4)
	if preview.character == null or preview.model == null:
		check(false, "preview fully initializes")
		finish()
		return
	var meshes = descendants(preview.model, "MeshInstance3D")
	check(meshes.size() == int(report.all_mesh_objects), "Godot imported every Blender mesh object")
	check(descendants(preview.model, "Sprite3D").is_empty(), "no terrain/building sprite substitution")
	check(descendants(preview.model, "TextureRect").is_empty(), "no map bitmap in the imported model")
	var vertices = 0
	var textured = 0
	for node in meshes:
		check(node.mesh != null and node.mesh.get_surface_count() > 0, str(node.name) + " has real mesh surfaces")
		for surface in range(node.mesh.get_surface_count()):
			var arrays = node.mesh.surface_get_arrays(surface)
			vertices += arrays[Mesh.ARRAY_VERTEX].size()
			var material = node.get_active_material(surface)
			if material is BaseMaterial3D:
				for texture_slot in range(BaseMaterial3D.TEXTURE_MAX):
					if material.get_texture(texture_slot) != null: textured += 1
	check(vertices > 10000, "actual 3D geometry loaded, not empty resource wrappers")
	check(textured == 0, "building/vegetation materials have no raster textures")
	var colliders = preview.world.find_children("BuildingCollision_*", "StaticBody3D", true, false)
	check(colliders.size() == 7, "all seven wings have independent 3D collisions")
	for part in data.parts:
		var name_value = "BuildingCollision_" + part.id
		var body = preview.world.get_node_or_null(NodePath(name_value))
		check(body != null, name_value + " present")
		if body == null: continue
		var shape: ConvexPolygonShape3D = body.get_child(0).shape
		check(shape != null and shape.points.size() == part.polygon.size()*2, part.id + " all footprint corners extruded")
		var peak = 0.0
		for p in shape.points: peak = maxf(peak,p.y)
		check(is_equal_approx(peak, float(part.floors)*float(data.floor_height)), part.id + " height matches source")
		var center = Vector3.ZERO
		for raw in part.polygon: center += preview.design_position(raw)
		center /= part.polygon.size()
		var ray = PhysicsRayQueryParameters3D.create(center+Vector3.UP*20,center+Vector3.UP*0.5)
		ray.exclude = [preview.character.get_rid()]
		var hit = preview.world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not hit.is_empty() and hit.collider == body, part.id + " collision active in the physics space")
	check(is_equal_approx(float(preview.character.get_meta("height")),1.7), "student height is fixed at 1.7 design units")
	check(is_equal_approx(float(style.door_height),2.4), "door height is 2.4 design units")
	check(is_equal_approx(float(style.building_floor_height),float(data.floor_height)) and is_equal_approx(float(data.floor_height),3.2), "floor scale consistent between geometry and art direction")
	var student_sprite: Sprite3D = preview.character.get_node("DepthOccludedPixelStudent")
	check(is_equal_approx(student_sprite.pixel_size*18.0,1.7), "pixel student size is not enlarged to conceal scale mismatches")
	check(student_sprite.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y, "student stays vertically grounded in the 3D world")
	check(student_sprite.alpha_cut == SpriteBase3D.ALPHA_CUT_DISCARD, "student uses depth-tested alpha cutout for building occlusion")
	check(preview.viewport.size == Vector2i(640,400), "live 3D renders at 640x400")
	check(preview.viewport.own_world_3d, "preview has a separate 3D physics/render world")
	check(preview.viewport.msaa_3d == Viewport.MSAA_4X and preview.viewport.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "geometry resolves thin markings before the nearest pixel display")
	check(preview.get_node("NearestPixelDisplay").texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "nearest-neighbour image presentation")
	check(preview.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "orthographic projection")
	check(is_equal_approx(preview.camera.size,float(style.overview_size)), "overview camera scale from data")
	preview.set_overview(false)
	check(is_equal_approx(preview.camera.size,float(style.walking_size)), "walking camera scale from data")
	await frames(10)
	check(preview.character.position.y > -0.1 and preview.character.position.y < 0.3, "student settles on the ground")
	var start: Vector3 = preview.character.position
	preview.input_enabled = true
	key(KEY_D,true)
	await frames(60)
	key(KEY_D,false)
	await frames(1)
	var walked: float = preview.character.position.distance_to(start)
	check(absf(walked-preview.walk_metres_per_second)<.22, "one second at configured walking speed, including first step")
	check(preview.puppet.phase > 0, "walking drives articulated avatar animation")
	preview.input_enabled = false
	preview.set_physics_process(false)
	# Sweep directly into the entrance wall; do not rely only on static shape counts.
	preview.character.position = Vector3(-0.5,0.2,24)
	var hit = preview.character.move_and_collide(Vector3(0,0,-40))
	check(hit != null and str(hit.get_collider().name) == "BuildingCollision_EntranceMain", "student cannot walk through the entrance facade")
	check(preview.character.position.z > 3.2, "wall sweep stops at the real footprint plus capsule radius")
	# The U courtyard must not be filled by a single convex building collision.
	preview.character.position = Vector3(-0.5,0.2,21)
	var courtyard_hit = preview.character.move_and_collide(Vector3(40,0,0))
	check(courtyard_hit == null and preview.character.position.x > 39, "courtyard gap remains traversable between independent wings")
	preview.character.position = Vector3(74,0.2,40)
	var boundary_hit = preview.character.move_and_collide(Vector3(20,0,0))
	check(boundary_hit != null and preview.character.position.x < 76, "preview boundary prevents leaving the modeled site")
	preview.closed.connect(func(): closed_received = true)
	var close_button: Button
	for button in descendants(preview,"Button"):
		if button.text == "返回游戏": close_button = button
	check(close_button != null, "return-to-game control exists")
	if close_button != null: close_button.pressed.emit()
	check(closed_received, "return-to-game emits close signal")
	preview.queue_free()
	await get_tree().process_frame
	check(Game.state == before_state and Game.profile_path.is_empty(), "preview open, movement and close do not mutate game state or save routing")
	check(profile_snapshot() == before_profiles, "all existing profile files remain byte-identical")
	finish()

func finish() -> void:
	key(KEY_D,false)
	key(KEY_SHIFT,false)
	print("BLENDER_PIXEL_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
