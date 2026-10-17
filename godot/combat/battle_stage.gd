extends Control
const PixelActor = preload("res://characters/pixel_actor.gd")
var state: Dictionary = {}
var animation_speed = 1.0
var reduced_motion = false
var clock = 0.0
var animations: Dictionary = {}
var hp: Dictionary = {}
var max_hp: Dictionary = {}
var shields: Dictionary = {}
var floating: Array[Dictionary] = []
var charge = false
var sound: AudioStreamPlayer
var flash_time = 0.0
var results_text = ""
var asset_frames: Dictionary = {}
var asset_definitions: Dictionary = {}
var asset_summary = "临时程序像素动作 · 正式角色与恶龙素材待替换"
var playing = false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	custom_minimum_size = Vector2(780, 326)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sound = AudioStreamPlayer.new()
	add_child(sound)
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 22050
	var samples = PackedByteArray()
	samples.resize(1102)
	for i in range(samples.size()): samples[i] = int(128 + sin(i * .18) * 45 * (1 - float(i) / samples.size()))
	wav.data = samples
	sound.stream = wav
	sound.volume_db = -20

func apply_assets(frames_by_actor: Dictionary, definitions_by_actor: Dictionary) -> void:
	asset_frames = frames_by_actor
	asset_definitions = definitions_by_actor
	var formal_count = 0
	for definition in asset_definitions.values():
		if not bool(definition.get("temporary", true)): formal_count += 1
	asset_summary = "正式动作资源 %d / 4；缺失或标记临时的资源使用临时展示，尚未计入正式美术验收。" % formal_count
	queue_redraw()

func load_state(value: Dictionary) -> void:
	state = value.duplicate(true)
	animations.clear()
	hp.clear()
	max_hp.clear()
	shields.clear()
	for actor in state.get("actors", []):
		var cid = str(actor.characterId)
		hp[cid] = float(actor.hp)
		max_hp[cid] = float(actor.maxHp)
		shields[cid] = float(actor.shield)
		if actor.hp <= 0: _animate(cid, "down", 1)
	hp["dragon"] = float(state.dragon.hp)
	max_hp["dragon"] = float(state.dragon.maxHp)
	if state.dragon.hp <= 0: _animate("dragon", "down", 1)
	charge = state.get("difficulty", "") == "standard" and int(state.round) in [2, 3, 5, 6, 8, 9] and state.status == "active"
	results_text = ""
	if state.status == "won": results_text = "挑战成功"
	if state.status == "lost": results_text = "本次挑战结束 · 可免费重试"
	queue_redraw()

func walk_in() -> void:
	for actor in state.get("actors", []): _animate(str(actor.characterId), "walk", .65)
	await _wait(.65)

func play_events(events: Array, final_state: Dictionary) -> void:
	playing = true
	var index = 0
	while index < events.size() and is_inside_tree():
		var event: Dictionary = events[index]
		var kind = str(event.type)
		if kind in ["attack", "skill"]:
			var actor = str(event.actor)
			var action = kind
			if actor == "dragon": action = "breath" if kind == "skill" else "claw"
			if actor == "dragon": charge = false
			var duration = _action_duration(actor, action, 1.2 if kind == "skill" else .75)
			_animate(actor, action, duration)
			await _wait(duration * .48)
			index += 1
			# Results appear at the attack's impact frame, before the actor returns.
			while index < events.size() and str(events[index].type) in ["hit", "heal", "shield", "down"]:
				_apply_effect(events[index])
				index += 1
			await _wait(duration * .52)
			continue
		if kind == "guard": _animate(str(event.actor), "guard", .5)
		elif kind == "charge":
			charge = true
			_animate("dragon", "charge", .7)
		elif kind == "victory":
			results_text = "挑战成功"
			for actor in final_state.actors:
				if actor.hp > 0: _animate(str(actor.characterId), "victory", 2)
		elif kind == "defeat": results_text = "本次挑战结束 · 可免费重试"
		else: _apply_effect(event)
		await _wait(.25)
		index += 1
	state = final_state.duplicate(true)
	for actor in state.actors:
		hp[str(actor.characterId)] = float(actor.hp)
		shields[str(actor.characterId)] = float(actor.shield)
	hp["dragon"] = float(state.dragon.hp)
	playing = false
	queue_redraw()

func _apply_effect(event: Dictionary) -> void:
	var target = str(event.target)
	var amount = int(event.amount)
	match str(event.type):
		"hit":
			hp[target] = maxf(0, float(hp.get(target, 0)) - amount)
			_animate(target, "hit", .28)
			floating.append({"target": target, "text": "−%d" % amount, "color": Color("f4ae91"), "age": 0.0})
			if not reduced_motion: flash_time = .12
			if is_instance_valid(sound): sound.play()
		"heal":
			hp[target] = minf(float(max_hp.get(target, 0)), float(hp.get(target, 0)) + amount)
			floating.append({"target": target, "text": "+%d" % amount, "color": Color("a4dab8"), "age": 0.0})
		"shield": shields[target] = amount
		"down": _animate(target, "down", 1)

func _animate(actor: String, action: String, duration: float) -> void:
	animations[actor] = {"action": action, "age": 0.0, "duration": duration}

func _wait(seconds: float) -> void:
	var elapsed = 0.0
	while elapsed < seconds and is_inside_tree():
		await get_tree().process_frame
		elapsed += get_process_delta_time() * animation_speed

