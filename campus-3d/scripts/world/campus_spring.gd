extends RefCounted
## Make a fresh set of materials for each scene instance. Godot caches the
## original meshes, which may also be open in a separate Blender study.
const PAINT = preload("res://scripts/world/spring_surfaces.gdshader")
const KIT = preload("res://assets/campus_spring/campus_details.glb")
const CELL := 32
var meshes: Dictionary = {}
var batches: Dictionary = {}
var active: Dictionary = {}
var center_cell := Vector2i(9999,9999)
var last_mode := -1
var detail_root: Node3D
var window_count := 0
var planted := 0
const PALETTE := {
	"grass":"82b862","road":"858591","lake_avenue":"7a8192","path":"dcc3a7","path_dark":"d6b69c",
	"apron_stone":"d7c7ae","lake_stone":"c5c4ba","paver_rose":"c99f98","paver_light":"e6cab3",
	"track":"ce6952","court":"619f9f","court_red":"ca785e","court_teal":"4c9f98",
	"pitch_light":"95c268","pitch_dark":"78ac60","trim":"ede6d6","water_edge":"729e85",
	"grass_dark":"79a85e","grass_light":"c1d97a","glass_shadow":"274057",
	"glass_light":"97c8dc","window_light":"97c8dc","metal":"8c999e",
	"glass":"558599","window":"578ba5","brick":"c67a61","red_brick":"b75f4e"
}
var palette: Dictionary = {}
var has_perimeter := false
var buildings := 0
var grounds := 0

func finish(id: String, base: Color) -> int:
	if id=="grass": return 1
	if id in ["road","lake_avenue","court_asphalt"]: return 2
	if id in ["path","path_dark","apron_stone","lake_stone","lake_coping","paver_rose","paver_light"]: return 3
	if id.contains("glass") or id.begins_with("window") or id=="academic_blue": return 5
	if id in ["water","lake_blue"]: return 6
	if id.contains("roof") or id.begins_with("pavilion_tile"): return 7
	if id.contains("brick") or ((id.begins_with("authored_") or id.contains("_wall_")) and base.r>base.g*1.23): return 4
	if id.contains("wall") or id.begins_with("authored_") or id in ["white","warm_white","ivory","cream","stone","grey_wall","concrete","peach","academic_white"]: return 8
	if id.begins_with("court") or id.begins_with("pitch") or id=="track": return 9
	return 0

func apply(root: Node3D) -> void:
	has_perimeter = root.find_child("*_Visible_Perimeter_Fence",true,false)!=null
	for building in root.get_children():
		var applied:=false
		for item: MeshInstance3D in building.find_children("*","MeshInstance3D",true,false):
			if item.has_meta("tree_index") or not item.mesh: continue
			for i in item.mesh.get_surface_count():
				var src:=item.get_active_material(i) as StandardMaterial3D
				if not src or src.albedo_texture: continue
				var id:=src.resource_name.get_slice(".",0).to_lower()
				var k:=finish(id,src.albedo_color)
				if k==0 and not PALETTE.has(id): continue
				var c:=Color(PALETTE[id]) if PALETTE.has(id) else src.albedo_color
				var key:=str(k)+c.to_html()
				if not palette.has(key):
					var mat:=ShaderMaterial.new()
					mat.shader=PAINT
					mat.set_shader_parameter("tint",c)
					mat.set_shader_parameter("finish",k)
					palette[key]=mat
				item.set_surface_override_material(i,palette[key])
				applied=true
				if k==1: grounds+=1
		if applied: buildings+=1

func _stash(id: String, tr: Transform3D) -> void:
	var key:=Vector2i(floori(tr.origin.x/CELL),floori(tr.origin.z/CELL))
	if not batches.has(key): batches[key]={}
	if not batches[key].has(id): batches[key][id]=[]
	batches[key][id].append(tr)

