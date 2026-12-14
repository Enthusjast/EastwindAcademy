extends Control

const RuleNotes = preload("res://scripts/features/rule_notes.gd")

signal closed
var course_id = "physics"
var text_edit: TextEdit
var output: RichTextLabel
var status: Label
var consent: CheckBox
var devices: OptionButton
var meter: ProgressBar
var course_select: OptionButton
var record_button: Button
var pause_button: Button
var http: HTTPRequest
var task_kind = ""
var pending_text = ""
var pending_course = ""
var pending_course_id = ""
var player: AudioStreamPlayer
var playback: AudioStreamPlayer
var recorder: AudioEffectRecord
var bus = -1
var active = false
var paused = false
var elapsed = 0.0
var chunk_elapsed = 0.0
var chunks: Array[String] = []
var session_path = ""
var audio_path = ""
var file_dialog: FileDialog
var recording_label: Label
var tools_row: HBoxContainer
var endpoint_edit: LineEdit
var service_url := DEFAULT_SERVICE
var pending_upload := PackedByteArray()
var pending_boundary := ""
var retry_left := 0
const DEFAULT_SERVICE = "http://127.0.0.1:8765"
const MAX_BYTES = 100*1024*1024

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root = AppUI.column(12)
	AppUI.margin(self, 24).add_child(root)
	var head = AppUI.row()
	head.add_child(AppUI.expand(AppUI.label("课堂手记", 28)))
	head.add_child(AppUI.button("返回校园", _close))
	root.add_child(head)
	root.add_child(AppUI.paragraph("录音 / 导入 → 真实转写 → 人工校正 → 纪要与 5 道题。模型服务未配置时不会生成假结果。"))
	var top = AppUI.row()
	course_select = OptionButton.new()
	for c in Game.config.courses:
		course_select.add_item(c.title)
		if c.id == course_id:
			course_select.select(course_select.item_count-1)
	top.add_child(course_select)
	top.add_child(AppUI.button("检查语音服务", _health))
	top.add_child(AppUI.button("体验已审核示例", _demo))
	top.add_child(AppUI.button("已保存手记", _saved))
	root.add_child(top)
	# 服务地址可改：换机器 / 换端口 / 指向局域网里的识别服务时不用改代码
	var endpoint_row = AppUI.row(6)
	endpoint_row.add_child(AppUI.label("识别服务", 14, AppUI.MUTED))
	endpoint_edit = LineEdit.new()
	endpoint_edit.text = str(Game.state.get("settings", {}).get("asr_service", DEFAULT_SERVICE))
	endpoint_edit.placeholder_text = DEFAULT_SERVICE
	endpoint_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	endpoint_row.add_child(endpoint_edit)
	endpoint_row.add_child(AppUI.button("保存地址", _save_endpoint))
	root.add_child(endpoint_row)
	service_url = endpoint_edit.text.strip_edges().rstrip("/")
	if service_url.is_empty():
		service_url = DEFAULT_SERVICE
	var body = HSplitContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	var left = AppUI.column(10)
	left.custom_minimum_size.x = 480
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(left)
	var right = AppUI.column(10)
	right.custom_minimum_size.x = 440
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	devices = OptionButton.new()
	for device in AudioServer.get_input_device_list():
		devices.add_item(device)
	left.add_child(devices)
	var controls = AppUI.row(6)
	record_button = AppUI.button("开始录音", _record)
	pause_button = AppUI.button("暂停", _pause)
	pause_button.disabled = true
	controls.add_child(record_button)
	controls.add_child(pause_button)
	controls.add_child(AppUI.button("结束保存", _stop))
	controls.add_child(AppUI.button("取消录音", _cancel_recording))
	left.add_child(controls)
	recording_label = AppUI.label("麦克风仅在点击录音后启用 · 单段上限 30 分钟", 13, AppUI.MUTED)
	left.add_child(recording_label)
	meter = ProgressBar.new()
	meter.custom_minimum_size.y = 6
	meter.show_percentage = false
	left.add_child(meter)
	var files = AppUI.row(6)
	files.add_child(AppUI.button("导入 WAV", func(): file_dialog.popup_centered_ratio(0.7)))
	files.add_child(AppUI.button("试听音频", _listen))
	files.add_child(AppUI.button("开始真实转写", _transcribe))
	left.add_child(files)
	left.add_child(AppUI.label("转写文本 / 可粘贴并校正", 16, AppUI.MINT))
	text_edit = TextEdit.new()
	text_edit.placeholder_text = "也可直接粘贴课堂转写。生成题目前请核对识别错误。\n示例课程与真实模型输出始终分开标注。"
	text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_edit.custom_minimum_size.y = 180
	left.add_child(text_edit)
	consent = CheckBox.new()
	consent.text = "同意本次将所选音频 / 文本发送给已配置模型服务"
	consent.add_theme_font_size_override("font_size", 13)
	left.add_child(consent)
	tools_row = AppUI.row()
	tools_row.add_child(AppUI.button("生成真实纪要与题目", _generate))
	tools_row.add_child(AppUI.button("本地规则生成 · 不调用模型", _local_generate))
	tools_row.add_child(AppUI.button("取消请求", _cancel_request))
	left.add_child(tools_row)
	right.add_child(AppUI.label("知识点与来源", 18, AppUI.MINT))
	output = RichTextLabel.new()
	output.bbcode_enabled = false
	output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output.text = "尚未生成纪要\n\n1. 选择课程，录音或导入 WAV。\n2. 启动本地语音服务并配置模型。\n3. 勾选本次发送授权，开始转写。\n4. 校正文本后生成纪要。\n\n没有模型密钥也可以体验审核示例；不会显示为真实 AI 识别。\n\n录音每 10 秒保存一次片段；退出页面会停止采集。"
	right.add_child(output)
	status = AppUI.paragraph("服务地址：127.0.0.1:8765 · 当前未检查", 14, AppUI.GOLD)
	root.add_child(status)
	http = HTTPRequest.new()
	http.timeout = 180
	http.body_size_limit = 5*1024*1024
	add_child(http)
	http.request_completed.connect(_response)
	player = AudioStreamPlayer.new()
	player.stream = AudioStreamMicrophone.new()
	add_child(player)
	playback = AudioStreamPlayer.new()
	add_child(playback)
	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.wav ; PCM WAV 音频"])
	file_dialog.file_selected.connect(_select_audio)
	add_child(file_dialog)
	bus = AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "NotesCapture")
	AudioServer.set_bus_mute(bus, true)
	recorder = AudioEffectRecord.new()
	recorder.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(bus, recorder)
	player.bus = "NotesCapture"

