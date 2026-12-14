extends Control
var count := 0
var errors := 0
func check(ok: bool, what: String) -> void:
	count += 1
	if not ok:
		errors += 1
		push_error(what)

func camera_at(placement: Vector3) -> Camera3D:
	var camera = Camera3D.new()
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.15
	camera.position = placement
	camera.look_at(Vector3(0,.87,0))
	camera.current = true
	return camera

func run() -> void:
	Game.profile_path = ""
	Game.state = {"team":["lin"]}
	var body = preload("res://scripts/world/campus_student_body.gd").new()
	add_child(body)
	check(body.joints.size()==16,"all 16 exported pivot nodes resolve by name")
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/voxel_campus/build_report.json"))
	var mesh_count = body.model.find_children("*","MeshInstance3D",true,false).size()
	check(mesh_count==int(report.meshes) and mesh_count>0,"all editable Blender meshes retained")
	for side in ["L","R"]:
		var attachments := {"Trouser":"Hip","Shin":"Knee","Sole":"Ankle","Sleeve":"Shoulder","Cuff":"Elbow","Hand":"Wrist"}
		for id: String in attachments:
			var piece = body.model.find_child(id+side,true,false)
			check(piece is MeshInstance3D and piece.get_parent()==body.joints[attachments[id]+side],id+side+" uses its own pivot")
	for id in ["BlockHead","PixelHair","PixelEyes","ClosedEyes","ExpressionR","ExpressionL"]:
		var piece:MeshInstance3D=body.model.find_child(id,true,false)
		check(piece!=null and piece.get_parent()==body.joints.Neck and piece.mesh.get_surface_count()>0,"voxel face detail imported: "+id)
	check(body.model.find_child("CampusSatchel",true,false).get_parent()==body.joints.Spine,"satchel turns with shoulders")
	body.idle_clock=2.883
	body._apply_pose()
	check(body.closed_eyes.visible and not body.eyes.visible,"idle blink closes voxel eyes")
	body.pose_at(Vector3.BACK,0,0,false)
	check(body.eyes.visible and not body.closed_eyes.visible,"eyelids reopen")
	var low = INF
	var high = -INF
	for m: MeshInstance3D in body.model.find_children("*","MeshInstance3D",true,false):
		var bounds: AABB = m.global_transform*m.get_aabb()
		low = minf(low,bounds.position.y)
		high = maxf(high,bounds.end.y)
	check(abs(low)<.012 and abs(high-1.7)<.015,"crown and feet at physical 1.7 m")
	var shoe: Node3D = body.model.find_child("SoleL",true,false)
	var phases = 40
	var planted_low = INF
	var planted_high = -INF
	var swing_clear = 0.0
	var run_flight_frames:=0
	var walking_air_frames:=0
	var right_shoe:MeshInstance3D=body.model.find_child("SoleR",true,false)
	for running in [false,true]:
		for i in phases:
			var t = TAU*i/phases
			body.pose_at(Vector3.BACK,t,1.0,running)
			var sole: AABB = shoe.global_transform*shoe.get_aabb()
			var other:AABB=right_shoe.global_transform*right_shoe.get_aabb()
			check(other.position.y>-.022,"right shoe stays above floor")
			if minf(sole.position.y,other.position.y)>.04:
				if running: run_flight_frames+=1
				else: walking_air_frames+=1
			# Running includes an actual flight phase; its foot is planted
			# for less than half of a stride, unlike a walking foot.
			if float(i)/phases < (body.RUN_CONTACT if running else body.WALK_CONTACT):
				planted_low = minf(planted_low,sole.position.y)
				planted_high = maxf(planted_high,sole.position.y)
			else:
				swing_clear = maxf(swing_clear,sole.position.y)
			check(sole.position.y>-.022,"no sole penetration: "+str(sole.position.y))
	check(planted_low>-.022 and planted_high<.033,"stance contacts ground; range: "+str([planted_low,planted_high]))
	check(swing_clear>.12,"shoe clears the ground during running swing: "+str(swing_clear))
	check(run_flight_frames>=3 and walking_air_frames==0,"running has a flight phase; walking always carries weight")
	body.pose_at(Vector3.LEFT,0,1,true)
	check(absf(angle_difference(body.rotation.y,-PI/2))<.0001,"faces the world movement direction")
	check(signf(body.joints.HipL.rotation.x)!=signf(body.joints.ShoulderL.rotation.x),"arm and ipsilateral thigh swing oppositely")
	for i in 60: body.step(Vector3.ZERO,1.0/60,false)
	check(body.intensity==0 and body.pose=="idle","stopping relaxes into neutral")
	var art = preload("res://scripts/world/campus_student_art.gd").new()
	var directional=Sprite3D.new()
	add_child(directional)
	art.setup(body,body,directional,false)
	check(body.visible and not directional.visible and not art.published.visible,"default is the 3D student")
	var shirt: MeshInstance3D = body.model.find_child("ShapedFieldJacket",true,false)
	var lin: Material = shirt.get_active_material(0)
	Game.state.team = ["chen"]
	art.refresh()
	check(body.active_color == "73acf0" and lin != shirt.get_active_material(0),"team leader selects its own jacket palette")
	var test_image = Image.create_empty(512,512,false,Image.FORMAT_RGBA8)
	test_image.fill(Color.TRANSPARENT)
	for row in 2:
		for col in 8:
			test_image.fill_rect(Rect2i(col*64+23,row*64+7,18,53),Color.WHITE)
	art._apply_uploaded(test_image,{"actions":{"idle":4,"walk":6}})
	check(art.published.visible and is_equal_approx(art.published.pixel_size*53,1.7),"custom art fitted by opaque bounds rather than frame height")
	art.step(Vector2.RIGHT,PI,.03)
	check(art.published.frame==11,"published walk uses action row and current stride")
	art.has_directional = true
	Game.state.team = ["xu"]
	art.refresh()
	check(directional.visible and not body.visible and not art.published.visible,"dedicated 8-way hand artwork can override native student")
	directional.queue_free()
	body.visible = true
	if OS.get_cmdline_user_args().has("--capture"):
		var env = WorldEnvironment.new()
		env.environment=Environment.new()
		env.environment.background_mode=Environment.BG_COLOR
		env.environment.background_color=Color("afcfc5")
		env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color=Color("e1edff")
		env.environment.ambient_light_energy=.56
		add_child(env)
		var sun=DirectionalLight3D.new()
		add_child(sun)
		sun.rotation_degrees=Vector3(-56,-29,0)
		sun.light_energy=.375
		sun.light_color=Color("fff0ce")
		var camera = camera_at(Vector3(.6,1.65,4))
		body.dress("72c9ad")
		var configurations=[
			[Vector3.BACK,0.0,0.0,false],[Vector3(.65,0,.65),0.4,1.0,false],
			[Vector3.RIGHT,2.1,1.0,true],[Vector3(-.45,0,-1),1.3,1.0,false]]
		var names=["正面 · 站立","三分之四 · 慢走","侧面 · 奔跑","背面 · 迈步"]
		var first=true
		var plate: Image
		for i in configurations.size():
			var p=configurations[i]
			body.pose_at(p[0],p[1],p[2],p[3])
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var shot = get_viewport().get_texture().get_image()
			var h = shot.get_height()
			var w = floori(h*.62)
			var image = shot.get_region(Rect2i((shot.get_width()-w)/2,0,w,h))
			image.resize(248,400,Image.INTERPOLATE_NEAREST)
			if first:
				plate=Image.create_empty(248*configurations.size(),400,false,image.get_format())
				first=false
			plate.blit_rect(image,Rect2i(0,0,248,400),Vector2i(i*248,0))
			print("POSE_FRAME ",names[i])
		check(plate.save_png("res://tools/qa/native_student_pose_plate.png")==OK,"save GPU pose plate")
		camera.size=.76
		camera.position=Vector3(0,1.56,3)
		camera.look_at(Vector3(0,1.412,0))
		var portrait: Image
		for i in 3:
			body.pose_at([Vector3.BACK,Vector3(.68,0,.74),Vector3.RIGHT][i],0,0,false)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var shot=get_viewport().get_texture().get_image()
			var h=shot.get_height()
			var w=floori(h*.8)
			var crop=shot.get_region(Rect2i((shot.get_width()-w)/2,0,w,h))
			crop.resize(256,320,Image.INTERPOLATE_NEAREST)
			if i==0: portrait=Image.create_empty(768,320,false,crop.get_format())
			portrait.blit_rect(crop,Rect2i(0,0,256,320),Vector2i(i*256,0))
		check(portrait.save_png("res://tools/qa/student_anatomy_portrait.png")==OK,"save close portrait and profile of gameplay model")
		body.pose_at(Vector3.BACK,0,0,false)
		body.idle_clock=2.883
		body._apply_pose()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var closed=get_viewport().get_texture().get_image()
		var side=closed.get_height()
		var eyes=closed.get_region(Rect2i((closed.get_width()-side)/2,0,side,side))
		eyes.resize(320,320,Image.INTERPOLATE_NEAREST)
		check(eyes.save_png("res://tools/qa/student_blink.png")==OK,"save closed-eye render")
		camera.queue_free()
	print("NATIVE_STUDENT_TEST ",count," checks / ",errors," failures; stance=",planted_low,"..",planted_high," run_clearance=",swing_clear)
	get_tree().quit(1 if errors else 0)

func _ready() -> void:
	call_deferred("run")
