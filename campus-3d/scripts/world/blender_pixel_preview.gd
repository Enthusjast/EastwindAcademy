extends Control
## Render the editable 3D scene in a native 16:10 viewport. Keep the original
## display node name for map projection and classroom study compatibility.
signal closed
const SOURCE = "res://data/blender_models/d201.json"
const STYLE = "res://data/art_direction/blender_pixel.json"
const ASSET = "res://assets/blender_campus/d201/d201_courtyard.glb"
const FIELD_FIXTURES = preload("res://scripts/world/campus_field_fixtures.gd")
@export var source_path = SOURCE
@export var style_path = STYLE
@export var asset_path = ASSET
@export_range(1.0,3.5,.05) var walk_metres_per_second := 1.85
@export_range(3.0,7.5,.05) var run_metres_per_second := 4.45
@export_range(8,40,.5) var stride_acceleration := 20.0
var viewport: SubViewport
var world: Node3D
var model: Node3D
var grove := preload("res://scripts/world/campus_grove.gd").new()
var spring := preload("res://scripts/world/campus_spring.gd").new()
var camera: Camera3D
var character: CharacterBody3D
var puppet: Node2D
var student_body: Node3D
var student_art = preload("res://scripts/world/campus_student_art.gd").new()
var hint: Label
var data: Dictionary
var style: Dictionary
var overview = true
var input_enabled = true
var previous_position = Vector3.ZERO
var look_direction = Vector3(90,260,250).normalized()
var projection_axis = Vector3.RIGHT
var projection_forward = Vector3.FORWARD
var message_remaining = 0.0
var campus_focus: Array = []
var campus_overview_size = 0.0
var walk_lenses: Dictionary
var walk_lens_id := ""
var third_person := false
var study_view_button: Button
var study_dragging := false
var follow := preload("res://scripts/world/campus_follow_camera.gd").new()
var tunnel

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	data = JSON.parse_string(FileAccess.get_file_as_string(source_path))
	if data.has("layout_resource"):
		var layout = JSON.parse_string(FileAccess.get_file_as_string(data.layout_resource))
		if layout is Dictionary: data.merge(layout)
	var imported_fixtures: Array = FIELD_FIXTURES.for_campus(data)
	if not imported_fixtures.is_empty():
		data["sports_obstacles"] = data.get("sports_obstacles",[]).duplicate()
		data.sports_obstacles.append_array(imported_fixtures)
	style = JSON.parse_string(FileAccess.get_file_as_string(style_path))
	walk_lenses = JSON.parse_string(FileAccess.get_file_as_string("res://data/art_direction/campus_walk_lenses.json"))
	campus_focus = style.get("overview_focus",[0,0,9]).duplicate()
	campus_overview_size = float(style.overview_size)
	var view_direction: Array = style.camera_position
	look_direction = Vector3(view_direction[0],view_direction[1],view_direction[2]).normalized()
	viewport = SubViewport.new()
	viewport.name = "LivePixel3DViewport"
	var canvas: Array = style.viewport
	viewport.size = Vector2i(canvas[0],canvas[1])
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.positional_shadow_atlas_size = 2048
	add_child(viewport)
	var display = TextureRect.new()
	display.name = "NearestPixelDisplay"
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.texture = viewport.get_texture()
	add_child(display)
	world = Node3D.new()
	world.name = "BlenderCampusWorld"
	viewport.add_child(world)
	model = Node3D.new()
	model.name = "ImportedBlenderArchitecture"
	world.add_child(model)
	var assets: Array = data.get("assets",[asset_path])
	for path in assets:
		var resource: PackedScene = load(str(path) if str(path).begins_with("res://") else "res://"+str(path))
		model.add_child(resource.instantiate())
	grove.plant(model,data)
	if data.has("tunnel_portal"):
		tunnel = preload("res://scripts/world/campus_tunnel_portal.gd").new()
		tunnel.name = "UndergroundRoadPortal"
		world.add_child(tunnel)
		tunnel.setup(data.tunnel_portal)
	if data.has("buildings") or data.get("id","")=="d201":
		spring.apply(model)
		spring.assemble(world,data)
	else:
		_apply_pixel_roofs(model)
	var environment = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1d3d48")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1edff")
	env.ambient_light_energy = .56
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.environment = env
	world.add_child(environment)
	var sun = DirectionalLight3D.new()
	sun.name = "WarmAfternoonSun"
	sun.rotation_degrees = Vector3(-52,-27,-15)
	sun.light_color = Color("fff0ce")
	sun.light_energy = .375
	sun.shadow_normal_bias=.8
	sun.shadow_bias=.025
	sun.directional_shadow_blend_splits=true
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400
	world.add_child(sun)
	camera = Camera3D.new()
	camera.name = "OrthographicPixelCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.1
	camera.far = float(style.get("camera_far",1000))
	world.add_child(camera)
	camera.current = true
	projection_axis = Vector3(look_direction.z,0,-look_direction.x).normalized()
	projection_forward = Vector3(look_direction.x,0,look_direction.z).normalized()
	_start_world()

