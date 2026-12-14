extends "res://scripts/world/blender_pixel_preview.gd"
## Use the D201 courtyard and the gameplay meshes while signing in. There is
## no collision world, roster selection, player input or saved state here.
func _start_world() -> void:
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_key_input(false)
	get_node("NearestPixelDisplay").stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	student_body=preload("res://scripts/world/campus_student_body.gd").new()
	world.add_child(student_body)
	var plaza:=design_position(data.spawn)
	student_body.position=plaza+Vector3.UP*_courtyard_surface(plaza)
	student_body.face(Vector3(.12,0,1.))
	grove.focus(plaza,0.0)
	follow.enter(camera)
	camera.fov=47.
	camera.position=plaza+Vector3(-1.35,1.19,3.23)
	camera.look_at(plaza+Vector3(1.20,1.13,.49))
	world.get_node("WarmAfternoonSun").directional_shadow_max_distance=64.

func _process(delta: float) -> void:
	if student_body: student_body.step(Vector3.ZERO,delta,false)
