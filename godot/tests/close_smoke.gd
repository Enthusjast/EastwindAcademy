extends SceneTree
const Api = preload("res://scripts/api.gd")
var host: Node
var gate_url := ""
var failed := false

class SyntheticRecorder extends Node:
	var active := true
	var file_path := "user://close-synthetic.wav"
	func stop_recording() -> void:
		if not active: return
		active = false
		var file := FileAccess.open(file_path,FileAccess.WRITE)
		file.store_buffer("RIFF".to_ascii_buffer()); file.store_32(38)
		file.store_buffer("WAVEfmt ".to_ascii_buffer()); file.store_32(16)
		file.store_16(1); file.store_16(1); file.store_32(16000); file.store_32(32000)
		file.store_16(2); file.store_16(16); file.store_buffer("data".to_ascii_buffer())
		file.store_32(2); file.store_16(0); file.close()

func _initialize() -> void: _run.call_deferred()
func check(value: bool, message: String) -> bool:
	if not value:
		failed = true
		push_error("CLOSE_SMOKE: " + message)
		quit(1)
	return value
func control(action: String, name: String, count: int = 1) -> void:
	var request := HTTPRequest.new(); request.timeout = 10; root.add_child(request)
	if not check(request.request(gate_url + "/__gates/" + action + "/" + name + "?count=" + str(count)) == OK,"gate request failed"): return
	var result: Array = await request.request_completed
	request.queue_free()
	check(result[0] == HTTPRequest.RESULT_SUCCESS and result[1] == 200,"gate failed: " + action + "/" + name)
func wait_attempt() -> void:
	for index in range(500):
		if not host._exit_busy: return
		await create_timer(0.01).timeout
	check(false,"close attempt did not settle")

func expect_exit(expected: Dictionary) -> bool:
	var file := FileAccess.open(OS.get_environment("EASTWIND_CLOSE_EXPECTATION"),FileAccess.WRITE)
	if not check(file != null,"missing external expectation path"): return false
	file.store_string(JSON.stringify(expected)); file.close()
	return true

func capture_recovery() -> void:
	if DisplayServer.get_name() == "headless": return
	var directory := OS.get_environment("EASTWIND_SCREENSHOT_DIR")
	if directory.is_empty(): return
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(directory)
	root.get_texture().get_image().save_png(directory.path_join("close-recovery.png"))

func force_close(recording: Node) -> void:
	host.api.base_url = gate_url + "/scope/close-force"
	host.map.player.position = Vector2(1094,1152)
	await control("disconnect","close-force")
	root.close_requested.emit()
	await wait_attempt()
	if failed: return
	if not check(host._exit_dialog.visible and not host._exit_dialog.get_ok_button().disabled and not recording.active,"forced close skipped recovery choices or recording stop"): return
	if not expect_exit({"mode":"force","userId":host.api.user_id,"position":host.save_data.position,"recordingPath":ProjectSettings.globalize_path(recording.file_path)}): return
	print("FORCE_CLOSE ARMED: offline save remained unconfirmed; explicit direct-exit action selected")
	host._exit_dialog.custom_action.emit("force_exit")
	await create_timer(10).timeout
	check(false,"explicit direct exit did not terminate the native process")

func close_after_logout(recording_path: String) -> void:
	await host.events.open("pendulum")
	await host.events._start_length(0.4)
	await create_timer(0.2).timeout
	var expected := {"mode":"login","userId":host.api.user_id,"position":host.save_data.position,"modelTime":host.events.view.model_time,"recordingPath":recording_path}
	await host._logout()
	if not check(host.api.token.is_empty(),"fixture did not reach the login screen"): return
	if not expect_exit(expected): return
	print("LOGIN_CLOSE ARMED: logged out after pausing an experiment; closing the unauthenticated login screen")
	root.close_requested.emit()
	await create_timer(10).timeout
	check(false,"old account controller prevented login-screen exit")

