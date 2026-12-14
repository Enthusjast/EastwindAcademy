extends Node2D
var route=PackedVector2Array()
func _draw() -> void:
	if route.size()>1: draw_polyline(route,Color("f1cf79"),3,false)
