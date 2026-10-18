extends Node
## One background player. Narration, recording and previews own independent mute leases.
signal state_changed
var api: Node
var assets: Node
var player: AudioStreamPlayer
var config: Dictionary = {}
var mode := "campus"
var muted := false
var reasons: Dictionary = {}
var _session := ""
var _generation := 0
var _ready_track := ""
var _fade: Tween

func _ready() -> void:
	player = AudioStreamPlayer.new()
	player.name = "BackgroundMusic"
	add_child(player)
	player.finished.connect(func():
		if _allowed() and not _ready_track.is_empty(): player.play())

func begin_session(api_node: Node, cache: Node, music_config: Dictionary) -> void:
	stop()
	api = api_node; assets = cache
	_session = str(api.session_key())
	config = music_config.duplicate(true)
	mode = "campus"
	set_mode(mode,true)

func stop() -> void:
	_generation += 1
	if is_instance_valid(_fade): _fade.kill()
	if is_instance_valid(player): player.stop(); player.stream = null
	_ready_track = ""; _session = ""; reasons.clear()
	state_changed.emit()

func _allowed() -> bool:
	return is_instance_valid(api) and not api.is_queued_for_deletion() and not _session.is_empty() and _session == str(api.session_key()) and reasons.is_empty() and not muted and float(config.get("volume",0.18)) > 0 and is_inside_tree() and not is_queued_for_deletion()

func set_mode(next_mode: String, force: bool = false) -> void:
	if not next_mode in ["campus","battle"]: return
	if not force and mode == next_mode: return
	mode = next_mode
	_generation += 1
	var generation := _generation
	var reference: Variant = config.get(mode,null)
	if is_instance_valid(_fade): _fade.kill()
	player.stop(); player.stream = null; _ready_track = ""
	if reference == null or str(reference).is_empty(): state_changed.emit(); return
	var stream: AudioStream = await _load_stream(str(reference))
	if generation != _generation or not is_instance_valid(api) or _session != str(api.session_key()) or is_queued_for_deletion(): return
	if stream == null or stream.get_length() <= 0: state_changed.emit(); return
	var loop := stream.duplicate() as AudioStream
	if loop is AudioStreamWAV:
		loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop.loop_begin = 0
		loop.loop_end = roundi(loop.get_length()*loop.mix_rate)
	elif loop is AudioStreamOggVorbis or loop is AudioStreamMP3: loop.loop = true
	player.stream = loop; _ready_track = str(reference)
	_resume()
	state_changed.emit()

func _load_stream(reference: String) -> AudioStream:
	if reference.begins_with("res://assets/audio/"):
		if not reference.get_extension().to_lower() in ["wav","mp3","ogg"] or not ResourceLoader.exists(reference): return null
		var resource = load(reference)
		return resource if resource is AudioStream else null
	if not is_instance_valid(assets): return null
	var metadata: Dictionary = assets.definition(reference)
	if metadata.get("type","") != "audio": return null
	var bytes: PackedByteArray = await assets.get_bytes(reference)
	if bytes.is_empty(): return null
	match str(metadata.get("path","")).get_extension().to_lower():
		"wav": return AudioStreamWAV.load_from_buffer(bytes)
		"mp3": return AudioStreamMP3.load_from_buffer(bytes)
		"ogg": return AudioStreamOggVorbis.load_from_buffer(bytes)
	return null

func suspend(reason: String) -> void:
	reasons[reason] = true
	if is_instance_valid(_fade): _fade.kill()
	player.stream_paused = true
	state_changed.emit()

func release(reason: String) -> void:
	if not reasons.has(reason): return
	reasons.erase(reason)
	_resume()
	state_changed.emit()

func set_muted(value: bool) -> void:
	muted = value
	if muted:
		if is_instance_valid(_fade): _fade.kill()
		player.stream_paused = true
	else: _resume()
	state_changed.emit()

func _resume() -> void:
	if not _allowed() or player.stream == null: return
	if is_instance_valid(_fade): _fade.kill()
	player.volume_db = -60.0
	if not player.playing: player.play()
	player.stream_paused = false
	_fade = player.create_tween()
	_fade.tween_property(player,"volume_db",linear_to_db(maxf(0.001,float(config.get("volume",0.18)))),0.35)

func _process(_delta: float) -> void:
	if not _session.is_empty() and (not is_instance_valid(api) or str(api.session_key()) != _session): stop()

func _exit_tree() -> void:
	stop()
