extends Node
## Exercise the actual playable adapter at BOTH spawn and station in every
## registered campus, not the asset showcase or a manually staged plaza.
var failures := 0
var checks := 0
var capture := false
var proofs := {}
var c

func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("SIX_VIEWS "+msg)

func ticks(count: int) -> void:
	for i in count: await get_tree().physics_frame

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func _ready() -> void:
	call_deferred("run")

func _view(id: String, stop: String) -> void:
	var p = c.preview
	var cam: Camera3D = p.camera
	var player: CharacterBody3D = c.player
	await ticks(48)
	var stamp := id+"/"+stop
	var pos := player.position
	var forward: Vector3 = p.follow.forward()
	print("ENTRY ",stamp," arm=",snappedf(p.follow.current_distance,.01)," yaw=",snappedf(rad_to_deg(p.follow.yaw),1))
	check(p.third_person and cam.projection==Camera3D.PROJECTION_PERSPECTIVE and cam.current,stamp+" correct camera")
	check(c.is_walkable(pos), stamp+" walkable feet")
	if stop=="station":
		check(c.near_station() and pos.distance_to(c.marker_position(c._station()))>1.0,stamp+" alight beside the sign, within interaction reach")
	check(is_equal_approx(float(player.get_child(0).shape.height),1.7),stamp+" physical height")
	check(p.follow.current_distance>2.0,stamp+" room to see player on entry")
	var bounds := Rect2(Vector2.ZERO,Vector2(p.viewport.size)).grow(-8)
	for h in [.08,1.68]:
		var point := pos+Vector3.UP*float(h)
		check(not cam.is_position_behind(point) and bounds.has_point(cam.unproject_position(point)),stamp+" head and feet in frame")
	var ray := PhysicsRayQueryParameters3D.create(cam.global_position,pos+Vector3.UP*1.28)
	ray.exclude = [player.get_rid()]
	check(player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),stamp+" unobstructed body")
	if capture:
		await RenderingServer.frame_post_draw
		var img: Image = p.viewport.get_texture().get_image()
		# A physics ray alone missed opaque geometry in front of the hightech
		# player. Compare two otherwise identical GPU frames, around the body
		# only (no shadows/sky/menus). The difference must be the avatar.
		var walking: bool=p.is_physics_processing()
		p.set_physics_process(false)
		p.student_body.hide()
		await RenderingServer.frame_post_draw
		var blank: Image=p.viewport.get_texture().get_image()
		var torso:=Rect2i(Rect2(cam.unproject_position(pos+Vector3.UP*.25),Vector2.ZERO)
			.expand(cam.unproject_position(pos+Vector3.UP*1.50)).abs().grow_individual(13,0,13,0))
		torso=torso.intersection(Rect2i(Vector2i.ZERO,img.get_size()))
		var changed:=0
		for y in range(torso.position.y,torso.end.y):
			for x in range(torso.position.x,torso.end.x):
				var a:=img.get_pixel(x,y)
				var b:=blank.get_pixel(x,y)
				if absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)>.16: changed+=1
		print("VISIBLE ",stamp," torso_pixels=",changed)
		check(changed>120,stamp+" actual visible student pixels")
		p.student_body.show()
		p.set_physics_process(walking)
		check(img.save_png("res://tools/qa/six_views_"+id+"_"+stop+".png")==OK,stamp+" GPU frame")
		if stop=="spawn": proofs[id]=img
	key(KEY_W,true)
	# After a bus ride the first few real steps should lead onto the pavement,
	# not straight into the station bench; a single step missed that case.
	await ticks(ceili((3.6 if stop=="station" else .75)/p.walk_metres_per_second*60.0))
	key(KEY_W,false)
	await ticks(3)
	var travelled:=player.position-pos
	if stop=="station":
		var across:=travelled-forward*travelled.dot(forward)
		check(travelled.dot(forward)>3.15 and across.length()<.30,stamp+" first 3 metres clear of shelter")
	else:
		check(travelled.dot(forward)>.38 and travelled.length()<1.3,stamp+" actual W moves ahead")

