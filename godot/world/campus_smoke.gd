extends SceneTree
## Headless runtime checks. Run with --headless --path godot --script world/campus_smoke.gd.
const Campus = preload("res://world/campus.gd")
const PendulumView = preload("res://events/pendulum_view.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	var campus := Campus.new(content)
	root.add_child(campus)
	await physics_frame
	await physics_frame
	check(campus.get_node("Ground") != null and campus.get_node("Buildings") != null and campus.get_node("Decorations") != null and campus.get_node("Collisions") != null and campus.get_node("EventRegions") != null, "five map layers")
	check(campus.is_walkable(Vector2(1024, 1184)), "spawn is walkable")
	# Flood the same 32 px grid with the character's collision margin.
	var reached: Dictionary = {}
	var frontier: Array[Vector2i] = [Vector2i(32, 37)]
	reached[frontier[0]] = true
	var cursor := 0
	while cursor < frontier.size():
		var point: Vector2i = frontier[cursor]
		cursor += 1
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = point + direction
			if not reached.has(next) and campus.is_walkable(Vector2(next * 32)):
				reached[next] = true
				frontier.append(next)
	for place in content.places:
		var entrance := Vector2(float(place.entranceX), float(place.entranceY))
		check(campus.is_walkable(entrance), "entrance must be outside collision: " + str(place.placeId))
		check(reached.has(Vector2i(roundi(entrance.x / 32), roundi(entrance.y / 32))), "entrance reachable: " + str(place.placeId))
		check(not campus.is_walkable(Vector2(float(place.x) + 16, float(place.y) + 16)), "building geometry blocks player")
	# Actual physics collision: attempt to move from the entrance through first building.
	var building: Dictionary = content.places[0]
	campus.paused = true
	campus.player.position = Vector2(float(building.entranceX), float(building.entranceY))
	await physics_frame
	var collision = campus.player.move_and_collide(Vector2(0, -100), true)
	check(collision != null, "StaticBody2D must stop player from entering first building")
	var start_position: Vector2 = campus.player.position
	Input.action_press("move_down")
	await physics_frame
	await physics_frame
	check(campus.player.position.is_equal_approx(start_position), "modal pause must stop movement")
	campus.paused = false
	await physics_frame
	await physics_frame
	Input.action_release("move_down")
	check(campus.player.position.y > start_position.y, "movement action changes player position")
	var view := PendulumView.new()
	root.add_child(view)
	view.set_process(false)
	view.length = 0.6
	view.running = true
	view._process(0.25)
	check(is_equal_approx(view.model_time, 1.0), "4x model advances the animation and timer together")
	view.running = false
	view._process(1.0)
	check(is_equal_approx(view.model_time, 1.0), "pause preserves model time")
	view.running = true
	view._process(100.0)
	check(is_equal_approx(view.model_time, 10.0 * TAU * sqrt(0.6 / 9.8)), "exact ten-period measurement caps shared model time")
	check(not view.running, "measurement automatically stops after ten periods")
	campus.queue_free()
	view.queue_free()
	await process_frame
	print("CAMPUS_SMOKE ", "PASS" if failures.is_empty() else "FAIL", " · map reachability, physics collision, movement pause, shared pendulum model")
	quit(0 if failures.is_empty() else 1)
