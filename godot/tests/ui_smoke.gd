extends SceneTree
var host
var failed := false

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	failed = true
	push_error("UI_SMOKE: " + message)
	quit(1)

func _find(node: Node, kind: String, text: String) -> Node:
	if node.is_class(kind) and str(node.get("text") if kind == "Button" else node.get("placeholder_text")) == text:
		return node
	for child in node.get_children():
		var result := _find(child, kind, text)
		if result != null: return result
	return null

func _capture(name: String) -> void:
	var directory := OS.get_environment("EASTWIND_SCREENSHOT_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless": return
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(directory)
	root.get_texture().get_image().save_png(directory.path_join(name + ".png"))

func _run() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	host = packed.instantiate()
	root.add_child(host)
	await process_frame
	host.api.base_url = OS.get_environment("EASTWIND_TEST_URL")
	await _capture("login")
	var username := _find(host, "LineEdit", "用户名（3–32字）") as LineEdit
	var password := _find(host, "LineEdit", "密码（至少10字）") as LineEdit
	var register := _find(host, "Button", "创建账号") as Button
	if username == null or password == null or register == null:
		_fail("native login controls missing"); return
	username.text = "ui_" + host.api.new_operation_id().substr(0, 12)
	password.text = "ui-test-password-12345"
	register.pressed.emit()
	for i in range(600):
		await create_timer(0.02).timeout
		if is_instance_valid(host.map): break
	if not is_instance_valid(host.map):
		_fail("register did not enter native campus"); return
	await process_frame
	await _capture("campus")
	if host.save_data.characters.size() != 3 or host.save_data.balance != 0:
		_fail("initial HUD save mismatch"); return
	host._characters()
	if not host.map.paused:
		_fail("panel did not pause movement"); return
	await _capture("characters")
	host.close_panel()
	if host.map.paused:
		_fail("closing panel did not restore movement"); return
	host._settings()
	await _capture("settings")
	host.close_panel()
	host._place({"kind":"course","eventId":"pendulum","courseId":"physics"})
	await create_timer(0.4).timeout
	await _capture("experiment")
	host.close_panel()
	await create_timer(0.2).timeout
	await host._logout()
	await create_timer(0.2).timeout
	if not host.api.token.is_empty() or not host.save_data.is_empty():
		_fail("logout retained session"); return
	host.queue_free()
	await process_frame
	await process_frame
	print("UI_SMOKE PASS: actual main scene login, map, panels, movement pause and logout")
	quit(0)
