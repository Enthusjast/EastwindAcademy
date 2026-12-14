extends Control
## Native transition overlay. The caller changes campuses ONLY on `covered`.
## Add to a CanvasLayer above the game HUD, connect both signals, then call start().
## On forced removal, finished still fires (without a fake covered event).
signal covered
signal finished

var mode = "bus"
var from_label = "东校区"
var to_label = "高新校区"
var reduce_motion = false
var _started = false
var _covered_sent = false
var _finished_sent = false
var _clock = 0.0
var _skip_requested = false
var _fade_start = 3.5
var _cover_time = 3.85
var _reveal_time = 4.10
var _end_time = 4.60
var _bus: Texture2D
var _black: ColorRect
var _title: Label
var _subtitle: Label
var _skip_button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = AppUI.theme()
	# Loaded in _ready instead of preload so the caller can import the new asset first.
	_bus = load("res://assets/reconstruction/shuttle_pixel_v1.png")
	_title = AppUI.label("",32,AppUI.INK)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_title)
	_subtitle = AppUI.label("",16,AppUI.MUTED)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_subtitle)
	_skip_button = AppUI.button("跳过动画  Esc",skip)
	add_child(_skip_button)
	_black = ColorRect.new()
	_black.color = Color(0,0,0,0)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()
	set_process(false)

func start() -> void:
	if _started or _finished_sent or not is_inside_tree(): return
	_started = true
	_clock = 0.0
	if mode not in ["bus","tunnel","walk"]: mode="bus"
	# Reduced motion retains a readable route card and an ordered blackout transition.
	if reduce_motion:
		_fade_start=0.55; _cover_time=0.85; _reveal_time=1.10; _end_time=1.50
	elif mode=="bus":
		_fade_start=3.50; _cover_time=3.85; _reveal_time=4.10; _end_time=4.60
	else:
		_fade_start=1.05; _cover_time=1.40; _reveal_time=1.65; _end_time=2.10
	_title.text = from_label+"  →  "+to_label
	_subtitle.text = "校车即将到站" if mode=="bus" else ("穿过东中区连接隧道" if mode=="tunnel" else "步行穿过肥西路")
	visible=true
	set_process(true)
	queue_redraw()

func skip() -> void:
	if _finished_sent or not is_inside_tree(): return
	if not _started: start()
	if _skip_requested: return
	_skip_requested=true
	# Even a skip must cover the OLD map before emitting the transfer signal.
	_clock=_cover_time
	_reveal_time=_cover_time+0.25
	_end_time=_reveal_time+0.25
	_reach_black()
	queue_redraw()

func _process(delta: float) -> void:
	if not _started or _finished_sent: return
	_clock+=maxf(delta,0.0)
	if not _covered_sent and _clock>=_cover_time:
		# Clamp the first fully black frame: a slow frame cannot skip the 0.25s hold.
		_clock=_cover_time
		_reach_black()
		if _finished_sent or not is_inside_tree(): return
	if _clock<_fade_start:
		_black.color.a=0.0
	elif _clock<_cover_time:
		_black.color.a=clampf((_clock-_fade_start)/(_cover_time-_fade_start),0.0,1.0)
	elif _clock<_reveal_time:
		_black.color.a=1.0
	else:
		# Hide the CG itself under black, then reveal the destination campus beneath us.
		_title.visible=false
		_subtitle.visible=false
		_skip_button.visible=false
		_black.color.a=1.0-clampf((_clock-_reveal_time)/maxf(0.01,_end_time-_reveal_time),0.0,1.0)
	if not _covered_sent:
		if mode=="bus" and _clock>2.35: _subtitle.text="已上车 · 正在前往"+to_label
	elif _clock<_reveal_time:
		_subtitle.text="抵达 "+to_label
	queue_redraw()
	if _clock>=_end_time: _finish()

func _reach_black() -> void:
	if _covered_sent or _finished_sent: return
	_black.color.a=1.0
	_covered_sent=true
	covered.emit()

func _finish() -> void:
	if _finished_sent: return
	_finished_sent=true
	set_process(false)
	visible=false
	finished.emit()

func _exit_tree() -> void:
	# A caller may remove its overlay during scene teardown. Unlock without issuing a
	# transfer that was never visually covered. The normal path already emitted once.
	if _started and not _finished_sent:
		_finished_sent=true
		finished.emit()

func _layout() -> void:
	if not is_instance_valid(_title): return
	_title.position=Vector2(24,size.y*0.13)
	_title.size=Vector2(maxf(0,size.x-48),52)
	_subtitle.position=Vector2(24,size.y*0.13+64)
	_subtitle.size=Vector2(maxf(0,size.x-48),36)
	_skip_button.position=Vector2(maxf(16,size.x-196),maxf(16,size.y-72))
	_skip_button.size=Vector2(172,44)

