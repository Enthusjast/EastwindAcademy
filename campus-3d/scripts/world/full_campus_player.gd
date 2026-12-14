extends "res://scripts/world/player_body.gd"
## Local to the six-campus scene; legacy and D201 movement are unchanged.
var road_graph: RefCounted
func _physics_process(delta: float) -> void:
	var before = position
	super._physics_process(delta)
	if road_graph != null and not road_graph.allows_segment(before,position):
		var attempted = position
		position = before
		# Allow sliding along a corridor; check the entire swept segment even at low FPS.
		for candidate in [Vector2(attempted.x,before.y),Vector2(before.x,attempted.y)]:
			if road_graph.allows_segment(before,candidate):
				position = candidate
				break
		velocity = (position-before)/maxf(delta,0.001)