func _process(delta: float) -> void:
	if not active or paused:
		return
	elapsed += delta
	chunk_elapsed += delta
	var db = AudioServer.get_bus_peak_volume_left_db(bus, 0)
	meter.value = clampf(db_to_linear(db)*100, 0, 100)
	recording_label.text = "● 录音中 %02d:%02d · 16 kHz 单声道 · 每 10 秒落盘" % [int(elapsed)/60, int(elapsed)%60]
	if chunk_elapsed >= 10:
		_flush_chunk()
		recorder.set_recording_active(true)
	if elapsed >= 1800:
		_stop()
		status.text = "已达到 30 分钟上限，录音已保存。"

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and active and not paused:
		_pause()
		if is_instance_valid(status):
			status.text = "窗口失去焦点，已暂停录音并保存片段。"

func _record() -> void:
	if active:
		return
	if devices.item_count == 0:
		status.text = "没有检测到麦克风。可导入 WAV 或粘贴文本。"
		return
	AudioServer.input_device = devices.get_item_text(devices.selected)
	elapsed = 0
	chunk_elapsed = 0
	chunks.clear()
	session_path = "user://recordings/" + str(Time.get_unix_time_from_system()).replace(".", "_")
	DirAccess.make_dir_recursive_absolute(session_path)
	active = true
	paused = false
	playback.stop()
	player.play()
	recorder.set_recording_active(true)
	record_button.disabled = true
	pause_button.disabled = false
	pause_button.text = "暂停"
	status.text = "正在采集。若电平始终为零，请检查 Windows 麦克风隐私设置、设备连接或静音。"

