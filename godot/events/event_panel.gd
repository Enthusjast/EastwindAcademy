extends RefCounted
## Host contract: api, open_panel, label, button, notify, refresh_save, close_panel.
const PendulumView = preload("res://events/pendulum_view.gd")
const LENGTHS := [0.4, 0.6, 0.8]
const QUESTIONS := [
	{"prompt": "在小角度条件下，增大摆长后周期如何变化?", "options": ["增大", "减小", "保持不变"], "answer": 0, "explanation": "T = 2π√(L/g)。重力加速度不变时，摆长增大，周期增大。"},
	{"prompt": "为什么测 10 个周期后再取平均?", "options": ["让重力加速度变大", "降低人为计时误差对单周期结果的相对影响", "改变摆长"], "answer": 1, "explanation": "起止计时误差分摊到 10 个周期后，对单周期结果的相对影响更小。"},
	{"prompt": "为什么摆角不宜过大?", "options": ["摆长会消失", "重力不再存在", "小角度近似不再足够准确"], "answer": 2, "explanation": "摆角过大时，理想单摆周期公式的小角度近似不再足够准确。"}
]
var host
var event_id := ""
var state: Dictionary = {}
var root: VBoxContainer
var view
var audio: AudioStreamPlayer
var busy := false
var checkpointing := false
var closed := true
var review := false
var pending: Dictionary = {}
var pending_event := ""
var dialogue_label: Label
var dialogue_tween: Tween
var closed_model_time := 0.0
var definition: Dictionary = {}
var _music_lease: Dictionary = {}
var generation := 0
var dialogue_index := 0
var first_visit := false
var autoplay_attempted := false
var audio_loading := false
var audio_volume := 0.65
# Optional test adapter only overrides output availability. Production uses AudioServer.
var audio_output_adapter: RefCounted
var owner_session := ""
static var song_player: AudioStreamPlayer

func _init(panel_host) -> void:
	host = panel_host

func _session() -> String:
	return str(host.api.session_key())

func _identity() -> Dictionary:
	return {"generation": generation, "event": event_id, "session": _session()}

func _same(identity: Dictionary) -> bool:
	return is_instance_valid(host) and identity.generation == generation and identity.event == event_id and identity.session == _session()

func _active(identity: Dictionary) -> bool:
	if not _same(identity) or closed or checkpointing or not is_instance_valid(root):
		return false
	if "_exit_requested" in host and host._exit_requested: return false
	var ancestor: Node = root
	while is_instance_valid(ancestor):
		if ancestor.is_queued_for_deletion():
			return false
		ancestor = ancestor.get_parent()
	return true

func _configured(id: String) -> Dictionary:
	for item in host.content.get("events", []):
		if str(item.get("eventId", "")) == id:
			return item.duplicate(true)
	return {}

func _kind() -> String:
	return str(definition.get("kind", ""))

func _step_text(index: int) -> String:
	var steps: Array = definition.get("steps", [])
	return str(steps[index].get("text", "")) if index >= 0 and index < steps.size() else ""

func _discard_old_session(identity: Dictionary) -> void:
	if identity.generation == generation and identity.event == event_id and identity.session != _session():
		busy = false
		pending = {}
		pending_event = ""
		audio_loading = false
		closed = true
		if is_instance_valid(audio):
			audio.stop()
			audio.queue_free()
			audio = null

func open(next_event_id: String) -> void:
	if owner_session != _session():
		_discard_old_session({"generation": generation, "event": event_id, "session": owner_session})
	owner_session = _session()
	if busy:
		return
	if not pending.is_empty() and pending_event != next_event_id:
		host.notify("先恢复上次尚未确认的探索操作，完成后可前往其他地点。")
		next_event_id = pending_event
	if not closed:
		var previous := _identity()
		await _save_pause()
		if _same(previous) and _kind() == "dialogue" and state.get("status", "") == "in_progress" and int(state.get("step", 1)) >= definition.steps.size() and pending.is_empty():
			await _complete()
		if not _same(previous):
			return
		if not pending.is_empty():
			_render()
			return
		closed = true
		if is_instance_valid(audio):
			_fade_audio(audio)
			audio = null
		host.close_panel()
	generation += 1
	event_id = next_event_id
	definition = _configured(event_id)
	review = false
	closed = false
	first_visit = false
	autoplay_attempted = false
	audio_loading = false
	dialogue_index = 0
	state = {}
	root = host.open_panel(str(definition.get("title", "校园奇遇")))
	root.tree_exiting.connect(_panel_exiting.bind(root))
	_music_lease = {}
	_hold_background_music()
	host.label("正在读取探索进度…", root)
	var identity := _identity()
	busy = true
	var response: Dictionary = await host.api.call_api("eventGet", {}, {"eventId": event_id})
	if not _same(identity):
		_discard_old_session(identity)
		return
	busy = false
	if not _active(identity):
		return
	if not response.get("ok", false):
		host.notify(_error(response))
		host.button("重新读取探索进度", root, func(): await open(event_id))
		return
	state = response.data
	definition = state.get("data", {}).get("definition", definition).duplicate(true)
	if definition.is_empty():
		host.label("事件配置不可用，请刷新后重试。", root)
		return
	first_visit = state.status == "undiscovered"
	if first_visit:
		if not await _send({"action": "start"}):
			if _active(identity): _render()
			return
		if not _active(identity): return
	elif _kind() == "experiment" and state.status != "completed" and state.data.get("running", false):
		if not await _send({"action": "pause", "modelTime": float(state.data.get("modelTime", 0.0))}):
			if _active(identity): _render()
			return
		if not _active(identity): return
	dialogue_index = 0 if state.status == "completed" else maxi(0, int(state.get("step", 1)) - 1)
	_render()
	await _try_autoplay()

