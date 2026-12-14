extends Control
## Observe the player and a fixed environmental height at the same location.
## Snapshots use the live game viewport, not a camera that isolates/enlarges the actor.
var failures := 0
var checks := 0
var campus
var capture := false
var baseline := false

func check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("WALK_LENS "+note)

func shot(title: String) -> void:
	if not capture: return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image = get_viewport().get_texture().get_image()
	check(image.save_png("res://tools/qa/student_view_"+title+".png")==OK,"save real game view "+title)

func projected_metres(height_m: float) -> float:
	var here: Vector3 = campus.player.global_position
	return campus.preview.camera.unproject_position(here).distance_to(campus.preview.camera.unproject_position(here+Vector3.UP*height_m))

func same_camera_comparison() -> void:
	if not capture or baseline: return
	var old_path := "res://tools/qa/student_view_old_portrait.png"
	if not FileAccess.file_exists(old_path): return # Baseline is a preserved photograph, not a fake pose.
	var old := Image.load_from_file(old_path)
	var current := get_viewport().get_texture().get_image()
	if old.get_size()!=Vector2i(1280,800) or current.get_size()!=old.get_size(): return
	var frame := Rect2i(514,355,252,192)
	var plate := Image.create_empty(510,192,false,Image.FORMAT_RGBA8)
	plate.fill(Color("24363c"))
	old.convert(Image.FORMAT_RGBA8)
	current.convert(Image.FORMAT_RGBA8)
	plate.blit_rect(old,frame,Vector2i.ZERO)
	plate.blit_rect(current,frame,Vector2i(258,0))
	check(plate.save_png("res://tools/qa/student_same_camera_before_after.png")==OK,"comparison uses equal crops and no scaling")

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	baseline = OS.get_cmdline_user_args().has("--baseline")
	Game.profile_path = ""
	Game.state = {"name":"步行视角检查","guided":true,"events":{},"settings":{},"experiment":{"completed":true}}
	var main = preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	campus = main.campus
	check(campus.map_open and not campus.lens_selector.visible,"camera control does not cover atlas")
	campus.set_atlas(false)
	for frame in 28: await get_tree().physics_frame
	var pos: Vector3 = campus.player.position
	var height: float = campus.player.get_child(0).shape.height
	var ratio: float = projected_metres(1.7)/projected_metres(2.4)
	var normal = projected_metres(1.7)
	check(campus.preview.walk_lens_id=="street" and normal>=34 and normal<=43,"default resolves person in 640×400")
	check(absf(ratio-1.7/2.4)<.002 and is_equal_approx(height,1.7),"same relative scale as 2.4m door")
	var prefix := "old_" if baseline else "new_"
	await shot(prefix+"street")
	campus._choose_walk_lens(2)
	var wide = projected_metres(1.7)
	check(wide<normal and is_equal_approx(campus.preview.camera.size,campus.preview.style.walking_size),"district framing remains available")
	campus._choose_walk_lens(0)
	check(projected_metres(1.7)>normal and projected_metres(1.7)>=54,"portrait shows more real scene pixels")
	check(absf(projected_metres(1.7)/projected_metres(2.4)-ratio)<.002,"person and doorway magnify together")
	check(campus.player.position.distance_to(pos)<.02 and campus.player.get_child(0).shape.height==height,"lens change moves neither actor nor capsule")
	await shot(prefix+"portrait")
	same_camera_comparison()
	campus.set_atlas(true)
	var overview_size: float = campus.preview.camera.size
	campus._choose_walk_lens(2)
	check(campus.preview.walk_lens_id=="portrait" and is_equal_approx(overview_size,campus.preview.camera.size),"atlas ignores walking zoom")
	campus.set_atlas(false)
	campus.set_paused(true)
	campus._choose_walk_lens(2)
	check(campus.preview.walk_lens_id=="portrait","modal overlays lock zoom")
	campus.set_paused(false)
	campus.switch_region("middle",false)
	check(campus.preview.walk_lens_id=="portrait" and is_equal_approx(campus.preview.camera.size,8.5),"preference survives campus change")
	check(Game.profile_path.is_empty(),"in-memory state only")
	main.queue_free()
	await get_tree().process_frame
	print("WALK_LENS checks=",checks," failures=",failures," viewport_pixels: district=",wide," street=",normal)
	get_tree().quit(1 if failures else 0)