func _flush_chunk() -> void:
	if not recorder.is_recording_active():
		return
	recorder.set_recording_active(false)
	var audio = recorder.get_recording()
	chunk_elapsed = 0
	if audio == null or audio.data.is_empty():
		return
	var channels = 2 if audio.stereo else 1
	var frames = audio.data.size() / (2*channels)
	var out_frames = int(float(frames)*16000.0/audio.mix_rate)
	var pcm = PackedByteArray()
	pcm.resize(out_frames*2)
	for i in range(out_frames):
		var frame = mini(int(float(i)*audio.mix_rate/16000.0), frames-1)
		var sample = int(audio.data.decode_s16(frame*2*channels))
		if channels == 2:
			sample = (sample + int(audio.data.decode_s16(frame*4+2)))/2
		pcm.encode_s16(i*2, sample)
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 16000
	wav.stereo = false
	wav.data = pcm
	var path = session_path + "/chunk_%04d.wav" % chunks.size()
	if wav.save_to_wav(path) == OK:
		chunks.append(path)
	else:
		status.text = "录音片段保存失败，请检查磁盘权限与空间。"

func _pause() -> void:
	if not active:
		return
	if paused:
		player.play()
		recorder.set_recording_active(true)
		paused = false
		pause_button.text = "暂停"
	else:
		_flush_chunk()
		player.stop()
		paused = true
		pause_button.text = "继续"
		recording_label.text = "已暂停 · 已保存 %d 段" % chunks.size()

func _stop() -> void:
	if not active:
		return
	_flush_chunk()
	player.stop()
	active = false
	paused = false
	record_button.disabled = false
	pause_button.disabled = true
	var pcm = PackedByteArray()
	for path in chunks:
		var segment = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(path))
		if segment:
			pcm.append_array(segment.data)
	if pcm.is_empty():
		status.text = "未采集到音频。请检查 Windows 权限与录音设备；也可导入文件。"
		return
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 16000
	wav.data = pcm
	wav.stereo = false
	audio_path = session_path + "/recording.wav"
	var err = wav.save_to_wav(audio_path)
	if err != OK:
		status.text = "合并录音失败；已保存片段仍在 " + ProjectSettings.globalize_path(session_path)
		return
	recording_label.text = "已保存 %.1f 秒音频 · 可试听或转写" % elapsed
	status.text = ProjectSettings.globalize_path(audio_path)
	Game.state["last_recording"] = audio_path
	Game.save()

func _cancel_recording() -> void:
	if active:
		recorder.set_recording_active(false)
		player.stop()
		active = false
		paused = false
		record_button.disabled = false
		pause_button.disabled = true
	status.text = "已取消采集，未发送任何音频。已落盘片段保留在本机，可从设置打开存档目录删除。"

func _select_audio(path: String) -> void:
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_BYTES:
		status.text = "无法读取文件或超过 100 MB 限制。"
		return
	var wav = AudioStreamWAV.load_from_file(path)
	if wav == null or wav.get_length() > 1800 or wav.get_length() <= 0:
		status.text = "请选择有效且不超过 30 分钟的 PCM WAV。"
		return
	audio_path = path
	status.text = "已选择：" + path.get_file() + " · %.1f 秒" % wav.get_length()

func _listen() -> void:
	if active:
		status.text = "请先结束录音，再试听。"
		return
	if audio_path.is_empty():
		audio_path = Game.state.get("last_recording", "")
	if audio_path.is_empty():
		status.text = "请先录音或导入 WAV。"
		return
	playback.stream = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(audio_path))
	if playback.stream:
		playback.play()

