extends Node
var checks = 0
var failures = 0
func verify(ok: bool,message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BLENDER_CAMPUSES "+message)
func ray(preview: Control,point: Vector3) -> Dictionary:
	var query = PhysicsRayQueryParameters3D.create(point+Vector3.UP*150,point-Vector3.UP*2)
	query.exclude = [preview.character.get_rid()]
	return preview.world.get_world_3d().direct_space_state.intersect_ray(query)
func _ready() -> void:
	Game.profile_path = ""
	Game.state = {"assets":{},"events":{}}
	var before = Game.state.duplicate(true)
	for region in ["hightech","middle","west","south","north","east"]:
		var scenes = {"hightech":"BlenderHightechCampus","middle":"BlenderMiddleCampus","west":"BlenderWestCampus","south":"BlenderSouthCampus","north":"BlenderNorthCampus","east":"BlenderEastCampus"}
		var path = "res://scenes/"+scenes[region]+".tscn"
		var preview = load(path).instantiate()
		add_child(preview)
		preview.input_enabled = false
		await get_tree().physics_frame
		await get_tree().physics_frame
		var count = {"hightech":20,"middle":14,"west":36,"south":28,"north":25,"east":95}[region]
		verify(preview.data.buildings.size()==count,region+" complete building count")
		var original = JSON.parse_string(FileAccess.get_file_as_string("res://data/reconstruction/individual_rebuild/"+region+".json"))
		var ids: Dictionary = {}
		for b in preview.data.buildings:
			verify(not ids.has(b.id),region+" no duplicate building "+b.id)
			ids[b.id] = true
			verify(ResourceLoader.exists("res://"+b.glb),"independent GLB "+b.id)
			verify(FileAccess.file_exists("res://"+b.blend),"editable source "+b.id)
			var found = false
			for p in preview.data.parts:
				if p.building_id==b.id: found = true
			verify(found,"building has complete collision parts "+b.id)
		for b in original.buildings: verify(ids.has(b.id),"legacy inventory preserved "+b.id)
		verify(preview.data.assets.size()==count+1,"all independent buildings and single landscape assembled")
		verify(preview.world.find_children("BuildingCollision_*","StaticBody3D",true,false).size()==preview.data.parts.size(),"one collider per authored wing")
		verify(is_equal_approx(float(preview.character.get_meta("height")),1.7),"consistent student height")
		verify(preview.viewport.size==Vector2i(640,400),"same nearest pixel resolution")
		verify(preview.get_node("NearestPixelDisplay").texture_filter==CanvasItem.TEXTURE_FILTER_NEAREST,region+" pixel display")
		verify(preview.grove.trees.size()==preview.data.trees.size(),region+" every authored tree replaced")
		verify(preview.grove.layers.size()==27,region+" nine tree models with three levels of detail")
		verify(preview.spring.grounds>0,region+" ground uses the pixel palette")
		verify(preview.spring.buildings==count+1,region+" every building and landscape gets pixel surfaces")
		verify(preview.spring.has_perimeter==(region not in ["middle","hightech"]),region+" preexisting rails preserved")
		for tree: MeshInstance3D in preview.grove.trees:
			var pos:Array=preview.data.trees[int(tree.get_meta("tree_index"))]
			var extent:AABB=tree.transform*tree.get_aabb()
			verify(tree.position.distance_to(preview.design_position(pos))<.002 and absf(extent.position.y)<.002 and absf(extent.end.y-pos[2])<.005,region+" tree position and height "+str(tree.name))
		print("VOXEL_LAYOUT ",region," buildings=",preview.spring.buildings-1," trees=",preview.grove.trees.size()," ground=",preview.spring.grounds)
		if region=="north":
			for part in preview.data.parts:
				verify(is_equal_approx(float(part.height)/float(part.floors),3.2),"north floor height calibrated to its own map "+part.id)
		for part in preview.data.parts:
			var inside_frame = true
			for raw in part.polygon:
				for h in [0.0,float(part.height)]:
					var point = preview.camera.unproject_position(preview.design_position(raw)+Vector3.UP*h)
					if not Rect2(Vector2.ZERO,Vector2(preview.viewport.size)).has_point(point): inside_frame = false
			verify(inside_frame,"full-campus camera includes wing "+part.id)
		var start_hit = ray(preview,preview.character.position)
		verify(not start_hit.is_empty() and str(start_hit.collider.name)=="GroundCollision",region+" spawn is clear walkable ground")
		verify(preview.character.position.y > -.1,region+" character has not fallen through ground")
		var outline: Array = preview.data.ground_polygon
		for i in range(outline.size()):
			var a = preview.design_position(outline[i])
			var b = preview.design_position(outline[(i+1)%outline.size()])
			var hit = ray(preview,(a+b)*.5)
			verify(not hit.is_empty(),region+" boundary collider exists "+str(i))
		if region=="hightech":
			verify(preview.data.track.geometry=="equal_radius_tangent_capsule","track is built from tangent semicircles and straights")
			var axis = Vector2(preview.data.track.axis[0],preview.data.track.axis[1])
			var cross = Vector2(preview.data.track.cross[0],preview.data.track.cross[1])
			verify(absf(axis.dot(cross))<.00001,"track axes perpendicular in physical space")
			verify(preview.data.water_crossings.size()==3,"three bridge corridors registered")
			for bridge in preview.data.water_crossings:
				var center = Vector3.ZERO
				for p in bridge: center += preview.design_position(p)/bridge.size()
				var hit = ray(preview,center)
				verify(not hit.is_empty() and str(hit.collider.name)=="GroundCollision","bridge corridor is clear through water collision")
				# Walk the entire span in both directions, not just a midpoint ray.
				# ccw deck corners may be reversed; find its long opposite edges.
				var edges: Array = []
				for i in range(bridge.size()):
					var a = preview.design_position(bridge[i])
					var b = preview.design_position(bridge[(i+1)%bridge.size()])
					edges.append({"length":a.distance_to(b),"mid":(a+b)*.5})
				edges.sort_custom(func(a,b): return a.length<b.length)
				var start: Vector3 = edges[0].mid
				var finish: Vector3 = edges[1].mid
				var direction = (finish-start).normalized()
				preview.character.set_physics_process(false)
				for reverse in [false,true]:
					var from = (finish+direction*.3) if reverse else (start-direction*.3)
					var to = (start-direction*.3) if reverse else (finish+direction*.3)
					preview.character.position = from+Vector3.UP*.15
					var collision = preview.character.move_and_collide(to-from)
					verify(collision==null,"student can cross entire bridge in both directions")
			preview.character.set_physics_process(true)
		preview._focus_building(str(preview.data.buildings[0].id))
		verify(preview.overview and preview.camera.size<preview.campus_overview_size,"building locator frames selected architecture")
		preview.queue_free()
		await get_tree().process_frame
	verify(Game.profile_path.is_empty() and Game.state==before,"campus review does not change player saves")
	print("BLENDER_CAMPUSES_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)
