extends Control
## Actual physics and main-screen routes; never opens or writes a real profile.
var checks = 0
var failures = 0
var main: Control
var campus: Node2D
var cover_verified = false
var capture = false

func shot(name: String) -> void:
	if not capture: return
	await get_tree().create_timer(.25).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/qa/blender_playable_"+name+".png")

func find_button(root: Node, text: String) -> Button:
	if root is Button and root.text == text: return root
	for child in root.get_children():
		var result = find_button(child,text)
		if result != null: return result
	return null

func verify(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BLENDER_PLAYABLE "+message)

func marker(id: String) -> Dictionary:
	for value in campus.markers:
		if value.id == id: return value
	return {}

func place_at(value: Dictionary) -> void:
	campus.player.position = campus.marker_position(value)+Vector3.UP*0.2
	campus.player.velocity = Vector3.ZERO
	campus.preview.previous_position = campus.player.position

func foot_clear(at: Vector3) -> bool:
	var query = PhysicsShapeQueryParameters3D.new()
	query.shape = campus.player.get_child(0).shape
	query.transform = Transform3D(Basis.IDENTITY,at+Vector3.UP*0.85)
	query.exclude = [campus.player.get_rid(),campus.preview.world.get_node("GroundCollision").get_rid()]
	return campus.preview.world.get_world_3d().direct_space_state.intersect_shape(query).is_empty()

func settle() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame

func finish_trip(target: String) -> void:
	var animation: Control = campus.travel_control
	var old = str(campus.region.id)
	verify(campus.travel_active and not campus.preview.input_enabled,"travel locks movement")
	if capture and old == "east":
		await get_tree().create_timer(1.4).timeout
		await shot("bus_cg")
	animation.covered.connect(func():
		cover_verified = animation._black.color.a > .99 and campus.region.id == target)
	animation.skip()
	verify(cover_verified,"destination switches only under black")
	verify(campus.region.id == target and campus.region.id != old,"correct destination")
	await get_tree().create_timer(.6).timeout
	await settle()
	verify(not campus.is_transit_busy() and campus.preview.input_enabled,"arrival unlocks walking")
	verify(campus.near_station() and foot_clear(campus.player.position),"arrival at clear destination station")

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	Game.profile_path = ""
	Game.state = {"name":"立体校园检查","stars":1000,"roster":{"lin":{"level":1,"xp":0,"star":0,"shards":0},"chen":{"level":1,"xp":0,"star":0,"shards":0},"xu":{"level":1,"xp":0,"star":0,"shards":0}},"team":["lin","chen","xu"],"position":[900,900],"full_campus_positions":{"east":[1234,5678]},"events":{},"experiment":{"completed":false,"step":0,"records":[],"answers":[]},"notes":[],"guided":true,"settings":{"reduce_motion":true},"assets":{},"daily":{}}
	main = preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	await settle()
	campus = main.campus
	verify(campus.get_script().resource_path.ends_with("campus_blender.gd"),"normal login uses Blender campus")
	verify(campus.map_open and not campus.preview.input_enabled,"login starts in safe overview")
	verify(campus.regions.size()==6,"all six campuses available")
	verify(campus.preview.size == get_viewport_rect().size,"native world fills the game window")
	await shot("login_map")
	var total = 0
	for id in campus.regions:
		verify(campus.switch_region(id,false),"load "+id)
		await settle()
		total += campus.preview.data.buildings.size()
		verify(foot_clear(campus.player.position),"safe spawn "+id)
		verify(campus.preview.viewport.size==Vector2i(640,400),"pixel rendering "+id)
		for value in campus.markers:
			var at = campus.marker_position(value)
			verify(campus.is_walkable(at) and foot_clear(at),"clear interaction approach "+id+"/"+value.id)
			if value.has("arrival_toward"):
				var arrival = at.move_toward(campus.source_to_world(value.arrival_toward),4.5)
				verify(campus.is_walkable(arrival) and foot_clear(arrival),"clear gate arrival "+value.id)
	verify(total==218,"all 218 building instances playable")
	campus.switch_region("east",false)
	campus.set_atlas(false)
	await settle()
	var start = campus.player.position
	var key = InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	for i in range(18): await get_tree().physics_frame
	key.pressed = false
	Input.parse_input_event(key)
	verify(campus.player.position.distance_to(start)>.3,"keyboard moves actual 3D character")
	verify(not campus.request_bus("north"),"cannot board remotely")
	# The first physics experiment is triggered by actually approaching its marker.
	place_at(marker("p10620"))
	await get_tree().process_frame
	await get_tree().process_frame
	verify(main._overlay_valid() and campus.paused,"D201 approach opens compulsory experiment intro")
	main._close_overlay()
	await get_tree().process_frame
	await get_tree().process_frame
	verify(not campus.paused and campus.preview.input_enabled,"closing intro restores walking")
	# E interactions route through the existing feature screens.
	for id in ["p10631","p10662","dragon"]:
		place_at(marker(id))
		campus._interact()
		verify(main._overlay_valid() and campus.paused,"feature opens from new geometry "+id)
		main._close_overlay()
		await get_tree().process_frame
	verify(Game.state.events.get("youth",false),"youth encounter recorded")
	Game.state.experiment.completed = true
	for id in ["p10620","p10624","p10630"]:
		place_at(marker(id))
		campus._interact()
		await get_tree().process_frame
		verify(main._overlay_valid() and main.overlay.get_script().resource_path.ends_with("course.gd"),"course screen "+id)
		main._close_overlay()
		await get_tree().process_frame
	place_at(marker("bus_east"))
	verify(campus.open_station_menu(),"station menu opens nearby")
	await shot("station_menu")
	verify(not campus.preview.input_enabled,"station menu locks walking")
	verify(not campus.request_bus("west"),"east-west requires walking via middle")
	campus.close_station_menu()
	verify(campus.preview.input_enabled,"station cancel restores walking")
	if capture: Game.state.settings.reduce_motion = false
	verify(campus.request_bus("north"),"allowed bus starts")
	verify(not campus.request_bus("south"),"duplicate departure rejected")
	await finish_trip("north")
	await shot("north_arrival")
	Game.state.settings.reduce_motion = true
	verify(campus.request_bus("middle"),"return route starts")
	await finish_trip("middle")
	place_at(marker("feixi"))
	campus._interact()
	verify(main._overlay_valid() and main.overlay.get_script().resource_path.ends_with("recruit.gd"),"Feixi recruitment opens")
	main._close_overlay()
	await get_tree().process_frame
	place_at(marker("middle_west_feixi"))
	verify(campus.request_gate("middle_west_feixi"),"Feixi crossing succeeds")
	verify(campus.region.id == "west" and not campus.travel_active,"Feixi is a direct walk without bus CG")
	await settle()
	verify(foot_clear(campus.player.position),"west crossing arrival clear")
	verify(campus.last_gate=="west_middle_feixi","arrival suppresses immediate bounce")
	place_at(marker("west_middle_feixi"))
	verify(campus.request_gate("west_middle_feixi"),"walk back to middle")
	await settle()
	place_at(marker("middle_east_tunnel"))
	verify(campus.request_gate("middle_east_tunnel"),"tunnel trip starts")
	verify(Game.state.events.get("tunnel",false),"tunnel encounter recorded")
	campus.travel_control.skip()
	await get_tree().create_timer(.6).timeout
	verify(campus.region.id == "east" and not campus.is_transit_busy(),"tunnel reaches east")
	# Independent sidecar positions preserve every old coordinate field.
	campus._save_position()
	verify(Game.state.position==[900,900] and Game.state.full_campus_positions.east==[1234,5678],"legacy positions preserved")
	var saved = campus.player.position
	campus.switch_region("south",false)
	campus.switch_region("east",false)
	verify(Vector2(saved.x,saved.z).distance_to(Vector2(campus.player.position.x,campus.player.position.z))<.01,"native position restored")
	Game.state.blender_campus_positions.east = [INF,INF]
	campus.switch_region("east",false)
	verify(campus.player.position.is_finite() and campus.is_walkable(campus.player.position),"invalid save position recovers safely")
	verify(Game.profile_path.is_empty(),"no real profile opened or written")
	if capture:
		place_at(marker("p10620"))
		campus.preview.previous_position = campus.player.position
		await shot("d201")
	# An art review opened over the live 3D game must preserve native state too.
	var native_position = campus.player.position
	main._open_blender_preview("middle_campus")
	await get_tree().process_frame
	verify(campus.paused and not campus.preview.input_enabled,"art review pauses playable world")
	main.overlay.closed.emit()
	await get_tree().process_frame
	verify(not campus.paused and Vector2(campus.player.position.x,campus.player.position.z).distance_to(Vector2(native_position.x,native_position.z))<.01,"art review restores playable position")
	main._open_menu()
	find_button(main.overlay,"切换到旧版校园（回退）").pressed.emit()
	await get_tree().process_frame
	verify(main.legacy_campus and main.campus.get_script().resource_path.ends_with("campus_full.gd"),"fallback remains accessible")
	main._open_menu()
	find_button(main.overlay,"进入 Blender 立体校园").pressed.emit()
	await get_tree().process_frame
	campus = main.campus
	verify(not main.legacy_campus and Vector2(campus.player.position.x,campus.player.position.z).distance_to(Vector2(native_position.x,native_position.z))<.01,"fallback round-trip restores native position")
	main.queue_free()
	await get_tree().process_frame
	print("BLENDER_PLAYABLE_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
