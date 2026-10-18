extends Node
## Local inspection/conversion only. No network calls, shell commands or source writes.
signal stage_changed(message: String)
const EXTENSIONS := ["wav", "mp3", "m4a", "mp4", "flac", "ogg", "webm"]
const CONTAINERS := {"wav":["wav"],"mp3":["mp3"],"m4a":["mov","mp4","m4a"],"mp4":["mov","mp4"],"flac":["flac"],"ogg":["ogg"],"webm":["matroska","webm"]}
const CODECS := ["pcm_s16le","pcm_s24le","pcm_s32le","pcm_f32le","pcm_u8","mp3","aac","flac","vorbis","opus"]
const MAX_BYTES := 100 * 1024 * 1024
var _generation := 0
var _pid := -1
var _directories: Array[String] = []
var _directory_generations: Dictionary = {}
var _processes: Dictionary = {}
var _disposing := false
var _active_hashes := 0
var _prepared: Dictionary = {}

func _tool(name: String) -> String:
	if OS.has_feature("editor"):
		var configured := OS.get_environment("EASTWIND_AUDIO_TOOL_DIR")
		if not configured.is_empty(): return configured.path_join(name + (".exe" if OS.get_name() == "Windows" else ""))
		if OS.get_name() != "Windows": return name
	return OS.get_executable_path().get_base_dir().path_join("audio-tools").path_join(name + ".exe")

func _preflight(path: String) -> Dictionary:
	if not path.get_extension().to_lower() in EXTENSIONS:
		return {"ok":false,"error":"不支持的音频格式。"}
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null: return {"ok":false,"error":"音频文件无法读取。"}
	var bytes := file.get_length()
	file.close()
	if bytes <= 0 or bytes > MAX_BYTES:
		return {"ok":false,"error":"音频大小必须大于0且不超过100MB。"}
	return {"ok":true,"bytes":bytes,"modified":FileAccess.get_modified_time(path)}

func is_prepared(path: String, scope: String) -> bool:
	var current := _preflight(path)
	return current.ok and not _prepared.is_empty() and _prepared.originalPath == path and _prepared.scope == scope and current.bytes == _prepared.bytes and current.modified == _prepared.modified and FileAccess.file_exists(_prepared.previewPath)

