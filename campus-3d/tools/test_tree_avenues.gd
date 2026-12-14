extends Node
## Travel through the actual atlas, Godot physics world and third-person camera.
## The student never teleports to an avenue or uses a separate showroom.
const AVENUES := [
	{"id":"east_yuquan_cherry","query":"樱花","species":"cherry"},
	{"id":"east_tianshi_plane","query":"梧桐","species":"plane"},
]
var campus
var failures := 0
var checks := 0
var capture := false

func verify(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("AVENUES "+message)

func ticks(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _ready() -> void:
	call_deferred("run")

func _follow_route(route: PackedVector3Array) -> bool:
	var player: CharacterBody3D = campus.player
	for destination in route:
		for i in 3000:
			var offset := destination-player.position
			offset.y=0
			if offset.length()<.008: break
			var hit := player.move_and_collide(offset.limit_length(.22),false,.001)
			if hit:
				print("AVENUES blocked by ", hit.get_collider().name," at ",player.position)
				return false
		if Vector2(player.position.x,player.position.z).distance_to(Vector2(destination.x,destination.z))>.025: return false
	return true

func input_key(code: Key,down: bool) -> void:
	var event:=InputEventKey.new()
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)

func _avenue(spec: Dictionary) -> void:
	var tag:=str(spec.id)
	var p=campus.preview
	var player: CharacterBody3D=campus.player
	campus.set_atlas(true)
	campus.atlas_search.text=spec.query
	campus.atlas_search.text_changed.emit(spec.query)
	var rows: Array=campus.results
	var row:=rows.find_custom(func(item): return item.id==tag and item.type=="marker" and item.region=="east")
	verify(row>=0 and row<campus.atlas_list.get_child_count(),tag+" searchable by "+str(spec.query))
	if row<0 or row>=campus.atlas_list.get_child_count(): return
	campus.atlas_list.get_child(row).pressed.emit()
	verify(campus.guide.leg.get("id","")==tag,tag+" actual atlas result selects marker")
	var route: PackedVector3Array=campus.guide.points.duplicate()
	verify(route.size()>=2,tag+" walking path exists")
	if route.size()<2: return
	var marker: Dictionary=campus.guide.leg
	var target: Vector3=campus.marker_position(marker)
	verify(route[-1].distance_to(target)<.10,tag+" route reaches the avenue")
	await ticks(2)
	var reached:=_follow_route(route)
	verify(reached,tag+" physical path clear")
	if not reached: return
	var aim: Array=marker.get("look_toward",[])
	verify(aim.size()==2,tag+" has a street direction, not a made-up photo position")
	if aim.size()!=2: return
	var facing: Vector3=campus.source_to_world(aim)-target
	facing.y=0
	facing=facing.normalized()
	campus._clear_guide()
	campus.set_atlas(false)
	if not p.third_person: campus.view_toggle.pressed.emit()
	p.previous_position=player.position
	campus._interact() # E at the landscape marker also faces the avenue.
	verify(p.follow.forward().dot(facing)>.995,tag+" actual landmark interaction faces down the road")
	# Ordinary orbit and zoom controls; slightly up to include crowns as seen
	# by someone on this road, not a custom camera above the models.
	p.follow.orbit(0,-46.0)
	p.follow.zoom(4)
	await ticks(24)
	var start:=player.position
	input_key(KEY_W,true)
	await ticks(ceili(2.2/p.walk_metres_per_second*60.0))
	if capture: await _proof(tag)
	input_key(KEY_W,false)
	await ticks(3)
	var offset:=player.position-start
	var forward:=offset.dot(facing)
	var across:=(offset-facing*forward).length()
	verify(forward>1.8 and across<.32,tag+" 2 m down the avenue with ordinary W")
	verify(campus.is_walkable(player.position),tag+" still outside obstacles")
	print("AVENUES ",tag," route_pts=",route.size()," advance=",snappedf(forward,.01)," drift=",snappedf(across,.01))
	if capture and tag=="east_yuquan_cherry": await _motion(facing)

func _motion(facing: Vector3) -> void:
	var p=campus.preview
	# Use the existing orbit camera and real movement controls; no pose_at
	# samples or manual bone rotations in this strip.
	var view_direction:=Vector3.UP.cross(facing)
	p.follow.yaw=atan2(view_direction.x,view_direction.z)
	p.follow.pitch=deg_to_rad(6)
	p.follow.distance=2.65
	await ticks(15)
	var cell:=Vector2i(320,200)
	var strip:=Image.create_empty(cell.x*8,cell.y*8,false,Image.FORMAT_RGB8)
	var peak_run:=0.0
	var peak_turn:=0.0
	for i in 64:
		if i==3: input_key(KEY_D,true)
		if i==22: input_key(KEY_SHIFT,true)
		if i==38:
			input_key(KEY_D,false)
			input_key(KEY_SHIFT,false)
			input_key(KEY_A,true)
		if i==52: input_key(KEY_A,false)
		await ticks(4)
		peak_run=maxf(peak_run,p.student_body.run_blend)
		peak_turn=maxf(peak_turn,absf(p.student_body.turn_load))
		await RenderingServer.frame_post_draw
		var frame:Image=p.viewport.get_texture().get_image()
		frame.resize(cell.x,cell.y,Image.INTERPOLATE_NEAREST)
		frame.convert(Image.FORMAT_RGB8)
		strip.blit_rect(frame,Rect2i(Vector2i.ZERO,cell),Vector2i(i%8,i/8)*cell)
	verify(peak_run>.9 and peak_turn>.30 and p.student_body.intensity<.01,"includes walk, run, turning load and settled feet")
	verify(strip.save_png("res://tools/qa/cherry_gait_sequence.png")==OK,"save continuous gait frames")

func _proof(tag: String) -> void:
	var p=campus.preview
	var cam: Camera3D=p.camera
	var subject: Vector3=campus.player.position+Vector3.UP*1.1
	verify(cam.current and cam.projection==Camera3D.PROJECTION_PERSPECTIVE and (p.viewport.size as Vector2i).y>0,tag+" live street camera")
	verify(not cam.is_position_behind(subject) and Rect2(Vector2.ZERO,Vector2(p.viewport.size)).has_point(cam.unproject_position(subject)),tag+" character in frame")
	p.set_physics_process(false)
	await RenderingServer.frame_post_draw
	var frame: Image=p.viewport.get_texture().get_image()
	verify(frame.save_png("res://tools/qa/"+tag+"_walk.png")==OK,tag+" save walking view")
	p.student_body.hide()
	await RenderingServer.frame_post_draw
	var empty: Image=p.viewport.get_texture().get_image()
	var anchor:=Vector2i(cam.unproject_position(subject))
	var box:=Rect2i(anchor-Vector2i(17,25),Vector2i(34,50)).intersection(Rect2i(Vector2i.ZERO,frame.get_size()))
	var pixels:=0
	for y in range(box.position.y,box.end.y):
		for x in range(box.position.x,box.end.x):
			var a:=frame.get_pixel(x,y)
			var b:=empty.get_pixel(x,y)
			if absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)>.16: pixels+=1
	p.student_body.show()
	p.set_physics_process(true)
	verify(pixels>90,tag+" character really visible, not obscured by tree or sign")
	print("AVENUES ",tag," actual_avatar_pixels=",pixels)

func run() -> void:
	capture=OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name()!="headless"
	Game.profile_path=""
	Game.state={"name":"林荫道核验","guided":true,"assets":{},"events":{},"experiment":{"completed":true},"settings":{"campus_view_mode":"follow"}}
	var main=preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	if main._overlay_valid(): main._close_overlay()
	campus=main.campus
	verify(campus.region.id=="east","normal session starts in east")
	var by_kind:Dictionary={}
	for record in campus.preview.data.avenue_trees:
		by_kind[record.kind]=by_kind.get(record.kind,0)+1
		verify(campus.preview.model.find_child(record.mesh,true,false)!=null and
			campus.preview.world.get_node_or_null("TreeTrunkCollision_%02d"%int(record.tree_index))!=null,
			str(record.mesh)+" has exported geometry and in-game trunk")
	verify(by_kind.get("cherry",0)==102 and by_kind.get("cherry_green",0)==3 and by_kind.get("plane",0)==35,"published avenue inventory")
	for spec in AVENUES: await _avenue(spec)
	verify(Game.profile_path.is_empty(),"no real save")
	print("TREE_AVENUES checks=",checks," failures=",failures," gpu=",capture)
	get_tree().quit(1 if failures else 0)
