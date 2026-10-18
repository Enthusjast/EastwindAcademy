extends SceneTree
const StudyPanel = preload("res://study/study_panel.gd")

class FakeApi extends RefCounted:
	var user_id := ""
	var base_url := "http://127.0.0.1:8787"
	var token := "test-token"
	func storage_scope(owner: Variant = null) -> String:
		return (base_url.trim_suffix("/") + "\n" + (user_id if owner == null else str(owner))).sha256_text()
	func session_key() -> String: return (storage_scope() + "\n" + token).sha256_text()
	var offline := true
	var calls: Array[String] = []
	var response: Dictionary = {"ok": false, "error": "模拟断网"}
	func call_api(operation: String, _body: Dictionary = {}, _params: Dictionary = {}) -> Dictionary:
		calls.append(operation)
		return response

class FakeHost extends Node:
	var api = FakeApi.new()
	var content: Dictionary = {}
	var current: VBoxContainer
	var texts: Array[String] = []
	var buttons: Array[String] = []
	var notices: Array[String] = []
	var refreshed := 0
	var save_data: Dictionary = {"balance": 123, "characters": [{"xp": 7}], "onboarding": false}
	func open_panel(_title: String) -> VBoxContainer:
		if is_instance_valid(current):
			current.free()
		texts.clear()
		buttons.clear()
		current = VBoxContainer.new()
		add_child(current)
		return current
	func label(text: String, parent: Node) -> Label:
		texts.append(text)
		var result := Label.new()
		result.text = text
		parent.add_child(result)
		return result
	func button(text: String, parent: Node, callback: Callable) -> Button:
		buttons.append(text)
		var result := Button.new()
		result.text = text
		result.pressed.connect(callback)
		parent.add_child(result)
		return result
	func notify(text: String) -> void:
		notices.append(text)
	func refresh_save() -> void:
		refreshed += 1

func _initialize() -> void:
	call_deferred("_run")

func _questions(prefix: String = "q") -> Array:
	var result: Array = []
	for i in range(5):
		result.append({"questionId": "%s%s" % [prefix, i], "kind": "single", "prompt": "已学示例题%s" % i, "options": ["正确", "错误"], "answer": 0, "explanation": "原始课堂讲义给出的依据。", "sources": ["sample_s0"], "version": 1, "reviewed": true})
	return result

