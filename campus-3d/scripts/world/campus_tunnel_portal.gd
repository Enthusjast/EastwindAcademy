extends Node3D
## Local +Z faces the street. The Blender cut, walking floor and trigger use this
## same frame; no additional global flat floor should exist above the descent.
const SPEC = "res://data/blender_models/tunnel_portals.json"
var geometry: Dictionary
var gate_id: String

func setup(placement: Dictionary) -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SPEC))
	geometry = spec.geometry
	gate_id = placement.gate
	var forward := Vector3(placement.outward[0], 0, -placement.outward[1]).normalized()
	transform = Transform3D(Basis.looking_at(-forward, Vector3.UP),
		Vector3(placement.anchor[0], 0, -placement.anchor[1]))
	var scene: PackedScene = load(spec.assets[placement.region])
	add_child(scene.instantiate())

func floor_level(z: float) -> float:
	return -float(geometry.drop)*clampf(-z/float(geometry.ramp_length), 0, 1)

func foot_height(at: Vector3) -> float:
	var p := to_local(at)
	if absf(p.x) > float(geometry.half_width) or p.z < -float(geometry.end_depth): return 0
	return floor_level(p.z)

func blocks(at: Vector3) -> bool:
	# Include the student's radius when validating saved positions.
	var p := to_local(at)
	var w := float(geometry.half_width)
	var edge := w + float(geometry.wall_width)
	var near_back := absf(p.z+float(geometry.end_depth)) < .42
	var at_wall := absf(absf(p.x)-float(geometry.wall_center_x)) < float(geometry.wall_width)*.5+.27
	return (near_back and absf(p.x) < edge+.27) or (at_wall and p.z >= float(geometry.wall_back_z)-.27 and p.z <= float(geometry.wall_front_z)+.27)

func may_enter(at: Vector3, automatic: bool, thresholds: Dictionary) -> bool:
	var p := to_local(at)
	var end := -float(geometry.end_depth) + .3
	var start := -float(thresholds.auto_depth) if automatic else float(thresholds.manual_approach)
	return absf(p.x) < float(geometry.half_width)-.26 and p.z >= end and p.z <= start and absf(p.y-floor_level(p.z)) < .48

func cleared_entry(at: Vector3, thresholds: Dictionary) -> bool:
	var p := to_local(at)
	return p.z >= float(thresholds.rearm_approach) or absf(p.x) > float(geometry.half_width)+1.0

func _clip(poly: PackedVector2Array, axis: Vector2, limit: float, keep_outside: bool) -> PackedVector2Array:
	var result := PackedVector2Array()
	if poly.is_empty(): return result
	var a := poly[-1]
	var da := a.dot(axis)-limit
	for b in poly:
		var db := b.dot(axis)-limit
		if (da>0) != (db>0): result.append(a.lerp(b, da/(da-db)))
		if (db>0)==keep_outside: result.append(b)
		a=b
		da=db
	return result

func _shape(body: StaticBody3D, shape: Shape3D, at := Vector3.ZERO) -> void:
	var holder := CollisionShape3D.new()
	holder.shape = shape
	holder.position = at
	body.add_child(holder)

func _box(body: StaticBody3D, at: Vector3, size_value: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size_value
	_shape(body,box,at)

func build_floor(world: Node3D, bounds: Array) -> void:
	# Partition the exact old campus bounds into four convex floor sections,
	# leaving just one rotated rectangular aperture (no infinite floor planes).
	var body := StaticBody3D.new()
	body.name = "GroundCollision"
	body.transform = transform
	world.add_child(body)
	var poly := PackedVector2Array()
	for corner in [[bounds[0],bounds[1]],[bounds[2],bounds[1]],[bounds[2],bounds[3]],[bounds[0],bounds[3]]]:
		var p := to_local(Vector3(corner[0],0,-float(corner[1])))
		poly.append(Vector2(p.x,p.z))
	var w := float(geometry.half_width)
	var depth := float(geometry.end_depth)
	for cut in [[Vector2.RIGHT,w],[Vector2.LEFT,w],[Vector2.DOWN,0],[Vector2.UP,depth]]:
		var piece := _clip(poly,cut[0],cut[1],true)
		poly = _clip(poly,cut[0],cut[1],false)
		if piece.size()<3: continue
		var vertices := PackedVector3Array()
		for p in piece:
			vertices.append(Vector3(p.x,0,p.y))
			vertices.append(Vector3(p.x,-.4,p.y))
		var floor_piece := ConvexPolygonShape3D.new()
		floor_piece.points = vertices
		_shape(body,floor_piece)
	var length_value := float(geometry.ramp_length)
	var drop := float(geometry.drop)
	var points := PackedVector3Array()
	for x in [-w,w]:
		points.append(Vector3(x,0,0))
		points.append(Vector3(x,-drop,-length_value))
		points.append(Vector3(x,-drop-.35,-length_value))
		points.append(Vector3(x,-.35,0))
	var ramp := ConvexPolygonShape3D.new()
	ramp.points = points
	_shape(body,ramp)
	_box(body,Vector3(0,-drop-.15,-(depth+length_value)*.5),Vector3(2*w,.3,depth-length_value))
	var walls := StaticBody3D.new()
	walls.name = "TunnelWalls"
	add_child(walls)
	var front := float(geometry.wall_front_z)
	var back := float(geometry.wall_back_z)
	var width := float(geometry.wall_width)
	for x in [-float(geometry.wall_center_x),float(geometry.wall_center_x)]:
		_box(walls,Vector3(x,(1.1-drop)*.5,(front+back)*.5),Vector3(width,1.1+drop,front-back))
	_box(walls,Vector3(0,.4,-depth-.10),Vector3(2*w+.1,3.5,.2))
	var roof_front := float(geometry.roof_front_z)
	_box(walls,Vector3(0,float(geometry.roof_underside_y)+.12,(back+roof_front)*.5),Vector3(2*w+2*width,.24,roof_front-back))