func _try_autoplay() -> void:
	if _active(_identity()) and _kind() == "audio" and first_visit and not autoplay_attempted and state.get("status", "") == "in_progress" and definition.get("autoplayOnFirstVisit", false) and not _song_path().is_empty():
		autoplay_attempted = true
		await _play_song(_song_path())

func _error(response: Dictionary) -> String:
	var error = response.get("error", "网络请求失败")
	return str(error.get("message", "网络请求失败")) if error is Dictionary else str(error)

func _clear() -> void:
	if is_instance_valid(dialogue_tween):
		dialogue_tween.kill()
	view = null
	for child in root.get_children():
		root.remove_child(child)
		child.queue_free()

func _render() -> void:
	if owner_session != _session() or not _active(_identity()):
		return
	_clear()
	if not pending.is_empty() and pending_event == event_id:
		host.label("上次操作尚未确认，重试将沿用同一操作编号。", root)
		host.button("重试上次操作", root, _retry)
	host.label(str(definition.get("title", "校园奇遇")), root)
	match _kind():
		"dialogue": _render_dialogue()
		"audio": _render_tunnel()
		"experiment": _render_experiment()
		_: host.label("事件类型不可用，请刷新配置。", root)

func _render_dialogue() -> void:
	host.label("校园剧情 · %d / %d" % [dialogue_index + 1, definition.steps.size()], root)
	var text := _step_text(dialogue_index)
	dialogue_label = host.label(text, root)
	dialogue_label.mouse_filter = Control.MOUSE_FILTER_STOP
	dialogue_label.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_reveal_dialogue())
	dialogue_label.visible_characters = 0 if not host.reduced_motion else -1
	if not host.reduced_motion:
		dialogue_tween = dialogue_label.create_tween()
		dialogue_tween.tween_property(dialogue_label, "visible_characters", text.length(), text.length() * 0.045)
	host.button("显示整句", root, _reveal_dialogue)
	if dialogue_index < definition.steps.size() - 1:
		host.button("下一段", root, _next_dialogue)
		host.button("关闭 · 下次继续", root, host.close_panel)
	else:
		host.button("关闭并保存", root, _finish_dialogue)

func _reveal_dialogue() -> void:
	if is_instance_valid(dialogue_tween):
		dialogue_tween.kill()
	if is_instance_valid(dialogue_label):
		dialogue_label.visible_characters = -1

func _next_dialogue() -> void:
	var identity := _identity()
	if is_instance_valid(dialogue_label) and dialogue_label.visible_characters >= 0 and dialogue_label.visible_characters < dialogue_label.text.length():
		_reveal_dialogue()
		return
	if state.status == "completed":
		dialogue_index += 1
	elif await _send({"action": "next"}):
		if not _active(identity):
			return
		dialogue_index = int(state.step) - 1
	else:
		return
	if _active(identity):
		_render()

func _finish_dialogue() -> void:
	var identity := _identity()
	_reveal_dialogue()
	if await _complete() and _active(identity):
		host.close_panel()

func _song_path() -> String:
	var steps: Array = definition.get("steps", [])
	if steps.is_empty():
		return ""
	var song = host.content.get("audio", {}).get(str(steps[0].get("audioKey", "")), null)
	return "" if song == null else str(song)