func prepare(path: String, scope: String) -> Dictionary:
	cancel()
	var generation := _generation
	if _disposing or scope.length() != 64 or not scope.is_valid_hex_number(false): return {"ok":false,"error":"账号状态已变化，请重新打开音频页面。"}
	var input := _preflight(path)
	if not input.ok: return input
	stage_changed.emit("正在读取本机音频信息…")
	var source := ProjectSettings.globalize_path(path)
	var inspected: Dictionary = await _run(_tool("ffprobe"),PackedStringArray(["-v","error","-protocol_whitelist","file,pipe","-show_entries","format=format_name,duration:stream=codec_type,codec_name,sample_rate,channels","-of","json",source]),generation,60.0)
	if not inspected.ok: return inspected
	var parser := JSON.new()
	var parse_error := parser.parse(inspected.output)
	var parsed: Variant = parser.data
	if parse_error != OK or not parsed is Dictionary: return {"ok":false,"error":"无法读取音频信息，请检查文件是否完整。"}
	var duration := float(parsed.get("format",{}).get("duration",0))
	# Unknown-duration containers are decoded locally; the bounded WAV below is authoritative.
	# A small metadata allowance covers codec padding, never extra decoded audio.
	if not is_finite(duration) or duration > 1800.25:
		return {"ok":false,"error":"音频时长不能超过30分钟。"}
	var formats := str(parsed.get("format",{}).get("format_name","")).split(",")
	var matched := false
	for format in CONTAINERS[path.get_extension().to_lower()]:
		if format in formats: matched = true
	if not matched: return {"ok":false,"error":"实际音频格式与扩展名不符，请重新导出原始录音。"}
	var stream: Dictionary = {}
	for candidate in parsed.get("streams",[]):
		if candidate.get("codec_type","") == "audio":
			stream = candidate
			break
	if stream.is_empty() or not str(stream.get("codec_name","")) in CODECS:
		return {"ok":false,"error":"文件没有可用音轨或音频编码不受支持。"}
	var directory := "user://audio-import/%s/%s" % [scope,Crypto.new().generate_random_bytes(16).hex_encode()]
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return {"ok":false,"error":"本机音频准备目录无法写入。"}
	_directories.append(directory)
	_directory_generations[directory] = generation
	var preview := directory.path_join("preview.wav")
	stage_changed.emit("正在本机准备试听音频，尚未上传…")
	var converted: Dictionary = await _run(_tool("ffmpeg"),PackedStringArray(["-nostdin","-v","error","-y","-protocol_whitelist","file,pipe","-i",source,"-map","0:a:0","-vn","-map_metadata","-1","-t","1800.001","-ac","1","-ar","16000","-c:a","pcm_s16le","-f","wav",ProjectSettings.globalize_path(preview)]),generation,120.0)
	if not converted.ok:
		_remove_directory(directory)
		return converted
	var current := _preflight(path)
	if not current.ok or current.bytes != input.bytes or current.modified != input.modified:
		_remove_directory(directory)
		return {"ok":false,"error":"准备期间源文件发生变化，请重新选择并试听。"}
	var audio := AudioStreamWAV.load_from_file(preview)
	if audio != null and audio.get_length() > 1800.0:
		_remove_directory(directory)
		return {"ok":false,"error":"音频超过30分钟，请剪辑后导入。"}
	if audio == null or audio.format != AudioStreamWAV.FORMAT_16_BITS or audio.stereo or audio.mix_rate != 16000 or audio.get_length() <= 0:
		_remove_directory(directory)
		return {"ok":false,"error":"音频准备失败，请重新导出后再试。"}
	stage_changed.emit("正在核对本机音频，尚未上传…")
	var hashed: Dictionary = await _hash_source(path,generation)
	var source_hash := str(hashed.get("sha256",""))
	if not hashed.ok or source_hash.length() != 64 or not source_hash.is_valid_hex_number(false):
		_remove_directory(directory)
		return hashed if not hashed.ok else {"ok":false,"error":"无法核对选定音频，请重新选择文件。"}
	current = _preflight(path)
	if not current.ok or current.bytes != input.bytes or current.modified != input.modified:
		_remove_directory(directory)
		return {"ok":false,"error":"准备期间源文件发生变化，请重新选择并试听。"}
	var result := {"ok":true,"originalPath":path,"previewPath":preview,"duration":audio.get_length(),"scope":scope,"bytes":input.bytes,"modified":input.modified,"sourceSha256":source_hash}
	_prepared = result
	stage_changed.emit("本机准备完成，尚未上传。")
	return result.duplicate(true) if generation == _generation else {"ok":false,"cancelled":true,"error":"音频准备已取消。"}

func _hash_source(path: String, generation: int) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null: return {"ok":false,"error":"源音频无法读取。"}
	_active_hashes += 1
	var length := file.get_length()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var batch := 0
	var result: Dictionary = {}
	while file.get_position() < length:
		if generation != _generation or is_queued_for_deletion():
			result = {"ok":false,"cancelled":true,"error":"音频准备已取消。"}
			break
		var bytes := file.get_buffer(mini(65536,length-file.get_position()))
		if bytes.is_empty():
			result = {"ok":false,"error":"源音频无法完整读取。"}
			break
		context.update(bytes)
		batch += bytes.size()
		if batch >= 524288:
			batch = 0
			await get_tree().process_frame
	file.close()
	_active_hashes -= 1
	return {"ok":true,"sha256":context.finish().hex_encode()} if result.is_empty() else result

