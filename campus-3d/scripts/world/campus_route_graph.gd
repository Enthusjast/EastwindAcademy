extends RefCounted
## Road-centre graph. All coordinates are source-scene units (not metres).
## Split intersections, project onto EDGES, and never invent a straight shortcut.
var graph = AStar2D.new()
var segments: Array = []
var lines: Array[PackedVector2Array] = []
var node_ids: Dictionary = {}
var half_width = 16.0
var clearance = 4.0
var preview_to_world = 1.0
var boundary = PackedVector2Array()
var passages: Array[PackedVector2Array] = []
var obstacles: Array[PackedVector2Array] = []
var obstacle_bounds: Array[Rect2] = []

func configure(region: Dictionary, config: Dictionary, width: float) -> void:
	graph.clear()
	segments.clear()
	lines.clear()
	node_ids.clear()
	boundary.clear()
	passages.clear()
	obstacles.clear()
	obstacle_bounds.clear()
	half_width = width*0.5
	preview_to_world = float(region.units_per_pixel)/minf(1280.0/region.width,760.0/region.height)
	var raw_segments: Array = []
	for raw in config.paths:
		var line = PackedVector2Array()
		for p in raw: line.append(Vector2(p[0],p[1])*preview_to_world)
		lines.append(line)
		for i in range(line.size()-1):
			raw_segments.append({"a":line[i],"b":line[i+1],"splits":[line[i],line[i+1]]})
	for i in range(raw_segments.size()):
		for j in range(i+1,raw_segments.size()):
			var a = raw_segments[i]
			var b = raw_segments[j]
			var intersection = Geometry2D.segment_intersects_segment(a.a,a.b,b.a,b.b)
			if intersection != null:
				a.splits.append(intersection)
				b.splits.append(intersection)
	for segment in raw_segments:
		segment.splits.sort_custom(func(a,b): return segment.a.distance_squared_to(a)<segment.a.distance_squared_to(b))
		for i in range(segment.splits.size()-1):
			var a: Vector2 = segment.splits[i]
			var b: Vector2 = segment.splits[i+1]
			if a.distance_to(b)<0.1: continue
			var ai = _node(a)
			var bi = _node(b)
			if ai==bi: continue
			graph.connect_points(ai,bi)
			segments.append({"a":a,"b":b,"ai":ai,"bi":bi})

func configure_obstacles(shapes: Array) -> void:
	obstacles.clear()
	obstacle_bounds.clear()
	for polygon in shapes:
		if polygon.size()<3: continue
		obstacles.append(polygon)
		var bounds=Rect2(polygon[0],Vector2.ZERO)
		for p in polygon: bounds=bounds.expand(p)
		obstacle_bounds.append(bounds.grow(clearance))
	for segment in segments:
		var open=true
		var steps=maxi(1,ceili(segment.a.distance_to(segment.b)/3.0))
		for i in range(steps+1):
			if not clear_of_obstacles(segment.a.lerp(segment.b,float(i)/steps)):
				open=false
				break
		segment["open"]=open
		if not open and graph.are_points_connected(segment.ai,segment.bi): graph.disconnect_points(segment.ai,segment.bi)

func clear_of_obstacles(p: Vector2) -> bool:
	for index in range(obstacles.size()):
		if not obstacle_bounds[index].has_point(p): continue
		var polygon=obstacles[index]
		if Geometry2D.is_point_in_polygon(p,polygon): return false
		for i in range(polygon.size()):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p,polygon[i],polygon[(i+1)%polygon.size()]))<clearance: return false
	return true

func configure_boundary(config: Dictionary) -> void:
	boundary.clear()
	passages.clear()
	for p in config.get("boundary",[]): boundary.append(Vector2(p[0],p[1])*preview_to_world)
	for raw in config.get("passages",[]):
		var line = PackedVector2Array()
		for p in raw: line.append(Vector2(p[0],p[1])*preview_to_world)
		passages.append(line)

func inside_campus(p: Vector2) -> bool:
	if boundary.is_empty() or Geometry2D.is_point_in_polygon(p,boundary): return true
	# The only allowed external corridors are the explicit Feixi crossing gates.
	for line in passages:
		for i in range(line.size()-1):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p,line[i],line[i+1]))<=half_width-clearance: return true
	return false

func is_walkable(p: Vector2) -> bool:
	return inside_campus(p) and clear_of_obstacles(p)

## 行走只在"压楼/涉水/出界"时被拦；道路只用于自动寻路。
func allows_segment(a: Vector2, b: Vector2) -> bool:
	var steps = maxi(1,ceili(a.distance_to(b)/3.0))
	for i in range(1,steps+1):
		if not is_walkable(a.lerp(b,float(i)/steps)): return false
	return true

func _node(p: Vector2) -> int:
	var key = Vector2i((p*10.0).round())
	if node_ids.has(key): return node_ids[key]
	var id = node_ids.size()
	node_ids[key] = id
	graph.add_point(id,p)
	return id

func nearest(p: Vector2) -> Dictionary:
	var result = {"point":Vector2.ZERO,"distance":INF,"edge":-1}
	for i in range(segments.size()):
		var segment = segments[i]
		if not segment.get("open",true): continue
		var q = Geometry2D.get_closest_point_to_segment(p,segment.a,segment.b)
		var distance = q.distance_to(p)
		if distance<result.distance: result={"point":q,"distance":distance,"edge":i}
	return result

## 道路只用于自动寻路，不再限制自由行走。
## 目标或起点不在路上时，先沿路走到离它最近的路点，再直线走完最后一小段
## （该小段必须不压楼/不涉水）；两端都能直线到达时直接走直线。
func path_between(start: Vector2, target: Vector2) -> PackedVector2Array:
	if allows_segment(start,target): return PackedVector2Array([start,target])
	var a = nearest(start)
	var b = nearest(target)
	if a.edge<0 or b.edge<0: return PackedVector2Array()
	var start_id = graph.get_available_point_id()
	graph.add_point(start_id,a.point)
	var end_id = graph.get_available_point_id()
	graph.add_point(end_id,b.point)
	for pair in [[start_id,a],[end_id,b]]:
		var edge = segments[pair[1].edge]
		graph.connect_points(pair[0],edge.ai)
		graph.connect_points(pair[0],edge.bi)
	if a.edge==b.edge: graph.connect_points(start_id,end_id)
	var path = graph.get_point_path(start_id,end_id)
	graph.remove_point(start_id)
	graph.remove_point(end_id)
	for i in range(path.size()-1):
		if not allows_segment(path[i],path[i+1]): return PackedVector2Array()
	# 补最后一段离路行走（起点接到路、目标接到路），各段仍要能过
	if path.is_empty(): return path
	if path[0].distance_to(start) > 2.0 and allows_segment(start,path[0]):
		path.insert(0,start)
	if path[-1].distance_to(target) > 2.0 and allows_segment(path[-1],target):
		path.append(target)
	return path
