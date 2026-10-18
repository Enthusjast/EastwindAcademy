extends SceneTree
const Importer = preload("res://study/audio_importer.gd")
const StudyPanel = preload("res://study/study_panel.gd")
const Api = preload("res://scripts/api.gd")
var failed := false
var gate_url := ""
var frames := 0

class TracedApi extends Api:
	var calls: Array[String] = []
	var uploads := 0
	var uploaded_path := ""
	func call_api(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
		calls.append(operation)
		return await super.call_api(operation,body,params)
	func upload_audio(path: String, course: String, id: String, source_sha: String = "") -> Dictionary:
		uploads += 1
		uploaded_path = path
		return await super.upload_audio(path,course,id,source_sha)

class Host extends Node:
	var api: Node
	var content: Dictionary
	var save_data: Dictionary
	var current: VBoxContainer
	var notices: Array[String] = []
	var reduced_motion := true
	func open_panel(_title: String) -> VBoxContainer:
		if is_instance_valid(current): current.queue_free()
		current = VBoxContainer.new()
		add_child(current)
		return current
	func label(text: String, parent: Node) -> Label:
		var item := Label.new(); item.text = text; parent.add_child(item); return item
	func button(text: String, parent: Node, callback: Callable) -> Button:
		var item := Button.new(); item.text = text; item.pressed.connect(callback); parent.add_child(item); return item
	func notify(text: String) -> void: notices.append(text)
	func refresh_save() -> void:
		var result: Dictionary = await api.call_api("save")
		if result.ok: save_data = result.data

func _initialize() -> void:
	process_frame.connect(func(): frames += 1)
	_run.call_deferred()
func check(value: bool, message: String) -> bool:
	if not value:
		failed = true
		push_error("AUDIO_IMPORT_SMOKE: " + message)
		quit(1)
	return value
func prepare_later(importer: Node, path: String, scope: String, results: Dictionary, key: String) -> void:
	results[key] = await importer.prepare(path,scope)
func upload_later(api: Node, prepared: Dictionary, id: String, results: Dictionary) -> void:
	results.upload = await api.upload_audio(prepared.previewPath,"calculus",id,prepared.sourceSha256)
func control(action: String, name: String) -> void:
	var req := HTTPRequest.new(); req.timeout = 10; root.add_child(req)
	req.request(gate_url + "/__gates/" + action + "/" + name)
	var response: Array = await req.request_completed
	req.queue_free()
	check(response[0] == HTTPRequest.RESULT_SUCCESS and response[1] == 200,"response gate failed")
func wait_result(results: Dictionary, key: String) -> void:
	for index in range(1000):
		if results.has(key): return
		await process_frame
	check(false,"local preparation did not finish: " + key)
func process_exists(pid: int) -> bool:
	if OS.get_name() == "Linux": return DirAccess.dir_exists_absolute("/proc/" + str(pid))
	var output: Array = []
	OS.execute("tasklist",PackedStringArray(["/FI","PID eq " + str(pid),"/FO","CSV","/NH"]),output)
	return ("\"%d\"" % pid) in "".join(output)
func _run() -> void:
	var required := OS.get_environment("EASTWIND_REQUIRED_USER_ROOT").replace("\\","/").to_lower()
	if not required.is_empty() and not check(OS.get_user_data_dir().replace("\\","/").to_lower().begins_with(required+"/"),"refusing non-isolated user directory"): return
	var directory := OS.get_environment("EASTWIND_IMPORT_FIXTURES")
	gate_url = OS.get_environment("EASTWIND_RESPONSE_GATES_URL")
	if not check(not directory.is_empty(),"use tools/run-godot-tests.ts fixture generation"): return
	var importer := Importer.new(); root.add_child(importer)
	var scope := "audio-import-fixture".sha256_text()
	var first_frame := frames
	for name in ["tone.wav","tone.mp3","中文 课堂 ' $&().m4a","video.mp4","tone.flac","tone.ogg","tone.webm","opus.ogg","unknown-duration.webm"]:
		var path: String = directory.path_join(name)
		var hash := FileAccess.get_sha256(path)
		var result: Dictionary = await importer.prepare(path,scope)
		if not check(result.ok,"valid import failed: " + name + " / " + str(result)): return
		var wav := AudioStreamWAV.load_from_file(result.previewPath)
		if not check(wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo and wav.mix_rate == 16000 and wav.get_length() > 0.95 and wav.get_length() < 1.1,"preview was not decoded 16k mono PCM: " + name): return
		if not check(result.sourceSha256 == hash and FileAccess.get_sha256(path) == hash,"original source changed or fingerprint differs: " + name): return
		if not check(importer.is_prepared(path,scope) and not importer.is_prepared(path,"other-service".sha256_text()),"prepared audio crossed scopes"): return
	if not check(frames > first_frame,"local process blocked the frame loop"): return
	for name in ["overlong.wav","overlong-unknown.webm","oversized.wav","spoof.wav","broken.flac"]:
		var result: Dictionary = await importer.prepare(directory.path_join(name),scope)
		if not check(not result.ok,"invalid or over-limit import accepted: " + name): return
	# Cancellation after output has begun must stop the owned decoder and discard partial WAV.
	var results: Dictionary = {}
	prepare_later(importer,directory.path_join("overlong-unknown.webm"),scope,results,"cancel")
	var decoding := false
	for index in range(600):
		for owned in importer._directories:
			var path: String = str(owned).path_join("preview.wav")
			if FileAccess.file_exists(path):
				var f := FileAccess.open(path,FileAccess.READ)
				if f.get_length() > 1000000 and importer._pid > 0: decoding = true
				f.close()
		if decoding or results.has("cancel"): break
		await process_frame
	if not check(decoding,"cancellation fixture did not reach an active decoder"): return
	var pid: int = importer._pid
	importer.cancel()
	await wait_result(results,"cancel")
	await process_frame; await process_frame
	if not check(not results.cancel.ok and results.cancel.get("cancelled",false) and not process_exists(pid) and importer._directories.is_empty(),"cancel retained process or partial preview"): return
	# A replacement has its own generation and output directory.
	prepare_later(importer,directory.path_join("tone.webm"),scope,results,"old")
	var replacement: Dictionary = await importer.prepare(directory.path_join("tone.flac"),"second-scope".sha256_text())
	await wait_result(results,"old")
	if not check(replacement.ok and not results.old.ok and importer.is_prepared(directory.path_join("tone.flac"),"second-scope".sha256_text()),"late preparation replaced the current file"): return
	var configured_tools := OS.get_environment("EASTWIND_AUDIO_TOOL_DIR")
	OS.set_environment("EASTWIND_AUDIO_TOOL_DIR",directory.path_join("missing-tools"))
	var missing: Dictionary = await importer.prepare(directory.path_join("tone.wav"),scope)
	OS.set_environment("EASTWIND_AUDIO_TOOL_DIR",configured_tools)
	if not check(not missing.ok and "工具不可用" in missing.error,"missing local tool did not produce a usable error"): return
	# Real study panel + real HTTP: choosing/preparing/listening never submits an audio job.
	var host := Host.new(); root.add_child(host)
	var api := TracedApi.new(); host.api = api; host.add_child(api)
	api.base_url = OS.get_environment("EASTWIND_TEST_URL")
	var auth: Dictionary = await api.call_api("register",{"username":"import_"+api.new_operation_id().substr(0,12),"password":"local-import-password-12345"})
	if not check(auth.ok,"audio panel registration failed"): return
	api.token = auth.data.accessToken; api.user_id = auth.data.userId
	host.content = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	await host.refresh_save()
	var panel := StudyPanel.new(host)
	await panel.open_minutes("calculus")
	var calls := api.calls.size()
	if not check(await panel._prepare_audio(directory.path_join("中文 课堂 ' $&().m4a")),"panel could not prepare imported AAC"): return
	await panel._listen()
	if not check(api.uploads == 0 and api.calls.size() == calls and is_instance_valid(panel._preview),"local selection or listening submitted private audio"): return
	await panel._upload()
	if not check(api.uploads == 1 and api.uploaded_path.get_file() == "preview.wav","explicit submit did not upload the prepared WAV"): return
	var jobs: Dictionary = await api.call_api("aiJobs")
	if not check(jobs.ok and jobs.data.jobs.size() == 1 and jobs.data.jobs[0].inputSource == "live","explicit upload failed or was labelled as sample content"): return
	# A raw pre-upgrade upload may commit between a held 404 and the new WAV retry.
	var legacy := Api.new(); root.add_child(legacy)
	legacy.base_url = api.base_url; legacy.token = api.token; legacy.user_id = api.user_id
	var client := Api.new(); root.add_child(client)
	client.base_url = gate_url + "/scope/audio-upgrade"; client.token = api.token; client.user_id = api.user_id
	var prepared: Dictionary = await importer.prepare(directory.path_join("tone.mp3"),client.storage_scope())
	var operation_id: String = client.new_operation_id()
	var fingerprint: String = ("upload:calculus" + prepared.sourceSha256).sha256_text()
	client._remember_pending(client._request_context(),operation_id,"aiUpload",fingerprint)
	await control("hold","audio-upgrade")
	upload_later(client,prepared,operation_id,results)
	await control("ready","audio-upgrade")
	if failed: return
	var raw: Dictionary = await legacy.upload_audio(directory.path_join("tone.mp3"),"calculus",operation_id)
	if not check(raw.ok,"raw upgrade fixture failed"): return
	await control("release","audio-upgrade")
	await wait_result(results,"upload")
	if not check(results.upload.ok and results.upload.get("recovered",false) and results.upload.data.jobId == raw.data.jobId,"changed upload encoding duplicated or lost the original operation"): return
	jobs = await api.call_api("aiJobs")
	if not check(jobs.ok and jobs.data.jobs.size() == 2,"upgrade retry created an additional task"): return
	panel.dispose(); importer.dispose(); host.queue_free(); legacy.queue_free(); client.queue_free()
	await process_frame; await process_frame; await process_frame
	print("AUDIO_IMPORT_SMOKE PASS: seven formats plus Opus/unknown-duration WebM, Chinese paths, local PCM preview, strict limits, active cancellation, scope replacement, explicit upload and raw-to-WAV UUID recovery; synthetic fixtures only")
	quit(0)