func _start_world() -> void:
	_build_collisions()
	_build_character()
	_build_ui()
	set_overview(true)

func _apply_pixel_roofs(node: Node) -> void:
	# Thin curved roofs can shadow themselves with a patchy realistic gradient.
	# Use the authored palette directly for those roof surfaces, while retaining
	# real depth, geometry and shadows cast onto the ground and neighbouring walls.
	if node is MeshInstance3D and (str(node.name).begins_with("Arena_Four_") or str(node.name).begins_with("WestHall_Circular_") or str(node.name).begins_with("p18006_CurvedOrange_")):
		for surface in range(node.mesh.get_surface_count()):
			var source = node.get_active_material(surface)
			if source is BaseMaterial3D:
				var material: BaseMaterial3D = source.duplicate()
				material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				node.set_surface_override_material(surface,material)
	for child in node.get_children(): _apply_pixel_roofs(child)

func design_position(raw: Array) -> Vector3:
	return Vector3(float(raw[0]),0,-float(raw[1]))

func _courtyard_surface(at: Vector3) -> float:
	# The standalone courtyard has a raised paved walk over a flat collision
	# floor. Follow the authored strips without introducing a physical step.
	var point:=Vector2(at.x,-at.z)
	var surface:=-.03
	for road: Dictionary in data.roads:
		for i in range(1,road.points.size()):
			var p:Array=road.points[i-1]
			var q:Array=road.points[i]
			var nearest:=Geometry2D.get_closest_point_to_segment(point,Vector2(p[0],p[1]),Vector2(q[0],q[1]))
			var edge:=point.distance_to(nearest)-float(road.width)*.5
			surface=maxf(surface,lerpf(.16,-.03,smoothstep(-.08,.23,edge)))
	return surface

func _collider(name_value: String, shape: Shape3D, at: Vector3) -> void:
	var body = StaticBody3D.new()
	body.name = name_value
	body.position = at
	var collision = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	world.add_child(body)

func _polygon_collider(name_value: String, raw_polygon: Array, height: float) -> void:
	var outline = PackedVector2Array()
	for raw in raw_polygon: outline.append(Vector2(raw[0],raw[1]))
	# One convex hull closes the open side of a U/concave footprint. Decompose the
	# authored outline instead, retaining one independently named building body.
	var pieces = Geometry2D.decompose_polygon_in_convex(outline)
	if pieces.is_empty():
		push_error("Invalid authored collision polygon: "+name_value)
		return
	var body = StaticBody3D.new()
	body.name = name_value
	for piece in pieces:
		var points = PackedVector3Array()
		for raw in piece:
			var point = Vector3(raw.x,0,-raw.y)
			points.append(point)
			points.append(point+Vector3.UP*height)
		var shape = ConvexPolygonShape3D.new()
		shape.points = points
		var collision = CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
	world.add_child(body)

