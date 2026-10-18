extends SceneTree
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	for path in ["res://dev/asset_preview.tscn", "res://dev/asset_preview.gd", "res://tests/e2e.gd", "res://tests/ui_smoke.gd", "res://tests/session_privacy_smoke.gd", "res://tests/storage_scope_smoke.gd", "res://tests/network_smoke.gd", "res://study/review_cache_smoke.gd", "res://combat/runtime_smoke.gd", "res://study/recorder_smoke.gd", "res://world/campus_smoke.gd", "res://world/tiles_smoke.gd", "res://events/event_smoke.gd", "res://events/fixtures/test_tone.tres"]:
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			push_error("Player package contains developer file: " + path)
			quit(1)
			return
	if ResourceLoader.exists("res://recruitment/config_smoke.gd") or FileAccess.file_exists("res://recruitment/config_smoke.gd"):
		push_error("Player package contains recruitment test")
		quit(1)
		return
	if ResourceLoader.exists("res://study/import_smoke.gd") or FileAccess.file_exists("res://study/import_smoke.gd"):
		push_error("Player package contains audio import test")
		quit(1)
		return
	if ResourceLoader.exists("res://tests/music_smoke.gd") or FileAccess.file_exists("res://tests/music_smoke.gd"):
		push_error("Player package contains music test")
		quit(1)
		return
	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("Player main scene missing")
		quit(1)
		return
	var main := packed.instantiate()
	root.add_child(main)
	await process_frame
	if main.api == null or not main.api.token.is_empty():
		push_error("Player did not start unauthenticated")
		quit(1)
		return
	main.queue_free()
	await process_frame
	await process_frame
	print("PLAYER_PACKAGE PASS: standalone main scene loads; developer/test entries excluded")
	quit(0)
