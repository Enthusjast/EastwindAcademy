extends Control
signal selected(place: Dictionary)
var texture: Texture2D
var world_size = Vector2.ONE
var places: Array = []
var roads: Array = []
var player_position = Vector2.ZERO
var selected_id = ""
var selected_position = Vector2.ZERO
var rect = Rect2()
var map_scale = 1.0
var show_player = true
var boundary = PackedVector2Array()
var building_shapes: Array=[]
var water_shapes: Array=[]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(queue_redraw)

func _draw() -> void:
	draw_style_box(AppUI.box(Color("0c1b24"),8),Rect2(Vector2.ZERO,size))
	map_scale = minf((size.x-16)/world_size.x,(size.y-16)/world_size.y)
	rect = Rect2((size-world_size*map_scale)*0.5,world_size*map_scale)
	draw_rect(rect,Color("596b50"))
	for raw in water_shapes:
		var shape=PackedVector2Array()
		for p in raw: shape.append(rect.position+Vector2(p[0],p[1])*map_scale)
		if shape.size()>=3: draw_colored_polygon(shape,Color("79a6ab"))
	for raw in building_shapes:
		var shape=PackedVector2Array()
		for p in raw: shape.append(rect.position+Vector2(p[0],p[1])*map_scale)
		if shape.size()>=3: draw_colored_polygon(shape,Color("dbab7b"))
	if not boundary.is_empty():
		var outline = PackedVector2Array()
		for p in boundary: outline.append(rect.position+p*map_scale)
		outline.append(outline[0])
		draw_polyline(outline,Color(0.95,0.82,0.59,0.9),2,false)
	for line in roads:
		var mapped = PackedVector2Array()
		for point in line: mapped.append(rect.position+point*map_scale)
		if mapped.size()>1: draw_polyline(mapped,Color(0.8,0.52,0.12,0.85),2,false)
	for place in places:
		if not place.in_bounds: continue
		# 之前只画 poitype==0（教学/行政），公寓与生活类 POI 整批消失，
		# 地图看起来"缺了一半"。现在全画，只用大小/颜色区分主次。
		var p = rect.position+place.local_position*map_scale
		var selected_now = place.id==selected_id
		var major: bool = int(place.get("poitype",0))==0 or place.has("transport")
		var color := Color("224b62")
		if place.has("transport"):
			color = Color("f3c56b")
		elif major:
			color = Color("c55449")
		if selected_now:
			color = Color("c55449")
		draw_circle(p,5 if selected_now or place.has("transport") else (3.0 if major else 2.0),color)
		if selected_now:
			draw_arc(p,8,0,TAU,24,Color("ffedb0"),2)
	if show_player:
		var avatar = rect.position+player_position*map_scale
		draw_circle(avatar,6,Color("0c1b24"))
		draw_circle(avatar,4,Color("70e4cf"))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var best: Dictionary = {}
		var distance = 16.0
		for place in places:
			if not place.in_bounds: continue
			var p = rect.position+place.local_position*map_scale
			var d = p.distance_to(event.position)
			if d<distance: best=place; distance=d
		if not best.is_empty(): selected.emit(best)
		accept_event()