func _build_collisions() -> void:
	var bounds: Array = data.bounds
	var width = float(bounds[2])-float(bounds[0])
	var depth = float(bounds[3])-float(bounds[1])
	var center = Vector3((float(bounds[0])+float(bounds[2]))*0.5,0,-(float(bounds[1])+float(bounds[3]))*0.5)
	if tunnel != null:
		tunnel.build_floor(world,bounds)
	else:
		var floor_shape = BoxShape3D.new()
		floor_shape.size = Vector3(width,0.4,depth)
		_collider("GroundCollision",floor_shape,center+Vector3(0,-0.2,0))
	for part in data.parts:
		_polygon_collider("BuildingCollision_"+part.id,part.polygon,float(part.get("height",float(part.floors)*float(data.floor_height))))
	for item in data.get("sports_obstacles",[]):
		var shape = BoxShape3D.new()
		shape.size = Vector3(item.size[0],item.size[1],item.size[2])
		var id = "SportsFixture_"+str(item.id)
		_collider(id,shape,Vector3(item.center[0],shape.size.y*.5,item.center[1]))
		world.get_node(id).rotation.y = float(item.yaw)
	for water in data.get("water",[]):
		var outlines: Array[PackedVector2Array] = [_outline(water.polygon)]
		for crossing in data.get("water_crossings",[]):
			var next: Array[PackedVector2Array] = []
			for outline in outlines:
				next.append_array(Geometry2D.clip_polygons(outline,_outline(crossing)))
			outlines = next
		for i in range(outlines.size()):
			var raw: Array = []
			for point in outlines[i]: raw.append([point.x,point.y])
			var suffix = "_%d"%i if outlines.size()>1 else ""
			_polygon_collider("WaterBoundary_"+water.id+suffix,raw,float(water.get("height",0.7)))
	for i in range(data.trees.size()):
		var point: Array = data.trees[i]
		var shape = CylinderShape3D.new()
		shape.radius = 0.32
		shape.height = 2.5
		_collider("TreeTrunkCollision_%02d"%i,shape,design_position(point)+Vector3.UP*1.25)
	for i in data.get("water_walks",[]).size():
		var walk: Dictionary = data.water_walks[i]
		_polygon_collider("StoneDeck_"+str(walk.id),data.water_crossings[i],float(walk.deck_height))
	if data.has("ground_polygon"):
		var outline: Array = data.ground_polygon
		for i in range(outline.size()):
			var a = design_position(outline[i])
			var b = design_position(outline[(i+1)%outline.size()])
			var shape = BoxShape3D.new()
			shape.size = Vector3(a.distance_to(b)+0.2,3,0.4)
			_collider("CourtyardBoundary_%02d"%i,shape,(a+b)*0.5+Vector3.UP*1.5)
			var body: StaticBody3D = world.get_child(world.get_child_count()-1)
			body.rotation.y = -atan2(b.z-a.z,b.x-a.x)
		return
	for item in [[Vector3(bounds[0],1.5,center.z),Vector3(0.5,3,depth)],
		[Vector3(bounds[2],1.5,center.z),Vector3(0.5,3,depth)],
		[Vector3(center.x,1.5,-float(bounds[1])),Vector3(width,3,0.5)],
		[Vector3(center.x,1.5,-float(bounds[3])),Vector3(width,3,0.5)]]:
		var shape = BoxShape3D.new()
		shape.size = item[1]
		_collider("CourtyardBoundary",shape,item[0])

func _outline(raw: Array) -> PackedVector2Array:
	var outline = PackedVector2Array()
	for point in raw: outline.append(Vector2(point[0],point[1]))
	return outline

