extends Node2D
## Articulated native pixel puppet, anchored at feet. Kept independent of physics.
## Palette and scale are editable data. No environmental bitmap dependency.
var config: Dictionary
var parts: Dictionary={}
var facing_vector=Vector2.DOWN
var phase=0.0
var idle_time=0.0
var last_delta=0.016
var pose="idle"
var sheet: Sprite2D

func _ready() -> void:
	config=JSON.parse_string(FileAccess.get_file_as_string("res://data/overworld_avatar.json"))
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	_build()
	_load_custom_sheet()
	animate(Vector2.ZERO,0.0,false,0.0)

func _color(key: String) -> Color: return Color(config.palette[key])
func _piece(id: String, polygon: Array, color: String, parent: Node2D=null) -> Polygon2D:
	var shape=Polygon2D.new()
	shape.name=id
	shape.color=_color(color)
	var points=PackedVector2Array()
	for p in polygon: points.append(Vector2(p[0],p[1]))
	shape.polygon=points
	(parent if parent else self).add_child(shape)
	parts[id]=shape
	return shape
func _rectangle(id: String, rect: Rect2, color: String, parent: Node2D=null) -> Polygon2D:
	var a=rect.position; var b=rect.end
	return _piece(id,[[a.x,a.y],[b.x,a.y],[b.x,b.y],[a.x,b.y]],color,parent)

func _build() -> void:
	var shadow=_piece("Shadow",[[-3.5,-0.5],[-2.5,-1.5],[2.5,-1.5],[3.5,-0.5],[2.5,0.5],[-2.5,0.5]],"outline")
	shadow.modulate.a=0.24
	for side in ["Left","Right"]:
		var leg=Node2D.new(); leg.name=side+"Leg"; add_child(leg); parts[leg.name]=leg
		_rectangle(side+"Trouser",Rect2(-1,-4.5,2,3.8),"trousers",leg)
		_rectangle(side+"Shoe",Rect2(-1.2,-1.2,2.4,1.2),"shoes",leg)
		_rectangle(side+"Sole",Rect2(-1.2,-0.5,2.4,0.5),"jacket_shadow",leg)
	var torso=Node2D.new(); torso.name="Torso"; add_child(torso); parts.Torso=torso
	_rectangle("Neck",Rect2(-1,-12.5,2,2.5),"skin",torso)
	_piece("JacketOutline",[[-2,-11],[-3,-10],[-3,-6],[-2,-5],[2,-5],[3,-6],[3,-10],[2,-11]],"outline",torso)
	_piece("Jacket",[[-2,-10.5],[2,-10.5],[2.5,-9.5],[2.5,-6],[-2.5,-6],[-2.5,-9.5]],"jacket",torso)
	_rectangle("Hem",Rect2(-2.5,-6.5,5,1),"jacket_shadow",torso)
	_rectangle("Zip",Rect2(-0.25,-10,0.5,3.5),"jacket_shadow",torso)
	for side in ["Left","Right"]:
		var arm=Node2D.new(); arm.name=side+"Arm"; torso.add_child(arm); parts[arm.name]=arm
		_rectangle(side+"Sleeve",Rect2(-0.9,0,1.8,3),"jacket",arm)
		_rectangle(side+"Cuff",Rect2(-0.9,2.5,1.8,0.6),"jacket_shadow",arm)
		_rectangle(side+"Hand",Rect2(-0.7,3,1.4,1.3),"skin",arm)
	var head=Node2D.new(); head.name="Head"; torso.add_child(head); parts.Head=head
	_piece("HairOutline",[[-2,-18], [1.5,-18],[1.5,-17.5],[2.5,-17.5],[3,-16.5],[3,-13], [2,-12],[-2,-12],[-3,-13],[-3,-16.5],[-2,-16.5]],"outline",head)
	_rectangle("Face",Rect2(-2.5,-16,5,3.5),"skin",head)
	_piece("Hair",[[-2,-18],[1.5,-18],[1.5,-17.5],[2.5,-17.5],[2.5,-15.5],[1,-15.5],[1,-16],[-0.5,-16],[-0.5,-15.5],[-2.5,-15.5],[-2.5,-17],[-2,-17]],"hair",head)
	_rectangle("LeftEye",Rect2(-1.5,-14.5,0.65,0.8),"outline",head)
	_rectangle("RightEye",Rect2(0.9,-14.5,0.65,0.8),"outline",head)
	_rectangle("Nose",Rect2(2.1,-14.3,1.1,1.1),"skin",head)
	_rectangle("FringeLight",Rect2(-1.5,-17.5,2,0.5),"jacket_shadow",head)
	_rectangle("BackHair",Rect2(-2.5,-16,5,3.5),"hair",head)
	var pack=_rectangle("Backpack",Rect2(-2,-10,4,4.5),"backpack",torso)
	_rectangle("PackPocket",Rect2(-1.5,-7.5,3,1.5),"jacket_shadow",pack)
	_rectangle("StrapLeft",Rect2(-2,-10.5,0.5,4),"backpack",torso)
	_rectangle("StrapRight",Rect2(1.5,-10.5,0.5,4),"backpack",torso)
	var scale_factor=float(config.height_source)/18.0
	scale=Vector2.ONE*scale_factor

