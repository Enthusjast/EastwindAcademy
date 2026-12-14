extends MeshInstance3D
## A depth-tested ribbon in the actual campus, not a HUD line drawn across roofs.
## It is non-colliding, is hidden while walking, and follows the tunnel's ramp.
var paint: StandardMaterial3D
var destination_paint: StandardMaterial3D

func _make_paint(tint: Color) -> StandardMaterial3D:
	var result = StandardMaterial3D.new()
	result.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	result.cull_mode = BaseMaterial3D.CULL_DISABLED
	result.albedo_color = tint
	return result

func _ready() -> void:
	name = "AtlasGroundRoute"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paint = _make_paint(Color("277a87"))
	destination_paint = _make_paint(Color("92fff2"))

func _foot(p: Vector3, preview: Control, lift: float) -> Vector3:
	return Vector3(p.x,(float(preview.tunnel.foot_height(p)) if preview.tunnel != null else 0.0)+lift,p.z)

func _quad(m: ImmediateMesh, a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for p in [a,b,c,a,c,d]: m.surface_add_vertex(p)

func rebuild(campus: Node) -> void:
	var guide = campus.guide
	visible = campus.map_open and not guide.points.is_empty()
	if not visible:
		mesh = null
		return
	var preview: Control = campus.preview
	var width := clampf(preview.camera.size / float(preview.viewport.size.y)*2.1,.3,1.5)
	var line = PackedVector3Array([campus.player.position])
	for i in range(mini(guide.cursor,guide.points.size()-1),guide.points.size()):
		var knot: Vector3 = guide.points[i]
		if Vector2(knot.x,knot.z).distance_squared_to(Vector2(line[-1].x,line[-1].z))>.0001:
			line.append(knot)
	var drawing = ImmediateMesh.new()
	for layer in 2:
		var half = width*(.85 if layer == 0 else .46)
		drawing.surface_begin(Mesh.PRIMITIVE_TRIANGLES,paint if layer == 0 else destination_paint)
		for i in range(1,line.size()):
			var a = line[i-1]
			var b = line[i]
			var side = Vector3(b.z-a.z,0,a.x-b.x).normalized()*half
			# Enough samples to conform to a real sloping entrance. Elsewhere
			# all imported ground and bridge decks share a level datum.
			var spans = maxi(1,ceili(a.distance_to(b)/.75)) if preview.tunnel != null else 1
			for n in spans:
				var p = a.lerp(b,float(n)/spans)
				var q = a.lerp(b,float(n+1)/spans)
				var lift = .20+layer*.025
				_quad(drawing,_foot(p+side,preview,lift),_foot(q+side,preview,lift),_foot(q-side,preview,lift),_foot(p-side,preview,lift))
		var target: Vector3 = guide.points[-1]
		var h = .23+layer*.025
		var v = _foot(target,preview,h)
		var radius = width*(2.4 if layer == 0 else 1.65)
		for n in 24:
			drawing.surface_add_vertex(v)
			drawing.surface_add_vertex(v+Vector3(cos(n*TAU/24),0,sin(n*TAU/24))*radius)
			drawing.surface_add_vertex(v+Vector3(cos((n+1)*TAU/24),0,sin((n+1)*TAU/24))*radius)
		drawing.surface_end()
	mesh = drawing