func _run(executable: String, arguments: PackedStringArray, generation: int, timeout: float) -> Dictionary:
	if generation != _generation or is_queued_for_deletion(): return {"ok":false,"cancelled":true,"error":"音频准备已取消。"}
	if executable.is_absolute_path() and not FileAccess.file_exists(executable): return {"ok":false,"error":"本机音频工具不可用，请检查安装是否完整；仍可使用手工转写。"}
	var process: Dictionary = OS.execute_with_pipe(executable,arguments,false)
	if process.is_empty(): return {"ok":false,"error":"本机音频工具不可用，请检查安装是否完整；仍可使用手工转写。"}
	var pid := int(process.pid)
	process["stopped"] = false
	_pid = pid
	_processes[pid] = process
	var output := PackedByteArray()
	var started := Time.get_ticks_msec()
	var stopped := false
	while not process.stopped and OS.is_process_running(pid):
		_drain(process,output)
		if generation != _generation or is_queued_for_deletion() or float(Time.get_ticks_msec()-started)/1000.0 > timeout or output.size() > 2 * 1024 * 1024:
			_stop_process(pid,process)
			stopped = true
			break
		await get_tree().process_frame
	stopped = stopped or process.stopped
	_drain(process,output)
	if not stopped:
		# Windows may deliver the last async pipe read after process exit is observed.
		var quiet_since := Time.get_ticks_msec()
		var drain_started := quiet_since
		while Time.get_ticks_msec()-quiet_since < 50 and Time.get_ticks_msec()-drain_started < 250:
			await get_tree().process_frame
			if _drain(process,output): quiet_since = Time.get_ticks_msec()
	process.stdio.close()
	process.stderr.close()
	_processes.erase(pid)
	if _pid == pid: _pid = -1
	if generation != _generation or is_queued_for_deletion(): return {"ok":false,"cancelled":true,"error":"音频准备已取消。"}
	if stopped or output.size() > 2 * 1024 * 1024: return {"ok":false,"error":"本机音频准备超时或文件信息异常，请剪辑或重新导出后导入。"}
	if OS.get_process_exit_code(pid) != 0:
		return {"ok":false,"error":"音频无法解码，请检查实际格式或重新导出。"}
	return {"ok":true,"output":output.get_string_from_utf8()}

func _drain(process: Dictionary, output: PackedByteArray) -> bool:
	var received := false
	for channel in ["stdio","stderr"]:
		for _batch in range(128):
			var bytes: PackedByteArray = process[channel].get_buffer(16384)
			if bytes.is_empty(): break
			received = true
			if channel == "stdio": output.append_array(bytes)
	return received

func cancel() -> void:
	_generation += 1
	for pid in _processes:
		_stop_process(pid,_processes[pid])
	_pid = -1
	_prepared = {}
	_cleanup_cancelled()

func dispose() -> void:
	_disposing = true
	cancel()

func _cleanup_cancelled() -> void:
	if not _processes.is_empty(): return
	for directory in _directories.duplicate():
		if _directory_generations.get(directory,-1) != _generation: _remove_directory(directory)

func _process(_delta: float) -> void:
	_cleanup_cancelled()
	if _disposing and _processes.is_empty() and _directories.is_empty() and _active_hashes == 0: queue_free()

func _stop_process(pid: int, process: Dictionary) -> void:
	if process.stopped: return
	if OS.is_process_running(pid): OS.kill(pid)
	# Godot removes killed children from its process table; do not query that PID again.
	process.stopped = true

func _remove_directory(directory: String) -> void:
	# Only a directory created by this importer can be removed; source files are untouched.
	if not directory in _directories: return
	var preview := directory.path_join("preview.wav")
	if FileAccess.file_exists(preview): DirAccess.remove_absolute(preview)
	if DirAccess.remove_absolute(directory) == OK:
		_directories.erase(directory)
		_directory_generations.erase(directory)

func _exit_tree() -> void:
	cancel()
	for process in _processes.values():
		process.stdio.close(); process.stderr.close()
	_processes.clear()
	# Application exit cannot await another frame; allow Windows file handles to close.
	var start := Time.get_ticks_msec()
	while not _directories.is_empty() and Time.get_ticks_msec()-start < 100:
		_cleanup_cancelled()
		if not _directories.is_empty(): OS.delay_msec(1)
