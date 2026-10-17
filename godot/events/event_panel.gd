extends RefCounted
## Host contract: api, open_panel, label, button, notify, refresh_save, close_panel.
const PendulumView = preload("res://events/pendulum_view.gd")
const DIALOGUE := "你也听说了那个投蓝手的故事? 这里有很多传奇."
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
var closed := true
var review := false
var pending: Dictionary = {}
var pending_event := ""
var dialogue_label: Label
var dialogue_tween: Tween
var closed_model_time := 0.0
static var song_player: AudioStreamPlayer

func _init(panel_host) -> void:
	host = panel_host

func open(next_event_id: String) -> void:
	if busy:
		return
	if not pending.is_empty() and pending_event != next_event_id:
		host.notify("先恢复上次尚未确认的探索操作，完成后可前往其他地点。")
		next_event_id = pending_event
	if not closed:
		await _save_pause()
		if is_instance_valid(audio):
			_fade_audio(audio)
			audio = null
		host.close_panel()
	event_id = next_event_id
	review = false
	closed = false
	var title: String = {"tunnel": "东区与中区连接隧道", "youth": "少年班学院楼", "pendulum": "第一教学楼 · 单摆实验"}.get(event_id, "校园奇遇")
	root = host.open_panel(title)
	root.tree_exiting.connect(_panel_exiting.bind(root))
	host.label("正在读取探索进度…", root)
	busy = true
	var response: Dictionary = await host.api.call_api("eventGet", {}, {"eventId": event_id})
	busy = false
	if closed:
		return
	if not response.get("ok", false):
		host.notify(_error(response))
		host.button("重新读取探索进度", root, func(): await open(event_id))
		return
	state = response.data
	if state.status == "undiscovered":
		await _send({"action": "start"})
		if closed:
			return
	elif event_id == "pendulum" and state.status != "completed" and state.data.get("running", false):
		# A recovered experiment resumes paused at its last acknowledged model time.
		await _send({"action": "pause", "modelTime": float(state.data.get("modelTime", 0.0))})
	_render()

func _error(response: Dictionary) -> String:
	var error = response.get("error", "网络请求失败")
	return str(error.get("message", "网络请求失败")) if error is Dictionary else str(error)

func _clear() -> void:
	if is_instance_valid(dialogue_tween):
		dialogue_tween.kill()
	if is_instance_valid(audio):
		_fade_audio(audio)
		audio = null
	view = null
	for child in root.get_children():
		root.remove_child(child)
		child.queue_free()

func _render() -> void:
	if closed or not is_instance_valid(root):
		return
	_clear()
	if not pending.is_empty() and pending_event == event_id:
		host.label("上次操作尚未确认，重试将沿用同一操作编号。", root)
		host.button("重试上次操作", root, _retry)
	if event_id == "youth":
		_render_dialogue()
	elif event_id == "tunnel":
		_render_tunnel()
	else:
		_render_experiment()

func _render_dialogue() -> void:
	host.label("校园剧情 · 关闭后写入探索日志，可随时回看。", root)
	dialogue_label = host.label(DIALOGUE, root)
	dialogue_label.mouse_filter = Control.MOUSE_FILTER_STOP
	dialogue_label.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_reveal_dialogue())
	dialogue_label.visible_characters = 0 if not host.reduced_motion else -1
	if not host.reduced_motion:
		dialogue_tween = dialogue_label.create_tween()
		dialogue_tween.tween_property(dialogue_label, "visible_characters", DIALOGUE.length(), DIALOGUE.length() * 0.045)
	host.button("显示整句", root, _reveal_dialogue)
	host.button("继续 · 记入探索日志", root, _finish_dialogue)
	host.button("关闭并保存", root, _finish_dialogue)

func _reveal_dialogue() -> void:
	if is_instance_valid(dialogue_tween):
		dialogue_tween.kill()
	if is_instance_valid(dialogue_label):
		dialogue_label.visible_characters = -1

func _finish_dialogue() -> void:
	_reveal_dialogue()
	if await _complete():
		host.close_panel()

func _render_tunnel() -> void:
	var title = host.label("《永恒的东风》", root)
	if not host.reduced_motion:
		title.modulate.a = 0.0
		title.create_tween().tween_property(title, "modulate:a", 1.0, 0.5)
	var song = host.content.get("audio", {}).get("schoolSong", null)
	if song == null or str(song).is_empty():
		host.label("校歌音源待配置。仍可继续探索；本项正式音频尚未验收。", root)
	else:
		host.button("播放校歌", root, func(): await _play_song(str(song)))
		host.button("暂停 / 继续", root, func():
			if is_instance_valid(audio):
				audio.stream_paused = not audio.stream_paused)
		var volume := HSlider.new()
		volume.min_value = 0
		volume.max_value = 1
		volume.step = 0.05
		volume.value = 0.65
		volume.value_changed.connect(func(value):
			if is_instance_valid(audio):
				audio.volume_db = linear_to_db(maxf(0.001, value)))
		host.label("校歌音量", root)
		root.add_child(volume)
	host.button("暂不播放 · 记录首访并离开" if state.status != "completed" else "离开隧道", root, func():
		if await _complete():
			host.close_panel())
	host.label("后续仅通过 E 或点击主动重听。纪念记录不要求听完整曲。", root)

