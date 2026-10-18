extends SceneTree
## Explicit in-memory HTTP and headless-output fixtures; test_tone is never a school song.
const EventPanel = preload("res://events/event_panel.gd")
const TEST_TONE := "res://events/fixtures/test_tone.tres"
var failures: Array[String] = []

class ApiFixture extends RefCounted:
	signal released
	var calls: Array = []
	var serial := 0
	var events: Dictionary = {}
	var content: Dictionary = {}
	var fail_next_write := false
	var hold_operation := ""
	var session := "fixture-account-a"
	func session_key() -> String:
		return session
	func new_operation_id() -> String:
		serial += 1
		return "00000000-0000-4000-8000-%012d" % serial
	func call_api(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
		var identity := session
		calls.append({"operation": operation, "body": body.duplicate(true), "params": params.duplicate(true)})
		if hold_operation == operation:
			hold_operation = ""
			await released
		if identity != session:
			return {"ok": false, "code": "SESSION_CHANGED", "error": "fixture session changed"}
		if operation == "eventAdvance" and fail_next_write:
			fail_next_write = false
			return {"ok": false, "error": "测试：连接中断"}
		var id: String = str(params.get("eventId", ""))
		if not events.has(id):
			var definition: Dictionary = {}
			for item in content.events:
				if item.eventId == id:
					definition = item.duplicate(true)
			if definition.is_empty():
				return {"ok": false, "status": 404, "error": "fixture unknown event"}
			events[id] = {"eventId": id, "status": "undiscovered", "step": 0, "data": {"definition": definition, "length": 0.4, "modelTime": 0.0, "running": false, "records": [], "answers": [false, false, false], "feedback": null}}
		if operation == "eventAdvance" and events[id].status != "completed":
			if body.action == "start":
				events[id].status = "in_progress"
				events[id].step = maxi(1, int(events[id].step))
				if body.has("length"):
					events[id].data.length = body.length
					events[id].data.running = true
			elif body.action == "next":
				events[id].step += 1
			elif body.action == "pause":
				events[id].data.modelTime = body.modelTime
				events[id].data.running = false
			elif body.action == "complete":
				events[id].status = "completed"
		return {"ok": true, "data": events[id].duplicate(true), "error": ""}

class OutputFixture extends RefCounted:
	var available := true
	var checks := 0
	func output_available() -> bool:
		checks += 1
		return available

class AssetsFixture extends Node:
	signal released
	var hold := false
	var bytes := PackedByteArray()
	var downloads := 0
	func definition(_id: String) -> Dictionary:
		return {"type": "audio", "path": "fixture.wav"}
	func get_bytes(_id: String) -> PackedByteArray:
		downloads += 1
		if hold:
			await released
		return bytes

class HostFixture extends Control:
	var api := ApiFixture.new()
	# The generated client copy comes from canonical content/game.json, not duplicated dialogue.
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	var assets := AssetsFixture.new()
	var save_data: Dictionary = {}
	var reduced_motion := true
	var panel: VBoxContainer
	var messages: Array[String] = []
	func _init() -> void:
		api.content = content
		add_child(assets)
	func open_panel(_title: String) -> VBoxContainer:
		close_panel()
		panel = VBoxContainer.new()
		add_child(panel)
		return panel
	func close_panel() -> void:
		if is_instance_valid(panel):
			panel.queue_free()
	func label(text: String, parent: Node) -> Label:
		var item := Label.new()
		item.text = text
		parent.add_child(item)
		return item
	func button(text: String, parent: Node, callback: Callable) -> Button:
		var item := Button.new()
		item.text = text
		item.pressed.connect(callback)
		parent.add_child(item)
		return item
	func notify(message: String) -> void:
		messages.append(message)
	func refresh_save() -> void:
		pass

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _settle() -> void:
	await process_frame
	await process_frame

func _writes(host: HostFixture, id: String, action: String) -> Array:
	return host.api.calls.filter(func(call): return call.operation == "eventAdvance" and call.params.eventId == id and call.body.action == action)

func _run() -> void:
	var host := HostFixture.new()
	root.add_child(host)
	var panel := EventPanel.new(host)
	await panel.open("youth")
	check(panel.dialogue_label.text == "你也听说了那个投蓝手的故事? 这里有很多传奇.", "exact canonical NPC dialogue")
	check(panel.dialogue_label.visible_characters == -1, "reduced motion reveals complete dialogue")
	host.close_panel()
	await _settle()
	check(host.api.events.youth.status == "completed", "closing single dialogue records completion")

	# Another configured ID with multiple dialogue segments, typewriter and persisted next.
	var story: Dictionary = host.content.events[1].duplicate(true)
	story.eventId = "second_story"
	story.title = "fixture configured title"
	story.steps = [{"stepId": "one", "action": "dialogue", "text": "fixture first paragraph"}, {"stepId": "two", "action": "dialogue", "text": "fixture second paragraph"}]
	host.content.events.append(story)
	host.reduced_motion = false
	await panel.open("second_story")
	check(panel.dialogue_label.text == story.steps[0].text and panel.dialogue_label.visible_characters == 0, "new configured ID starts its configured typewriter text")
	await panel._next_dialogue()
	check(panel.dialogue_label.visible_characters == -1 and panel.dialogue_index == 0, "first next click reveals complete text")
	host.close_panel()
	await _settle()
	check(host.api.events.second_story.status == "in_progress", "closing before final paragraph preserves incomplete story")
	host.reduced_motion = true
	await panel.open("second_story")
	await panel._next_dialogue()
	check(panel.dialogue_label.text == story.steps[1].text and host.api.events.second_story.step == 2, "next paragraph is configured and persisted")
	await panel._finish_dialogue()
	await _settle()
	check(host.api.events.second_story.status == "completed", "last paragraph close completes story")

	await panel.open("tunnel")
	check(host.api.events.tunnel.status == "in_progress", "missing song does not mark playback success")
	check(panel.audio == null and not panel.autoplay_attempted, "missing song creates no substitute player and makes no auto attempt")
	check(await panel._complete(), "explicit skip records first visit")
	host.close_panel()
	await _settle()

	await panel.open("pendulum")
	await panel._start_length(0.6)
	panel.view.set_process(false)
	panel.view._process(0.25)
	host.close_panel()
	await _settle()
	check(is_equal_approx(host.api.events.pendulum.data.modelTime, 1.0), "closing experiment saves exact animation model time")
	check(not host.api.events.pendulum.data.running, "closing experiment pauses persisted progress")
	await panel.open("tunnel")
	await panel.open("youth")
	await process_frame
	check(not panel.closed and is_instance_valid(panel.root), "deferred old-panel deletion cannot close new event")
	host.close_panel()
	await _settle()
	host.api.events.pendulum.status = "completed"
	host.api.events.pendulum.data.gpa = 3.3
	await panel.open("pendulum")
	var calls_before: int = host.api.calls.size()
	panel._start_review()
	await panel._start_length(0.4)
	panel.view.set_process(false)
	panel.view._process(100)
	await panel._record()
	check(host.api.calls.size() == calls_before and host.api.events.pendulum.data.gpa == 3.3, "local experiment review preserves GPA and never writes API")
	host.close_panel()
	await _settle()

	host.api.events.tunnel.status = "in_progress"
	await panel.open("tunnel")
	host.api.fail_next_write = true
	check(not await panel._complete(), "ambiguous transport failure surfaced")
	var pending_id: String = panel.pending.operationId
	await panel._retry()
	check(panel.pending.is_empty() and panel.state.status == "completed", "retry resolves pending event operation")
	var writes: Array = host.api.calls.filter(func(call): return call.operation == "eventAdvance" and call.body.get("operationId", "") == pending_id)
	check(writes.size() == 2 and writes[0].body == writes[1].body, "retry preserves original UUID and body")
	host.close_panel()
	await _settle()

	# The only injected behavior is output availability: real AudioStreamPlayer uses an explicit fixture.
	var output := OutputFixture.new()
	panel.audio_output_adapter = output
	host.content.audio.schoolSong = TEST_TONE
	host.api.events.erase("tunnel")
	var completions: int = _writes(host, "tunnel", "complete").size()
	await panel.open("tunnel")
	check(panel.autoplay_attempted and output.checks == 1, "first visit automatically attempts configured audio exactly once")
	check(is_instance_valid(panel.audio) and panel.audio.playing and host.api.events.tunnel.status == "completed", "successful fixture playback records first visit")
	check(_writes(host, "tunnel", "complete").size() == completions + 1, "successful playback completes once")
	panel._render()
	check(output.checks == 1, "rerender never repeats autoplay")
	var player: AudioStreamPlayer = panel.audio
	player.stream_paused = true
	await panel._play_song(TEST_TONE)
	check(panel.audio == player and not player.stream_paused, "manual resume keeps one audio player")
	await panel.open("tunnel")
	check(not panel.autoplay_attempted and panel.audio == null, "completed revisit requires active replay")
	await panel._play_song(TEST_TONE)
	check(is_instance_valid(panel.audio) and panel.audio != player and (not is_instance_valid(player) or not player.playing), "active revisit replaces old player without overlap")
	host.close_panel()
	await _settle()
	check(panel.closed and panel.audio == null, "leaving audio panel detaches player for fade-out")
	await create_timer(0.4).timeout
	check(not is_instance_valid(EventPanel.song_player), "audio player is freed after exit fade")

	output.available = false
	host.api.events.erase("tunnel")
	await panel.open("tunnel")
	check(panel.autoplay_attempted and host.api.events.tunnel.status == "in_progress" and panel.audio == null, "no output keeps first visit incomplete")
	check(host.messages[-1].contains("没有可用音频输出"), "no output failure is visible")
	var checks_after_failure := output.checks
	await panel.open("tunnel")
	check(output.checks == checks_after_failure and not panel.autoplay_attempted, "failed first visit does not automatically retry on revisit")
	output.available = true
	await panel._play_song(TEST_TONE)
	check(host.api.events.tunnel.status == "completed", "manual retry can succeed after output recovery")
	host.close_panel()
	await _settle()

	host.content.audio.schoolSong = "fixture_asset"
	host.api.events.erase("tunnel")
	host.assets.bytes = PackedByteArray()
	await panel.open("tunnel")
	check(host.messages[-1].contains("下载失败") and host.api.events.tunnel.status == "in_progress", "download failure is visible and cannot complete event")
	host.close_panel()
	await _settle()
	# Valid download with an unsupported/empty decoded stream remains visibly incomplete.
	host.api.events.erase("tunnel")
	host.assets.bytes = PackedByteArray([82, 73, 70, 70, 36, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32, 16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 64, 31, 0, 0, 1, 0, 8, 0, 100, 97, 116, 97, 0, 0, 0, 0])
	await panel.open("tunnel")
	check(host.messages[-1].contains("格式无法播放") and host.api.events.tunnel.status == "in_progress", "decode failure cannot fake playback success")
	host.close_panel()
	await _settle()

	# Download returning after a different panel opens must never start old audio or complete the new event.
	var fixture_stream: AudioStreamWAV = load(TEST_TONE)
	fixture_stream.save_to_wav("user://eastwind-event-fixture.wav")
	host.assets.bytes = FileAccess.get_file_as_bytes("user://eastwind-event-fixture.wav")
	DirAccess.remove_absolute("user://eastwind-event-fixture.wav")
	host.assets.hold = true
	host.api.events.erase("tunnel")
	panel.open("tunnel")
	await process_frame
	check(panel.audio_loading, "fixture download is suspended")
	await panel.open("second_story")
	var calls_before_release: int = host.api.calls.size()
	host.assets.released.emit()
	await _settle()
	check(panel.event_id == "second_story" and panel.audio == null and host.api.calls.size() == calls_before_release, "late download cannot start old song or send complete for replacement panel")
	check(host.api.events.tunnel.status == "in_progress", "late download does not complete original event")
	host.close_panel()
	await _settle()

	# Same event reopened still has a distinct generation.
	host.api.events.erase("tunnel")
	panel.open("tunnel")
	await process_frame
	host.close_panel()
	await _settle()
	host.assets.hold = false
	await panel.open("tunnel")
	check(panel.audio == null, "same-event revisit does not autoplay")
	host.assets.released.emit()
	await _settle()
	check(panel.audio == null and host.api.events.tunnel.status == "in_progress", "late same-event download cannot attach to reopened generation")
	await panel._play_song("fixture_asset")
	check(is_instance_valid(panel.audio) and host.api.events.tunnel.status == "completed", "active asset ID download decodes and plays configured audio")
	host.close_panel()
	await _settle()

	# Close during AudioStreamPlayer startup, before the success frame, must not complete.
	host.content.audio.schoolSong = TEST_TONE
	host.api.events.tunnel.status = "in_progress"
	await panel.open("tunnel")
	panel._play_song(TEST_TONE)
	host.close_panel()
	await _settle()
	check(host.api.events.tunnel.status == "in_progress" and panel.audio == null, "closing before playback confirmation never completes event")

	# A read arriving after an unrelated overlay replaced this panel cannot render.
	host.api.hold_operation = "eventGet"
	panel.open("youth")
	await process_frame
	var replacement: VBoxContainer = host.open_panel("unrelated fixture overlay")
	host.label("replacement untouched", replacement)
	host.api.released.emit()
	await _settle()
	check(panel.closed and not panel.busy and replacement.get_child_count() == 1, "late event read leaves unrelated replacement panel unchanged")
	host.close_panel()
	await _settle()

	# Stale reads and writes cannot leak state across account changes or keep the panel locked.
	host.api.hold_operation = "eventGet"
	panel.open("youth")
	await process_frame
	host.api.session = "fixture-account-b"
	host.api.released.emit()
	await _settle()
	check(panel.closed and not panel.busy and panel.pending.is_empty(), "stale read clears busy state without rendering prior account")
	await panel.open("tunnel")
	host.api.hold_operation = "eventAdvance"
	panel._complete()
	await process_frame
	host.api.session = "fixture-account-c"
	host.api.released.emit()
	await _settle()
	check(panel.closed and not panel.busy and panel.pending.is_empty(), "stale write cannot mutate new account or retain old UUID")
	await panel.open("youth")
	check(not panel.closed, "new account can reopen events after stale response")
	host.close_panel()
	await _settle()
	host.queue_free()
	await _settle()
	print("EVENT_SMOKE ", "PASS" if failures.is_empty() else "FAIL", " · configured dialogue, fixed experiment review, UUID retry, first autoplay, active replay, failures, exit, async panel/session isolation; tone and output are test fixtures")
	quit(0 if failures.is_empty() else 1)
