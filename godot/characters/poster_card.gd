extends Control
## Explicit placeholder composition, never presented as the required final anime illustration.
var character_name = "伙伴"
var quality = "blue"
var poster_texture: Texture2D
var temporary = true
const COLORS = {"blue": Color("88bedc"), "purple": Color("c2a7dd"), "gold": Color("efd18e")}
const NAMES = {"blue": "蓝色", "purple": "紫色", "gold": "金色"}

func _ready() -> void:
	custom_minimum_size = Vector2(170, 240)

func _draw() -> void:
	var color: Color = COLORS.get(quality, Color.WHITE)
	draw_rect(Rect2(Vector2.ZERO, size), Color("192f3d"))
	draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), color, false, 2)
	if poster_texture != null:
		var ratio = minf((size.x - 16) / poster_texture.get_width(), (size.y - 65) / poster_texture.get_height())
		var image_size = poster_texture.get_size() * ratio
		draw_texture_rect(poster_texture, Rect2(Vector2((size.x - image_size.x) * .5, 8), image_size), false)
		if temporary: draw_string(get_theme_default_font(), Vector2(10, 175), "临时海报 · 非正式素材", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("c9d1d1"))
	else:
		# A quiet geometric layout keeps the absence of final illustration obvious.
		draw_arc(Vector2(size.x * .5, 92), 46, 0, TAU, 48, Color(color, .45), 1.5)
		draw_rect(Rect2(size.x * .5 - 30, 68, 60, 70), Color(color, .15))
		for i in range(4): draw_line(Vector2(size.x * .5 - 19, 85 + i * 12), Vector2(size.x * .5 + 19, 85 + i * 12), Color(color, .7), 2)
		draw_string(get_theme_default_font(), Vector2(10, 175), "临时展示卡 · 非正式插画", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("c9d1d1"))
	draw_string(get_theme_default_font(), Vector2(12, size.y - 37), character_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, color)
	draw_string(get_theme_default_font(), Vector2(12, size.y - 12), NAMES.get(quality, "") + "伙伴", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
