extends RefCounted
## Imported Blender landmarks batch court markings, nets and backboards in
## one object. Only the narrow footprint of a physical fixture blocks walking.
const CACHE := "res://data/blender_models/field_fixture_collisions.json"
static var regions: Dictionary = {}

static func for_campus(data: Dictionary) -> Array:
	var id := str(data.get("id",""))
	if not id.ends_with("_campus"): return []
	if regions.is_empty():
		regions = JSON.parse_string(FileAccess.get_file_as_string(CACHE)).regions
	return regions.get(id.trim_suffix("_campus"),{}).get("obstacles",[])

static func blocks(sports_obstacles: Array, world_point: Vector3, radius := .25) -> bool:
	# Project a foot disc onto the rotated box; don't block diagonal points
	# outside the rounded corners of the character's capsule.
	var point := Vector2(world_point.x,world_point.z)
	for item in sports_obstacles:
		var center := Vector2(item.center[0],item.center[1])
		var p := (point-center).rotated(float(item.yaw)).abs()
		var outside := (p-Vector2(item.size[0],item.size[2])*.5).max(Vector2.ZERO)
		if outside.length_squared()<=radius*radius: return true
	return false
