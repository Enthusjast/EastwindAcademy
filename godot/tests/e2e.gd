extends SceneTree
## Actual native Godot -> HTTP -> persistent backend end-to-end test.
## Requires an isolated test backend with its real job runner, plus the public question fixture.
## This test does not call paid models and does not claim human visual/audio/Windows acceptance.
const Api = preload("res://scripts/api.gd")
const Campus = preload("res://world/campus.gd")
const PendulumView = preload("res://events/pendulum_view.gd")
const YOUTH_TEXT := "你也听说了那个投蓝手的故事? 这里有很多传奇."
var api: Node
var campus: Node2D
var failed := false
var finished := false
var interactions: Array[String] = []
var answers_by_id: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	if failed:
		return
	failed = true
	push_error("GODOT_HTTP_E2E FAIL: " + message)
	quit(1)

func check(condition: bool, message: String) -> bool:
	if not condition:
		_fail(message)
	return condition

func request(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	if failed:
		return {}
	var response: Dictionary = await api.call_api(operation, body, params)
	if not response.get("ok", false):
		_fail(operation + " failed: " + str(response.get("error", "unknown error")))
		return {}
	if not response.get("data") is Dictionary:
		_fail(operation + " returned non-object data")
		return {}
	return response.data

func operation(body: Dictionary) -> Dictionary:
	var result := body.duplicate(true)
	result.operationId = api.new_operation_id()
	return result

func _run() -> void:
	create_timer(120.0).timeout.connect(func():
		if not finished:
			_fail("test exceeded 120 second deadline"))
	var base_url := OS.get_environment("EASTWIND_TEST_URL")
	var fixture_path := OS.get_environment("EASTWIND_QUESTION_FIXTURE")
	if not check(not base_url.is_empty(), "EASTWIND_TEST_URL must point to the isolated test backend"):
		return
	if not check(not fixture_path.is_empty() and FileAccess.file_exists(fixture_path), "EASTWIND_QUESTION_FIXTURE must point to public content/questions.json"):
		return
	var fixture: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if not check(fixture is Dictionary and fixture.get("questions", []) is Array, "invalid public question fixture"):
		return
	for question in fixture.questions:
		answers_by_id[str(question.questionId)] = int(question.answer)
	api = Api.new()
	root.add_child(api)
	api.base_url = base_url.trim_suffix("/")
	var suffix: String = api.new_operation_id().replace("-", "").substr(0, 20)
	var username := "e2e_" + suffix
	var password := "Test-" + suffix + "-Only"
	var auth := await request("register", {"username": username, "password": password})
	if failed:
		return
	api.token = auth.accessToken
	api.user_id = auth.userId
	var initial := await request("save")
	if failed or not check(initial.characters.size() == 3 and initial.balance == 0, "new account starts with three blue characters and zero balance"):
		return
	for character in initial.characters:
		if not check(character.quality == "blue" and character.level == 1, "initial characters must be level-one blue characters"):
			return
	print("[E2E] account registered; initial save verified")

	var content: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	if not check(content is Dictionary and content.get("places", []).size() == 7, "campus content must include seven entrances"):
		return
	campus = Campus.new(content, Vector2(initial.position.x, initial.position.y))
	root.add_child(campus)
	campus.paused = true
	campus.place_entered.connect(func(place): interactions.append(str(place.placeId)))
	await physics_frame
	await physics_frame
	if not _check_map(content):
		return
	print("[E2E] native campus instantiated; seven entrances reachable and building collision active")

	var job := await request("aiSample", operation({"courseId": "calculus"}))
	if failed or not check(job.status == "awaiting_confirmation" and job.source == "sample", "example transcript must be explicit sample content awaiting confirmation"):
		return
	job = await request("aiConfirm", operation({"segments": job.segments}), {"jobId": job.jobId})
	if failed:
		return
	var job_id: String = job.jobId
	for attempt in range(24):
		job = await request("aiJob", {}, {"jobId": job_id})
		if failed:
			return
		if job.status in ["succeeded", "failed", "cancelled"]:
			break
		await create_timer(0.5).timeout
	if not check(job.status == "succeeded", "actual job runner must finish the sample minutes: " + str(job.get("error", job.status))):
		return
	if not check(job.source == "sample" and job.minutes is Dictionary and job.minutes.questions.size() == 5, "sample generation returns labelled minutes and five source-linked questions"):
		return
	var segment_ids: Array = job.segments.map(func(segment): return segment.segmentId)
	for question in job.minutes.questions:
		if not check(question.sources.size() > 0, "sample question must cite a transcript segment"):
			return
		for source_id in question.sources:
			if not check(source_id in segment_ids, "sample question cites an existing transcript segment"):
				return
	print("[E2E] sample transcript confirmed; real worker generated labelled minutes and five questions")

	var paper := await request("paper", {}, {"courseId": "calculus"})
	if failed:
		return
	var answers: Array[int] = []
	for question in paper.questions:
		if not check(answers_by_id.has(question.questionId), "paper question is present in the public checked fixture"):
			return
		if not check(not question.has("answer"), "reward paper must not expose its answers"):
			return
		answers.append(answers_by_id[question.questionId])
	var answer_body := operation({"paperId": paper.paperId, "answers": answers})
	var result := await request("answer", answer_body, {"courseId": "calculus"})
	if failed or not check(result.score == 100 and result.rewarded and result.onboardingRewarded and result.balance == 1050, "perfect daily paper grants 50 plus the one-time 1000 onboarding reward"):
		return
	var replay := await request("answer", answer_body, {"courseId": "calculus"})
	if failed or not check(replay == result, "same daily answer operation replays without a second reward"):
		return
	print("[E2E] daily learning passed; same-operation reward retry is idempotent")

	await _visit("dragon")
	if failed:
		return
	var battle := await request("battleStart", operation({"difficulty": "standard"}))
	if failed:
		return
	var battle_id: String = battle.battleId
	var battle_steps := 0
	while battle.status == "active" and battle_steps < 80:
		battle = await request("battleAction", operation({"action": "auto"}), {"battleId": battle_id})
		if failed:
			return
		battle_steps += 1
	if not check(battle.status == "won" and battle.rewarded, "initial blue squad must win standard battle and receive the daily first-win reward"):
		return
	var before_draw := await request("save")
	if failed or not check(before_draw.balance == 1100, "learning and standard battle produce the expected 1100 balance"):
		return
	print("[E2E] standard dragon won with initial blue squad in ", battle_steps, " actions")

	await _visit("feixi")
	if failed:
		return
	var draw_body := operation({"count": 10})
	var draw := await request("gacha", draw_body)
	if failed or not check(draw.results.size() == 10 and draw.balance == 100, "Feixi ten-pull spends exactly 1000 and returns ten results"):
		return
	var draw_replay := await request("gacha", draw_body)
	if failed or not check(draw_replay == draw, "same recruitment operation preserves results, balance and pity"):
		return
	print("[E2E] Feixi recruitment succeeded; ten-pull retry preserved results")

	await _visit("tunnel")
	if failed:
		return
	var tunnel := await request("eventAdvance", operation({"action": "start"}), {"eventId": "tunnel"})
	if failed or not check(tunnel.status == "in_progress", "tunnel starts in progress before an explicit playback choice"):
		return
	# Explicitly choosing 暂不播放 completes the visit; no audio playback is claimed.
	tunnel = await request("eventAdvance", operation({"action": "complete"}), {"eventId": "tunnel"})
	if failed or not check(tunnel.status == "completed", "explicit skip records the first tunnel visit"):
		return
	await _visit("youth")
	if failed:
		return
	var youth := await request("eventAdvance", operation({"action": "start"}), {"eventId": "youth"})
	if failed or not check(youth.get("data", {}).get("definition", {}).get("steps", [])[0].get("text", "") == YOUTH_TEXT, "configured NPC dialogue preserves the exact required wording and punctuation"):
		return
	youth = await request("eventAdvance", operation({"action": "complete"}), {"eventId": "youth"})
	if failed or not check(youth.status == "completed", "closing NPC dialogue persists its exploration log"):
		return
	print("[E2E] explicit tunnel skip and exact youth dialogue persisted (audio remains unverified)")

	await _visit("first_building")
	if failed:
		return
	var experiment := await request("eventAdvance", operation({"action": "start"}), {"eventId": "pendulum"})
	if failed:
		return
	var view := PendulumView.new()
	root.add_child(view)
	for length in [0.4, 0.6, 0.8]:
		experiment = await request("eventAdvance", operation({"action": "start", "length": length}), {"eventId": "pendulum"})
		if failed:
			return
		view.length = float(experiment.data.length)
		view.model_time = float(experiment.data.modelTime)
		view.running = true
		if is_equal_approx(length, 0.4):
			# Persist a real partial animation step, then resume the same server event.
			await create_timer(0.3).timeout
			view.running = false
			var partial_time: float = view.model_time
			experiment = await request("eventAdvance", operation({"action": "pause", "modelTime": partial_time}), {"eventId": "pendulum"})
			if failed or not check(is_equal_approx(float(experiment.data.modelTime), partial_time) and not experiment.data.running, "pause saves the exact native animation model time"):
				return
			var restored := await request("eventGet", {}, {"eventId": "pendulum"})
			if failed or not check(restored == experiment, "saved partial experiment restores from the server"):
				return
			experiment = await request("eventAdvance", operation({"action": "start", "length": length}), {"eventId": "pendulum"})
			if failed:
				return
			view.model_time = float(experiment.data.modelTime)
			view.running = true
		while view.running:
			await create_timer(0.1).timeout
		# Use the same model_time that drove the live pendulum animation; never skip wall time.
		experiment = await request("eventAdvance", operation({"action": "record", "length": length, "modelTime": view.model_time}), {"eventId": "pendulum"})
		if failed:
			return
		print("[E2E] pendulum L=", length, " m measured ten cycles in ", view.model_time, " model seconds (4x demonstration)")
	view.queue_free()
	if not check(experiment.data.records.size() == 3, "all three actually selected lengths have measurements"):
		return
	for measurement in experiment.data.records:
		if not check(is_equal_approx(float(measurement.totalTime) / 10.0, TAU * sqrt(float(measurement.length) / 9.8)) and is_equal_approx(float(measurement.gravity), 9.8), "saved model measurements match the same physical relation as the animation"):
			return
	experiment = await request("eventAdvance", operation({"action": "answer", "question": 0, "answer": 2}), {"eventId": "pendulum"})
	if failed or not check(not experiment.data.feedback.correct and not str(experiment.data.feedback.explanation).is_empty(), "wrong experiment answer returns an explanation and permits correction"):
		return
	for question in range(3):
		experiment = await request("eventAdvance", operation({"action": "answer", "question": question, "answer": question}), {"eventId": "pendulum"})
		if failed:
			return
	var complete_body := operation({"action": "complete"})
	experiment = await request("eventAdvance", complete_body, {"eventId": "pendulum"})
	if failed or not check(experiment.status == "completed" and is_equal_approx(float(experiment.data.gpa), 3.3), "only the completed experiment records game GPA 3.3"):
		return
	var completed_again := await request("eventAdvance", complete_body, {"eventId": "pendulum"})
	if failed or not check(completed_again == experiment, "experiment completion retry preserves the first result"):
		return
	print("[E2E] three pendulum measurements and corrected fixed questions completed; GPA 3.3 persisted")

	var position := {"x": 704.0, "y": 1088.0}
	await request("position", position)
	if failed:
		return
	var snapshot := await request("save")
	if failed or not check(snapshot.balance == draw.balance and snapshot.pity == draw.pity, "exploration and experiment never grant extra currency or change pity"):
		return
	await request("logout", {})
	if failed:
		return
	# Replace the actual API node to simulate a new client login without persisted credentials.
	api.queue_free()
	api = Api.new()
	root.add_child(api)
	api.base_url = base_url.trim_suffix("/")
	auth = await request("login", {"username": username, "password": password})
	if failed:
		return
	api.token = auth.accessToken
	api.user_id = auth.userId
	var resumed := await request("save")
	if failed or not check(resumed.userId == snapshot.userId and resumed.balance == snapshot.balance and resumed.pity == snapshot.pity and resumed.team == snapshot.team, "logout/login restores the same account, balance, pity and formation"):
		return
	if not check(resumed.position == snapshot.position and resumed.events == snapshot.events and _character_snapshot(resumed.characters) == _character_snapshot(snapshot.characters), "logout/login restores position, characters, XP, fragments and event progress"):
		return
	var persisted := await request("eventGet", {}, {"eventId": "pendulum"})
	if failed or not check(persisted == experiment and is_equal_approx(float(persisted.data.gpa), 3.3), "logout/login preserves the original game experiment GPA 3.3"):
		return
	var history := await request("gachaHistory")
	if failed or not check(history.history.size() == 1 and history.history[0] == draw, "recruitment history contains exactly one committed ten-pull"):
		return
	await request("logout", {})
	if failed:
		return
	campus.queue_free()
	api.queue_free()
	await process_frame
	finished = true
	print("GODOT_HTTP_E2E PASS: native campus + actual HTTP/worker sample minutes + daily learning + standard battle + Feixi recruitment + three events + logout/login persistence")
	print("[E2E] Limits: sample content only; real ASR/LLM, song playback, human visual QA and Windows device acceptance were not run.")
	quit(0)

func _character_snapshot(characters: Array) -> Dictionary:
	var result: Dictionary = {}
	for character in characters:
		result[str(character.characterId)] = character.duplicate(true)
	return result

func _check_map(content: Dictionary) -> bool:
	if not check(campus.get_node("EventRegions").get_child_count() == 7, "seven native event areas exist"):
		return false
	var reached: Dictionary = {}
	var frontier: Array[Vector2i] = [Vector2i(32, 37)]
	reached[frontier[0]] = true
	var cursor := 0
	while cursor < frontier.size():
		var point: Vector2i = frontier[cursor]
		cursor += 1
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = point + direction
			if not reached.has(next) and campus.is_walkable(Vector2(next * 32)):
				reached[next] = true
				frontier.append(next)
	for place in content.places:
		var entrance := Vector2(float(place.entranceX), float(place.entranceY))
		if not check(campus.is_walkable(entrance) and reached.has(Vector2i(roundi(entrance.x / 32), roundi(entrance.y / 32))), "native campus entrance is reachable: " + str(place.placeId)):
			return false
		campus.player.position = entrance
		var center := Vector2(float(place.x) + float(place.width) / 2.0, float(place.y) + float(place.height) / 2.0)
		if not check(campus.player.move_and_collide(center - entrance, true) != null, "native building collision blocks entry: " + str(place.placeId)):
			return false
	return true

func _visit(place_id: String) -> void:
	var place: Dictionary = {}
	for candidate in campus.places:
		if str(candidate.placeId) == place_id:
			place = candidate
			break
	if not check(not place.is_empty(), "map place exists: " + place_id):
		return
	campus.player.position = Vector2(float(place.entranceX), float(place.entranceY))
	campus.paused = false
	await physics_frame
	await physics_frame
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.keycode = KEY_E
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame
	campus.paused = true
	check(place_id in interactions, "native E interaction reaches " + place_id + " (position=" + str(campus.player.position) + ", nearest=" + str(campus.nearest.get("placeId", "none")) + ")")
