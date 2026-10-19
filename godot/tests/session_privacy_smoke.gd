extends SceneTree
const Api = preload("res://scripts/api.gd")
var api: Node
var direct_url := ""
var gate_url := ""
var failed := false

class DelayedLeaderAssets extends Node:
	signal finish(frames: SpriteFrames)
	var requested := false
	func refresh() -> bool: return true
	func sprite_frames(_id: String) -> SpriteFrames:
		requested = true
		return await finish
	func definition(_id: String) -> Dictionary: return {}

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> bool:
	if not condition:
		failed = true
		push_error("SESSION_PRIVACY_SMOKE: " + message)
		quit(1)
	return condition

func _control(action: String, gate: String, count: int = 1) -> void:
	var request := HTTPRequest.new()
	request.timeout = 10.0
	root.add_child(request)
	var error := request.request(gate_url + "/__gates/" + action + "/" + gate + "?count=" + str(count))
	if not check(error == OK, "gate connection failed"): return
	var result: Array = await request.request_completed
	request.queue_free()
	check(result[0] == HTTPRequest.RESULT_SUCCESS and result[1] == 200, "gate did not become ready or release")

func _request_later(operation: String, results: Dictionary, key: String, params: Dictionary = {}) -> void:
	results[key] = await api.call_api(operation, {}, params)

func _upload_later(path: String, id: String, results: Dictionary) -> void:
	results.upload = await api.upload_audio(path, "calculus", id)

func _logout_later(host: Node, results: Dictionary) -> void:
	await host._logout()
	results.logged_out = true

func _position_logout_checks(host: Node, username: String) -> void:
	host.save_timer.stop()
	host.map.paused = true
	api.base_url = gate_url + "/hold-all/position-failure"
	host.pending_position = Vector2(5,5)
	host._save_position()
	await _control("ready","position-failure")
	if failed: return
	var latest := Vector2(1088,1152)
	host.pending_position = latest
	await _control("release","position-failure")
	for index in range(200):
		if host._saving_position_session.is_empty(): break
		await create_timer(0.01).timeout
	if not check(host.pending_position == latest,"failed older position replaced the latest unsaved movement"): return

	api.base_url = gate_url + "/hold-all/position-drain"
	var previous := latest - Vector2(2,0)
	host.pending_position = previous
	host._save_position()
	await _control("ready","position-drain")
	if failed: return
	# The last movement is still inside the map's throttle window. Logout must
	# first collect it, then drain the running save and submit this newer point.
	host.pending_position = Vector2.ZERO
	host.map.player.position = latest
	host.map.last_saved = previous
	var results := {}
	_logout_later(host,results)
	await _control("release","position-drain")
	await _control("ready","position-drain")
	if failed: return
	var helper := Api.new()
	root.add_child(helper)
	helper.base_url = direct_url
	helper.token = api.token
	helper.user_id = api.user_id
	var saved: Dictionary = await helper.call_api("save")
	if not check(saved.ok and Vector2(saved.data.position.x,saved.data.position.y) == latest and not results.has("logged_out") and host.map.paused,"logout revoked the session before the newest position was saved"): return
	await _control("release","position-drain")
	await _control("ready","position-drain")
	if failed: return
	await _control("release","position-drain")
	await _wait_result(results,"logged_out")
	if not check(api.token.is_empty() and host.save_data.is_empty(),"position flush prevented logout from clearing the local session"): return
	var renewed: Dictionary = await helper.call_api("login",{"username":username,"password":"session-test-password-12345"})
	if not check(renewed.ok,"post-logout login failed"): return
	helper.token = renewed.data.accessToken
	helper.user_id = renewed.data.userId
	saved = await helper.call_api("save")
	if not check(saved.ok and Vector2(saved.data.position.x,saved.data.position.y) == latest,"latest position was not restored after re-login"): return
	await process_frame
	api.base_url = gate_url + "/scope/position-offline"
	api.token = renewed.data.accessToken
	api.user_id = renewed.data.userId
	host.pending_position = latest
	await _control("disconnect","position-offline")
	await host._logout()
	if not check(api.token.is_empty() and api.user_id.is_empty() and host.save_data.is_empty(),"offline logout kept local credentials while position save failed"): return
	var warned := false
	for item in host.hud.find_children("*","Label",true,false):
		if "最近位置未确认同步" in item.text: warned = true
	if not check(warned,"offline logout hid the unconfirmed position from the login screen"): return
	await helper.call_api("logout")
	helper.queue_free()

func _wait_result(results: Dictionary, key: String) -> void:
	for index in range(300):
		if results.has(key): return
		await create_timer(0.02).timeout
	check(false, "late response never returned: " + key)

func _login_other(owner: String) -> Dictionary:
	var helper := Api.new()
	root.add_child(helper)
	helper.base_url = direct_url
	var username: String = owner + "_" + helper.new_operation_id().substr(0,12)
	var result: Dictionary = await helper.call_api("register", {"username":username,"password":"session-test-password-12345"})
	result["testUsername"] = username
	helper.queue_free()
	return result