func _build_character() -> void:
	character = CharacterBody3D.new()
	character.name = "ScaleCalibratedStudent"
	world.add_child(character)
	character.position = design_position(data.spawn)+Vector3.UP*0.2
	character.set_meta("height",float(style.character_height))
	var collision = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.25
	capsule.height = float(style.character_height)
	collision.shape = capsule
	collision.position.y = float(style.character_height)*0.5
	character.add_child(collision)
	student_body = preload("res://scripts/world/campus_student_body.gd").new()
	student_body.name = "NativeCampusStudent"
	character.add_child(student_body)
	student_body.scale = Vector3.ONE*float(style.character_height)/1.7
	student_body.face(projection_forward)
	# Keep the old eight-direction artwork contract available as an override,
	# without rendering a second 2D viewport when using the native human.
	var avatar_viewport = SubViewport.new()
	avatar_viewport.name = "ArticulatedAvatarCanvas"
	avatar_viewport.size = Vector2i(40,32)
	avatar_viewport.transparent_bg = true
	avatar_viewport.disable_3d = true
	avatar_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	avatar_viewport.world_2d = World2D.new()
	add_child(avatar_viewport)
	puppet = preload("res://scripts/world/overworld_avatar.gd").new()
	avatar_viewport.add_child(puppet)
	puppet.position = Vector2(20,26)
	var sprite = Sprite3D.new()
	sprite.name = "DepthOccludedPixelStudent"
	sprite.texture = avatar_viewport.get_texture()
	sprite.pixel_size = float(style.character_height)/18.0
	sprite.position.y = sprite.pixel_size*10.0
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.shaded = false
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.alpha_scissor_threshold = 0.2
	character.add_child(sprite)
	if puppet.sheet != null: avatar_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	student_art.setup(character,student_body,sprite,puppet.sheet != null)
	Game.changed.connect(student_art.refresh)
	previous_position = character.position

func _build_ui() -> void:
	var panel = PanelContainer.new()
	panel.name = "PreviewControls"
	panel.position = Vector2(18,18)
	panel.theme = preload("res://scripts/world/campus_pixel_theme.gd").create()
	add_child(panel)
	var col = AppUI.column(5)
	panel.add_child(col)
	col.add_child(AppUI.label(str(data.label),22,Color("f6e6b8")))
	col.add_child(AppUI.label("实时立体模型 / 原创暖色像素处理 / 非测绘复原",12,Color("e0d1a9")))
	var row = HBoxContainer.new()
	col.add_child(row)
	row.add_child(AppUI.button("全景 / 步行视角",func(): set_overview(not overview)))
	study_view_button=AppUI.button("进入第三人称 · C",_toggle_study_view)
	study_view_button.name="StudyPerspective"
	row.add_child(study_view_button)
	row.add_child(AppUI.button("回到起点",func():
		character.position = design_position(data.spawn)+Vector3.UP*0.2
		character.velocity = Vector3.ZERO
		previous_position = character.position
		if third_person and not overview: _face_study_focus()))
	row.add_child(AppUI.button("返回游戏",func(): closed.emit()))
	if data.has("review_stops"):
		var stops = HBoxContainer.new()
		stops.name = "StudyStops"
		col.add_child(stops)
		for stop in data.review_stops:
			stops.add_child(AppUI.button(str(stop.label),func():
				character.position = design_position(stop.ground)+Vector3.UP*.12
				character.velocity = Vector3.ZERO
				previous_position = character.position
				if third_person: _face_study_focus()
				set_overview(false)
			))
	if data.has("assets"):
		var places = HBoxContainer.new()
		col.add_child(places)
		places.add_child(AppUI.button("校区全景",func():
			style.overview_focus = campus_focus.duplicate()
			style.overview_size = campus_overview_size
			set_overview(true)))
		var selector = OptionButton.new()
		selector.name = "BuildingLocator"
		selector.add_item("定位建筑…")
		selector.custom_minimum_size.x = 240
		selector.clip_text = true
		for building in data.buildings: selector.add_item(str(building.label))
		selector.item_selected.connect(func(index: int):
			if index>0: _focus_building(str(data.buildings[index-1].id)))
		places.add_child(selector)
	hint = AppUI.label(str(data.get("walking_hint","WASD 移动 · Shift 跑步 · E 查看建筑入口")),13,Color("f6e6b8"))
	col.add_child(hint)