func _play_song(path: String) -> void:
	if is_instance_valid(audio):
		audio.stream_paused = false
		return
	if AudioServer.get_output_device_list().is_empty() or AudioServer.get_output_device() == "Dummy":
		host.notify("没有可用音频输出，可选择暂不播放后继续探索。")
		return
	var stream: AudioStream
	if path.begins_with("res://") and ResourceLoader.exists(path):
		stream = load(path)
	elif "assets" in host and is_instance_valid(host.assets):
		var spec: Dictionary = host.assets.definition(path)
		if spec.get("type", "") != "audio":
			host.notify("校歌资源清单待配置；仍可暂不播放。")
			return
		var bytes: PackedByteArray = await host.assets.get_bytes(path)
		if closed or bytes.is_empty():
			return
		match str(spec.get("path", "")).get_extension().to_lower():
			"ogg": stream = AudioStreamOggVorbis.load_from_buffer(bytes)
			"wav": stream = AudioStreamWAV.load_from_buffer(bytes)
			"mp3":
				var mp3 := AudioStreamMP3.new()
				mp3.data = bytes
				stream = mp3
	else:
		host.notify("校歌资源不可用，请检查资源清单；仍可暂不播放。")
		return
	if not stream is AudioStream:
		host.notify("校歌格式无法播放；仍可暂不播放。")
		return
	if is_instance_valid(song_player):
		song_player.stop()
		song_player.queue_free()
	audio = AudioStreamPlayer.new()
	song_player = audio
	audio.stream = stream
	audio.volume_db = linear_to_db(0.65)
	host.add_child(audio)
	audio.play()
	await host.get_tree().process_frame
	if is_instance_valid(audio) and audio.playing:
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
		host.label("实验完成 · 游戏内实验成绩 3.3", root)
		host.label("这是独立的游戏记录，不代表真实课程 GPA。成绩只保存一次；复习不会覆盖成绩或发放星石。", root)
		_show_records(state.data.get("records", []))
		host.button("实验复习", root, _start_review)
		host.button("返回校园", root, host.close_panel)
		return
	var data: Dictionary = state.data
	host.label("实验复习 · 不更新原成绩" if review else "认识装置：依次设置 0.40 / 0.60 / 0.80 米，每组测 10 个周期，再完成三道问题。可暂停保存退出。", root)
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
	host.button("暂停并保存", controls, func():
		await _save_pause()
		_render())
	host.button("记录 10 周期", controls, _record)
	host.button("保存退出", controls, _save_exit)
	_show_records(data.get("records", []))
	if data.get("records", []).size() == 3:
		host.label("比较结果：摆长越长，周期越长。请完成以下三题；答错可看解析并重答。", root)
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
	if busy:
		return
	if is_instance_valid(view) and state.data.get("running", false):
		await _save_pause()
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
	_render()

func _duration(length: float) -> float:
	return TAU * sqrt(length / 9.8) * 10.0

func _save_pause() -> void:
	if is_instance_valid(view) and state.get("status", "") != "completed":
		var time: float = view.model_time
		view.running = false
		if review:
			state.data.modelTime = time
			state.data.running = false
		elif state.data.get("running", false):
			await _send({"action": "pause", "modelTime": time})

func _record() -> void:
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
	_render()

func _answer(question: int, answer: int) -> void:
	if review:
		var correct: bool = answer == QUESTIONS[question].answer
		if correct:
			state.data.answers[question] = true
		state.data.feedback = {"question": question, "correct": correct, "explanation": QUESTIONS[question].explanation}
	else:
		await _send({"action": "answer", "question": question, "answer": answer})
	_render()

func _finish_experiment() -> void:
	if review:
		host.notify("实验复习已完成，原成绩保留。")
		host.close_panel()
	elif await _complete():
		_render()

func _complete() -> bool:
	if state.get("status", "") == "completed":
		return true
	return await _send({"action": "complete"})

func _send(command: Dictionary) -> bool:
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
	await _request_pending()
	_render()

func _request_pending() -> bool:
	if busy or pending.is_empty():
		return false
	busy = true
	var response: Dictionary = await host.api.call_api("eventAdvance", pending, {"eventId": pending_event})
	busy = false
	if not response.get("ok", false):
		host.notify(_error(response))
		# A definite client error did not commit; allow a corrected operation.
		if int(response.get("status", 0)) >= 400 and int(response.get("status", 0)) < 500:
			pending = {}
			pending_event = ""
		return false
	state = response.data
	pending = {}
	pending_event = ""
	await host.refresh_save()
	if closed and event_id == "pendulum" and state.status != "completed" and state.data.get("running", false):
		await _send({"action": "pause", "modelTime": maxf(float(state.data.get("modelTime", 0.0)), closed_model_time)})
	return true

func _save_exit() -> void:
	await _save_pause()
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
	if event_id == "youth" and state.get("status", "") == "in_progress" and pending.is_empty():
		await _complete()
	elif event_id == "pendulum":
		await _save_pause()