func _load_custom_sheet() -> void:
	var spec: Dictionary=config.custom_sheet
	var path=str(spec.get("path",""))
	if path.is_empty(): return
	var texture: Texture2D
	if path.begins_with("res://") and ResourceLoader.exists(path): texture=load(path)
	elif FileAccess.file_exists(path):
		var img=Image.load_from_file(path)
		if img!=null: texture=ImageTexture.create_from_image(img)
	if texture==null or texture.get_width()!=int(spec.columns)*int(spec.frame_width) or texture.get_height()!=int(spec.rows)*int(spec.frame_height):
		push_warning("Invalid overworld sheet; native puppet retained")
		return
	for child in get_children(): child.visible=false
	sheet=Sprite2D.new()
	sheet.name="HandDrawnOverride"
	sheet.texture=texture; sheet.hframes=int(spec.columns); sheet.vframes=int(spec.rows)
	sheet.offset=Vector2(0,float(spec.frame_height)*0.5-float(spec.foot_y))
	sheet.scale=Vector2.ONE*(18.0/maxf(float(spec.foot_y),1.0))
	add_child(sheet)

func animate(displacement: Vector2, dt: float, running: bool, speed: float) -> void:
	if config.is_empty(): return
	last_delta=dt
	idle_time+=dt
	var moving=displacement.length()>0.03
	if moving:
		facing_vector=displacement.normalized()
		phase=fposmod(phase+displacement.length()/float(config.run_cycle_distance if running else config.walk_cycle_distance)*TAU,TAU)
	pose="run" if moving and running else ("walk" if moving else "idle")
	var cycle=sin(phase) if moving else 0.0
	var bob=-absf(cycle)*(0.75 if running else 0.45) if moving else sin(idle_time*2.4)*0.16
	var horizontal=absf(facing_vector.x)>0.45
	var back=facing_vector.y < -0.28
	var sign_x=signf(facing_vector.x) if horizontal else 0.0
	parts.Torso.position=Vector2(sign_x*(0.25 if moving else 0),bob).snapped(Vector2.ONE*0.25)
	var hip_width=0.6 if horizontal else 1.2
	parts.LeftLeg.position=Vector2(-hip_width+cycle*(1.6 if horizontal else 0.2),-maxf(cycle,0)*1.0).snapped(Vector2.ONE*0.25)
	parts.RightLeg.position=Vector2(hip_width-cycle*(1.6 if horizontal else 0.2),-maxf(-cycle,0)*1.0).snapped(Vector2.ONE*0.25)
	parts.LeftArm.position=Vector2(-3,-10+cycle*0.7)
	parts.RightArm.position=Vector2(3,-10-cycle*0.7)
	parts.LeftArm.rotation=cycle*(0.4 if running else 0.25)
	parts.RightArm.rotation=-cycle*(0.4 if running else 0.25)
	parts.Head.position.x=sign_x*0.35
	parts.Face.scale.x=0.80 if horizontal else 1.0
	parts.Face.position.x=sign_x*0.5
	parts.HairOutline.scale.x=0.88 if horizontal else 1.0
	parts.Nose.visible=horizontal and not back
	parts.Nose.scale.x=sign_x if horizontal else 1
	parts.BackHair.visible=back
	parts.Backpack.visible=back or horizontal
	parts.Backpack.position.x=-sign_x*2.2
	parts.Backpack.z_index=1 if back else -1
	parts.LeftArm.z_index=-1 if sign_x>0 else 1
	parts.RightArm.z_index=-1 if sign_x<0 else 1
	parts.Zip.visible=not back
	var blink=fmod(idle_time,4.8)>4.65
	parts.LeftEye.visible=not back and not blink and sign_x<=0
	parts.RightEye.visible=not back and not blink and sign_x>=0
	parts.StrapLeft.visible=not back
	parts.StrapRight.visible=not back
	if sheet!=null:
		var octant=posmod(roundi((facing_vector.angle()-PI/2)/(-PI/4)),8)
		var column=1+int(floor(phase/TAU*float(sheet.hframes-1))) if moving else 0
		sheet.frame=mini(sheet.vframes-1,octant)*sheet.hframes+mini(column,sheet.hframes-1)
