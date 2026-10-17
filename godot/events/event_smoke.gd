extends SceneTree
## UI lifecycle smoke with an explicit in-memory API fixture; HTTP rules are tested in Vitest.
const EventPanel = preload("res://events/event_panel.gd")
var failures: Array[String] = []

class ApiFixture extends RefCounted:
	var calls: Array = []
	var serial := 0
	var events: Dictionary = {}
	var fail_next_write := false
	func new_operation_id() -> String:
		serial += 1
		return "00000000-0000-4000-8000-%012d" % serial
	func call_api(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
		calls.append({"operation": operation, "body": body.duplicate(true), "params": params.duplicate(true)})
		if operation == "eventAdvance" and fail_next_write:
			fail_next_write = false
			return {"ok": false, "error": "测试：连接中断"}
		var id: String = str(params.get("eventId", ""))
		if not events.has(id):
			events[id] = {"eventId": id, "status": "undiscovered", "step": 0, "data": {"length": 0.4, "modelTime": 0.0, "running": false, "records": [], "answers": [false, false, false], "feedback": null}}
		if operation == "eventAdvance":
			if body.action == "start":
				events[id].status = "in_progress"
				if body.has("length"):
					events[id].data.length = body.length
					events[id].data.running = true
			elif body.action == "pause":
				events[id].data.modelTime = body.modelTime
				events[id].data.running = false
			elif body.action == "complete":
				events[id].status = "completed"
		return {"ok": true, "data": events[id].duplicate(true), "error": ""}

class HostFixture extends Control:
	var api := ApiFixture.new()
	var content := {"audio": {"schoolSong": null}}
	var save_data: Dictionary = {}
	var reduced_motion := true
	var panel: VBoxContainer
	var messages: Array[String] = []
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

func _run() -> void:
	var host := HostFixture.new()
	root.add_child(host)
	var panel := EventPanel.new(host)
	await panel.open("youth")
	check(panel.dialogue_label.text == "你也听说了那个投蓝手的故事? 这里有很多传奇.", "exact NPC dialogue")
	check(panel.dialogue_label.visible_characters == -1, "reduced motion reveals complete dialogue")
	host.close_panel()
	await process_frame
	await process_frame
	check(host.api.events.youth.status == "completed", "closing dialogue records first visit")
	await panel.open("tunnel")
	check(host.api.events.tunnel.status == "in_progress", "missing song does not silently mark playback success")
	check(panel.audio == null, "missing song never creates a substitute audio player")
	check(await panel._complete(), "explicit skip records first visit")
	host.close_panel()
	await process_frame
	await panel.open("pendulum")
	await panel._start_length(0.6)
	panel.view.set_process(false)
	panel.view._process(0.25)
	host.close_panel()
	await process_frame
	await process_frame
	check(is_equal_approx(host.api.events.pendulum.data.modelTime, 1.0), "closing experiment saves the exact animation model time")
	check(not host.api.events.pendulum.data.running, "closing experiment pauses persisted progress")
	# Reopening before deferred deletion must not close the new panel.
	await panel.open("tunnel")
	await panel.open("youth")
	await process_frame
	check(not panel.closed and is_instance_valid(panel.root), "deferred old-panel deletion must not close the new event")
	host.close_panel()
	await process_frame
	host.api.events.pendulum.status = "completed"
	host.api.events.pendulum.data.gpa = 3.3
	await panel.open("pendulum")
	var calls_before: int = host.api.calls.size()
	panel._start_review()
	await panel._start_length(0.4)
	panel.view.set_process(false)
	panel.view._process(100)
	await panel._record()
	check(host.api.calls.size() == calls_before, "review never writes to the API")
	check(host.api.events.pendulum.data.gpa == 3.3, "review preserves original GPA")
	host.close_panel()
	await process_frame
	# An ambiguous transport failure retains the complete request and UUID for retry.
	host.api.events.tunnel.status = "in_progress"
	await panel.open("tunnel")
	host.api.fail_next_write = true
	check(not await panel._complete(), "fixture connection failure is surfaced")
	var pending_id: String = panel.pending.operationId
	await panel._retry()
	check(panel.pending.is_empty() and panel.state.status == "completed", "retry resolves the pending event operation")
	var writes: Array = host.api.calls.filter(func(call): return call.operation == "eventAdvance" and call.body.get("operationId", "") == pending_id)
	check(writes.size() == 2 and writes[0].body == writes[1].body, "network retry preserves UUID and request body")
	host.queue_free()
	await process_frame
	print("EVENT_SMOKE ", "PASS" if failures.is_empty() else "FAIL", " · fixture UI lifecycle, exact dialogue, absent audio, pause save, review isolation, UUID retry")
	quit(0 if failures.is_empty() else 1)
