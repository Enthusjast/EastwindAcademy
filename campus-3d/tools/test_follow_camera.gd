extends Node
var failures := 0
var checks := 0
var cap := false

func verify(v: bool, label: String) -> void:
	checks+=1
	if not v:
		failures+=1
		push_error("FOLLOW_CAMERA "+label)

func ticks(n: int) -> void:
	for i in n: await get_tree().physics_frame

func button(k: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode=k
	e.pressed=pressed
	Input.parse_input_event(e)

func shot(label: String) -> void:
	if not cap: return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	verify(get_viewport().get_texture().get_image().save_png("res://tools/qa/"+label+".png")==OK,label)

func _ready() -> void: call_deferred("run")

func run() -> void:
	cap=OS.get_cmdline_user_args().has("--capture")
	Game.profile_path=""
	Game.state={"name":"校区镜头实测","guided":true,"settings":{},"events":{},"experiment":{"completed":true}}
	var main=preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	var c=main.campus
	c.switch_region("south",false)
	c.set_atlas(false)
	await ticks(8)
	var p=c.preview
	var actor: CharacterBody3D=c.player
	var cam: Camera3D=p.camera
	# Start the repeatable walk on the pitch, not by a bus shelter; the shelter's
	# real columns would also shorten the camera after the synthetic wall is gone.
	var open_pitch: Vector3 = c.source_to_world([730,539])
	verify(c.is_walkable(open_pitch),"test starts on open ground")
	actor.position=open_pitch+Vector3.UP*.08
	p.previous_position=actor.position
	p.student_body.face(c.source_to_world([720,420])-open_pitch)
	await ticks(12)
	var anchor:=actor.position
	var radius: float=actor.get_child(0).shape.radius
	var height: float=actor.get_child(0).shape.height
	verify(cam.projection==Camera3D.PROJECTION_ORTHOGONAL,"default overhead retained")
	button(KEY_C,true)
	await ticks(2)
	button(KEY_C,false)
	await ticks(35)
	verify(p.third_person and c.orbit_hint.visible and cam.projection==Camera3D.PROJECTION_PERSPECTIVE,"actual C input toggles view")
	verify(absf(cam.global_position.y-actor.global_position.y)<2.8 and cam.global_position.distance_to(actor.global_position)<8,"camera is at street level")
	verify(anchor.distance_to(actor.position)<.06 and radius==actor.get_child(0).shape.radius and height==actor.get_child(0).shape.height,"switching view does not move or scale actor")
	verify(not cam.is_position_behind(actor.position+Vector3.UP),"avatar in front of lens")
	await shot("south_third_person_walk")
	var heading: float=p.follow.yaw
	var drag:=InputEventMouseMotion.new()
	drag.position=Vector2(1000,550)
	var click:=InputEventMouseButton.new()
	click.position=drag.position
	click.button_index=MOUSE_BUTTON_RIGHT
	click.button_mask=MOUSE_BUTTON_MASK_RIGHT
	click.pressed=true
	get_viewport().push_input(click,true)
	drag.relative=Vector2(135,-16)
	drag.screen_relative=drag.relative
	drag.button_mask=MOUSE_BUTTON_MASK_RIGHT
	get_viewport().push_input(drag,true)
	await ticks(2)
	click.button_mask=0
	click.pressed=false
	get_viewport().push_input(click,true)
	verify(absf(angle_difference(heading,p.follow.yaw))>.45,"real world-canvas RMB drag orbits")
	var initial_zoom:float=p.follow.distance
	var wheel:=InputEventMouseButton.new()
	wheel.position=drag.position
	wheel.button_index=MOUSE_BUTTON_WHEEL_UP
	wheel.pressed=true
	get_viewport().push_input(wheel,true)
	await ticks(2)
	verify(p.follow.distance<initial_zoom,"wheel adjusts perspective distance, not overhead mode")
	var facing:Vector3=p.follow.forward()
	var start:=actor.position
	button(KEY_W,true)
	await ticks(12)
	button(KEY_W,false)
	await ticks(2)
	verify((actor.position-start).dot(facing)>.25,"W walks into the view after yawing")
	# The actual campus physics space, a temporary wall at a known distance.
	var block:=StaticBody3D.new()
	var hit:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(3,3,.2)
	hit.shape=shape
	block.add_child(hit)
	p.world.add_child(block)
	block.position=actor.position-facing*1.5+Vector3.UP*1.3
	block.look_at(block.position+facing,Vector3.UP)
	await ticks(4)
	verify(p.follow.current_distance<1.55,"wall shortens the camera boom before it clips")
	block.queue_free()
	await ticks(35)
	verify(p.follow.current_distance>2.6,"camera eases out after obstruction clears")
	c.set_atlas(true)
	verify(cam.projection==Camera3D.PROJECTION_ORTHOGONAL and not c.view_toggle.visible,"atlas is still orthographic")
	c._choose_perspective(false)
	c.set_atlas(false)
	verify(cam.projection==Camera3D.PROJECTION_PERSPECTIVE and p.third_person,"close atlas restores walking preference")
	c.set_paused(true)
	c._choose_perspective(false)
	c.set_paused(false)
	verify(p.third_person,"menus cannot change the view underneath")
	if cap:
		var here: Vector3 = c.source_to_world([699,449])
		var stadium: Vector3 = c.source_to_world([734,535])
		if c.is_walkable(here):
			actor.position=here+Vector3.UP*.08
			p.student_body.face(stadium-here)
			p.follow.recenter(p.student_body)
			await ticks(40)
			await shot("south_sports_third_person")
	c.switch_region("east",false)
	verify(c.preview.third_person and c.preview.camera.projection==Camera3D.PROJECTION_PERSPECTIVE,"campus change keeps preference")
	c.view_toggle.pressed.emit()
	verify(not c.preview.third_person and c.lens_selector.visible and c.preview.camera.projection==Camera3D.PROJECTION_ORTHOGONAL,"button restores overhead")
	verify(Game.profile_path.is_empty(),"no real save")
	print("FOLLOW_CAMERA checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
