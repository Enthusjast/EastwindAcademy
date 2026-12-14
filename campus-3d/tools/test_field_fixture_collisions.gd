extends Control
## Check the actual student's capsule against obstacles derived from GLB faces.
## This test compares against its independent bake, not preview.data's colliders.
const CACHE = "res://data/blender_models/field_fixture_collisions.json"
const FIELD_FIXTURES = preload("res://scripts/world/campus_field_fixtures.gd")
const COUNTS = {"east":20,"middle":0,"west":6,"south":12,"north":0,"hightech":16}
var checks := 0
var failures := 0
var captures := false

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		if failures <= 8: push_error("FIELD_FIXTURES "+message)

func render_stop(preview: Control, feet: Vector3, label: String) -> void:
	preview.character.position = feet + Vector3.UP*.02
	preview.set_overview(false)
	preview.get_node("PreviewControls").hide()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = preview.viewport.get_texture().get_image()
	check(image != null and image.get_width()==640 and image.save_png("res://tools/qa/field_fixtures_"+label+".png")==OK, "walking frame "+label)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	Game.profile_path = ""
	Game.state = {"assets":{},"events":{}}
	var saved = Game.state.duplicate(true)
	captures = DisplayServer.get_name()!="headless" and "--capture" in OS.get_cmdline_user_args()
	var cache: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CACHE))
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/blender_models/campus_gameplay.json"))
	for region in COUNTS:
		var preview: Control = load(str(cfg.regions[region].scene)).instantiate()
		add_child(preview)
		preview.input_enabled = false
		preview.set_physics_process(false)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var student: CharacterBody3D = preview.character
		var records: Array = cache.regions[region].obstacles
		check(records.size()==COUNTS[region],region+" independent GLB fixture count")
		var source_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(preview.source_path))
		var on_site: Array = source_data.get("sports_obstacles",[])
		check(preview.world.find_children("SportsFixture_*","StaticBody3D",false,false).size()==records.size()+on_site.size(),region+" baked sports plus separately modeled site fixture count")
		for tree in source_data.get("reference_trees",[]):
			var feet: Vector3 = preview.design_position(source_data.trees[int(tree.tree_index)])
			var body: StaticBody3D = preview.world.get_node_or_null("TreeTrunkCollision_%02d"%int(tree.tree_index))
			var shape_query := PhysicsPointQueryParameters3D.new()
			shape_query.position = feet+Vector3.UP*.8
			var contacts := student.get_world_3d().direct_space_state.intersect_point(shape_query)
			check(preview.model.find_child(str(tree.mesh),true,false)!=null,region+" displayed tree "+str(tree.id))
			check(body!=null and contacts.any(func(hit): return hit.collider==body),region+" live trunk at "+str(tree.id))
		if region=="south":
			# Nearest track/court edge points from the exported mesh (reference
			# coordinates 787.58,460.72 and 792.83,451.60). Sweep the real
			# capsule both across this gap and sideways along the open apron.
			var track_end: Vector3 = preview.design_position(_south_ground([787.58,460.72],source_data.reference_projection))
			var court_end: Vector3 = preview.design_position(_south_ground([792.83,451.60],source_data.reference_projection))
			var middle: Vector3 = (track_end+court_end)/2
			var lateral := (court_end-track_end).normalized().cross(Vector3.UP)
			for ends in [[track_end,court_end],[court_end,track_end],[middle-lateral*3,middle+lateral*3]]:
				student.position=ends[0]+Vector3.UP*.07
				check(student.move_and_collide(ends[1]-ends[0],true)==null,"south open apron capsule sweep")
		var captured := {}
		for item in records:
			var center := Vector3(item.center[0],0,item.center[1])
			var axis := Vector3.RIGHT.rotated(Vector3.UP,float(item.yaw))
			var normal := Vector3.BACK.rotated(Vector3.UP,float(item.yaw))
			var baked: Array = preview.data.get("sports_obstacles",[])
			check(FIELD_FIXTURES.blocks(baked,center),"walkability detects "+str(item.id))
			check(not FIELD_FIXTURES.blocks(baked,center+normal*(.36+float(item.size[2])*.5)),"walkability allows the adjacent space "+str(item.id))
			check(preview.model.find_child(str(item.source_node),true,false)!=null, region+" real render mesh "+str(item.id))
			# Sweep through the centre with the full-size student from each side.
			# At the bridges, both shores and the water rim stay in place: the
			# first contact from the deck is the railing, not a distant shore.
			var hit_fixture := false
			for sign_value in [-1,1]:
				var start := center+normal*float(sign_value)*.78+Vector3.UP*.07
				student.position = start
				var contact := student.move_and_collide(-normal*float(sign_value)*1.56,true)
				var expected := contact!=null and str(contact.get_collider().name)=="SportsFixture_"+str(item.id)
				if expected:
					hit_fixture = true
				if item.kind!="bridge_rail":
					check(expected,region+" capsule stops from either side of "+str(item.id))
			check(hit_fixture,region+" capsule stops at "+str(item.id))
			# A player can pass the end of a net and go around a post; no
			# oversized rectangular collider across the court has been introduced.
			if item.kind!="bridge_rail":
				student.position = center + axis*(float(item.size[0])*.5+.56) + normal*.65 + Vector3.UP*.07
				check(student.move_and_collide(-normal*1.3,true)==null,region+" walk around "+str(item.id))
			if captures and not captured.has(item.kind) and region in ["east","hightech"]:
				captured[item.kind] = true
				var shot_point := center + normal*2
				if item.kind=="bridge_rail":
					# The deck is the walkable side of the railing.
					for q in preview.data.water_crossings:
						var midpoint := Vector3.ZERO
						for v in q: midpoint += preview.design_position(v)/q.size()
						if midpoint.distance_to(center)<4: shot_point = midpoint
				await render_stop(preview,shot_point,region+"_"+str(item.kind))
		if region=="hightech":
			for deck in preview.data.water_crossings:
				var mids: Array = []
				for j in range(4):
					var a: Vector3 = preview.design_position(deck[j])
					var b: Vector3 = preview.design_position(deck[(j+1)%4])
					mids.append({"length":a.distance_to(b),"point":(a+b)*.5})
				mids.sort_custom(func(a,b): return a.length<b.length)
				var start: Vector3 = mids[0].point
				var end: Vector3 = mids[1].point
				for reverse in [false,true]:
					student.position = (end if reverse else start)+Vector3.UP*.07
					check(student.move_and_collide((start-end) if reverse else (end-start),true)==null,"open bridge length both directions")
		preview.queue_free()
		await get_tree().process_frame
	check(Game.profile_path=="" and Game.state==saved,"no impact on real saves")
	print("FIELD_FIXTURES_TEST checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)

func _south_ground(raw: Array, proj: Dictionary) -> Array:
	var x := (float(raw[0])-float(proj.origin[0]))*float(proj.unit)
	var y := (float(raw[1])-float(proj.origin[1]))*float(proj.unit)
	var det := -float(proj.right[0])*float(proj.up[1])+float(proj.right[1])*float(proj.up[0])
	return [(-float(proj.up[1])*x-float(proj.right[1])*y)/det,(float(proj.up[0])*x+float(proj.right[0])*y)/det]
