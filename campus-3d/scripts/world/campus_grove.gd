extends RefCounted
## Keep each editable Blender node and its matching static trunk. Only replace
## the draw mesh. The geometry and paint for each species are shared.
const PROTOTYPES := preload("res://assets/voxel_campus/trees.glb")
const PAINT := preload("res://scripts/world/campus_grove.gdshader")
const LEVELS := ["near","mid","far"]
var layers: Dictionary = {}
var trees: Array[MeshInstance3D] = []
var sets: Array[Array] = []
var last_center := Vector3.INF
var last_size := -1.0
var painted := ShaderMaterial.new()

func plant(root: Node3D, data: Dictionary) -> void:
	if data.trees.is_empty(): return
	var prototypes: Node3D = PROTOTYPES.instantiate()
	for mesh_node: MeshInstance3D in prototypes.find_children("*","MeshInstance3D",true,false):
		layers[String(mesh_node.name)] = mesh_node.mesh
	prototypes.free()
	painted.shader = PAINT
	var named := {}
	for key in ["avenue_trees","reference_trees"]:
		for record: Dictionary in data.get(key,[]):
			named[int(record.tree_index)] = record
	var nodes := {}
	for node: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		nodes[String(node.name)] = node
	var species := {}
	for i in data.trees.size():
		var rec: Dictionary = named.get(i,{})
		var id := str(rec.get("mesh","CourtyardTree_%02d_TrunkAndCanopy"%i))
		var kind := str(rec.get("kind","broadleaf"))
		var trunk: MeshInstance3D = nodes.get(id)
		if trunk == null or not layers.has(kind+"_near"):
			push_warning("Unmatched tree, retaining original Blender mesh: "+id)
			continue
		if not species.has(kind):
			var group := []
			for level in LEVELS: group.append(layers[kind+"_"+level])
			species[kind] = group
		var coords: Array = data.trees[i]
		var h := float(coords[2])
		var seed_value := (id + str(coords[0])).hash()
		# Keep square cells square, with four orientations in the campus grid.
		var yaw := float(seed_value%4)*PI*.5
		var axes := Basis(Vector3.UP,yaw)*Basis.from_scale(Vector3.ONE*h)
		trunk.transform = Transform3D(axes,Vector3(coords[0],0,-coords[1]))
		trunk.material_override = painted
		trunk.mesh = species[kind][2]
		trunk.set_meta("grove_species",kind)
		trunk.set_meta("tree_index",i)
		trunk.extra_cull_margin = .1
		trunk.lod_bias = 6.0
		trees.append(trunk)
		sets.append(species[kind])

func focus(center: Vector3, ortho_size: float) -> void:
	# Orthographic cameras can be hundreds of metres above a 20 m crop.
	# Use the focus point and crop size, not the distance to the camera.
	if ortho_size==last_size and center.distance_squared_to(last_center)<2.25: return
	last_size=ortho_size
	last_center=center
	for i in trees.size():
		var tree:=trees[i]
		var d2:=tree.position.distance_squared_to(center)
		var level:=2
		if ortho_size<45.0 and d2<900.0: level=0
		elif ortho_size<175.0 and d2<10000.0: level=1
		var mesh: Mesh = sets[i][level]
		if tree.mesh!=mesh: tree.mesh=mesh