func _request(kind: String, path: String, payload: Dictionary = {}) -> void:
	if not task_kind.is_empty():
		status.text = "已有请求处理中，请等待或取消。"
		return
	task_kind = kind
	var err: int
	if kind == "health":
		err = http.request(service_url+path)
	else:
		err = http.request(service_url+path, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		task_kind = ""
		status.text = "请求无法启动：" + error_string(err)
	else:
		status.text = "正在检查服务…" if kind == "health" else "正在生成真实纪要，请稍候…"

func _health() -> void:
	_request("health", "/health")

func _generate() -> void:
	if not consent.button_pressed:
		status.text = "请先确认本次向模型服务发送文本的授权。"
		return
	if text_edit.text.strip_edges().length() < 20:
		status.text = "请提供至少 20 字的课堂转写。"
		return
	if not task_kind.is_empty():
		return
	pending_text = text_edit.text
	var c = Game.config.courses[course_select.selected]
	pending_course = c.title
	pending_course_id = c.id
	_request("notes", "/v1/notes", {"text":pending_text,"course":pending_course,"consent":true})

## 无模型服务时的降级路径：只对用户校正后的文本做字面抽句/填空，
## 结果标注 local_rules_v1，不冒充 AI 识别。
func _local_generate() -> void:
	if text_edit.text.strip_edges().length() < 20:
		status.text = "请提供至少 20 字的课堂转写。"
		return
	var c = Game.config.courses[course_select.selected]
	var note: Dictionary = RuleNotes.build(str(c.title), text_edit.text)
	if note.has("error"):
		status.text = str(note.error)
		return
	note["course_id"] = c.id
	Game.state.notes.push_front(note)
	Game.state.guided = true
	Game.save()
	_show_note(note)
	status.text = "已用本地规则生成 5 题（未调用语音/语言模型）。题目只做字面填空与真假判断，请自行核对。"


func _transcribe() -> void:
	if not task_kind.is_empty():
		return
	if not consent.button_pressed:
		status.text = "请先确认本次向语音识别服务发送音频的授权。"
		return
	if active:
		_stop()
	if audio_path.is_empty() or not FileAccess.file_exists(audio_path):
		status.text = "请先录音或导入 WAV。"
		return
	var data = FileAccess.get_file_as_bytes(audio_path)
	if data.size() > MAX_BYTES:
		status.text = "文件超过 100 MB。"
		return
	var boundary = "Startrail" + str(Time.get_ticks_usec())
	var bytes = ("--"+boundary+"\r\nContent-Disposition: form-data; name=\"consent\"\r\n\r\ntrue\r\n--"+boundary+"\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"classroom.wav\"\r\nContent-Type: audio/wav\r\n\r\n").to_utf8_buffer()
	bytes.append_array(data)
	bytes.append_array(("\r\n--"+boundary+"--\r\n").to_utf8_buffer())
	task_kind = "transcribe"
	pending_upload = bytes
	pending_boundary = boundary
	retry_left = 1
	var err = http.request_raw(service_url+"/v1/transcribe", PackedStringArray(["Content-Type: multipart/form-data; boundary="+boundary]), HTTPClient.METHOD_POST, bytes)
	if err != OK:
		task_kind = ""
		status.text = "上传未启动：" + error_string(err)
	else:
		status.text = "正在上传并识别真实音频…"

## 服务地址写进设置，下次打开沿用；只允许 http(s)，避免误填本地路径。
func _save_endpoint() -> void:
	var value := endpoint_edit.text.strip_edges().rstrip("/")
	if not (value.begins_with("http://") or value.begins_with("https://")):
		status.text = "服务地址需要以 http:// 或 https:// 开头。"
		return
	service_url = value
	if not Game.state.get("settings", {}) is Dictionary:
		Game.state["settings"] = {}
	Game.state.settings["asr_service"] = value
	Game.save()
	status.text = "识别服务地址已保存：" + value


func _response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var kind = task_kind
	task_kind = ""
	if result != HTTPRequest.RESULT_SUCCESS:
		# 长录音上传偶发超时：同一份字节自动重试一次，避免用户重录
		if kind == "transcribe" and retry_left > 0 and not pending_upload.is_empty():
			retry_left -= 1
			var retry_err = http.request_raw(service_url+"/v1/transcribe",
				PackedStringArray(["Content-Type: multipart/form-data; boundary="+pending_boundary]),
				HTTPClient.METHOD_POST, pending_upload)
			if retry_err == OK:
				task_kind = "transcribe"
				status.text = "上传中断，正在自动重试一次…"
				return
		status.text = "无法连接或请求超时。请启动 backend 服务；现有文本与录音已保留。"
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary:
		status.text = "服务返回了无法解析的数据。"
		return
	if code < 200 or code >= 300:
		status.text = "服务未完成（%d）：%s" % [code, str(data.get("detail", data)).left(320)]
		return
	if kind == "health":
		status.text = "本地服务在线 · ASR %s · 文本模型 %s" % ["已配置" if data.get("asr_configured",false) else "未配置", "已配置" if data.get("llm_configured",false) else "未配置"]
	elif kind == "transcribe":
		text_edit.text = str(data.get("text", ""))
		status.text = "真实转写完成。请校正文本，再生成纪要。"
		output.text = "真实语音识别结果\n\n" + text_edit.text
	elif kind == "notes":
		if text_edit.text != pending_text:
			status.text = "请求期间文本已修改，旧版本结果未入库。请基于当前文本重新生成。"
			return
		data["course_id"] = pending_course_id
		data["source_text"] = pending_text
		if not data.get("questions") is Array or data.questions.size() != 5:
			status.text = "返回题目未通过数量校验，未保存。"
			return
		Game.state.notes.push_front(data)
		Game.state.guided = true
		Game.save()
		_show_note(data)
		status.text = "真实纪要与 5 题已保存。到对应教学楼选择这份资料即可答题。"

func _show_note(note: Dictionary) -> void:
	output.text = str(note.get("title", "课堂纪要")) + "\n" + str(note.get("generated_by", "")) + "\n\n" + str(note.get("summary", "")) + "\n\n"
	for point in note.get("key_points", []):
		if point is Dictionary:
			output.text += "• " + str(point.get("text", "")) + "\n依据：" + str(point.get("source", "")) + "\n\n"
	output.text += "\n题目预览\n"
	for q in note.get("questions", []):
		output.text += "\n" + str(q.get("question", "")) + "\n依据：" + str(q.get("source", "")) + "\n"

func _demo() -> void:
	var c = Game.config.courses[course_select.selected]
	text_edit.text = c.summary
	var note = {"title":c.title+" · 审核示例","summary":c.summary,"course_id":c.id,"questions":c.questions.duplicate(true),"key_points":[],"generated_by":"demo_reviewed","source_text":c.summary}
	Game.state.guided = true
	Game.save()
	_show_note(note)
	status.text = "已打开预置审核示例，未调用 AI。引导已完成，首次通过教学楼答题可领新手星石。"

func _saved() -> void:
	if Game.state.notes.is_empty():
		output.text = "尚无真实模型生成的已保存手记。示例课程始终可以从教学楼进入。"
		return
	var dialog = AcceptDialog.new()
	dialog.title = "本地手记 · 删除后无法在游戏中恢复"
	dialog.min_size = Vector2i(700,400)
	var list = AppUI.column()
	for note in Game.state.notes.duplicate():
		var row = AppUI.row()
		row.add_child(AppUI.expand(AppUI.button(str(note.get("title", "课堂纪要")), func():
			_show_note(note)
			text_edit.text = note.get("source_text", "")
			dialog.hide()
		)))
		row.add_child(AppUI.button("删除", func():
			Game.state.notes.erase(note)
			Game.save()
			row.queue_free()
			output.text = "手记已从当前本地存档删除。历史备份可能仍包含旧记录。"
		))
		list.add_child(row)
	dialog.add_child(list)
	add_child(dialog)
	dialog.popup_centered()

func _cancel_request() -> void:
	http.cancel_request()
	task_kind = ""
	status.text = "已取消客户端等待。已发出的模型请求可能仍在服务端完成；不会保存迟到结果。"

func _close() -> void:
	_stop()
	_cancel_request()
	closed.emit()

func _exit_tree() -> void:
	if is_instance_valid(recorder):
		recorder.set_recording_active(false)
	if is_instance_valid(player):
		player.stop()
	if bus >= 0 and bus < AudioServer.bus_count:
		AudioServer.remove_bus(bus)