func assemble(world: Node3D, data: Dictionary) -> void:
	if not str(data.id).ends_with("_campus"): return
	var campus_id:=str(data.id).trim_suffix("_campus")
	var path:="res://assets/campus_spring/"+campus_id+".json"
	if not FileAccess.file_exists(path): return
	var layout: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	var kit:=KIT.instantiate()
	for src: MeshInstance3D in kit.find_children("*","MeshInstance3D",true,false):
		meshes[str(src.name)]=src.mesh
	kit.free()
	detail_root=Node3D.new()
	detail_root.name="ArchitecturalDetails"
	world.add_child(detail_root)
	# Match the existing boundary collider exactly. Four landscapes already
	# have rails in their source, so only fill the missing perimeters.
	if not has_perimeter:
		var outline:Array=data.ground_polygon
		for i in outline.size():
			var a:=Vector3(outline[i-1][0],0,-outline[i-1][1])
			var b:=Vector3(outline[i][0],0,-outline[i][1])
			var length_m:=a.distance_to(b)
			if length_m<.1: continue
			var count:=ceili(length_m/3.)
			var step:=(b-a)/count
			var basis:=Basis(step/3.,Vector3.UP,step.normalized().cross(Vector3.UP))
			for j in count:
				_stash("FenceBay",Transform3D(basis,a+step*(j+.5)))
	for group: Array in layout.windows.values():
		for p: Array in group:
			var normal:=Vector3(p[3],0,p[4]).normalized()
			var basis:=Basis(Vector3.UP.cross(normal)*float(p[5]),Vector3.UP*float(p[6]),normal)
			_stash("WindowCasement",Transform3D(basis,Vector3(p[0],p[1],p[2])))
			window_count+=1
	for p: Array in layout.beds:
		var plant:=Basis(Vector3.UP,snappedf(p[4],PI*.5)).scaled(Vector3.ONE*float(p[3]))
		_stash("Meadow%d"%int(p[2]),Transform3D(plant,Vector3(p[0],0,p[1])))
		planted+=1
	# One stone plinth per real contour edge. Keep the surface flush with
	# the wall so the narrowest paths and all building collisions stay valid.
	for part in data.parts:
		var ring:Array=part.polygon
		for i in ring.size():
			var a:=Vector3(ring[i-1][0],0,-ring[i-1][1])
			var b:=Vector3(ring[i][0],0,-ring[i][1])
			if a.distance_squared_to(b)<.01: continue
			var across:=b-a
			var axis:=Basis(across,Vector3.UP,across.normalized().cross(Vector3.UP))
			_stash("StoneStringcourse",Transform3D(axis,(a+b)*.5))

func _instances(cell: Vector2i, include_meadow: bool) -> Node3D:
	var node:=Node3D.new()
	node.name="Cell_%d_%d"%[cell.x,cell.y]
	for id: String in batches[cell]:
		var meadow:=id.begins_with("Meadow")
		if meadow and not include_meadow: continue
		var list:Array=batches[cell][id]
		var group:=MultiMesh.new()
		group.transform_format=MultiMesh.TRANSFORM_3D
		group.mesh=meshes[id]
		group.instance_count=list.size()
		for i in list.size(): group.set_instance_transform(i,list[i])
		var item:=MultiMeshInstance3D.new()
		item.name=id
		item.multimesh=group
		if meadow: item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(item)
	detail_root.add_child(node)
	return node

func focus(at: Vector3, ortho_size: float) -> void:
	if not detail_root: return
	var cell:=Vector2i(floori(at.x/CELL),floori(at.z/CELL))
	var mode:=0 if ortho_size>120.0 else (1 if ortho_size>44.0 else 2)
	if cell==center_cell and mode==last_mode: return
	var keep: Dictionary={}
	if mode>0:
		for dx in range(-3,4):
			for dz in range(-3,4):
				var p:=cell+Vector2i(dx,dz)
				if not batches.has(p): continue
				var garden:bool=mode==2 and absi(dx)<=1 and absi(dz)<=1
				var key:=Vector3i(p.x,p.y,int(garden))
				keep[key]=active[key] if active.has(key) else _instances(p,garden)
	for key in active:
		if not keep.has(key): active[key].queue_free()
	active=keep
	last_mode=mode
	center_cell=cell
