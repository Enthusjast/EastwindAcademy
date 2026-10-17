extends Control
## Five-second original meteor reveal; the immutable results already exist on the server.
var results: Array = []
var elapsed = 0.0
var duration = 5.0
var skipped = false
var reduced_motion = false
var running = false
const COLORS = {"blue": Color("88bedc"), "purple": Color("c2a7dd"), "gold": Color("efd18e")}
const NAMES = {"blue": "蓝色", "purple": "紫色", "gold": "金色"}

func _ready() -> void:
	custom_minimum_size = Vector2(780, 310)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

func play(value: Array) -> void:
	results = value.duplicate(true)
	elapsed = 0
	running = true
	queue_redraw()

func _process(delta: float) -> void:
	if not running: return
	elapsed = minf(duration, elapsed + delta * (1000 if skipped else 1))
	if elapsed >= duration: running = false
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("122136"))
	var font = get_theme_default_font()
	for i in range(45):
		var star = Vector2(fmod(i * 157.0 + 23, maxf(size.x, 1)), fmod(i * 83.0 + 11, maxf(size.y - 30, 1)))
		draw_rect(Rect2(star, Vector2(2, 2)), Color("a2b8c9"))
	if results.is_empty(): return
	var fraction = clampf(elapsed / duration, 0, 1)
	var visible_count = mini(results.size(), maxi(1, int(fraction * results.size()) + 1))
	var current: Dictionary = results[mini(visible_count - 1, results.size() - 1)]
	var color: Color = COLORS.get(str(current.quality), Color.WHITE)
	var phase = fmod(elapsed * maxf(1, results.size()) / duration, 1)
	var meteor = Vector2(size.x * .85, 16).lerp(Vector2(size.x * .38, 222), phase)
	if reduced_motion: meteor = Vector2(size.x * .5, 125)
	for i in range(12):
		var trail = meteor + Vector2(i * 8, -i * 4)
		draw_rect(Rect2(trail.round(), Vector2(8 - i * .4, 5)), Color(color, 1 - i / 12.0))
	draw_rect(Rect2(meteor.round() - Vector2(6, 6), Vector2(12, 12)), color)
	draw_string(font, Vector2(24, 38), "肥西路 · 星轨相遇", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("e6e8de"))
	draw_string(font, Vector2(24, 77), "%s · %s" % [NAMES.get(str(current.quality), ""), str(current.name)], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, color)
	if not reduced_motion:
		for i in range(8):
			var ray = Vector2(cos(i * PI / 4), sin(i * PI / 4)) * (12 + phase * 34)
			draw_rect(Rect2((meteor + ray).round(), Vector2(3, 3)), Color(color, 1 - phase))
	for i in range(visible_count):
		var result: Dictionary = results[i]
		var x = 24 + i * (size.x - 48) / maxf(results.size(), 1)
		draw_rect(Rect2(x, 268, 34, 6), COLORS.get(str(result.quality), Color.WHITE))
	draw_string(font, Vector2(24, 305), "已确定招募结果 · 跳过只加速演出", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("bec9cc"))