func _atlas(id: String) -> void:
	var p=c.preview
	c.set_atlas(true)
	await ticks(2)
	var cam: Camera3D=p.camera
	check(c.map_open and cam.projection==Camera3D.PROJECTION_ORTHOGONAL and not p.input_enabled,id+" atlas mode")
	var bounds := Rect2(Vector2.ZERO,Vector2(p.viewport.size)).grow(1)
	for v in p.data.ground_polygon:
		var pixel := cam.unproject_position(p.design_position(v))
		check(bounds.has_point(pixel),id+" entire ground boundary in atlas "+str(pixel))
	for marker in c.markers:
		check(bounds.has_point(cam.unproject_position(c.marker_position(marker))),id+" interaction "+marker.id+" visible in atlas")
	c.set_atlas(false)
	check(cam.projection==Camera3D.PROJECTION_PERSPECTIVE,id+" return from atlas to follow")

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name()!="headless"
	Game.profile_path=""
	Game.state={"name":"六区实机","guided":true,"events":{},"assets":{},"experiment":{"completed":true},"settings":{"campus_view_mode":"follow"}}
	var main=preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	c=main.campus
	var ids: Array=c.regions.keys()
	check(ids.size()==6,"six configured maps")
	for id: String in ids:
		check(c.switch_region(id,false),id+" loads")
		c.set_atlas(false)
		await _view(id,"spawn")
		await _atlas(id)
		var station: Dictionary = c._station(id)
		check(not station.is_empty() and c.switch_region(id,false,station.id),id+" transit arrival")
		await _view(id,"station")
		c.view_toggle.pressed.emit()
		check(c.preview.camera.projection==Camera3D.PROJECTION_ORTHOGONAL and not c.map_open,id+" overhead walking")
		c.view_toggle.pressed.emit()
		check(c.preview.third_person,id+" reselect follow")
	for kind in ["taihu_athletics","taihu_chem_c"]:
		main._open_blender_preview(kind)
		var study=main.overlay
		check(study!=null and study.data.id==kind and c.paused,kind+" opened from real game")
		if study==null: continue
		key(KEY_C,true)
		await ticks(2)
		key(KEY_C,false)
		await ticks(40)
		check(study.third_person and not study.overview and study.camera.projection==Camera3D.PROJECTION_PERSPECTIVE,kind+" C works in panel")
		check(study.camera.global_position.distance_to(study.character.global_position)>2,kind+" street framing")
		var start:Vector3=study.character.position
		key(KEY_W,true)
		await ticks(10)
		key(KEY_W,false)
		await ticks(2)
		check(start.distance_to(study.character.position)>.2,kind+" walk")
		if capture:
			await RenderingServer.frame_post_draw
			check(study.viewport.get_texture().get_image().save_png("res://tools/qa/six_views_"+kind+".png")==OK,kind+" actual GPU frame")
		study.study_view_button.pressed.emit()
		check(not study.third_person and not study.overview and study.camera.projection==Camera3D.PROJECTION_ORTHOGONAL,kind+" button returns to overhead")
		main._close_overlay()
		await ticks(3)
		check(not c.paused and c.preview.third_person,kind+" exit keeps campus preference")
	if capture: await sheet(ids)
	check(Game.profile_path.is_empty(),"no real save")
	print("SIX_CAMPUS_VIEWS maps=",ids.size()," checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)

func sheet(ids: Array) -> void:
	# Build the contact sheet IN Godot from six unmodified viewport captures.
	var layer:=CanvasLayer.new()
	layer.layer=1000
	add_child(layer)
	var back:=ColorRect.new()
	back.color=Color("17232a")
	layer.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var window_size:=get_viewport().get_visible_rect().size
	var cell:=window_size/Vector2(3,2)
	for i in ids.size():
		var region_id: String=ids[i]
		var origin:=Vector2(i%3,i/3)*cell
		var label=AppUI.label(c.regions[region_id].label+" · 出生点第三人称",20,Color("f3e4bf"))
		label.position=origin+Vector2(9,5)
		back.add_child(label)
		var frame:=TextureRect.new()
		frame.position=origin+Vector2(4,35)
		frame.size=Vector2(cell.x-8,cell.y-39)
		frame.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		frame.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
		frame.texture=ImageTexture.create_from_image(proofs[region_id])
		back.add_child(frame)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	check(get_viewport().get_texture().get_image().save_png("res://tools/qa/six_campuses_third_person.png")==OK,"contact sheet")
