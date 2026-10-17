extends Control
## Animation, timer and measurements consume the same model_time value.
signal model_tick(model_time: float)
var length := 0.4
var gravity := 9.8
var model_time := 0.0
var running := false
var reduced_motion := false
const DEMO_SPEED := 4.0

func _ready() -> void:
	custom_minimum_size = Vector2(600, 208)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func duration() -> float:
	return 10.0 * TAU * sqrt(length / gravity)

func _process(delta: float) -> void:
	if running:
		model_time = minf(duration(), model_time + delta * DEMO_SPEED)
		if model_time >= duration():
			running = false
		model_tick.emit(model_time)
	queue_redraw()

func _draw() -> void:
	var origin := Vector2(145, 28)
	var angle := deg_to_rad(5.0) * cos(TAU * model_time / (TAU * sqrt(length / gravity)))
	var distance := length * 165.0
	var ball := origin + Vector2(sin(angle), cos(angle)) * distance
	draw_rect(Rect2(32, 190, 240, 10), Color("8d9c90"))
	draw_line(Vector2(60, 190), Vector2(60, 22), Color("809489"), 7)
	draw_line(Vector2(57, 25), Vector2(193, 25), Color("809489"), 7)
	draw_line(origin, ball, Color("b9cbc0"), 2)
	draw_circle(ball, 10, Color("d4b269"))
	draw_circle(origin, 4, Color("e1e8df"))
	var font := get_theme_default_font()
	draw_string(font, Vector2(300, 46), "理想小角度模型 · 初始摆角 5°", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("d4e1d7"))
	draw_string(font, Vector2(300, 78), "T = 2π√(L/g)    g = 9.8 m/s²", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("d4e1d7"))
	draw_string(font, Vector2(300, 110), "摆长 %.2f m · 4 倍演示加速" % length, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("dcc791"))
	draw_string(font, Vector2(300, 142), "模型时间 %.3f / %.3f s" % [model_time, duration()], HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color("ecf2e8"))
	draw_string(font, Vector2(300, 174), "累计 %.2f / 10 周期" % (model_time / (duration() / 10.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("d4e1d7"))
	draw_string(font, Vector2(40, 205), "临时程序绘图", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("99aa9c"))
