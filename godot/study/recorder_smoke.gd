extends SceneTree
const Recorder = preload("res://study/audio_recorder.gd")
func _initialize() -> void:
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
	print("RECORDER_SMOKE_PASS: 8/16/44.1/48kHz chunks -> 16kHz mono 16bit WAV")
	quit(0)
