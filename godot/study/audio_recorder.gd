extends Node
## Streams small microphone chunks to disk; a full recording is never kept in RAM.
signal changed(seconds: float, peak: float)
signal finished(path: String, reason: String)
const TARGET_RATE := 16000
const MAX_SAMPLES := TARGET_RATE * 1800
var active := false
var file_path := ""
var _file: FileAccess
var _player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _bus := -1
var _samples := 0
var _phase := 0.0
var _sum := 0.0
var _count := 0
var _mix_rate := 48000.0
var _devices := PackedStringArray()
var _poll_elapsed := 0.0

func start_recording() -> String:
	if active:
		return "已经在录音"
	_devices = AudioServer.get_input_device_list()
	if _devices.is_empty():
		return "没有可用麦克风，请检查系统隐私设置；仍可导入音频或粘贴文字。"
	DirAccess.make_dir_recursive_absolute("user://recordings")
	file_path = "user://recordings/lecture_%s.wav" % Time.get_ticks_usec()
	_file = FileAccess.open(file_path, FileAccess.WRITE)
	if _file == null:
		return "无法创建录音文件"
	_samples = 0
	_phase = 0.0
	_sum = 0.0
	_count = 0
	_mix_rate = AudioServer.get_mix_rate()
	_write_header(0)
	AudioServer.add_bus()
	_bus = AudioServer.bus_count - 1
	AudioServer.set_bus_name(_bus, "EastwindMic_%s" % get_instance_id())
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(_bus, _capture)
	AudioServer.set_bus_mute(_bus, true)
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = AudioServer.get_bus_name(_bus)
	add_child(_player)
	active = true
	_player.play()
	return ""

func _process(delta: float) -> void:
	if not active:
		return
	if delta > 2.0:
		stop_recording("录音因系统暂停而停止，已有片段已保存。")
		return
	if _capture.get_discarded_frames() > 0:
		stop_recording("录音缓冲溢出，已保存现有片段，请继续录制新文件。")
		return
	_drain()
	_poll_elapsed += delta
	if _poll_elapsed >= 1.0:
		_poll_elapsed = 0.0
		var devices := AudioServer.get_input_device_list()
		if devices.is_empty() or devices != _devices:
			stop_recording("麦克风设备发生变化，已有录音已保存。")
	if _samples >= MAX_SAMPLES:
		stop_recording("已达到30分钟上限，录音已保存。")

func _drain() -> void:
	if _capture == null or _file == null:
		return
	var available := _capture.get_frames_available()
	# Drain the current snapshot in bounded chunks. A delayed frame can leave more
	# than 8192 samples in the capture ring; a single read loses that tail on stop.
	while available > 0 and _samples < MAX_SAMPLES:
		var frames := _capture.get_buffer(mini(available, 8192))
		if frames.is_empty(): break
		available -= frames.size()
		_write_frames(frames)

func _write_frames(frames: PackedVector2Array) -> void:
	var chunk := PackedByteArray()
	var peak := 0.0
	for frame in frames:
		if _samples >= MAX_SAMPLES:
			break
		var mono := clampf((frame.x + frame.y) * 0.5, -1.0, 1.0)
		peak = maxf(peak, absf(mono))
		_sum += mono
		_count += 1
		_phase += TARGET_RATE
		if _phase >= _mix_rate:
			var value := int(clampf(_sum / _count, -1.0, 1.0) * 32767.0)
			while _phase >= _mix_rate and _samples < MAX_SAMPLES:
				_phase -= _mix_rate
				chunk.append(value & 255)
				chunk.append((value >> 8) & 255)
				_samples += 1
			_sum = 0.0
			_count = 0
	_file.store_buffer(chunk)
	_file.flush()
	changed.emit(float(_samples) / TARGET_RATE, peak)

func stop_recording(reason: String = "已停止，试听后可主动上传。") -> void:
	if not active:
		return
	active = false
	_player.stop()
	_drain()
	_player.queue_free()
	_player = null
	AudioServer.remove_bus(_bus)
	_bus = -1
	_capture = null
	_write_header(_samples * 2)
	_file.close()
	_file = null
	finished.emit(file_path, reason)

func cancel_recording() -> void:
	if active:
		stop_recording("录音已取消")
	if not file_path.is_empty():
		DirAccess.remove_absolute(file_path)
	file_path = ""

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and active:
		stop_recording("应用失去焦点，录音已暂停并保存；回到窗口后可试听。")

func _exit_tree() -> void:
	if active:
		stop_recording("页面关闭，已有录音已保存。")

func _write_header(bytes: int) -> void:
	_file.seek(0)
	_file.store_buffer("RIFF".to_ascii_buffer())
	_file.store_32(36 + bytes)
	_file.store_buffer("WAVEfmt ".to_ascii_buffer())
	_file.store_32(16)
	_file.store_16(1)
	_file.store_16(1)
	_file.store_32(TARGET_RATE)
	_file.store_32(TARGET_RATE * 2)
	_file.store_16(2)
	_file.store_16(16)
	_file.store_buffer("data".to_ascii_buffer())
	_file.store_32(bytes)
	_file.seek_end()
