extends RefCounted
## The final destination is not the same as the current walking leg. Keep it
## across real gate/bus transfers, never move the player or open an interaction.
var destination: Dictionary = {}
var leg: Dictionary = {}
var next_region = ""
var points := PackedVector3Array()
var cursor = 1
var router
var graph_region = ""
var last_plan := Vector3.ZERO
var retry_in = 0.0
var metres_after := PackedFloat32Array()

func clear() -> void:
	destination = {}
	leg = {}
	next_region = ""
	points.clear()
	metres_after.clear()
	cursor = 1

func prepare(campus: Node) -> void:
	leg = {}
	next_region = ""
	points.clear()
	metres_after.clear()
	if destination.is_empty(): return
	var current: String = campus.region.id
	if current != str(destination.region):
		var steps: Array = campus.directory.itinerary(current,destination.region)
		if steps.is_empty(): return
		next_region = steps[0].to
		for marker in campus.markers:
			if marker.id == steps[0].marker: leg = marker
	else:
		# A listed building with a known gameplay approach uses the verified
		# interaction point. Other buildings have exterior destinations only.
		for marker in campus.markers:
			if marker.id == destination.id: leg = marker
		if leg.is_empty() and destination.type == "building":
			leg = {"kind":"building","id":destination.id,"label":destination.label}
	if not leg.is_empty(): replan(campus)

func replan(campus: Node) -> void:
	var current: String = campus.region.id
	if router == null: router = load("res://scripts/world/campus_walk_routes.gd").new()
	if current != graph_region:
		router.configure(current)
		graph_region = current
	last_plan = _flat(campus.player.position)
	retry_in = 1.0
	cursor = 1
	if leg.kind == "building":
		points = router.route_to_building(last_plan,leg.id)
	else:
		points = router.route(last_plan,campus.marker_position(leg))
	metres_after.resize(points.size())
	var length = 0.0
	for i in range(points.size()-1,-1,-1):
		if i+1 < points.size(): length += _flat(points[i]).distance_to(_flat(points[i+1]))
		metres_after[i] = length

func _flat(at: Vector3) -> Vector3:
	return Vector3(at.x,0,at.z)

func update(campus: Node, delta: float) -> void:
	if leg.is_empty(): return
	retry_in = maxf(0,retry_in-delta)
	var here = _flat(campus.player.position)
	if points.size() < 2:
		if retry_in <= 0 and here.distance_to(last_plan) >= 2.0: replan(campus)
		return
	while cursor < points.size()-1 and here.distance_to(_flat(points[cursor])) <= .85: cursor += 1
	var a = _flat(points[cursor-1])
	var b = _flat(points[cursor])
	var closest = a if a.is_equal_approx(b) else Geometry3D.get_closest_point_to_segment(here,a,b)
	if retry_in <= 0 and here.distance_to(closest) > 3.0: replan(campus)

func remaining(at: Vector3) -> float:
	if points.is_empty(): return INF
	var index = mini(cursor,points.size()-1)
	return _flat(at).distance_to(_flat(points[index]))+metres_after[index]

func hint(campus: Node) -> String:
	if destination.is_empty(): return ""
	if leg.is_empty(): return "没有已开放的跨区线路"
	var label: String = leg.label
	if not next_region.is_empty():
		label += " → "+str(campus.regions[next_region].label)
	if points.is_empty(): return "暂未找到可走路线 · 移到开阔处重试"
	var left = remaining(campus.player.position)
	if left < 1.3:
		return ("已到建筑外侧 · " if leg.kind == "building" else "已到互动点 · ")+label
	var index = mini(cursor,points.size()-1)
	var offset = _flat(points[index]-campus.player.position)
	var angle = atan2(offset.dot(campus.preview.projection_forward),offset.dot(campus.preview.projection_axis))
	var arrow = ["→","↘","↓","↙","←","↖","↑","↗"][posmod(roundi(angle/(PI/4)),8)]
	return "%s %s · 约 %.0f 米"%[arrow,label,left]
