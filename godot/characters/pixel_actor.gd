extends RefCounted
## Original, temporary procedural sprites. Coordinates are snapped to a pixel grid.
## Formal art can replace rendering without changing server combat events.

static func character(canvas: Control, origin: Vector2, tint: Color, action: String, progress: float, clock: float, facing := 1.0) -> void:
	var p = clampf(progress, 0.0, 1.0)
	var bounce = floor(sin(clock * 4.0) * 1.2)
	var offset = Vector2(0, bounce)
	if action == "walk":
		offset.x = sin(p * TAU) * 5.0
		offset.y = -abs(sin(p * TAU * 2.0)) * 3.0
	elif action == "attack":
		offset.x = sin(p * PI) * 34.0 * facing
	elif action == "skill":
		offset.y = -sin(p * PI) * 12.0
	elif action == "hit":
		offset.x = -sin(p * PI) * 9.0 * facing
	elif action == "victory":
		offset.y = -abs(sin(clock * 7.0)) * 9.0
	var base = (origin + offset).round()
	if action == "down":
		_rect(canvas, base, Rect2(-14, 5, 29, 8), tint.darkened(.3))
		_rect(canvas, base, Rect2(9, -1, 10, 10), Color("edc5aa"))
		return
	var legs = sin(clock * 12.0) * 4.0 if action == "walk" else 0.0
	_rect(canvas, base, Rect2(-7, 6, 6, 11 + legs), Color("263b56"))
	_rect(canvas, base, Rect2(2, 6, 6, 11 - legs), Color("263b56"))
	_rect(canvas, base, Rect2(-10, -13, 20, 22), tint)
	_rect(canvas, base, Rect2(-8, -27, 16, 15), Color("edc5aa"))
	_rect(canvas, base, Rect2(-10, -29, 20, 6), tint.darkened(.6))
	_rect(canvas, base, Rect2(3 * facing, -21, 3, 3), Color("152236"))
	_rect(canvas, base, Rect2(-2, -10, 4, 16), tint.lightened(.5))
	var arm_y = -8.0
	if action == "skill" or action == "victory": arm_y = -26.0
	_rect(canvas, base, Rect2(-14, arm_y, 5, 15), Color("edc5aa"))
	_rect(canvas, base, Rect2(9, arm_y, 5, 15), Color("edc5aa"))
	if action == "attack":
		_rect(canvas, base, Rect2(12 * facing, -7, 23 * facing, 4), Color("d7e3ec"))
		_rect(canvas, base, Rect2(17 * facing, -10, 3, 10), Color("f2c570"))
	elif action == "guard":
		_rect(canvas, base, Rect2(11 * facing, -16, 8, 29), Color("78b4c4"))
		_rect(canvas, base, Rect2(13 * facing, -11, 3, 17), Color("dce8e2"))
	elif action == "skill":
		for i in range(5):
			var orbit = Vector2(cos(clock * 6.0 + i * TAU / 5), sin(clock * 6.0 + i * TAU / 5)) * 24.0
			_rect(canvas, base + orbit, Rect2(-2, -2, 4, 4), Color("c7f0e5"))

static func dragon(canvas: Control, origin: Vector2, action: String, progress: float, clock: float, reduced: bool, reach := 240.0) -> void:
	var p = clampf(progress, 0.0, 1.0)
	var base = origin.round()
	if action == "down":
		_rect(canvas, base, Rect2(-62, 5, 118, 31), Color("53536b"))
		_rect(canvas, base, Rect2(-76, -1, 43, 28), Color("696077"))
		return
	if action == "claw": base.x -= sin(p * PI) * 37.0
	if action == "hit": base.x += sin(p * PI) * 10.0
	base.y += floor(sin(clock * 2.0) * 3.0)
	var tone = Color("785f91")
	if action == "charge": tone = Color("ae765e")
	canvas.draw_colored_polygon(PackedVector2Array([base + Vector2(9, -20), base + Vector2(71, -87), base + Vector2(59, -6), base + Vector2(21, 6)]), tone.darkened(.2))
	canvas.draw_colored_polygon(PackedVector2Array([base + Vector2(33, 7), base + Vector2(96, 25), base + Vector2(74, 38), base + Vector2(18, 30)]), tone.darkened(.1))
	_rect(canvas, base, Rect2(-35, -31, 80, 65), tone)
	_rect(canvas, base, Rect2(-58, -59, 42, 47), tone.lightened(.1))
	_rect(canvas, base, Rect2(-77, -37, 39, 20), tone.lightened(.08))
	_rect(canvas, base, Rect2(-44, -74, 10, 22), Color("d7c4a2"))
	_rect(canvas, base, Rect2(-23, -70, 9, 18), Color("d7c4a2"))
	_rect(canvas, base, Rect2(-55, -47, 9, 6), Color("ffce70"))
	_rect(canvas, base, Rect2(-26, 26, 21, 18), tone.darkened(.28))
	_rect(canvas, base, Rect2(20, 26, 21, 18), tone.darkened(.28))
	_rect(canvas, base, Rect2(-25, -15, 24, 40), Color("baaa9f"))
	if action == "claw":
		for i in range(3): _rect(canvas, base, Rect2(-80 - i * 4, 3 + i * 7, 37, 3), Color("f4e2b0"))
	if action == "breath":
		var length = reach * sin(p * PI)
		canvas.draw_colored_polygon(PackedVector2Array([base + Vector2(-68, -27), base + Vector2(-68 - length, -145), base + Vector2(-68 - length, 70)]), Color(1.0, .55, .3, .30 if reduced else .55))
		for i in range(8): _rect(canvas, base, Rect2(-90 - i * length / 8, -24 + sin(clock * 8 + i) * 17, 10, 7), Color("ffd68e"))
	if action == "charge":
		for i in range(4):
			var orbit = Vector2(cos(clock * 3 + i * PI / 2), sin(clock * 3 + i * PI / 2)) * 64
			_rect(canvas, base + orbit, Rect2(-3, -3, 6, 6), Color("eebc7c"))

static func _rect(canvas: Control, origin: Vector2, rect: Rect2, color: Color) -> void:
	# Negative weapon widths are normalized so the same sprite can face either way.
	canvas.draw_rect(Rect2((origin + rect.position).round(), rect.size).abs(), color)