func _input(event: InputEvent) -> void:
	if not _started or _finished_sent: return
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode in [KEY_ESCAPE,KEY_SPACE]: skip()
		# Includes M/E so the game cannot open its atlas or re-enter the station mid-CG.
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton or event is InputEventMouseMotion or event is InputEventScreenTouch:
		# Let this overlay's own GUI button receive clicks; its full rect stops the world.
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			if _skip_button.get_global_rect().has_point(event.position): skip()
		get_viewport().set_input_as_handled()

func _draw() -> void:
	if not _started or (_covered_sent and _clock>=_reveal_time): return
	var w=size.x
	var h=size.y
	draw_rect(Rect2(Vector2.ZERO,size),Color("112a37"))
	if mode=="tunnel":
		_draw_tunnel(w,h)
	else:
		_draw_street(w,h)
		if mode=="bus": _draw_bus(w,h)
		else: _draw_walk(w,h)
	# Letterbox bars keep the cutscene visually distinct from playable character scale.
	draw_rect(Rect2(0,0,w,h*0.075),Color("07141b"))
	draw_rect(Rect2(0,h*0.89,w,h*0.11),Color("07141b"))

func _draw_street(w: float,h: float) -> void:
	var horizon=h*0.58
	draw_rect(Rect2(0,h*0.34,w,h*0.24),Color("294b52"))
	# Stylised scenery, not a reconstruction of a real campus bus route.
	for i in range(12):
		var bw=w/12.0
		var bh=h*(0.10+float((i*7)%5)*0.018)
		var x=float(i)*bw
		draw_rect(Rect2(x,horizon-bh,bw-8,bh),Color("536568"))
		for row in range(3):
			for col in range(4):
				draw_rect(Rect2(x+10+col*bw*0.19,horizon-bh+12+row*bh*0.23,bw*0.08,bh*0.10),Color("b9bb9f"))
	for i in range(18):
		var x=float(i)*w/17.0
		draw_rect(Rect2(x-3,horizon-25,6,28),Color("634e37"))
		draw_rect(Rect2(x-18,horizon-42,36,26),Color("355b3e"))
		draw_rect(Rect2(x-12,horizon-52,24,18),Color("67834b"))
	draw_rect(Rect2(0,horizon,w,h*0.04),Color("b1b19b"))
	draw_rect(Rect2(0,horizon+h*0.04,w,h*0.27),Color("354651"))
	draw_line(Vector2(0,h*0.63),Vector2(w,h*0.63),Color("d1c8a9"),3)
	var offset=0.0 if reduce_motion else fmod(_clock*90.0,100.0)
	for x in range(-100,int(w)+100,100):
		draw_rect(Rect2(float(x)-offset,h*0.78,52,5),Color("d1c8a9"))

func _draw_bus(w: float,h: float) -> void:
	if _bus==null: return
	var width=minf(w*0.60,h*1.15)
	var height=width*_bus.get_height()/float(_bus.get_width())
	var parked=(w-width)*0.5
	var x=parked
	if not reduce_motion:
		if _clock<1.80:
			var t=clampf((_clock-0.15)/1.65,0.0,1.0)
			x=lerpf(-width-30,parked,1.0-pow(1.0-t,2.0))
		elif _clock>2.35:
			var t=clampf((_clock-2.35)/1.15,0.0,1.0)
			x=lerpf(parked,w+width,t*t)
	draw_texture_rect(_bus,Rect2(floorf(x),floorf(h*0.75-height),width,height),false)

func _draw_walk(w: float,h: float) -> void:
	# Footstep motif, not a giant playable avatar; the world avatar is never rescaled.
	var travel=0.5 if reduce_motion else clampf(_clock/1.05,0.0,1.0)
	for i in range(7):
		var x=w*(0.28+0.065*i)
		var alpha=1.0 if float(i)/7.0<travel else 0.12
		draw_rect(Rect2(x,h*0.70+(i%2)*12,15,7),Color(0.85,0.80,0.60,alpha))

func _draw_tunnel(w: float,h: float) -> void:
	draw_rect(Rect2(0,h*0.28,w,h*0.61),Color("1c2931"))
	var centre=Vector2(w*0.5,h*0.58)
	for i in range(8,0,-1):
		var scale_value=float(i)/8.0
		var half=Vector2(w*0.48*scale_value,h*0.32*scale_value)
		var color=Color("556268") if i%2==0 else Color("39484f")
		draw_rect(Rect2(centre-half,half*2),color,false,8)
	draw_rect(Rect2(centre-Vector2(35,50),Vector2(70,90)),Color("a3c3ae"))
	for i in range(6):
		var x=w*(0.12+i*0.15)
		draw_rect(Rect2(x,h*0.31,28,6),Color("e0d49a"))
