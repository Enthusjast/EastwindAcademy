extends Node
var checks = 0
var failures = 0
func verify(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BLENDER_INTEGRATION " + message)
func all_nodes(node: Node) -> Array:
	var result: Array = [node]
	for child in node.get_children(): result.append_array(all_nodes(child))
	return result
func _ready() -> void:
	Game.profile_path = ""
	Game.state = {"name":"Blender menu test","stars":0,"roster":{"lin":{"level":1},"chen":{"level":1},"xu":{"level":1}},"team":["lin","chen","xu"],"position":[900,900],"events":{},"experiment":{"completed":false,"step":0,"records":[],"answers":[]},"notes":[],"guided":true,"settings":{"reduce_motion":true},"assets":{},"daily":{}}
	var main = preload("res://main.tscn").instantiate()
	# Exercise the retained fallback while previews must leave it unchanged.
	Game.state["campus_render_mode"] = "legacy"
	add_child(main)
	main._enter_campus()
	await get_tree().process_frame
	var campus: Node = main.campus
	var original_position: Vector2 = campus.player.position
	var titles = {"d201":"Blender 像素风 · 一教样板","middle_sports":"Blender 像素风 · 中区三馆","hightech_living":"Blender 像素风 · 高新生活区","hightech_campus":"Blender 像素风 · 高新完整校区","middle_campus":"Blender 像素风 · 中区完整校区","west_campus":"Blender 像素风 · 西区建筑与地景","south_campus":"Blender 像素风 · 南区建筑与地景","north_campus":"Blender 像素风 · 北区建筑与地景","east_campus":"Blender 像素风 · 东区建筑与地景"}
	titles["taihu_athletics"]="太湖路园区 · 运动场地样板"
	titles["taihu_chem_c"]="太湖路园区 · 化学材料 C 楼"
	for variant in titles:
		main._open_menu()
		var menu: Control = main.overlay
		var button: Button
		for node in all_nodes(menu):
			if node is Button and node.text == titles[variant]:
				button = node
		verify(button != null,"menu entry exists "+variant)
		if button == null: continue
		var before = Game.state.duplicate(true)
		button.pressed.emit()
		await get_tree().physics_frame
		await get_tree().physics_frame
		var preview: Control = main.overlay
		verify(preview != menu and preview.has_method("set_overview"),"menu opens live preview "+variant)
		verify(preview.data.id==variant,"correct model selected "+variant)
		verify(campus.paused and campus.player.input_locked,"real campus locked during preview")
		verify(preview.character.position.y > -0.1,"spawn above ground "+variant)
		verify(preview.viewport.size==Vector2i(640,400),"pixel viewport preserved "+variant)
		verify(preview.model.find_children("*","MeshInstance3D",true,false).size()>0,"imported 3D meshes exist "+variant)
		if variant=="middle_sports":
			verify(preview.world.find_children("BuildingCollision_*","StaticBody3D",true,false).size()==3,"three independent hall colliders")
			var hashes: Dictionary = {}
			for bid in ["p10777","p10776","p10778"]:
				var path = "res://assets/blender_campus/middle_sports/"+bid+".glb"
				verify(ResourceLoader.exists(path),"independent hall resource "+bid)
				hashes[FileAccess.get_sha256(path)] = true
				verify(FileAccess.file_exists("res://art/blender/middle_sports/"+bid+".blend"),"editable hall source "+bid)
			verify(hashes.size()==3,"three different models, not renamed duplicates")
		if variant=="hightech_living":
			verify(preview.world.find_children("BuildingCollision_*","StaticBody3D",true,false).size()==9,"nine hightech building bodies")
			verify(preview.data.buildings.size()==9,"all nine hightech instances registered")
		if variant=="taihu_athletics":
			var stops: HBoxContainer = preview.find_child("StudyStops",true,false)
			verify(stops!=null and stops.get_child_count()==3,"three safe sports inspection viewpoints")
			for i in preview.data.review_stops.size():
				stops.get_child(i).pressed.emit()
				await get_tree().physics_frame
				var at=preview.design_position(preview.data.review_stops[i].ground)
				verify(not preview.overview and Vector2(at.x,at.z).distance_to(Vector2(preview.character.position.x,preview.character.position.z))<.02,"study viewpoint "+str(i))
		preview.closed.emit()
		await get_tree().process_frame
		verify(main.overlay==null,"preview close clears overlay "+variant)
		verify(main.campus==campus and not campus.paused,"original campus restored without recreation")
		verify(campus.player.position.is_equal_approx(original_position),"real campus position unchanged")
		verify(campus.map_open and campus.player.input_locked,"atlas pause retained after closing preview")
		verify(Game.state==before and Game.profile_path.is_empty(),"no save/state mutation "+variant)
	main.queue_free()
	await get_tree().process_frame
	print("BLENDER_INTEGRATION_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
