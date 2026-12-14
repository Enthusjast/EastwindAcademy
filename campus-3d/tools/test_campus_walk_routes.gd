extends Node
## Exercise the exact runtime provider independently of the graphics backend and
## of real player state. Optional traces go under the OS temp directory only.
const PROVIDER := preload("res://scripts/world/campus_walk_routes.gd")
var checks := 0
var errors := 0
var traces: Array = []
var router := PROVIDER.new()

func verify(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func vec(p: Array) -> Vector3:
	return Vector3(p[0],0,-float(p[1]))

func trace(name_text: String, path: PackedVector3Array, start: Vector3) -> void:
	verify(not path.is_empty(),router.region_id+"/"+name_text+" path exists")
	if path.is_empty(): return
	verify(path[0].distance_to(start) < .001, "start is exact")
	var packed: Array = []
	for point in path: packed.append([point.x,point.z])
	traces.append([router.region_id,name_text,packed])

func source_to_world(raw: Array, p: Dictionary) -> Vector3:
	var x := (float(raw[0])-float(p.origin[0]))*float(p.unit)
	var y := (float(raw[1])-float(p.origin[1]))*float(p.unit)
	var det := float(p.right[0])*-float(p.up[1])-float(p.right[1])*-float(p.up[0])
	return Vector3((-float(p.up[1])*x-float(p.right[1])*y)/det,0,-(float(p.up[0])*x+float(p.right[0])*y)/det)

func _ready() -> void:
	var gameplay = JSON.parse_string(FileAccess.get_file_as_string("res://data/blender_models/campus_gameplay.json"))
	var fixtures = JSON.parse_string(FileAccess.get_file_as_string("res://data/blender_models/field_fixture_collisions.json"))
	for region: String in gameplay.regions:
		var model = JSON.parse_string(FileAccess.get_file_as_string("res://data/blender_models/"+region+"_campus.json"))
		var at := vec(model.spawn)
		var tick := Time.get_ticks_msec()
		verify(router.configure(region),region+" loads")
		var build_time := Time.get_ticks_msec()-tick
		tick = Time.get_ticks_msec()
		for mark in gameplay.regions[region].markers:
			var target := source_to_world(mark.position,model.reference_projection)
			var path := router.route(at,target)
			trace("marker:"+str(mark.id),path,at)
			verify(not path.is_empty() and path[-1].distance_to(target)<.001,"marker exact "+str(mark.id))
		for b in model.buildings:
			trace("building:"+str(b.id),router.route_to_building(at,b.id),at)
		for fixture in fixtures.regions[region].obstacles:
			var center := Vector3(fixture.center[0],0,fixture.center[1])
			verify(router.route(at,center).is_empty(),"physical fixture "+region+"/"+fixture.id+" rejects target")
		for i in model.get("water_crossings",[]).size():
			var crossing: Array = model.water_crossings[i]
			var a := vec(crossing[0]).lerp(vec(crossing[3]),.5)
			var b := vec(crossing[1]).lerp(vec(crossing[2]),.5)
			var axis := a.direction_to(b)
			a -= axis*1.0
			b += axis*1.0
			var max_length := a.distance_to(b)+1.0
			if i < model.get("water_walks",[]).size():
				var spine: Array = model.water_walks[i].walkline
				a = vec(spine.front())
				b = vec(spine.back())
				max_length = 1.0
				for k in range(1,spine.size()): max_length += vec(spine[k-1]).distance_to(vec(spine[k]))
			var path := router.route(a,b)
			trace("bridge:"+str(i),path,a)
			var length_m := 0.0
			for k in range(1,path.size()): length_m+=path[k].distance_to(path[k-1])
			verify(not path.is_empty() and length_m < max_length,"bridge is directly crossable along its deck")
		if not model.water.is_empty():
			# Vertex belongs to the lake bank; away from a dedicated deck this
			# is safely inside the blocked water margin from either direction.
			var edge := vec(model.water[0].polygon[0])
			verify(router.route(at,edge).is_empty(),"no direct fallback into water")
		verify(router.route(at,Vector3(999999,0,999999)).is_empty(),"no out-of-bound fallback")
		verify(router.route(Vector3(NAN,0,0),at).is_empty(),"nonfinite rejected")
		verify(router.route_to_building(at,"not_a_building").is_empty(),"unknown building rejected")
		print("PEDESTRIAN ",region," mesh_ms=",build_time," all_destinations_ms=",Time.get_ticks_msec()-tick)
	verify(not router.configure("absent") and router.route(Vector3.ZERO,Vector3.ONE).is_empty(),"invalid region clears previous mesh")
	if OS.get_cmdline_user_args().has("--trace"):
		var out := FileAccess.open(OS.get_temp_dir().path_join("ustc_campus_walk_routes_check.json"), FileAccess.WRITE)
		out.store_string(JSON.stringify(traces,"",true,true))
		out.close()
	print("CAMPUS_WALK_ROUTES checks=",checks," errors=",errors," traced=",traces.size())
	get_tree().quit(1 if errors else 0)