func _focus_building(building_id: String) -> void:
	var vertices: Array[Vector3] = []
	for part in data.parts:
		if str(part.get("building_id",part.id)) != building_id: continue
		for point in part.polygon:
			var base = design_position(point)
			vertices.append(base)
			vertices.append(base+Vector3.UP*float(part.height))
	if vertices.is_empty(): return
	var center = Vector3.ZERO
	for point in vertices: center += point/vertices.size()
	var up = look_direction.cross(projection_axis).normalized()
	var width = 0.0
	var height = 0.0
	for point in vertices:
		width = maxf(width,absf((point-center).dot(projection_axis))*2)
		height = maxf(height,absf((point-center).dot(up))*2)
	style.overview_focus = [center.x,center.y,center.z]
	style.overview_size = maxf(35,maxf(height,width/1.6)*1.3)
	set_overview(true)

func set_walk_lens(id: String) -> void:
	walk_lens_id = str(walk_lenses.default)
	for lens in walk_lenses.lenses:
		if lens.id == id:
			walk_lens_id = id
			break
	if not overview: set_overview(false)

func get_walk_view_size() -> float:
	for lens in walk_lenses.lenses:
		if lens.id == walk_lens_id and lens.has("height_m"): return float(lens.height_m)
	# Standalone art studies retain their authored framing until requested.
	return float(style.walking_size)

func set_overview(enabled: bool) -> void:
	overview = enabled
	world.get_node("WarmAfternoonSun").directional_shadow_max_distance = float(style.get("camera_distance",350.0))*1.55 if enabled or not third_person else 105.0
	if study_view_button:
		study_view_button.text = "切回俯视 · C" if third_person and not enabled else "进入第三人称 · C"
	if third_person and not enabled:
		follow.enter(camera)
	else:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.environment = null
		camera.near = .1
	camera.size = float(style.overview_size) if enabled else get_walk_view_size()
	_update_camera()

func set_third_person(enabled: bool) -> void:
	if third_person==enabled: return
	third_person = enabled
	if enabled:
		follow.recenter(student_body)
		follow.current_distance = .85
	set_overview(overview)

func _update_camera(delta: float = 0.0) -> void:
	if third_person and not overview:
		follow.place(camera,character,delta,delta>0)
		grove.focus(character.position,0.0)
		spring.focus(character.position,0.0)
		return
	var overview_focus: Array = style.get("overview_focus",[0,0,9])
	var focus = Vector3(overview_focus[0],overview_focus[1],overview_focus[2]) if overview else Vector3(character.position.x,1.5,character.position.z)
	grove.focus(focus,camera.size)
	spring.focus(focus,camera.size)
	camera.position = focus+look_direction*float(style.get("camera_distance",350.0))
	camera.look_at(focus,Vector3.UP)

