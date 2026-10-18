extends SceneTree
const Recorder = preload("res://study/audio_recorder.gd")
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for rate in [8000, 16000, 44100, 48000]:
		var recorder = Recorder.new()
		recorder._mix_rate = float(rate)
		var path := "user://recorder_smoke_%s.wav" % rate
		recorder._file = FileAccess.open(path, FileAccess.WRITE)
		recorder._write_header(0)
		var frames := PackedVector2Array()
		frames.resize(rate)
		frames.fill(Vector2(0.5, 0.5))
		# Chunk boundaries deliberately do not divide the source sample rate.
		for start in range(0, rate, 733):
			recorder._write_frames(frames.slice(start, mini(start + 733, rate)))
		assert(recorder._samples == 16000, "one second must contain 16000 mono PCM samples")
		recorder._write_header(recorder._samples * 2)
		recorder._file.close()
		recorder._file = null
		var file := FileAccess.open(path, FileAccess.READ)
		assert(file.get_length() == 32044)
		file.seek(22)
		assert(file.get_16() == 1, "must be mono")
		assert(file.get_32() == 16000, "must be 16kHz")
		assert(file.get_32() == 32000)
		assert(file.get_16() == 2)
		assert(file.get_16() == 16, "must use 16bit PCM")
		file.seek(44)
		assert(file.get_16() == 16383, "stereo must be mixed to mono")
		file.close()
		DirAccess.remove_absolute(path)
		recorder.free()
	for action in ["stop", "focus_out", "process"]:
		if not await _buffered_capture(action):
			quit(1)
			return
	print("RECORDER_SMOKE_PASS: 8/16/44.1/48kHz mono PCM; complete buffered tail on stop/focus loss and process; synthetic audio only")
	quit(0)

func _buffered_capture(action: String) -> bool:
	# Exercise the real mixer and AudioEffectCapture without opening a microphone.
	# A single read of 8192 frames would discard the rest of this half-second ring.
	var recorder = Recorder.new()
	root.add_child(recorder)
	recorder.set_process(false)
	recorder._mix_rate = AudioServer.get_mix_rate()
	recorder.file_path = "user://recorder_tail_%s.wav" % action
	recorder._file = FileAccess.open(recorder.file_path, FileAccess.WRITE)
	recorder._write_header(0)
	AudioServer.add_bus()
	recorder._bus = AudioServer.bus_count - 1
	var bus_name := "RecorderTail_%s" % recorder.get_instance_id()
	AudioServer.set_bus_name(recorder._bus, bus_name)
	AudioServer.set_bus_mute(recorder._bus, true)
	recorder._capture = AudioEffectCapture.new()
	recorder._capture.buffer_length = 0.5
	AudioServer.add_bus_effect(recorder._bus, recorder._capture)
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = int(recorder._mix_rate)
	var data := PackedByteArray()
	data.resize(tone.mix_rate * 2)
	for i in tone.mix_rate: data.encode_s16(i * 2, 8192)
	tone.data = data
	recorder._player = AudioStreamPlayer.new()
	recorder._player.bus = bus_name
	recorder._player.stream = tone
	recorder.add_child(recorder._player)
	recorder._player.play()
	var available := 0
	for attempt in 100:
		await create_timer(0.01).timeout
		available = recorder._capture.get_frames_available()
		if available > 8192: break
	var failure := ""
	if available <= 8192:
		failure = "synthetic mixer did not fill a multi-chunk capture buffer"
	var expected := floori(available * 16000.0 / recorder._mix_rate)
	recorder.active = true
	var finished: Array = []
	recorder.finished.connect(func(path: String, reason: String): finished.append({"path":path,"reason":reason}))
	if action == "focus_out":
		recorder.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	elif action == "process":
		recorder._process(0.01)
		if recorder._samples < expected: failure = "process left buffered capture frames unread"
		recorder.stop_recording()
	else:
		recorder.stop_recording()
	# Double-stop must neither emit twice nor damage the completed WAV.
	recorder.stop_recording()
	if recorder._samples < expected: failure = "buffered tail lost: expected >=%s samples, saved %s" % [expected,recorder._samples]
	if recorder.active or finished.size() != 1: failure = "recording did not finish exactly once"
	if action == "focus_out" and not str(finished[0].reason).contains("失去焦点"):
		failure = "focus-loss reason was not preserved"
	var file := FileAccess.open(recorder.file_path, FileAccess.READ)
	if file.get_length() != 44 + recorder._samples * 2: failure = "WAV length mismatch"
	file.seek(40)
	if file.get_32() != recorder._samples * 2: failure = "WAV data size was not finalized"
	file.seek(44)
	var pcm := file.get_buffer(file.get_length() - 44)
	if pcm.count(0) == pcm.size(): failure = "synthetic signal was not captured"
	file.close()
	DirAccess.remove_absolute(recorder.file_path)
	print("RECORDER_TAIL ",action," available=",available," expected_samples>=",expected," saved=",recorder._samples," ","PASS" if failure.is_empty() else failure)
	recorder.queue_free()
	tone = null
	await process_frame
	await create_timer(0.2).timeout
	return failure.is_empty()