func _create_wav() -> String:
	var path := "user://session-privacy-fixture.wav"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("RIFF".to_ascii_buffer()); file.store_32(32036)
	file.store_buffer("WAVEfmt ".to_ascii_buffer()); file.store_32(16)
	file.store_16(1); file.store_16(1); file.store_32(16000); file.store_32(32000)
	file.store_16(2); file.store_16(16); file.store_buffer("data".to_ascii_buffer()); file.store_32(32000)
	var silence := PackedByteArray(); silence.resize(32000); file.store_buffer(silence); file.close()
	return path

func _root_session_checks(account_a: Dictionary, account_b: Dictionary) -> void:
	var scene := load("res://scenes/main.tscn") as PackedScene
	var host := scene.instantiate()
	root.add_child(host)
	await process_frame
	var unused_api: Node = host.api
	host.api = api
	unused_api.queue_free()
	api.token = account_a.data.accessToken; api.user_id = account_a.data.userId
	api.base_url = gate_url + "/hold/refresh"
	host.refresh_save()
	await _control("ready", "refresh")
	if failed: return
	api.token = account_b.data.accessToken; api.user_id = account_b.data.userId
	host.refresh_save()
	await _control("ready", "refresh", 2)
	if failed: return
	await _control("release", "refresh")
	for index in range(100):
		if host._refreshing_session.is_empty(): break
		await create_timer(0.02).timeout
	if not check(host.save_data.get("userId", "") == account_b.data.userId, "main scene applied old account save or blocked new account refresh"): return

	api.token = account_a.data.accessToken; api.user_id = account_a.data.userId
	api.base_url = gate_url + "/hold-all/position"
	host.pending_position = Vector2(1040,1184)
	host._save_position()
	await _control("ready", "position")
	if failed: return
	api.token = account_b.data.accessToken; api.user_id = account_b.data.userId
	host.pending_position = Vector2(1088,1152)
	host._save_position()
	await _control("ready", "position", 2)
	if failed: return
	await _control("release", "position")
	for index in range(100):
		if host._saving_position_session.is_empty(): break
		await create_timer(0.02).timeout
	if not check(host.pending_position == Vector2.ZERO, "old position response restored a different account's coordinates"): return

	api.base_url = gate_url + "/hold-all/logout"
	host._logout()
	await _control("ready", "logout")
	if failed: return
	var helper := Api.new(); root.add_child(helper); helper.base_url = direct_url
	var renewed: Dictionary = await helper.call_api("login", {"username":account_b.testUsername,"password":"session-test-password-12345"})
	helper.queue_free()
	if not check(renewed.ok, "new session fixture login failed"): return
	api.token = renewed.data.accessToken
	await _control("release", "logout")
	await create_timer(0.1).timeout
	if not check(api.token == renewed.data.accessToken and host.save_data.get("userId", "") == account_b.data.userId, "late logout cleared a newer login"): return
	# Public sprite downloads may finish late; gameplay must already be initialized.
	api.base_url = direct_url
	var delayed := DelayedLeaderAssets.new()
	host.add_child(delayed)
	host.assets = delayed
	host._enter_campus()
	for index in range(200):
		if delayed.requested: break
		await create_timer(0.02).timeout
	if not check(delayed.requested and is_instance_valid(host.map), "leader download fixture did not start"): return
	if not check(host.study != null and host.events != null and host.combat != null and host.recruitment != null and is_instance_valid(host.balance_label), "slow leader download left campus interactions uninitialized"): return
	delayed.finish.emit(null)
	await process_frame
	await _position_logout_checks(host,str(account_b.testUsername))
	if failed: return
	host.queue_free()
	await process_frame; await process_frame

