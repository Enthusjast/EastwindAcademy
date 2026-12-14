extends Control
## Screen-space map symbols over the live 3D viewport, never teleport controls.
var campus: Node2D
var roof_rims: Array[PackedVector3Array] = []
var last_key := ""

func highlight_building(id: String) -> void:
	var key = str(campus.region.id)+"/"+id
	if key == last_key: return
	last_key = key
	roof_rims.clear()
	if id.is_empty(): return
	for part in campus.preview.data.parts:
		if part.get("building_id",part.id) != id: continue
		var rim := PackedVector3Array()
		for xy in part.polygon:
			rim.append(Vector3(xy[0],float(part.height),-xy[1]))
		if rim.size() >= 3:
			rim.append(rim[0])
			roof_rims.append(rim)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _process(_delta: float) -> void:
	visible = is_instance_valid(campus.preview) and campus.map_open

func project(at: Vector3) -> Vector2:
	var preview: Control = campus.preview
	var rect: Rect2 = preview.get_node("NearestPixelDisplay").get_global_rect()
	var view_size = Vector2(preview.viewport.size)
	var scale = minf(rect.size.x/view_size.x,rect.size.y/view_size.y)
	return rect.get_center()-view_size*scale*.5+preview.camera.unproject_position(at)*scale-global_position

func scale_measure() -> Vector2:
	# The camera's horizontal axis is parallel to the walking plane; measuring
	# it on screen also accounts for letterboxing, zoom and window resizing.
	var origin: Vector3 = campus.player.position
	var pixels_per_m = project(origin).distance_to(project(origin+campus.preview.projection_axis*10.0))*.1
	if pixels_per_m <= 0: return Vector2.ZERO
	var metres = 1.0
	for step in [1,2,5,10,20,50,100,200,500,1000,2000]:
		if float(step)*pixels_per_m > minf(size.x*.24,108.0): break
		metres = float(step)
	return Vector2(metres,metres*pixels_per_m)

func _draw_scale() -> void:
	var measure = scale_measure()
	if measure.y < 2 or size.x < 180: return
	var base = Vector2(size.x-16-measure.y,size.y-12)
	var font = get_theme_default_font()
	var text = "%d 米 · 游戏比例"%roundi(measure.x)
	var width = maxf(measure.y,font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
	var left = Vector2(size.x-16-width,base.y)
	draw_rect(Rect2(left-Vector2(8,24),Vector2(width+16,32)),Color("152f40e6"))
	draw_string(font,left+Vector2(0,-8),text,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("f7f1d4"))
	var end = base+Vector2(measure.y,0)
	draw_line(base,end,Color("f7f1d4"),2)
	draw_line(base+Vector2.UP*4,base+Vector2.DOWN,Color("f7f1d4"),2)
	draw_line(end+Vector2.UP*4,end+Vector2.DOWN,Color("f7f1d4"),2)

func _pin(at: Vector2, inside: Color, large: bool) -> void:
	var center:=at.round()
	var extent:=8 if large else 6
	for pass_index in 2:
		var w:=extent-2*pass_index
		var color:=Color("102a40") if pass_index==0 else inside
		draw_rect(Rect2(center-Vector2(w,w-2),Vector2(2*w,2*w-4)),color)
		draw_rect(Rect2(center-Vector2(w-2,w),Vector2(2*w-4,2*w)),color)
	draw_rect(Rect2(center-Vector2(extent-3,extent-3),Vector2(3,2)),Color("fff8d7"))

func _draw() -> void:
	if not is_instance_valid(campus.preview): return
	for rim in roof_rims:
		var outline = PackedVector2Array()
		for corner in rim: outline.append(project(corner))
		draw_polyline(outline,Color("fff0aa"),1.4,true)
	for marker in campus.markers:
		var at = project(campus.marker_position(marker))
		_pin(at,Color("ffbe55"),false)
		if marker.id == campus.selected_marker.get("id",""):
			draw_rect(Rect2(at.round()-Vector2(10,10),Vector2(20,20)),Color("fff1ac"),false,2)
	var player_at = project(campus.player.position)
	_pin(player_at,Color("45e4ef"),true)
	_draw_scale()
