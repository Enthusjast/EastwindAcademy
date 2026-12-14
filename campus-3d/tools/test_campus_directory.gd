extends Control
## End-to-end atlas checks on the playable scene; synthetic profile only.
var failures := 0
var checks := 0
var campus
var capture := false

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ATLAS "+description)

func screenshot(label: String) -> void:
	if not capture: return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image = get_viewport().get_texture().get_image()
	check(image.save_png("res://tools/qa/campus_directory_"+label+".png") == OK,"save "+label)

func _ready() -> void:
	call_deferred("run")

func walk_route_with_player() -> bool:
	# Move the real student capsule through the actual physics world in short
	# strides. No teleport to waypoints, and no ray-casting stand-in for a body.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var path: PackedVector3Array = campus.guide.points
	if path.size()<2: return false
	for target in path:
		for unused in 3000:
			var remaining = Vector3(target.x-campus.player.position.x,0,target.z-campus.player.position.z)
			if remaining.length()<.008: break
			var hit = campus.player.move_and_collide(remaining.limit_length(.22),false,.001)
			if hit:
				push_error("Blocked on guidance route by "+str(hit.get_collider().name)+" at "+str(campus.player.position))
				return false
	var end = path[-1]
	return Vector2(end.x,end.z).distance_to(Vector2(campus.player.position.x,campus.player.position.z))<.02

func run() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	Game.profile_path = ""
	Game.state = {"name":"校园导览检查","experiment":{"completed":true},"settings":{"reduce_motion":true}}
	var main = preload("res://main.tscn").instantiate()
	add_child(main)
	main._enter_campus()
	if main._overlay_valid(): main._close_overlay()
	await get_tree().process_frame
	campus = main.campus
	var directory = campus.directory
	var total = 0
	for id in campus.regions:
		var buildings = directory.find_entries(id,"","building")
		total += buildings.size()
		check(not buildings.is_empty(),id+" has real model entries")
		for row in buildings:
			check(row.region == id and row.type == "building" and not str(row.label).is_empty(),id+" "+str(row.id))
	check(total == 218,"all published building instances indexed exactly once")
	var shortcut = directory.find_entries("east","一教","building")
	check(shortcut.any(func(item): return item.id=="p10620" and item.type=="building"),"一教 alias")
	check(directory.find_entries("east","d201","building").size()>=1,"case-insensitive D201")
	var remote = directory.find_entries("east","高新 食堂","building")
	check(remote.size()==2 and remote.all(func(row): return row.region=="hightech") and remote[0].id=="p18007","both High-Tech canteens searchable")
	var itinerary = directory.itinerary("east","west")
	check(itinerary.size()==2 and itinerary[0].mode=="tunnel" and itinerary[1].mode=="walk","East to West through Middle")
	var empty = directory.find_entries("east","不存在的名字","marker")
	check(empty.is_empty(),"no made-up search results")
	campus._directory_filter("building")
	var first = campus.atlas_list.get_child(0).text
	campus._directory_turn(1)
	check(campus.atlas_list.get_child(0).text != first and campus.directory_page==1,"pagination changes reachable rows")
	campus.atlas_search.text = "高新 食堂"
	campus.atlas_search.text_changed.emit(campus.atlas_search.text)
	check(campus.atlas_list.get_child_count()==2 and campus.directory_page==0,"typing resets pagination")
	if capture: await screenshot("search")
	if OS.get_cmdline_user_args().has("--index-only"):
		print("CAMPUS_DIRECTORY_INDEX checks=",checks," failures=",failures)
		main.queue_free()
		await get_tree().process_frame
		get_tree().quit(1 if failures else 0)
		return
	var before: Vector3 = campus.player.position
	campus.atlas_list.get_child(0).pressed.emit()
	check(campus.region.id=="east" and campus.player.position==before,"select remote campus does not move anyone")
	check(campus.guide.leg.id=="bus_east" and campus.guide.next_region=="hightech","first walking leg is local station")
	check(campus.guide.points.size()>=2,"route to station exists")
	await screenshot("east_departure")
	check(await walk_route_with_player(),"student physically walks from East spawn to the bus stop")
	campus.set_atlas(false)
	check(campus.open_station_menu(),"standing at physical station opens routes")
	var recommendation = false
	for b in campus.station_choices.get_children():
		if str(b.text).contains("导览推荐") and str(b.text).contains("高新"): recommendation = true
	check(recommendation,"recommended bus matches selected destination")
	check(campus.request_bus("hightech"),"real bus boards")
	if campus.travel_control != null: campus.travel_control.skip()
	await get_tree().create_timer(.65).timeout
	check(campus.region.id=="hightech" and not campus.is_transit_busy(),"blackout transfer completes")
	check(campus.guide.leg.get("id","")=="p18007" and campus.guide.next_region.is_empty(),"arrival installs the last walking leg")
	campus.set_atlas(true)
	campus._frame_guide()
	await screenshot("hightech_canteen")
	check(campus.guide.points.size()>=2,"route from arrival to canteen")
	if campus.guide.points.size()>1:
		var end: Vector3 = campus.guide.points[-1]
		check(campus.is_walkable(end),"canteen guide ends outdoors")
		var road_length = campus.guide.remaining(campus.player.position)
		var direct = Vector2(campus.player.position.x,campus.player.position.z)
		check(road_length+.1 >= direct.distance_to(Vector2(end.x,end.z)),"distance follows actual path")
	var arrived: Vector3 = campus.player.position
	campus.atlas_inspect.pressed.emit()
	check(campus.atlas_inspect.text=="查看路线" and not campus.map_dots.roof_rims.is_empty(),"actual local building footprint highlighted")
	await screenshot("hightech_building")
	check(campus.player.position==arrived,"inspection camera does not move the student")
	campus.atlas_inspect.pressed.emit()
	check(await walk_route_with_player(),"student physically walks from the High-Tech stop to the canteen")
	for id in ["east","west","south","hightech"]:
		check(campus.switch_region(id,false),"reload "+id)
		var fix: Dictionary = campus.preview.data.sports_obstacles[0]
		var p = Vector3(fix.center[0],0,fix.center[1])
		check(not campus.is_walkable(p),"saved positions reject fixture in "+id)
	campus._clear_guide()
	check(campus.guide.destination.is_empty() and campus.guide.points.is_empty(),"clear removes both target and line")
	check(Game.profile_path.is_empty(),"never opens a real save")
	main.queue_free()
	await get_tree().process_frame
	print("CAMPUS_DIRECTORY_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
