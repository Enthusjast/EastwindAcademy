extends Control
## CLI regression for the two actual playable underpass approaches. There is no
## real profile and no change to any building, portal, save file, or map config.
const SCENE = preload("res://scenes/CampusBlender.tscn")
var campus
var checks := 0
var failures := 0
var capture := false

func check(value: bool, message: String) -> bool:
	checks += 1
	if not value:
		failures += 1
		push_error("TUNNEL_PORTAL "+str(campus.region.id)+": "+message)
	return value

func portal() -> Node3D:
	return campus.preview.get("tunnel") as Node3D

func foot() -> Vector3:
	return portal().to_local(campus.player.global_position)

func gate() -> Dictionary:
	for m in campus.markers:
		if m.get("mode","") == "tunnel": return m
	return {}

func start_fixture(local: Vector3) -> void:
	# Teleport only to stage an independent test at its starting point. All
	# movement and ground contacts under test use the actual playable capsule.
	campus.player.global_position = portal().to_global(local)
	campus.player.velocity = Vector3.ZERO
	campus.preview.previous_position = campus.player.position

func tick_motion(local: Vector3,frames: int,interactions := false) -> void:
	var body: CharacterBody3D = campus.player
	var speed: Vector3 = portal().global_basis * local
	for _i in range(frames):
		await get_tree().physics_frame
		if campus.travel_active: return
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		body.velocity.x = speed.x
		body.velocity.z = speed.z
		body.velocity.y = -1.0 if body.is_on_floor() else body.velocity.y-20.0*dt
		body.move_and_slide()
		if interactions:
			# The adapter polls on idle frames in the game. Poll explicitly here
			# so an unlocked 600 fps renderer and a fixed-step CI run agree.
			campus._process(dt)
			if campus.travel_active: return

func setup_region(id: String) -> bool:
	if not check(campus.switch_region(id,false),"scene loads"): return false
	campus.set_atlas(false)
	campus.set_process(false)
	campus.preview.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	return check(is_instance_valid(portal()),"portal is installed in the actual campus") and check(not gate().is_empty(),"there is a paired tunnel marker")