func _render_tunnel() -> void:
	_hold_background_music()
	var title = host.label(_step_text(0), root)
	if not host.reduced_motion:
		title.modulate.a = 0.0
		title.create_tween().tween_property(title, "modulate:a", 1.0, 0.5)
	var song := _song_path()
	if song.is_empty():
		host.label("校歌音源待配置。仍可继续探索；本项正式音频尚未验收。", root)
	else:
		host.button("重听校歌" if state.status == "completed" else "播放校歌", root, func(): await _play_song(song))
		host.button("暂停 / 继续", root, func():
			if is_instance_valid(audio):
				audio.stream_paused = not audio.stream_paused)
		var volume := HSlider.new()
		volume.min_value = 0
		volume.max_value = 1
		volume.step = 0.05
		volume.value = audio_volume
		volume.value_changed.connect(func(value):
			audio_volume = value
			if is_instance_valid(audio):
				audio.volume_db = linear_to_db(maxf(0.001, value)))
		host.label("校歌音量", root)
		root.add_child(volume)
	host.button("暂不播放 · 记录首访并离开" if state.status != "completed" else "离开隧道", root, _skip_audio)
	host.label("后续仅通过 E 或点击主动重听。纪念记录不要求听完整曲。", root)

func _skip_audio() -> void:
	var identity := _identity()
	if await _complete() and _active(identity):
		host.close_panel()

func _output_available() -> bool:
	if audio_output_adapter != null:
		return bool(audio_output_adapter.output_available())
	return not AudioServer.get_output_device_list().is_empty() and AudioServer.get_output_device() != "Dummy"

func _play_song(path: String) -> void:
	var identity := _identity()
	if not _active(identity) or audio_loading:
		return
	if is_instance_valid(audio) and (audio.playing or audio.stream_paused):
		audio.stream_paused = false
		return
	if not _output_available():
		host.notify("没有可用音频输出，可选择暂不播放后继续探索。")
		return
	audio_loading = true
	var stream: AudioStream
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var resource = load(path)
		if resource is AudioStream:
			stream = resource
	elif "assets" in host and is_instance_valid(host.assets):
		var spec: Dictionary = host.assets.definition(path)
		if spec.get("type", "") != "audio":
			audio_loading = false
			host.notify("校歌资源清单待配置；仍可暂不播放。")
			return
		var bytes: PackedByteArray = await host.assets.get_bytes(path)
		if not _active(identity):
			if _same(identity): audio_loading = false
			return
		if bytes.is_empty():
			audio_loading = false
			host.notify("校歌下载失败，请检查网络后主动重试；仍可暂不播放。")
			return
		match str(spec.get("path", "")).get_extension().to_lower():
			"ogg": stream = AudioStreamOggVorbis.load_from_buffer(bytes)
			"wav": stream = AudioStreamWAV.load_from_buffer(bytes)
			"mp3": stream = AudioStreamMP3.load_from_buffer(bytes)
	else:
		audio_loading = false
		host.notify("校歌资源不可用，请检查资源清单；仍可暂不播放。")
		return
	if not _active(identity):
		if _same(identity): audio_loading = false
		return
	if not stream is AudioStream or stream.get_length() <= 0:
		audio_loading = false
		host.notify("校歌格式无法播放；仍可暂不播放。")
		return
	if is_instance_valid(song_player):
		song_player.stop()
		song_player.queue_free()
	var player := AudioStreamPlayer.new()
	audio = player
	song_player = player
	if not _music_lease.is_empty(): _music_lease.player = player
	player.stream = stream
	player.volume_db = linear_to_db(maxf(0.001, audio_volume))
	host.add_child(player)
	player.play()
	await host.get_tree().process_frame
	if not _active(identity) or not is_instance_valid(player) or audio != player:
		if is_instance_valid(player):
			player.stop()
			player.queue_free()
		if _same(identity): audio_loading = false
		return
	audio_loading = false
	if player.playing:
		await _complete()
	else:
		host.notify("校歌播放失败，请检查音频设备；仍可暂不播放。")

func _fade_audio(player: AudioStreamPlayer) -> void:
	if not is_instance_valid(player):
		return
	var fade := player.create_tween()
	fade.tween_property(player, "volume_db", -60.0, 0.35)
	fade.tween_callback(player.queue_free)

