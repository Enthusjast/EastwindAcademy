extends SceneTree
var host
var failed := false

class DelayedPosterAssets extends Node:
	signal finished(texture: Texture2D)
	var requested := false
	func definition(_id: String) -> Dictionary: return {"type":"poster","temporary":true}
	func get_texture(_id: String) -> Texture2D:
		requested = true
		return await finished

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
	var original_assets: Node = host.assets
	var delayed := DelayedPosterAssets.new()
	host.add_child(delayed)
	host.assets = delayed
	var character_id := str(host.save_data.characters[0].characterId)
	var position_before: Vector2 = host.map.player.position
	host._character_details(character_id)
	var card: Control = host.panel_body.find_child("CharacterPoster",true,false)
	if card == null or not delayed.requested or card.poster_texture != null:
		_fail("character detail did not open the shared poster component with async loading"); return
	var picture := Image.create(64,96,false,Image.FORMAT_RGBA8)
	picture.fill(Color("355782"))
	var texture := ImageTexture.create_from_image(picture)
	delayed.finished.emit(texture)
	await process_frame
	if card.poster_texture != texture or not card.temporary or not host.map.paused or host.map.player.position != position_before:
		_fail("character poster response or map pause/position mismatch"); return
	await _capture("character-details")
	host._character_details(character_id)
	card = host.panel_body.find_child("CharacterPoster",true,false)
	host.close_panel()
	delayed.finished.emit(texture)
	# queue_free has not run yet; the queued panel must already reject the response.
	if card.poster_texture != null:
		_fail("closed character detail accepted a late poster response"); return
	await process_frame
	host._character_details(character_id)
	card = host.panel_body.find_child("CharacterPoster",true,false)
	var old_token := str(host.api.token)
	host.api.token = "replacement-detail-session"
	delayed.finished.emit(texture)
	if card.poster_texture != null:
		_fail("different session accepted an old poster response"); return
	host.api.token = old_token
	host.close_panel()
	host.assets = original_assets
	delayed.queue_free()
	host.close_panel()
	if host.map.paused:
		_fail("closing panel did not restore movement"); return
	host._settings()
	await _capture("settings")
	var service_input := _find(host.panel_body,"LineEdit","") as LineEdit
	var save_service := _find(host.panel_body,"Button","保存服务地址（重登后生效）") as Button
	if service_input == null or save_service == null:
		_fail("service settings controls missing"); return
	var config_before: String = host.settings.encode_to_text()
	var existed_before := FileAccess.file_exists("user://settings.cfg")
	var file_before := FileAccess.get_file_as_bytes("user://settings.cfg") if existed_before else PackedByteArray()
	var active_service: String = host.api.base_url
	service_input.text = "http://localhost@api.example.invalid"
	save_service.pressed.emit()
	var exists_after := FileAccess.file_exists("user://settings.cfg")
	var file_after := FileAccess.get_file_as_bytes("user://settings.cfg") if exists_after else PackedByteArray()
	if host.settings.encode_to_text() != config_before or existed_before != exists_after or file_after != file_before or host.api.base_url != active_service:
		_fail("invalid service setting changed config or active session"); return
	service_input.text = "  " + active_service + "/  "
	save_service.pressed.emit()
	var saved_config := ConfigFile.new()
	if saved_config.load("user://settings.cfg") != OK or saved_config.get_value("network","url","") != active_service or host.api.base_url != active_service:
		_fail("valid service setting was not normalized and persisted"); return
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
	print("UI_SMOKE PASS: actual main scene login, map, panels, shared character poster, service settings validation/persistence, late-response guards, movement pause and logout")
	quit(0)
