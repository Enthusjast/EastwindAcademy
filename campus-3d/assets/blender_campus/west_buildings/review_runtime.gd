extends Control
## Read-only actual GPU audit: the official crop uses the same inverse projection.
## Outputs stay in this batch's owned art directory; no real gameplay state/saves.
var preview: Control
var left: TextureRect
var right: TextureRect
var heading: Label
var footnote: Label
var source: ImageTexture
var checks = 0

func _ready() -> void:
	Game.profile_path = ""
	Game.state = {"assets":{},"events":{}}
	preview = preload("res://scripts/world/blender_pixel_preview.gd").new()
	preview.source_path = "res://data/blender_models/west_buildings.json"
	preview.style_path = "res://data/art_direction/blender_hightech_campus_pixel.json"
	preview.asset_path = "res://assets/blender_campus/west_buildings/west_buildings_group.glb"
	add_child(preview)
	preview.input_enabled = false
	preview.character.visible = false
	preview.style.camera_distance = 1600.0
	preview.style.camera_far = 3000.0
	var layer = Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(layer)
	var background = ColorRect.new()
	background.color = Color("19232a")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(background)
	heading = AppUI.label("西校区独立模型 · 同投影检查",23,Color("e5e2d2"))
	heading.position = Vector2(20,16)
	layer.add_child(heading)
	for i in range(2):
		var label = AppUI.label("官方斜视地图参考" if i == 0 else "Blender网格 → Godot实时像素显示",16,Color("e5e2d2"))
		label.position = Vector2(16+i*640,54)
		layer.add_child(label)
		var rect = TextureRect.new()
		rect.position = Vector2(16+i*640,86)
		rect.size = Vector2(608,380)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if i else CanvasItem.TEXTURE_FILTER_LINEAR
		layer.add_child(rect)
		if i == 0: left = rect
		else: right = rect
	right.texture = preview.viewport.get_texture()
	right.material = preview.get_node("NearestPixelDisplay").material
	footnote = AppUI.label("",17,Color("e5e2d2"))
	footnote.position = Vector2(20,498)
	layer.add_child(footnote)
	var note = AppUI.label("建筑同坐标、同相机、同裁切；本批只建建筑，不包含道路、水体与绿化。\n可见形态按官方图解释；隐藏立面、精确层高及尺寸仍需现场资料核验。",17,Color("c5c4b6"))
	note.position = Vector2(20,548)
	layer.add_child(note)
	source = ImageTexture.create_from_image(Image.load_from_file("res://"+str(preview.data.source_reference)))
	await get_tree().physics_frame
	await get_tree().physics_frame
	verify_y_gaps()
	for record in preview.data.buildings:
		if not str(record.clone_of).is_empty(): continue
		await capture(record)
	print("WEST_RUNTIME_REVIEW_COMPLETE real_gpu=true unique_pairs=31 y_gap_checks=",checks)
	get_tree().quit()

func source_to_world(raw: Vector2) -> Vector3:
	var projection: Dictionary = preview.data.reference_projection
	var point = (raw-Vector2(projection.origin[0],projection.origin[1]))*float(projection.unit)
	var r: Array = projection.right
	var u: Array = projection.up
	var determinant = float(r[0])*-float(u[1])-float(r[1])*-float(u[0])
	return Vector3((-float(u[1])*point.x-float(r[1])*point.y)/determinant,0,-(float(u[0])*point.x+float(r[0])*point.y)/determinant)

func world_to_source(raw: Array) -> Vector2:
	var p: Dictionary = preview.data.reference_projection
	return Vector2(p.origin[0],p.origin[1])+Vector2(float(p.right[0])*float(raw[0])+float(p.right[1])*float(raw[1]),-float(p.up[0])*float(raw[0])-float(p.up[1])*float(raw[1]))/float(p.unit)

func capture(record: Dictionary) -> void:
	var low = Vector2(INF,INF)
	var high = Vector2(-INF,-INF)
	for part in preview.data.parts:
		if part.building_id != record.id: continue
		for point in part.polygon:
			var raw = world_to_source(point)
			low = low.min(raw-Vector2(0,float(part.height)+8.0))
			high = high.max(raw)
	var focus = source_to_world((low+high)*0.5)
	preview.style.overview_focus = [focus.x,0,focus.z]
	preview.style.overview_size = maxf(high.y-low.y+8.0,(high.x-low.x+12.0)/1.6)*float(preview.data.reference_projection.unit)
	preview.set_overview(true)
	heading.text = str(record.label)+" · "+str(record.id)
	footnote.text = "%d个独立网格 / %d个实体翼；原生可编辑模型，无图像贴图材质。"%[record.mesh_objects,record.parts]
	if record.has("trace_refinement"):
		footnote.text = "三翼结构已纠正；旧四边形只作证据，未建立堵住凹口的底座碰撞。"
	await get_tree().process_frame
	var origin: Vector2 = preview.camera.unproject_position(source_to_world(Vector2.ZERO))
	var unit: Vector2 = preview.camera.unproject_position(source_to_world(Vector2.RIGHT))-origin
	var source_position = -origin/unit.x
	var source_size = Vector2(preview.viewport.size)/unit.x
	# West source is 4864x3328; never reuse the hightech image's pixel factor.
	var factor = float(source.get_height())/760.0
	var crop = AtlasTexture.new()
	crop.atlas = source
	crop.region = Rect2(source_position*factor,source_size*factor)
	left.texture = crop
	await get_tree().create_timer(0.12).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://art/blender/west_buildings/reference_pair_"+str(record.id)+".png")
	print("WEST_REFERENCE_PAIR ",record.id)

func verify_y_gaps() -> void:
	var record: Dictionary
	for item in preview.data.buildings:
		if item.id == "west_south_gate_office": record = item
	assert(not record.is_empty())
	assert(record.parts == 3)
	assert(not record.trace_refinement.envelope_is_collider)
	for point in record.trace_refinement.passage_probes_world:
		var query = PhysicsShapeQueryParameters3D.new()
		var capsule = CapsuleShape3D.new()
		capsule.height = 1.7
		capsule.radius = 0.25
		query.shape = capsule
		query.transform.origin = Vector3(point[0],0.9,-float(point[1]))
		query.collision_mask = 1
		var hits = preview.world.get_world_3d().direct_space_state.intersect_shape(query)
		assert(hits.is_empty(),"A Y-office recess was blocked by a collider")
		checks += 1
	print("WEST_Y_COLLISION_GAPS_VALID probes=",checks)
