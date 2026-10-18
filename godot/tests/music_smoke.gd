extends SceneTree
const Music = preload("res://scripts/music.gd")
var failed := false

class FakeApi extends Node:
	var identity := "music-a"
	func session_key() -> String: return identity
class DelayedAssets extends Node:
	signal delivered(bytes: PackedByteArray)
	var requested := false
	func definition(_id: String) -> Dictionary: return {"type":"audio","path":"fixture.wav"}
	func get_bytes(_id: String) -> PackedByteArray:
		requested = true
		return await delivered
class ReadyAssets extends Node:
	var bytes: PackedByteArray
	func definition(id: String) -> Dictionary: return {"type":"audio","path":"fixture.wav"} if id == "fixture-school" else {}
	func get_bytes(_id: String) -> PackedByteArray: return bytes
	func sprite_frames(_id: String) -> SpriteFrames: return null
class ReadyImporter extends Node:
	func is_prepared(path: String,_scope: String) -> bool: return FileAccess.file_exists(path)
	func cancel() -> void: pass
	func dispose() -> void: queue_free()
class FakeRecorder extends Node:
	signal changed(seconds: float,peak: float)
	signal finished(path: String,reason: String)
	var active := false
	func start_recording() -> String: active = true; return ""
	func stop_recording() -> void:
		if active: active = false; finished.emit("","synthetic recorder adapter stopped")
	func cancel_recording() -> void: stop_recording()
class OutputAdapter extends RefCounted:
	func output_available() -> bool: return true

func _initialize() -> void: _run.call_deferred()
func check(value: bool,message: String) -> bool:
	if not value:
		failed = true
		push_error("MUSIC_SMOKE: " + message)
		quit(1)
	return value
func frames() -> void: await process_frame; await process_frame
func _run() -> void:
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	var config: Dictionary = content.audio.music
	var api := FakeApi.new(); root.add_child(api)
	var assets := DelayedAssets.new(); root.add_child(assets)
	var music := Music.new(); root.add_child(music)
	music.begin_session(api,assets,config)
	await frames()
	if not check(music.player.playing and music.player.stream is AudioStreamWAV and music.player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,"bundled original loop did not decode/play"): return
	music.suspend("record"); music.suspend("preview")
	music.release("record"); music.release("unknown-old-session")
	if not check(music.player.stream_paused,"overlapping mute owners resumed too early"): return
	music.release("preview")
	if not check(not music.player.stream_paused,"last owner did not resume music"): return
	music.set_mode("battle")
	if not check(music.mode == "battle" and music._ready_track == config.battle,"battle theme did not change"): return
	var zero := config.duplicate(true); zero.volume = 0.0
	music.begin_session(api,assets,zero)
	if not check(not music.player.playing,"zero configured gain still starts audible playback"): return
	var delayed := config.duplicate(true); delayed.campus = "delayed-theme"
	music.begin_session(api,assets,delayed)
	if not check(assets.requested,"delayed audio fixture was not requested"): return
	music.set_mode("battle")
	var selected: AudioStream = music.player.stream
	var fixture := AudioStreamWAV.new(); fixture.format = AudioStreamWAV.FORMAT_16_BITS; fixture.mix_rate = 16000
	var samples := PackedByteArray(); samples.resize(32000); fixture.data = samples
	fixture.save_to_wav("user://music-fixture.wav")
	assets.delivered.emit(FileAccess.get_file_as_bytes("user://music-fixture.wav"))
	await frames()
	if not check(music.player.stream == selected and music._ready_track == config.battle,"late audio replaced current theme"): return
	music.begin_session(api,assets,delayed)
	api.identity = "music-b"
	assets.delivered.emit(FileAccess.get_file_as_bytes("user://music-fixture.wav"))
	await frames()
	if not check(music.player.stream == null and not music.player.playing,"old-session background audio was accepted"): return
	music.queue_free(); api.queue_free(); assets.queue_free(); await frames()
	# Actual main controller, API, panel transitions, record/preview and school-song leases.
	var host := (load("res://scenes/main.tscn") as PackedScene).instantiate(); root.add_child(host)
	await frames()
	host.api.base_url = OS.get_environment("EASTWIND_TEST_URL")
	var auth: Dictionary = await host.api.call_api("register",{"username":"music_"+host.api.new_operation_id().substr(0,12),"password":"music-test-password-12345"})
	if not check(auth.ok,"main music fixture registration failed"): return
	host.api.token = auth.data.accessToken; host.api.user_id = auth.data.userId
	await host._enter_campus()
	if not check(host.music.player.playing and host.music.mode == "campus","main campus music was not initialized"): return
	host._place({"kind":"battle"}); await frames()
	if not check(host.music.mode == "battle","battle panel failed to select battle theme"): return
	host.close_panel(); await frames()
	if not check(host.music.mode == "campus","closing battle did not restore campus music"): return
	await host.study.open_minutes("calculus")
	host.study.recorder_factory = func(): return FakeRecorder.new()
	host.study._record()
	if not check(host.music.player.stream_paused,"recording did not pause background before capture"): return
	host.study._stop_record()
	if not check(not host.music.player.stream_paused,"recording stop did not resume background"): return
	var prepared := ReadyImporter.new(); host.add_child(prepared)
	host.study._audio_importer = prepared
	host.study._audio_path = "user://music-fixture.wav"
	host.study._prepared_audio = {"previewPath":"user://music-fixture.wav"}
	await host.study._listen()
	if not check(host.music.player.stream_paused,"audio preview did not pause background"): return
	host.study._stop_preview(); await frames()
	if not check(not host.music.player.stream_paused,"stopped preview retained a mute lease"): return
	var saved_assets: Node = host.assets
	var school := ReadyAssets.new(); school.bytes = FileAccess.get_file_as_bytes("user://music-fixture.wav"); host.add_child(school); host.assets = school
	host.content.audio.schoolSong = "fixture-school"
	host.events.audio_output_adapter = OutputAdapter.new()
	await host.events.open("tunnel")
	if not check(host.music.player.stream_paused and is_instance_valid(host.events.audio),"school song did not isolate background music"): return
	host.close_panel(); await create_timer(0.05).timeout
	if not check(host.music.player.stream_paused,"background resumed before outgoing school audio faded"): return
	await create_timer(0.45).timeout
	if not check(not host.music.player.stream_paused and host.music.reasons.is_empty(),"school fade did not release its lease"): return
	host.assets = saved_assets; school.queue_free()
	host._settings()
	var toggle: CheckBox
	for node in host.panel_body.get_children():
		if node is CheckBox and node.text == "背景音乐": toggle = node
	if not check(toggle != null,"music setting missing"): return
	toggle.button_pressed = false
	if not check(host.music.muted and not bool(host.settings.get_value("audio","music_enabled",true)),"music mute preference was not saved"): return
	toggle.button_pressed = true
	await host._logout(); await frames()
	if not check(not host.music.player.playing and host.music.player.stream == null,"logout left background playing"): return
	host.queue_free(); await frames()
	selected = null; fixture = null
	# AudioServer retires stopped playbacks on its own mixing thread.
	await create_timer(0.2).timeout
	DirAccess.remove_absolute("user://music-fixture.wav")
	print("MUSIC_SMOKE PASS: original loops, modes, overlapping owners, zero/mute gain, delayed/session fencing, real main panels, synthetic recorder, PCM preview and isolated school-song fade; device listening not accepted")
	quit(0)