func shots(id: String) -> void:
	if not capture: return
	if not check(DisplayServer.get_name() != "headless","capture must use real rendering"): return
	var p: Control = campus.preview
	var camera: Camera3D = p.camera
	var original: float = camera.size
	campus._process(0) # Display the real proximity prompt in the HUD shot.
	for mode in ["walk","detail","approach"]:
		# One unmodified walking view with the actual HUD, one HUD-free crop
		# at the same angle, and a supplementary view from the open approach.
		campus.ui.visible = mode == "walk"
		camera.size = original if mode == "walk" else 14.0
		p._update_camera()
		if mode == "approach":
			camera.size = 12.0
			var focus := portal().to_global(Vector3(0,.25,-1.8))
			var sight := (portal().global_basis * Vector3(.42,.62,1.0)).normalized()
			camera.position = focus+sight*55.0
			camera.look_at(focus,Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image: Image = get_viewport().get_texture().get_image()
		var path := "res://tools/qa/tunnel_portal_%s_%s.png"%[id,mode]
		check(image != null and not image.is_empty() and image.save_png(path) == OK,"GPU capture "+mode)
	camera.size = original
	p._update_camera()
	campus.ui.show()

func exercise_geometry(id: String) -> void:
	if not await setup_region(id): return
	var m := gate()
	check(portal().global_position.distance_to(campus.marker_position(m)) < .03,"portal anchored to map marker")
	check(absf(float(campus.player.get_meta("height"))-1.7) < .02,"same 1.7 m campus avatar")
	start_fixture(Vector3(0,.12,2.1))
	await tick_motion(Vector3.ZERO,10)
	check(absf(foot().y)<.08 and campus.player.is_on_floor(),"approach holds student at grade")
	await tick_motion(Vector3(0,0,-3.2),35)
	await shots(id)
	await tick_motion(Vector3(0,0,-3.2),42)
	var mid := foot()
	check(mid.z < -1.3 and mid.z > -2.6 and mid.y < -.35 and absf(mid.y-mid.z*.30)<.11,"feet follow slope, measured "+str(mid))
	await tick_motion(Vector3(0,0,-3.2),70)
	var back := foot()
	check(back.z < -4.25 and back.z > -5.6 and absf(back.y+1.2)<.12 and campus.player.is_on_floor(),"flat lower landing and solid rear wall, measured "+str(back))
	await tick_motion(Vector3(0,0,-3.2),22)
	check(foot().distance_to(back)<.08,"cannot keep walking through rear wall")
	await tick_motion(Vector3(0,0,3.2),158)
	var exit := foot()
	check(exit.z > 2.2 and absf(exit.y)<.10 and campus.player.is_on_floor(),"same player climbs back to pavement, measured "+str(exit))
	for side in [-1.0,1.0]:
		start_fixture(Vector3(side*1.0,-.45,-2.0))
		await tick_motion(Vector3.ZERO,14)
		await tick_motion(Vector3(side*3.2,0,0),55)
		var stop := foot()
		check(absf(stop.x)>2.4 and absf(stop.x)<3 and absf(stop.y+.6)<.12,"lateral collision "+str(side)+" measured "+str(stop))
		check(not campus.is_walkable(portal().to_global(Vector3(side*3.16,0,-2))),"saved position cannot be restored inside wall "+str(side))
	# Negative controls: the old radial gate would accept a side approach or
	# a body overhead. Rejecting a request must not start a journey.
	for local in [Vector3(3.35,.1,-.3),Vector3(0,3.5,-1)]:
		start_fixture(local)
		if not check(not campus.request_gate(m.id) and not campus.travel_active,"reject off-corridor interaction "+str(local)): return
	start_fixture(Vector3(.5,-.4,-3.25))
	await tick_motion(Vector3.ZERO,25)
	var saved := foot()
	campus._save_position()
	if not await setup_region(id): return
	await tick_motion(Vector3.ZERO,40,true)
	var restored := foot()
	check(not campus.travel_active and Vector2(restored.x,restored.z).distance_to(Vector2(saved.x,saved.z))<.13 and absf(restored.y-saved.y)<.12,"saved on slope, resumes there without a surprise transfer "+str(restored))
	print("TUNNEL_PROFILE ",id," slope=",mid," landing=",back," walked_out=",exit," restored=",restored)

func round_trip() -> void:
	if not await setup_region("east"): return
	start_fixture(Vector3(0,.06,4.5))
	await tick_motion(Vector3.ZERO,14,true)
	for target in ["middle","east"]:
		var old: String = campus.region.id
		var history: int = Game.state.get("travel_history",[]).size()
		# No E key: walk from the road down the real slope. Must not fire at
		# the top, nor underneath a passing pedestrian's feet outside the mouth.
		await tick_motion(Vector3(0,0,-3.2),90,true)
		if not check(not campus.travel_active and absf(foot().z)<1.15,"can reach mouth before auto-crossing from "+old): return
		await tick_motion(Vector3(0,0,-3.2),90,true)
		if not check(campus.travel_active,"walking down starts the crossing from "+old): return
		var entry := foot()
		check(entry.z < -2.0 and entry.y < -.55,"trigger under grade "+str(entry))
		check(campus.region.id == old and not campus.preview.input_enabled,"old scene retained and movement locked before blackout")
		campus.travel_control.skip()
		check(campus.region.id == target and campus.travel_control._black.color.a > .99,"destination committed under black")
		await get_tree().create_timer(.62).timeout
		campus.preview.set_physics_process(false)
		await tick_motion(Vector3.ZERO,32,true)
		var arrival := foot()
		check(campus.region.id == target and not campus.is_transit_busy() and Game.state.travel_history.size()==history+1,"exactly one arrival; no bounce even while stationary")
		check(arrival.z > 3.65 and arrival.z < 5.35 and absf(arrival.x)<.25 and absf(arrival.y)<.1 and campus.player.is_on_floor(),"destination is clear pavement, measured "+str(arrival))
		print("TUNNEL_TRAVERSAL ",old," -> ",target," entered=",entry," arrived=",arrival)
	check(Game.state.events.get("tunnel",false),"song encounter retained")
	# Manual E was retained for accessibility; use the real interaction router.
	await tick_motion(Vector3(0,0,-3.2),82,true)
	campus._interact()
	if check(campus.travel_active,"E near the actual mouth also enters"):
		campus.travel_control.skip()
		await get_tree().create_timer(.62).timeout

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	Game.profile_path = ""
	Game.state = {"blender_campus_region":"east","events":{},"experiment":{"completed":true},"settings":{"reduce_motion":true},"assets":{}}
	campus = SCENE.instantiate()
	add_child(campus)
	campus.set_process(false)
	for id in ["east","middle"]:
		await exercise_geometry(id)
		if failures: break
	if not failures: await round_trip()
	check(Game.profile_path.is_empty(),"no disk-backed profile used")
	campus.queue_free()
	await get_tree().process_frame
	print("TUNNEL_PORTALS_TEST checks=",checks," failures=",failures," gpu_capture=",capture)
	get_tree().quit(1 if failures else 0)