func _process(delta: float) -> void:
	clock += delta
	flash_time = maxf(0, flash_time - delta)
	for key in animations:
		animations[key].age += delta * animation_speed
	for number in floating: number.age += delta * minf(animation_speed, 4)
	floating = floating.filter(func(n): return n.age < .9)
	queue_redraw()

func _position_for(actor: String) -> Vector2:
	if actor == "dragon": return Vector2(size.x * .77, 205)
	var actors: Array = state.get("actors", [])
	for i in range(actors.size()):
		if str(actors[i].characterId) == actor: return Vector2(size.x * .21 + i * 22, 105 + i * 80)
	return Vector2.ZERO

func _animation_for(actor: String) -> Dictionary:
	var animation: Dictionary = animations.get(actor, {})
	if animation.is_empty(): return {"action": "idle", "p": 0.0}
	var action = str(animation.action)
	if float(animation.age) >= float(animation.duration) and action not in ["down", "victory"]: action = "idle"
	return {"action": action, "p": clampf(float(animation.age) / float(animation.duration), 0, 1)}

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("142235"))
	for x in range(0, int(size.x), 32):
		for y in range(270, int(size.y), 16):
			draw_rect(Rect2(x + (16 if (y / 16) % 2 else 0), y, 30, 14), Color("253747"))
	if state.is_empty(): return
	var font = get_theme_default_font()
	for i in range(state.actors.size()):
		var actor: Dictionary = state.actors[i]
		var cid = str(actor.characterId)
		var position = _position_for(cid)
		var animation = _animation_for(cid)
		var palette = [Color("82b1c5"), Color("b3b9d2"), Color("a8bfa4")]
		if animation.action == "idle" and actor.get("guard", false): animation.action = "guard"
		if not _draw_asset(cid, position, animation): PixelActor.character(self, position, palette[i % palette.size()], animation.action, animation.p, clock)
		_bar(position + Vector2(-56, 24), cid, 118)
		draw_string(font, position + Vector2(-112, -15), str(actor.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("e9ece4"))
		if int(shields.get(cid, 0)) > 0: draw_arc(position + Vector2(0, -6), 33, 0, TAU, 16, Color("8dd6dd"), 2)
	var dragon_pos = _position_for("dragon")
	var dragon_anim = _animation_for("dragon")
	if charge and dragon_anim.action == "idle": dragon_anim.action = "charge"
	if not _draw_asset("dragon", dragon_pos, dragon_anim): PixelActor.dragon(self, dragon_pos, dragon_anim.action, dragon_anim.p, clock, reduced_motion, maxf(240, dragon_pos.x - size.x * .21 - 25))
	_bar(Vector2(size.x * .57, 54), "dragon", size.x * .34)
	draw_string(font, Vector2(size.x * .57, 30), "教学恶龙" if state.difficulty == "tutorial" else "标准恶龙", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("f1e1c3"))
	if charge: draw_string(font, Vector2(size.x * .48, 95), "蓄力预警：%s全体吐息" % ("本轮结束" if int(state.round) in [3, 6, 9] else "下一轮"), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("ffd197"))
	for number in floating:
		var pos = _position_for(str(number.target)) + Vector2(24, -40 - float(number.age) * 30)
		draw_string(font, pos, str(number.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, number.color)
	if flash_time > 0 and not reduced_motion: draw_rect(Rect2(Vector2.ZERO, size), Color(1, .9, .7, .04))
	if not results_text.is_empty(): draw_string(font, Vector2(size.x * .41, 304), results_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("e8d7a2"))

func _draw_asset(actor: String, origin: Vector2, animation: Dictionary) -> bool:
	if not asset_frames.has(actor): return false
	var frames: SpriteFrames = asset_frames[actor]
	var action = str(animation.action)
	if not frames.has_animation(action) or frames.get_frame_count(action) < 1: return false
	var count = frames.get_frame_count(action)
	var index = mini(count - 1, int(float(animation.p) * count))
	if frames.get_animation_loop(action): index = int(clock * frames.get_animation_speed(action)) % count
	var frame: Texture2D = frames.get_frame_texture(action, index)
	if frame == null: return false
	var definition: Dictionary = asset_definitions.get(actor, {})
	var anchor: Dictionary = definition.get("anchor", {"x": frame.get_width() * .5, "y": frame.get_height() * .8})
	var displacement = Vector2.ZERO
	if action == "attack": displacement.x = sin(float(animation.p) * PI) * 34
	if action == "claw": displacement.x = -sin(float(animation.p) * PI) * 37
	draw_texture(frame, (origin + displacement - Vector2(float(anchor.x), float(anchor.y))).round())
	return true

func _action_duration(actor: String, action: String, fallback: float) -> float:
	if not asset_frames.has(actor): return fallback
	var frames: SpriteFrames = asset_frames[actor]
	if not frames.has_animation(action) or frames.get_frame_count(action) < 1: return fallback
	return frames.get_frame_count(action) / maxf(1, frames.get_animation_speed(action))

func _bar(position: Vector2, actor: String, width: float) -> void:
	var current = float(hp.get(actor, 0))
	var maximum = maxf(1, float(max_hp.get(actor, 1)))
	draw_rect(Rect2(position, Vector2(width, 8)), Color("090f19"))
	draw_rect(Rect2(position, Vector2(width * current / maximum, 8)), Color("a2c7ac") if actor != "dragon" else Color("cf9a8a"))
	draw_string(get_theme_default_font(), position + Vector2(0, 22), "%d / %d" % [current, maximum], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("d9dfdd"))