func _run() -> void:
	if DisplayServer.get_name() != "headless": root.gui_embed_subwindows = true
	var required := OS.get_environment("EASTWIND_REQUIRED_USER_ROOT").replace("\\","/").to_lower()
	if not required.is_empty() and not check(OS.get_user_data_dir().replace("\\","/").to_lower().begins_with(required + "/"),"non-isolated Windows data directory"): return
	gate_url = OS.get_environment("EASTWIND_RESPONSE_GATES_URL")
	host = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(host)
	await process_frame
	var direct := OS.get_environment("EASTWIND_TEST_URL")
	host.api.base_url = direct
	var username: String = "close_" + host.api.new_operation_id().substr(0,12)
	var auth: Dictionary = await host.api.call_api("register",{"username":username,"password":"close-test-password-12345"})
	if not check(auth.ok,"register failed"): return
	host.api.token = auth.data.accessToken; host.api.user_id = auth.data.userId
	await host._enter_campus()
	host.save_timer.stop()
	var recording := SyntheticRecorder.new(); host.add_child(recording)
	host.study._recorder = recording
	var recording_path := ProjectSettings.globalize_path(recording.file_path)
	if OS.get_environment("EASTWIND_CLOSE_MODE") == "force":
		await force_close(recording)
		return
	if OS.get_environment("EASTWIND_CLOSE_MODE") == "login":
		await close_after_logout(recording_path)
		return
	host.api.base_url = gate_url + "/scope/close-cancel"
	host.map.player.position = Vector2(1088,1152)
	await control("hold-all","close-cancel")
	root.close_requested.emit()
	await control("ready","close-cancel")
	if failed: return
	if not check(host._exit_busy and host.map.paused and not recording.active and FileAccess.file_exists(recording.file_path),"close did not stop local recording before waiting for HTTP"): return
	host._exit_dialog.canceled.emit()
	if not check(not host._exit_requested and not host.map.paused,"cancel did not return control to campus"): return
	await control("release","close-cancel")
	await wait_attempt()
	if failed: return
	if not check(not host._exit_requested and not host.api.token.is_empty(),"cancelled close applied a late exit"): return
	host.save_timer.stop()

	host.api.base_url = gate_url + "/scope/close-offline"
	await host.events.open("pendulum")
	await host.events._start_length(0.4)
	await create_timer(0.2).timeout
	host.map.player.position = Vector2(1090,1152)
	await control("disconnect","close-offline")
	root.close_requested.emit()
	await wait_attempt()
	if failed: return
	if not check(host._exit_requested and host._exit_dialog.visible and not host._exit_dialog.get_ok_button().disabled and not host.events.view.running and not host.api.token.is_empty(),"offline close exited or hid recovery choices"): return
	await capture_recovery()
	host._exit_dialog.canceled.emit()
	await control("connect","close-offline")
	await host.events._retry()
	if not check(host.events.pending.is_empty(),"cancelled offline experiment could not recover its original operation"): return
	host.save_timer.stop()

	# Renew the actual server session while an old close response is held.
	host.api.base_url = gate_url + "/scope/close-renew"
	host.map.player.position = Vector2(1092,1152)
	await control("hold-all","close-renew")
	root.close_requested.emit()
	await control("ready","close-renew")
	if failed: return
	var helper := Api.new(); root.add_child(helper); helper.base_url = direct
	var renewed: Dictionary = await helper.call_api("login",{"username":username,"password":"close-test-password-12345"})
	if not check(renewed.ok,"session renewal failed"): return
	host.api.token = renewed.data.accessToken
	await control("release","close-renew")
	await wait_attempt()
	if failed: return
	if not check(host._exit_requested and host._exit_dialog.visible and host.api.token == renewed.data.accessToken,"old close applied to a renewed session"): return
	host._exit_dialog.canceled.emit()
	helper.queue_free()
	host.save_timer.stop()

	host.api.base_url = gate_url + "/scope/close-logout"
	await host.events.open("pendulum")
	await host.events._start_length(0.4)
	await create_timer(0.2).timeout
	var logout_time: float = host.events.view.model_time
	await host._logout()
	if not check(host.api.token.is_empty(),"experiment checkpoint prevented logout"): return
	var after_logout := Api.new(); root.add_child(after_logout); after_logout.base_url = direct
	var login: Dictionary = await after_logout.call_api("login",{"username":username,"password":"close-test-password-12345"})
	if not check(login.ok,"login after experiment logout failed"): return
	after_logout.token = login.data.accessToken; after_logout.user_id = login.data.userId
	var experiment: Dictionary = await after_logout.call_api("eventGet",{}, {"eventId":"pendulum"})
	if not check(experiment.ok and not experiment.data.data.running and absf(float(experiment.data.data.modelTime) - logout_time) < 0.01,"logout lost the running experiment time"): return
	host.api.base_url = direct; host.api.token = login.data.accessToken; host.api.user_id = login.data.userId
	await host._enter_campus()
	after_logout.queue_free()
	host.save_timer.stop()

	host.api.base_url = gate_url + "/scope/close-final"
	await host.events.open("pendulum")
	await host.events._start_length(0.6)
	await create_timer(0.2).timeout
	await control("hold-all","close-final")
	host.events._pause_and_render()
	await control("ready","close-final")
	if failed: return
	root.close_requested.emit()
	await process_frame
	if not check(host._exit_busy and host.events.checkpointing,"close skipped an in-flight experiment operation"): return
	host._exit_dialog.canceled.emit()
	await control("release","close-final")
	await wait_attempt()
	if failed: return
	if not check(not host._exit_requested and not host.events.checkpointing,"cancelled experiment checkpoint applied a late exit"): return
	host.save_timer.stop()
	await host.events._start_length(0.6)
	await create_timer(0.2).timeout
	await control("hold-all","close-final")
	host.pending_position = Vector2(1093,1152)
	host._save_position()
	await control("ready","close-final")
	if failed: return
	host.map.player.position = Vector2(1094,1152)
	host.map.last_saved = Vector2(1092,1152)
	host.pending_position = Vector2.ZERO
	var expected := {"mode":"save","userId":host.api.user_id,"position":{"x":1094,"y":1152},"modelTime":host.events.view.model_time,"recordingPath":recording_path}
	if not expect_exit(expected): return
	root.close_requested.emit()
	root.close_requested.emit()
	await control("ready","close-final",2)
	if failed: return
	if not check(host._exit_busy and host.events.checkpointing and not host.events.view.running,"close did not wait for the in-flight experiment"): return
	print("CLOSE_SMOKE ARMED: cancel, offline recovery and renewed session checked; waiting for actual process exit and independent server verification")
	await control("release","close-final")
	await create_timer(10).timeout
	check(false,"confirmed close did not terminate the native process")