func _run() -> void:
	var required_root := OS.get_environment("EASTWIND_REQUIRED_USER_ROOT").replace("\\", "/").to_lower()
	if not required_root.is_empty() and not check(OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(required_root + "/"), "refusing to use a non-isolated user data directory"):
		return
	direct_url = OS.get_environment("EASTWIND_TEST_URL")
	gate_url = OS.get_environment("EASTWIND_RESPONSE_GATES_URL")
	if not check(not direct_url.is_empty() and not gate_url.is_empty(), "use tools/run-godot-tests.ts with its response gates"): return
	api = Api.new(); root.add_child(api)
	await process_frame
	var account_a: Dictionary = await _login_other("privacy_a")
	var account_b: Dictionary = await _login_other("privacy_b")
	if not check(account_a.ok and account_b.ok, "account creation failed"): return
	api.token = account_a.data.accessToken; api.user_id = account_a.data.userId; api.base_url = direct_url
	var text_body := {"operationId":api.new_operation_id(),"courseId":"calculus","transcriptText":"账号甲的私有课堂资料：导数描述函数局部变化率，不属于账号乙。"}
	var job: Dictionary = await api.call_api("aiText", text_body)
	if not check(job.ok, "private text fixture failed"): return

	# Hold a real authenticated response after the API has read A's private data.
	api.base_url = gate_url + "/hold/account"
	var results: Dictionary = {}
	_request_later("aiJobs", results, "account")
	await _control("ready", "account")
	if failed: return
	api.token = account_b.data.accessToken; api.user_id = account_b.data.userId
	await _control("release", "account"); await _wait_result(results, "account")
	if not check(not results.account.ok and results.account.get("code", "") == "SESSION_CHANGED", "old account response was accepted after switching accounts"): return
	if not check(not FileAccess.file_exists(api._cache_path("aiJobs", {})), "A's classroom data was cached for B"): return

	# Renewing the same account's token also invalidates pending responses.
	api.token = account_a.data.accessToken; api.user_id = account_a.data.userId
	api.base_url = gate_url + "/hold/token"
	_request_later("save", results, "token")
	await _control("ready", "token")
	if failed: return
	api.token = "replaced-session-token"
	await _control("release", "token"); await _wait_result(results, "token")
	if not check(not results.token.ok and results.token.get("code", "") == "SESSION_CHANGED", "same account token replacement accepted old save"): return
	api.token = account_a.data.accessToken

	# A changed service address must not apply a late response either.
	api.base_url = gate_url + "/hold/service"
	_request_later("save", results, "service")
	await _control("ready", "service")
	if failed: return
	api.base_url = direct_url
	await _control("release", "service"); await _wait_result(results, "service")
	if not check(not results.service.ok and results.service.get("code", "") == "SESSION_CHANGED", "service switch accepted old save"): return

	var params := {"jobId":job.data.jobId}
	api.base_url = gate_url + "/scope/deletion"
	var detail: Dictionary = await api.call_api("aiJob", {}, params)
	var listing: Dictionary = await api.call_api("aiJobs")
	if not check(detail.ok and listing.ok, "private cache fixture failed"): return
	var detail_path: String = api._cache_path("aiJob", params)
	var list_path: String = api._cache_path("aiJobs", {})
	if not check(FileAccess.file_exists(detail_path) and FileAccess.file_exists(list_path), "private cache fixture was not stored"): return

	# Deletion fences reads already captured before its commit and drops both caches.
	await _control("hold", "deletion")
	_request_later("aiJob", results, "old_detail", params)
	_request_later("aiJobs", results, "old_list")
	await _control("ready", "deletion", 2)
	if failed: return
	var deleted: Dictionary = await api.call_api("aiDelete", {}, params)
	if not check(deleted.ok, "delete failed"): return
	if not check(not FileAccess.file_exists(detail_path) and not FileAccess.file_exists(list_path), "delete retained private disk caches"): return
	await _control("release", "deletion")
	await _wait_result(results, "old_detail"); await _wait_result(results, "old_list")
	if not check(not results.old_detail.ok and results.old_detail.get("code", "") == "CACHE_CHANGED" and not results.old_list.ok, "late read restored deleted private content"): return
	if not check(not FileAccess.file_exists(detail_path) and not FileAccess.file_exists(list_path), "late read rewrote deleted disk caches"): return
	await _control("disconnect", "deletion")
	var offline: Dictionary = await api.call_api("aiJob", {}, params)
	if not check(not offline.ok, "offline cache resurrected deleted minutes"): return

	# Raw multipart uploads have their own async path and must retain the original owner.
	api.base_url = gate_url + "/hold-all/upload"
	var upload_id: String = api.new_operation_id()
	var upload_scope: String = api.storage_scope()
	_upload_later(_create_wav(), upload_id, results)
	await _control("ready", "upload")
	if failed: return
	api.token = account_b.data.accessToken; api.user_id = account_b.data.userId
	await _control("release", "upload"); await _wait_result(results, "upload")
	if not check(not results.upload.ok and results.upload.get("code", "") == "SESSION_CHANGED", "old upload result was accepted by the next account"): return
	if not check(api.pending.has(api._pending_key(upload_id,upload_scope)) and api.pending[api._pending_key(upload_id,upload_scope)].userId == account_a.data.userId, "upload recovery metadata moved to the next account"): return
	api.base_url = direct_url
	var b_jobs: Dictionary = await api.call_api("aiJobs")
	if not check(b_jobs.ok and b_jobs.data.jobs.is_empty(), "uploaded audio leaked across accounts"): return
	await _root_session_checks(account_a, account_b)
	if failed: return
	api.queue_free()
	await process_frame; await process_frame
	# Give the independent mixer thread time to retire the stopped background loop.
	await create_timer(0.2).timeout
	print("SESSION_PRIVACY_SMOKE PASS: gated real HTTP responses, account/token/service switch, upload ownership, deletion cache fencing, newest-position retention and logout save ordering")
	quit(0)