func _physics_process(delta: float) -> void:
	if character == null: return
	var direction = Vector2.ZERO
	if input_enabled:
		direction = Vector2(float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))).limit_length()
	var running = Input.is_physical_key_pressed(KEY_SHIFT)
	var speed:float = run_metres_per_second if running else walk_metres_per_second
	var walking_right: Vector3 = projection_axis
	var walking_back: Vector3 = projection_forward
	if third_person and not overview:
		if input_enabled:
			follow.yaw += (float(Input.is_physical_key_pressed(KEY_J))-float(Input.is_physical_key_pressed(KEY_L)))*delta*1.9
		walking_right = follow.right()
		walking_back = -follow.forward()
	var world_direction = walking_right*direction.x+walking_back*direction.y
	var velocity_xz := Vector2(character.velocity.x,character.velocity.z)
	var desired:Vector2 = Vector2(world_direction.x,world_direction.z)*speed
	var braking:=desired.length_squared()<velocity_xz.length_squared()
	velocity_xz=velocity_xz.move_toward(desired,stride_acceleration*(1.65 if braking else 1.0)*delta) if input_enabled else Vector2.ZERO
	character.velocity.x = velocity_xz.x
	character.velocity.z = velocity_xz.y
	character.velocity.y = -1.0 if character.is_on_floor() else character.velocity.y-20.0*delta
	character.move_and_slide()
	if data.id=="d201":
		student_body.position.y = _courtyard_surface(character.position)
	var displacement = character.position-previous_position
	var is_running_gait:=running and Vector2(displacement.x,displacement.z).length()/maxf(.001,delta)>walk_metres_per_second*1.16
	student_body.step(displacement,delta,is_running_gait)
	var screen_step = Vector2(displacement.dot(walking_right),displacement.dot(walking_back))
	if puppet.sheet != null: puppet.animate(screen_step*10.6,delta,running,speed*10.6)
	else: puppet.phase = student_body.phase # Legacy diagnostics use the same distance clock.
	student_art.step(screen_step,student_body.phase,delta)
	previous_position = character.position
	_update_camera(delta)
	message_remaining = maxf(0,message_remaining-delta)
	if message_remaining > 0: return
	if data.has("walking_hint"):
		hint.text = str(data.walking_hint)
		return
	var distance = Vector2(character.position.x,character.position.z).distance_to(Vector2(data.entrance[0],-data.entrance[1]))
	if distance < 4:
		hint.text = str(data.get("entrance_label","第一教学楼"))+"入口 · E 查看 / 人物保持统一尺度"
	else: hint.text = "WASD 移动 · Shift 跑步 · E 查看建筑入口"

func _face_study_focus() -> void:
	var target: Array=data.get("study_look_ground",[])
	var aim: Vector3=design_position(target) if target.size()==2 else Vector3(campus_focus[0],0,campus_focus[2])
	student_body.face(aim-character.position)
	follow.recenter(student_body)

func _toggle_study_view() -> void:
	if not get_node("PreviewControls").is_visible_in_tree(): return
	var use_follow: bool=overview or not third_person
	if use_follow: _face_study_focus()
	set_third_person(use_follow)
	set_overview(false)
	if use_follow: follow.recenter(student_body)

func _input(event: InputEvent) -> void:
	# Standalone previews live in a game panel. The six playable campuses
	# hide these controls and own their input in campus_blender.gd.
	if not input_enabled or not third_person or overview or not is_instance_valid(study_view_button) or not study_view_button.is_visible_in_tree(): return
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_RIGHT and not event.pressed:
			study_dragging=false
			return
		if not event.pressed: return
		var hovered:=get_viewport().gui_get_hovered_control()
		if hovered and get_node("PreviewControls").is_ancestor_of(hovered): return
		if event.button_index==MOUSE_BUTTON_RIGHT: study_dragging=true
		elif event.button_index==MOUSE_BUTTON_WHEEL_UP: follow.zoom(-1)
		elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN: follow.zoom(1)
		else: return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and study_dragging:
		if (event.button_mask & MOUSE_BUTTON_MASK_RIGHT)==0: study_dragging=false
		else:
			follow.orbit(event.relative.x,event.relative.y)
			get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if not input_enabled or not event.is_pressed() or event.is_echo(): return
	if event is InputEventKey and study_view_button.is_visible_in_tree():
		if event.physical_keycode==KEY_C:
			_toggle_study_view()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode==KEY_R and third_person and not overview:
			follow.recenter(student_body)
			get_viewport().set_input_as_handled()
			return
	if data.has("walking_hint"): return
	if event is InputEventKey and event.physical_keycode == KEY_E:
		var distance = Vector2(character.position.x,character.position.z).distance_to(Vector2(data.entrance[0],-data.entrance[1]))
		if distance < 4:
			hint.text = "建筑与像素显示正在校对；课程等玩法仍从正式地图入口进入。"
			message_remaining = 3.0