func _render_experiment() -> void:
	if state.status == "completed" and not review:
		host.label(_step_text(5), root)
		host.label("成绩只保存一次；复习不会覆盖成绩或发放星石。", root)
		_show_records(state.data.get("records", []))
		host.button("实验复习", root, _start_review)
		host.button("返回校园", root, host.close_panel)
		return
	var data: Dictionary = state.data
	host.label("实验复习 · 不更新原成绩" if review else _step_text(0), root)
	host.label(_step_text(clampi(int(state.get("step", 1)) - 1, 1, 4)), root)
	host.label("理想小角度模型。下方动画相位、实验计时及数据记录使用同一模型时间；4 倍演示加速不计墙钟时间。", root)
	view = PendulumView.new()
	view.length = float(data.get("length", 0.4))
	view.model_time = float(data.get("modelTime", 0.0))
	view.running = data.get("running", false)
	view.reduced_motion = host.reduced_motion
	root.add_child(view)
	var lengths := HBoxContainer.new()
	root.add_child(lengths)
	for length in LENGTHS:
		var chosen: float = length
		host.button("设置 %.2f m 并开始" % chosen, lengths, func(): await _start_length(chosen))
	var controls := HBoxContainer.new()
	root.add_child(controls)
	host.button("暂停并保存", controls, _pause_and_render)
	host.button("记录 10 周期", controls, _record)
	host.button("保存退出", controls, _save_exit)
	_show_records(data.get("records", []))
	if data.get("records", []).size() == 3:
		host.label(_step_text(3), root)
		host.label(_step_text(4), root)
		var correct: Array = data.get("answers", [false, false, false])
		for index in range(3):
			var question_index := index
			host.label(("✓ " if correct[index] else "") + str(index + 1) + ". " + str(QUESTIONS[index].prompt), root)
			for option_index in range(QUESTIONS[index].options.size()):
				var selected := option_index
				host.button(str(QUESTIONS[index].options[option_index]), root, func(): await _answer(question_index, selected))
		var feedback = data.get("feedback", null)
		if feedback is Dictionary:
			host.label(("回答正确。" if feedback.correct else "再试一次。") + str(feedback.explanation), root)
		if correct.all(func(item): return item):
			host.button("完成复习" if review else "保存实验结果 · 游戏内实验成绩 3.3", root, _finish_experiment)

func _show_records(records: Array) -> void:
	host.label("摆长 L (m)     10 周期总时间 (s)     周期 T (s)     计算 g (m/s²)", root)
	for record in records:
		host.label("%.2f                 %.4f                       %.4f               %.2f" % [record.length, record.totalTime, record.period, record.gravity], root)
	if records.is_empty():
		host.label("尚无测量记录。请选择摆长后启动装置。", root)

func _start_review() -> void:
	review = true
	state = {"status": "in_progress", "step": 1, "data": {"length": 0.4, "modelTime": 0.0, "running": false, "records": [], "answers": [false, false, false], "feedback": null}}
	_render()

func _start_length(length: float) -> void:
	var identity := _identity()
	if busy:
		return
	if is_instance_valid(view) and state.data.get("running", false):
		await _save_pause()
		if not _active(identity):
			return
		if not pending.is_empty():
			_render()
			return
	if review:
		if float(state.data.length) != length or float(state.data.modelTime) >= _duration(length):
			state.data.modelTime = 0.0
		state.data.length = length
		state.data.running = true
	else:
		await _send({"action": "start", "length": length})
	if _active(identity):
		_render()

func _duration(length: float) -> float:
	return TAU * sqrt(length / 9.8) * 10.0

func _pause_and_render() -> void:
	var identity := _identity()
	await _save_pause()
	if _active(identity):
		_render()

func _save_pause() -> void:
	if is_instance_valid(view) and state.get("status", "") != "completed":
		var time: float = view.model_time
		view.running = false
		if review:
			state.data.modelTime = time
			state.data.running = false
		elif state.data.get("running", false):
			await _send({"action": "pause", "modelTime": time})

func checkpoint() -> bool:
	if event_id.is_empty(): return true
	if owner_session != _session() or checkpointing: return false
	var identity := _identity()
	var model_time := closed_model_time
	var length := -1.0
	if is_instance_valid(view):
		model_time = view.model_time
		length = view.length
		view.running = false
	if is_instance_valid(audio): audio.stream_paused = true
	checkpointing = true
	var confirmed := await _checkpoint(identity,model_time,length)
	checkpointing = false
	return confirmed

func _checkpoint(identity: Dictionary, model_time: float, length: float) -> bool:
	while busy and _same(identity):
		await host.get_tree().process_frame
	if not _same(identity): return false
	if not pending.is_empty() and not await _request_pending(): return false
	if not _same(identity): return false
	if _kind() == "experiment" and not review and state.get("status","") == "in_progress" and state.data.get("running",false):
		var time := float(state.data.get("modelTime",0.0))
		if is_equal_approx(length,float(state.data.get("length",0.4))): time = maxf(time,model_time)
		return await _send({"action":"pause","modelTime":time})
	if _kind() == "dialogue" and state.get("status","") == "in_progress" and int(state.get("step",0)) >= definition.steps.size():
		return await _complete()
	return _same(identity) and pending.is_empty()

