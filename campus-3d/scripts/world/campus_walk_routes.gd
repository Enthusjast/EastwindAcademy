extends RefCounted
## World X/Z in metres. Route ends are exact; building stops are outdoor
## approaches, not surveyed entrances. A failed request never draws a direct line.
const FOLDER := "res://data/campus_walk/"
const BIN := 16.0
var region_id := ""
var graph := AStar2D.new()
var verts := PackedVector2Array()
var triangles := PackedInt32Array()
var adjacent := PackedInt32Array()
var components := PackedInt32Array()
var weights := PackedByteArray()
var approaches: Dictionary = {}
var bins: Dictionary = {}

func _decode(value: String, size_bytes: int) -> PackedByteArray:
	return Marshalls.base64_to_raw(value).decompress(size_bytes, FileAccess.COMPRESSION_DEFLATE)

func configure(id: String) -> bool:
	if region_id == id and not id.is_empty(): return true
	region_id = ""
	graph.clear()
	bins.clear()
	approaches.clear()
	if id.is_empty() or not id.is_valid_identifier() or not FileAccess.file_exists(FOLDER + id + ".json"): return false
	var value = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + id + ".json"))
	if not value is Dictionary or value.get("schema", 0) != 1: return false
	var count := int(value.triangle_count)
	var nv := int(value.vertex_count)
	var coords := _decode(value.vertices, nv * 8).to_float32_array()
	triangles = _decode(value.triangles, count * 12).to_int32_array()
	adjacent = _decode(value.neighbors, count * 12).to_int32_array()
	components = _decode(value.components, count * 4).to_int32_array()
	weights = _decode(value.weights, count)
	if coords.size() != nv * 2 or triangles.size() != count * 3 or adjacent.size() != count * 3 or components.size() != count or weights.size() != count or count == 0: return false
	verts.resize(nv)
	for i in nv: verts[i] = Vector2(coords[2*i], coords[2*i+1])
	graph.reserve_space(count)
	for i in count:
		var a := verts[triangles[i*3]]
		var b := verts[triangles[i*3+1]]
		var c := verts[triangles[i*3+2]]
		graph.add_point(i, (a+b+c)/3.0, float(weights[i])/10.0)
		var low := Vector2i((a.min(b).min(c)/BIN).floor())
		var high := Vector2i((a.max(b).max(c)/BIN).floor())
		for y in range(low.y, high.y+1):
			for x in range(low.x, high.x+1):
				var key := Vector2i(x,y)
				if not bins.has(key): bins[key] = []
				bins[key].append(i)
	for i in count:
		for edge in 3:
			var n := adjacent[i*3+edge]
			if n > i: graph.connect_points(i,n)
	approaches = value.approaches
	region_id = id
	return true

func _locate(p: Vector2) -> int:
	if region_id.is_empty() or not p.is_finite(): return -1
	for i: int in bins.get(Vector2i((p/BIN).floor()), []):
		var a := verts[triangles[i*3]]
		var b := verts[triangles[i*3+1]]
		var c := verts[triangles[i*3+2]]
		# Triangles are counter-clockwise in Godot X/Z. Tolerance in metres
		# allows waypoints on a shared edge without swallowing thin barriers.
		if (b-a).cross(p-a) >= -.00002 * (b-a).length() and (c-b).cross(p-b) >= -.00002 * (c-b).length() and (a-c).cross(p-c) >= -.00002 * (a-c).length(): return i
	return -1

func route(start: Vector3, target: Vector3) -> PackedVector3Array:
	if not start.is_finite() or not target.is_finite(): return PackedVector3Array()
	var a := Vector2(start.x,start.z)
	var b := Vector2(target.x,target.z)
	return _route(a,b,_locate(a),_locate(b))

func route_to_building(start: Vector3, building_id: String) -> PackedVector3Array:
	if not start.is_finite(): return PackedVector3Array()
	var a := Vector2(start.x,start.z)
	var source := _locate(a)
	if source < 0: return PackedVector3Array()
	var best := INF
	var destination := -1
	var at := Vector2.ZERO
	for candidate in approaches.get(building_id, []):
		var t := int(candidate[2])
		var p := Vector2(candidate[0],candidate[1])
		if components[source] != components[t]: continue
		var distance := a.distance_squared_to(p)
		if distance < best:
			best = distance
			at = p
			destination = t
	return _route(a,at,source,destination)

func _route(a: Vector2, b: Vector2, source: int, destination: int) -> PackedVector3Array:
	var result := PackedVector3Array()
	if source < 0 or destination < 0 or components[source] != components[destination]: return result
	var ids := graph.get_id_path(source,destination)
	if ids.is_empty(): return result
	# Tighten a taut string through the actual shared edges of the chosen
	# triangle corridor. Each segment remains in that corridor, even over
	# a narrow bridge or around a concave building. No raycast/frame polling.
	var lefts := PackedVector2Array([a])
	var rights := PackedVector2Array([a])
	for k in range(1,ids.size()):
		var t := int(ids[k-1])
		var n := int(ids[k])
		for j in 3:
			if adjacent[t*3+j] != n: continue
			# The triangle interior is left of its directed boundary edge.
			# Crossing out of it, the edge end lies left of the travel vector.
			lefts.append(verts[triangles[t*3+(j+1)%3]])
			rights.append(verts[triangles[t*3+j]])
			break
	lefts.append(b)
	rights.append(b)
	_append(result,a)
	var apex := a
	var left := a
	var right := a
	var li := 0
	var ri := 0
	var i := 1
	while i < lefts.size():
		var l := lefts[i]
		var r := rights[i]
		if (right-apex).cross(r-apex) >= 0:
			if apex.is_equal_approx(right) or (left-apex).cross(r-apex) < 0:
				right = r
				ri = i
			else:
				_append(result,left)
				apex = left
				right = apex
				i = li+1
				ri = li
				continue
		if (left-apex).cross(l-apex) <= 0:
			if apex.is_equal_approx(left) or (right-apex).cross(l-apex) > 0:
				left = l
				li = i
			else:
				_append(result,right)
				apex = right
				left = apex
				i = ri+1
				li = ri
				continue
		i += 1
	_append(result,b)
	return result

func _append(points: PackedVector3Array, p: Vector2) -> void:
	var v := Vector3(p.x,0,p.y)
	if points.is_empty() or points[-1].distance_squared_to(v) > .00000001: points.append(v)