func _run() -> void:
	var owner := FakeHost.new()
	root.add_child(owner)
	var nonce := str(Time.get_ticks_usec())
	var alice := "cache_smoke_alice_" + nonce
	var bob := "cache_smoke_bob_" + nonce
	owner.api.user_id = alice
	var study = StudyPanel.new(owner)
	var questions := _questions()
	assert(study._save_review_cache(questions, "calculus", alice))
	assert(study._load_review_cache(alice, "calculus").ok)
	assert(not study._load_review_cache(alice, "physics").ok)
	assert(not study._load_review_cache(bob, "calculus").ok)
	assert(study._review_cache_path(alice, "calculus") != study._review_cache_path(bob, "calculus"))
	var alice_path: String = study._review_cache_path(alice, "calculus")
	var bob_path: String = study._review_cache_path(bob, "calculus")
	var valid := FileAccess.get_file_as_string(alice_path)
	var first_scope: String = owner.api.storage_scope()
	owner.api.base_url += "/second-service"
	assert(not study._load_review_cache(alice,"calculus").ok)
	assert(not study._save_review_cache(questions,"calculus",alice,first_scope))
	assert(FileAccess.get_file_as_string(alice_path) == valid)
	owner.api.base_url = "http://127.0.0.1:8787"
	# Even copying another user's cache into this account's path cannot expose it.
	DirAccess.make_dir_recursive_absolute(bob_path.get_base_dir())
	var file := FileAccess.open(bob_path, FileAccess.WRITE)
	file.store_string(valid)
	file.close()
	assert(not study._load_review_cache(bob, "calculus").ok)
	owner.api.user_id = bob
	assert(not study._save_review_cache(questions, "calculus", alice))
	owner.api.user_id = alice
	var corrupt: Array = questions.duplicate(true)
	corrupt[0].answer = 99
	assert(not study._save_review_cache(corrupt, "calculus", alice))
	var document: Dictionary = JSON.parse_string(valid)
	document.questions = corrupt
	file = FileAccess.open(alice_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(document))
	file.close()
	var rejected: Dictionary = study._load_review_cache(alice, "calculus")
	assert(not rejected.ok and rejected.error.contains("无法使用"))
	study.course_id = "calculus"
	study._open_offline_only()
	assert("\n".join(owner.texts).contains("无法使用"))
	assert(not owner.buttons.has("提交本地复习（无奖励）"))
	assert(owner.api.calls.is_empty())
	file = FileAccess.open(alice_path, FileAccess.WRITE)
	file.store_string("{malformed-json")
	file.close()
	assert(not study._load_review_cache(alice, "calculus").ok)
	corrupt = questions.duplicate(true)
	corrupt[0].answer = 0.5
	assert(not study._valid_review_questions(corrupt))
	corrupt = questions.duplicate(true)
	corrupt[0].options = ["重复", "重复"]
	assert(not study._valid_review_questions(corrupt))
	corrupt = questions.duplicate(true)
	corrupt[0].sources = []
	assert(not study._valid_review_questions(corrupt))
	corrupt = questions.duplicate(true)
	corrupt[1].questionId = corrupt[0].questionId
	assert(not study._valid_review_questions(corrupt))
	assert(study._save_review_cache(questions, "calculus", alice))
	assert(study._save_review_cache(_questions("new"), "calculus", alice))
	assert(study._load_review_cache(alice, "calculus").questions.size() == 10)
	# A normal online paper alone never caches answers. Only its successful answer result does.
	owner.api.offline = false
	var public_questions := questions.duplicate(true)
	for question in public_questions:
		question.erase("answer")
		question.erase("explanation")
	owner.api.response = {"ok": true, "data": {"paperId": "live-paper", "questions": public_questions}}
	await study.open("programming")
	assert(not study._load_review_cache(alice, "programming").ok)
	study._answers.assign([0, 0, 0, 0, 0])
	owner.api.response = {"ok": true, "data": {"score": 100, "gpa": 4.0, "rewarded": true, "onboardingRewarded": false, "balance": 173, "questions": questions}}
	await study._submit()
	assert(study._load_review_cache(alice, "programming").ok)
	assert(owner.api.calls == ["paper", "answer"] and owner.refreshed == 1)
	owner.api.calls.clear()
	owner.refreshed = 0
	owner.api.offline = true
	owner.api.response = {"ok": false, "error": "模拟断网"}
	var original_save: Dictionary = owner.save_data.duplicate(true)
	await study.open("calculus")
	assert(study._offline_review)
	assert(owner.api.calls == ["paper"])
	assert(not owner.buttons.has("提交今日答卷"))
	assert(owner.buttons.has("提交本地复习（无奖励）"))
	study._answers.assign([0, 0, 0, 0, 0])
	await study._submit()
	assert(owner.api.calls == ["paper"], "offline submission must not send any API request")
	assert(owner.refreshed == 0 and owner.save_data == original_save, "offline review must not update balances, XP or cloud save")
	assert("\n".join(owner.texts).contains("100分"))
	assert("\n".join(owner.texts).contains("不修改云端成绩"))
	# A successful cached public paper is also routed to unrewarded local review.
	owner.api.response = {"ok": true, "offline": true, "data": {"questions": []}}
	await study.open("calculus")
	assert(study._offline_review and not owner.buttons.has("提交今日答卷"))
	study._answers.assign([0, 0, 0, 0, 0])
	var calls_before: int = owner.api.calls.size()
	owner.api.user_id = bob
	await study._submit()
	assert(owner.api.calls.size() == calls_before)
	assert(owner.notices.is_empty(),"old-panel submit should not change the next account UI")
	owner.api.user_id = alice
	var job := {"jobId": "cached-job", "source": "sample", "inputSource": "sample", "status": "succeeded", "provider": "示例", "error": null, "segments": [], "minutes": {"title": "已缓存纪要", "keyPoints": [], "concepts": [], "examples": [], "review": [], "uncertain": [], "questions": []}}
	await study._show_job(job, true)
	assert("\n".join(owner.texts).contains("本机缓存纪要"))
	assert(not owner.buttons.has("编辑纪要内容") and not owner.buttons.has("删除任务、纪要和录音"))
	assert(owner.refreshed == 0 and owner.api.calls.size() == calls_before)
	assert(owner.save_data == original_save)
	DirAccess.remove_absolute(alice_path)
	DirAccess.remove_absolute(bob_path)
	DirAccess.remove_absolute(study._review_cache_path(alice, "programming"))
	owner.free()
	print("REVIEW_CACHE_SMOKE_PASS: validated account-isolated cache, offline paper fallback, local-only scoring, cached minutes")
	quit(0)