func _record() -> void:
	var identity := _identity()
	if busy or not is_instance_valid(view):
		return
	var length: float = view.length
	var time: float = view.model_time
	if time < _duration(length) - 0.001:
		host.notify("请先按演示时间完成 10 个周期。")
		return
	view.running = false
	if review:
		var records: Array = state.data.records.filter(func(item): return float(item.length) != length)
		records.append({"length": length, "totalTime": time, "period": time / 10.0, "gravity": 4.0 * PI * PI * length / pow(time / 10.0, 2)})
		records.sort_custom(func(a, b): return a.length < b.length)
		state.data.records = records
		state.data.modelTime = time
		state.data.running = false
	else:
		await _send({"action": "record", "length": length, "modelTime": time})
	if _active(identity):
		_render()

func _answer(question: int, answer: int) -> void:
	var identity := _identity()
	if review:
		var correct: bool = answer == QUESTIONS[question].answer
		if correct:
			state.data.answers[question] = true
		state.data.feedback = {"question": question, "correct": correct, "explanation": QUESTIONS[question].explanation}
	else:
		await _send({"action": "answer", "question": question, "answer": answer})
	if _active(identity):
		_render()

func _finish_experiment() -> void:
	var identity := _identity()
	if review:
		host.notify("实验复习已完成，原成绩保留。")
		host.close_panel()
	elif await _complete() and _active(identity):
		_render()

func _complete() -> bool:
	if state.get("status", "") == "completed":
		return true
	return await _send({"action": "complete"})

func _send(command: Dictionary) -> bool:
	if owner_session != _session():
		return false
	if busy:
		return false
	if not pending.is_empty():
		host.notify("请先重试尚未确认的操作。")
		return false
	var body := command.duplicate(true)
	body.operationId = host.api.new_operation_id()
	pending = body
	pending_event = event_id
	return await _request_pending()

func _retry() -> void:
	var identity := _identity()
	await _request_pending()
	if _active(identity):
		_render()
		await _try_autoplay()

func _request_pending() -> bool:
	if busy or pending.is_empty():
		return false
	var identity := _identity()
	var request := pending.duplicate(true)
	var request_event := pending_event
	busy = true
	var response: Dictionary = await host.api.call_api("eventAdvance", request, {"eventId": request_event})
	if not _same(identity):
		_discard_old_session(identity)
		return false
	busy = false
	if not response.get("ok", false):
		if response.get("code", "") == "SESSION_CHANGED":
			pending = {}
			pending_event = ""
			return false
		host.notify(_error(response))
		if int(response.get("status", 0)) >= 400 and int(response.get("status", 0)) < 500:
			pending = {}
			pending_event = ""
		if _active(identity): _render()
		return false
	state = response.data
	definition = state.data.get("definition", definition).duplicate(true)
	pending = {}
	pending_event = ""
	await host.refresh_save()
	if not _same(identity):
		_discard_old_session(identity)
		return false
	if closed and _kind() == "experiment" and state.status != "completed" and state.data.get("running", false):
		await _send({"action": "pause", "modelTime": maxf(float(state.data.get("modelTime", 0.0)), closed_model_time)})
	return _same(identity)

func _save_exit() -> void:
	var identity := _identity()
	await _save_pause()
	if not _active(identity):
		return
	if not pending.is_empty():
		_render()
		return
	host.close_panel()

func _panel_exiting(exiting_root: VBoxContainer) -> void:
	if closed or exiting_root != root:
		return
	closed = true
	if is_instance_valid(view):
		closed_model_time = view.model_time
	_reveal_dialogue()
	if is_instance_valid(audio):
		_fade_audio(audio)
		audio = null
	if owner_session != _session():
		return
	if _kind() == "dialogue" and state.get("status", "") == "in_progress" and int(state.get("step", 1)) >= definition.steps.size() and pending.is_empty():
		await _complete()
	elif _kind() == "experiment":
		await _save_pause()

func _hold_background_music() -> void:
	if _kind() != "audio" or not "music" in host or not is_instance_valid(host.music) or not _music_lease.is_empty(): return
	var controller: Node = host.music
	var reason := "event:" + str(root.get_instance_id())
	var lease := {"player":null}
	_music_lease = lease
	controller.suspend(reason)
	root.tree_exiting.connect(func():
		var fading: Variant = lease.player
		if is_instance_valid(fading):
			fading.tree_exiting.connect(func():
				if is_instance_valid(controller): controller.release(reason))
		elif is_instance_valid(controller): controller.release(reason))
