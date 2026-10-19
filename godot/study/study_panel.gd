extends RefCounted
const Recorder = preload("res://study/audio_recorder.gd")
const AudioImporter = preload("res://study/audio_importer.gd")
var host
var course_id := "physics"
var _paper: Dictionary = {}
var _answers: Array[int] = []
var _job: Dictionary = {}
var _recorder
var _audio_path := ""
var _audio_importer: Node
var _prepared_audio: Dictionary = {}
var _preparing_audio := false
var _audio_generation := 0
var _audio_buttons: Array[Button] = []
var recorder_factory: Callable
var _preview: AudioStreamPlayer
var _editor: TextEdit
var _record_label: Label
var _status_label: Label
var _job_list: VBoxContainer
var _record_node: Node
var _timer: Timer
var _answers_box: VBoxContainer
var _generation := 0
var _offline_review := false
var _review_user_id := ""
var _review_scope := ""
var _panel_root: WeakRef
var _panel_api: WeakRef
var _panel_session := ""
var _panel_scope := ""
const REVIEW_CACHE_VERSION := 2
const REVIEW_CACHE_LIMIT := 120

func _init(owner) -> void:
	host = owner

func open(selected_course_id: String) -> void:
	_generation += 1
	var generation := _generation
	course_id = selected_course_id
	_offline_review = false
	_paper = {}
	var panel: VBoxContainer = host.open_panel("课程 · " + _course_name())
	_watch_panel(panel, generation)
	host.label("示例内部审核题库 · 5题，每题20分，60分通过；北京时间每日刷新。答错可重试，不扣资源。", panel)
	host.label("题目来源：项目自编示例讲义，解析给出计算与概念依据。项目方人工教学验收待完成。", panel)
	host.button("查看语音纪要", panel, func(): open_minutes(course_id))
	host.button("历史错题与解析", panel, _open_mistakes)
	_answers_box = VBoxContainer.new()
	panel.add_child(_answers_box)
	var response: Dictionary = await host.api.call_api("paper", {}, {"courseId": course_id})
	if not _generation_active(generation):
		return
	if not response.ok or response.get("offline", false):
		if not response.ok:
			host.label(response.error, panel)
		_start_offline_review(panel)
		return
	host.label(_course_reward_notice(), panel)
	_paper = response.data
	_answers.assign([-1, -1, -1, -1, -1])
	_draw_questions(_paper.questions, _answers_box, false)
	host.button("提交今日答卷", panel, _submit)
	host.button("已有内容的离线复习（无奖励）", panel, _open_offline_only)

func _draw_questions(questions: Array, parent: VBoxContainer, show_answers: bool) -> void:
	for i in range(questions.size()):
		var q: Dictionary = questions[i]
		host.label("%s. %s" % [i + 1, q.prompt], parent)
		if show_answers:
			host.label("正确答案：%s\n解析：%s\n来源：%s" % [q.options[int(q.answer)], q.explanation, ", ".join(q.sources)], parent)
		else:
			var choices := OptionButton.new()
			choices.add_item("请选择")
			for option in q.options:
				choices.add_item(option)
			var question_index := i
			choices.item_selected.connect(func(index: int): _answers[question_index] = index - 1)
			parent.add_child(choices)

func _submit() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	if _answers.has(-1):
		host.notify("请先回答全部5题")
		return
	if _offline_review:
		_submit_offline()
		return
	var submission_user := str(host.api.user_id)
	var submission_scope := str(host.api.storage_scope())
	var submission_course := course_id
	var response: Dictionary = await host.api.call_api("answer", {"operationId": _operation_id(), "paperId": _paper.paperId, "answers": _answers}, {"courseId": course_id})
	if not _generation_active(generation): return
	if not response.ok:
		host.notify(response.error)
		return
	if response.get("offline", false):
		host.notify("未取得实时服务端结算，请联网后查询操作结果。")
		return
	if str(host.api.user_id) == submission_user:
		if not _save_review_cache(response.data.get("questions", []), submission_course, submission_user, submission_scope):
			host.notify("本次联网成绩已保存，但本机复习缓存无法写入。")
	if not _generation_active(generation) or str(host.api.storage_scope()) != submission_scope:
		return
	_generation += 1
	var result: Dictionary = response.data
	var panel: VBoxContainer = host.open_panel("答题结果 · " + _course_name())
	_watch_panel(panel, _generation)
	host.label("%s分 · 游戏内课程GPA：%s" % [result.score, str(result.gpa) if result.gpa != null else "待复习"], panel)
	host.label("首次通过奖励已发放" if result.rewarded else "本次未新增每日奖励", panel)
	if result.onboardingRewarded:
		host.label("新手任务完成：获得%d星石。" % int(host.content.get("rules", {}).get("rewards", {}).get("onboardingStones", 1000)), panel)
	_draw_questions(result.questions, panel, true)
	host.button("继续练习同一份今日题", panel, func(): open(course_id))
	await host.refresh_save()

func _open_mistakes() -> void:
	var generation := _generation
	var response: Dictionary = await host.api.call_api("mistakes", {}, {"courseId": course_id})
	if not _generation_active(generation): return
	if not response.ok:
		host.notify(response.error)
		return
	if generation != _generation:
		return
	_generation += 1
	var panel: VBoxContainer = host.open_panel("历史错题 · " + _course_name())
	_watch_panel(panel, _generation)
	if response.get("offline", false) or host.api.offline:
		host.label("以下为本机缓存的历史错题；离线查看不修改云端成绩。", panel)
	if response.data.questions.is_empty():
		host.label("还没有错题记录。", panel)
	_draw_questions(response.data.questions, panel, true)
	host.button("返回今日课程", panel, func(): open(course_id))

func open_minutes(selected_course_id: String = "physics") -> void:
	_generation += 1
	var generation := _generation
	course_id = selected_course_id
	var panel: VBoxContainer = host.open_panel("课堂纪要 · " + _course_name())
	_watch_panel(panel, generation)
	host.label("仅上传你有权使用的录音。录音先保存在本机，试听后主动上传；私有音频默认7天清除，纪要可随时删除。", panel)
	host.label("服务未配置时可使用手工转写、规则摘录或清楚标注的示例；不会把固定文本当作录音识别。", panel)
	host.button("示例课程（非录音识别）", panel, _sample)
	_editor = TextEdit.new()
	_editor.custom_minimum_size = Vector2(0, 120)
	_editor.placeholder_text = "粘贴至少20字的课堂转写。文字只作为资料处理，先确认再生成。"
	panel.add_child(_editor)
	host.button("提交手工转写", panel, _manual)
	host.button("选择本机音频", panel, _choose_audio)
	host.button("开始录音（允许使用麦克风）", panel, _record)
	host.button("停止并保存录音", panel, _stop_record)
	host.button("取消录音并删除本机文件", panel, _cancel_record)
	_record_label = host.label("最长30分钟 / 100MB；录音先保存在本机，主动提交后才上传。", panel)
	if not _audio_path.is_empty(): _record_label.text = "上次选择：%s。可试听、上传或清除选择。" % _audio_path.get_file()
	_audio_buttons.clear()
	_audio_buttons.append(host.button("试听选定音频", panel, _listen))
	host.button("停止试听", panel, _stop_preview)
	_audio_buttons.append(host.button("主动上传选定音频", panel, _upload))
	host.button("取消音频准备并清除选择", panel, _clear_audio_selection)
	_status_label = host.label("", panel)
	host.button("刷新我的纪要任务", panel, _refresh_jobs)
	_job_list = VBoxContainer.new()
	panel.add_child(_job_list)
	await _refresh_jobs()

func _sample() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	var response: Dictionary = await host.api.call_api("aiSample", {"operationId": _operation_id(), "courseId": course_id})
	await _handle_job_response(response, generation)

func _manual() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	if not is_instance_valid(_editor) or _editor.text.length() < 20:
		host.notify("请粘贴至少20字的转写")
		return
	var response: Dictionary = await host.api.call_api("aiText", {"operationId": _operation_id(), "courseId": course_id, "transcriptText": _editor.text})
	await _handle_job_response(response, generation)

func _handle_job_response(response: Dictionary, generation: int = -1) -> void:
	if not _generation_active(_generation if generation == -1 else generation):
		return
	if not response.ok:
		host.notify(response.error)
		return
	_job = response.data
	await _show_job(_job, bool(response.get("offline", false)) or host.api.offline)

func _refresh_jobs() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	var response: Dictionary = await host.api.call_api("aiJobs")
	if not _generation_active(generation): return
	if not response.ok:
		host.notify(response.error)
		return
	if not _generation_active(generation) or not is_instance_valid(_job_list):
		return
	for child in _job_list.get_children():
		child.queue_free()
	var from_cache := bool(response.get("offline", false)) or bool(host.api.offline)
	if from_cache:
		host.label("以下为本机缓存的纪要，可能不是最新状态。生成、编辑和删除需要联网。", _job_list)
	for item in response.data.jobs:
		if item.courseId != course_id:
			continue
		var job: Dictionary = item
		host.button("%s · %s · %s" % [_status_name(job.status), _source_name(job.source), job.provider], _job_list, func(): await _show_job(job, from_cache))

func _show_job(job: Dictionary, from_cache: bool = false) -> void:
	if _panel_root != null and not _generation_active(_generation): return
	_generation += 1
	var generation := _generation
	_stop_record()
	_stop_preview()
	_job = job
	var panel: VBoxContainer = host.open_panel("纪要任务 · " + _source_name(job.source))
	_watch_panel(panel, generation)
	from_cache = from_cache or bool(host.api.offline)
	if from_cache:
		host.label("本机缓存纪要：内容和任务状态可能已过期。当前只供离线阅读与导出，修改需联网。", panel)
	host.label("输入：%s\n生成方式：%s\n状态：%s\n服务：%s" % [_input_name(job.get("inputSource", job.source)), _source_name(job.source), _status_name(job.status), job.provider], panel)
	if job.error != null:
		host.label(str(job.error), panel)
	if job.status == "awaiting_confirmation" and not from_cache:
		host.label("请对照课堂资料逐段校正原文。确认后才会生成纪要与题目。", panel)
		var editors: Array[TextEdit] = []
		for segment in job.segments:
			host.label("片段 %s · %.1f–%.1f秒\n原始：%s" % [segment.segmentId, segment.start, segment.end, segment.originalText], panel)
			var edit := TextEdit.new()
			edit.text = segment.text
			edit.custom_minimum_size = Vector2(0, 85)
			panel.add_child(edit)
			editors.append(edit)
		host.button("确认转写并生成", panel, func():
			if not _generation_active(generation): return
			var segments: Array = job.segments.duplicate(true)
			for i in range(segments.size()):
				segments[i].text = editors[i].text
			var response: Dictionary = await host.api.call_api("aiConfirm", {"operationId": _operation_id(), "segments": segments}, {"jobId": job.jobId})
			await _handle_job_response(response, generation))
	elif job.status == "succeeded" and job.minutes != null:
		_display_minutes(job, panel, from_cache)
		if not from_cache:
			host.button("重新生成纪要（复用已确认转写）", panel, func():
				if not _generation_active(generation): return
				var response: Dictionary = await host.api.call_api("aiRetry", {"operationId": _operation_id()}, {"jobId": job.jobId})
				await _handle_job_response(response, generation))
	elif (job.status == "failed" or job.status == "cancelled") and not from_cache:
		host.button("重试可恢复阶段", panel, func():
			if not _generation_active(generation): return
			var response: Dictionary = await host.api.call_api("aiRetry", {"operationId": _operation_id()}, {"jobId": job.jobId})
			await _handle_job_response(response, generation))
	if job.status != "succeeded" and not from_cache:
		host.button("取消任务", panel, func():
			if not _generation_active(generation): return
			var response: Dictionary = await host.api.call_api("aiCancel", {}, {"jobId": job.jobId})
			await _handle_job_response(response, generation))
	host.button("刷新任务进度", panel, func():
		if not _generation_active(generation): return
		var response: Dictionary = await host.api.call_api("aiJob", {}, {"jobId": job.jobId})
		await _handle_job_response(response, generation))
	if not from_cache:
		host.button("删除任务、纪要和录音", panel, func():
			if not _generation_active(generation): return
			var response: Dictionary = await host.api.call_api("aiDelete", {}, {"jobId": job.jobId})
			if not _generation_active(generation): return
			if response.ok:
				host.notify("私有纪要及派生文件已删除")
				open_minutes(course_id)
			else:
				host.notify(response.error))
	host.button("返回纪要列表", panel, func(): open_minutes(course_id))
	if job.status == "succeeded" and not from_cache:
		await host.refresh_save()

func _display_minutes(job: Dictionary, parent: VBoxContainer, from_cache: bool = false) -> void:
	var generation := _generation
	var minutes: Dictionary = job.minutes
	host.label(minutes.title, parent)
	for category in ["keyPoints", "concepts", "examples", "review"]:
		var names := {"keyPoints": "核心知识", "concepts": "概念解释", "examples": "课堂例子", "review": "复习事项"}
		host.label(names[category], parent)
		for item in minutes[category]:
			host.label("• %s [来源：%s]" % [item.text, ", ".join(item.sources)], parent)
	for item in minutes.uncertain:
		host.label("待核实：" + item, parent)
	if minutes.questions.is_empty():
		host.label("本纪要没有生成题目：规则摘录不虚构问题。每日学习仍使用独立示例审核题库。", parent)
	_draw_questions(minutes.questions, parent, true)
	host.label("原始与修订转写（用于追溯）", parent)
	for segment in job.segments:
		host.label("%s [%.1f–%.1f秒]\n原始：%s\n修订：%s" % [segment.segmentId, segment.start, segment.end, segment.originalText, segment.text], parent)
	if not from_cache:
		host.button("编辑纪要内容", parent, func(): _edit_minutes(job))
	host.button("导出纪要为文本", parent, func(): _export_minutes(job))
	if not minutes.questions.is_empty() and not from_cache:
		var question := OptionButton.new()
		for q in minutes.questions:
			question.add_item(q.prompt)
		parent.add_child(question)
		var reason := LineEdit.new()
		reason.placeholder_text = "错误原因与更正依据"
		parent.add_child(reason)
		host.button("报告选中题目的错误", parent, func():
			if not _generation_active(generation): return
			if reason.text.strip_edges().is_empty():
				host.notify("请说明错误原因")
				return
			var response: Dictionary = await host.api.call_api("aiReport", {"questionId": minutes.questions[question.selected].questionId, "reason": reason.text}, {"jobId": job.jobId})
			if not _generation_active(generation): return
			host.notify("错误报告已保存" if response.ok else response.error))

func _edit_minutes(job: Dictionary) -> void:
	if not _generation_active(_generation): return
	_generation += 1
	var generation := _generation
	var panel: VBoxContainer = host.open_panel("编辑课堂纪要")
	_watch_panel(panel, generation)
	host.label("修改文字后保存，原有课堂片段来源会保留。题目错误请通过报告入口提交。", panel)
	var draft: Dictionary = job.minutes.duplicate(true)
	var title := LineEdit.new()
	title.text = draft.title
	title.placeholder_text = "纪要标题"
	panel.add_child(title)
	var edits: Array = []
	var names := {"keyPoints": "核心知识", "concepts": "概念解释", "examples": "课堂例子", "review": "复习事项"}
	for field in ["keyPoints", "concepts", "examples", "review"]:
		host.label(names[field], panel)
		for item in draft[field]:
			var editor := TextEdit.new()
			editor.text = item.text
			editor.custom_minimum_size = Vector2(0, 85)
			panel.add_child(editor)
			edits.append({"target": item, "editor": editor})
	host.label("待核实事项（每行一项）", panel)
	var uncertain := TextEdit.new()
	uncertain.text = "\n".join(draft.uncertain)
	uncertain.custom_minimum_size = Vector2(0, 100)
	panel.add_child(uncertain)
	host.button("保存修改", panel, func():
		if not _generation_active(generation): return
		if title.text.strip_edges().is_empty():
			host.notify("标题不能为空")
			return
		draft.title = title.text.strip_edges()
		for change in edits:
			if change.editor.text.strip_edges().is_empty():
				host.notify("知识内容不能为空")
				return
			change.target.text = change.editor.text.strip_edges()
		draft.uncertain = Array(uncertain.text.split("\n", false))
		var response: Dictionary = await host.api.call_api("aiMinutes", {"minutes": draft}, {"jobId": job.jobId})
		await _handle_job_response(response, generation))
	host.button("返回纪要", panel, func(): await _show_job(job))

func _export_minutes(job: Dictionary) -> void:
	var generation := _generation
	if not _generation_active(generation): return
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.txt ; 文本纪要"])
	dialog.current_file = "课堂纪要.txt"
	host.add_child(dialog)
	dialog.file_selected.connect(func(path: String):
		if not _generation_active(generation):
			dialog.queue_free()
			return
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			host.notify("无法写入文件")
		else:
			var m: Dictionary = job.minutes
			file.store_line("%s\n来源：%s / %s\n" % [m.title, job.source, job.provider])
			for field in ["keyPoints", "concepts", "examples", "review"]:
				for item in m[field]:
					file.store_line("%s [来源：%s]" % [item.text, ", ".join(item.sources)])
			for item in m.uncertain:
				file.store_line("待核实：" + item)
			file.close()
			host.notify("纪要已导出")
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(800, 500))

func _choose_audio() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.wav,*.mp3,*.m4a,*.mp4,*.flac,*.ogg,*.webm ; 课堂音频"])
	host.add_child(dialog)
	dialog.file_selected.connect(func(path: String):
		dialog.queue_free()
		if _generation_active(generation): await _prepare_audio(path))
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(800, 500))

func _record() -> void:
	if not _generation_active(_generation): return
	if is_instance_valid(_recorder) and _recorder.active:
		return
	if is_instance_valid(_recorder):
		_recorder.queue_free()
	_stop_preview()
	_cancel_audio_preparation(true)
	var recording_scope: String = host.api.storage_scope()
	var recording_session: String = host.api.session_key()
	var recording_generation := _generation
	_recorder = recorder_factory.call() if OS.has_feature("editor") and recorder_factory.is_valid() else Recorder.new()
	host.add_child(_recorder)
	var recording_id := str(_recorder.get_instance_id())
	var recording_music := _hold_music(_recorder)
	_recorder.finished.connect(func(_path: String, _reason: String):
		if is_instance_valid(recording_music): recording_music.release("audio:"+recording_id) )
	_recorder.changed.connect(func(seconds: float, peak: float):
		if _generation_active(recording_generation) and is_instance_valid(_record_label):
			_record_label.text = "录音 %.1f秒 · 电平 %s%% · 本机保存，尚未上传" % [seconds, roundi(peak * 100)])
	_recorder.finished.connect(func(path: String, reason: String):
		if host.api.storage_scope() == recording_scope and host.api.session_key() == recording_session:
			_audio_path = path
			if _generation_active(recording_generation): host.notify(reason))
	var error: String = _recorder.start_recording()
	if not error.is_empty():
		host.notify(error)
		_recorder.queue_free()

func _stop_record() -> void:
	if is_instance_valid(_recorder):
		_recorder.stop_recording()

func _cancel_record() -> void:
	_stop_preview()
	_cancel_audio_preparation(true)
	if is_instance_valid(_recorder):
		_recorder.cancel_recording()
	_audio_path = ""
	host.notify("本机录音已删除")

func _set_preparing(value: bool) -> void:
	_preparing_audio = value
	for item in _audio_buttons:
		if is_instance_valid(item): item.disabled = value

func _cancel_audio_preparation(clear_source: bool = false) -> void:
	_audio_generation += 1
	if is_instance_valid(_audio_importer): _audio_importer.cancel()
	_prepared_audio = {}
	_set_preparing(false)
	if clear_source: _audio_path = ""

func _clear_audio_selection() -> void:
	_stop_record()
	_stop_preview()
	_cancel_audio_preparation(true)
	if is_instance_valid(_record_label): _record_label.text = "已清除选择。原始导入文件保持在原位置，尚未上传。"

func _prepare_audio(path: String) -> bool:
	if not _generation_active(_generation): return false
	_stop_record()
	_stop_preview()
	_cancel_audio_preparation()
	var error := _audio_preflight(path)
	if not error.is_empty():
		_audio_path = ""
		host.notify(error)
		return false
	var generation := _generation
	var audio_generation := _audio_generation
	var scope: String = host.api.storage_scope()
	_audio_path = path
	if not is_instance_valid(_audio_importer):
		_audio_importer = AudioImporter.new()
		host.add_child(_audio_importer)
		_audio_importer.stage_changed.connect(func(message: String):
			if _generation_active(_generation) and is_instance_valid(_record_label): _record_label.text = message)
	_set_preparing(true)
	var result: Dictionary = await _audio_importer.prepare(path,scope)
	if audio_generation != _audio_generation or not _generation_active(generation) or scope != host.api.storage_scope(): return false
	_set_preparing(false)
	if not result.ok:
		_audio_path = ""
		if not result.get("cancelled",false): host.notify(result.error)
		return false
	_prepared_audio = result
	if is_instance_valid(_record_label): _record_label.text = "%s · %.1f秒 · 可试听，尚未上传。" % [path.get_file(),result.duration]
	return true

func _ensure_prepared_audio() -> bool:
	if _preparing_audio:
		host.notify("音频正在本机准备，请稍候或取消。")
		return false
	if _audio_path.is_empty():
		host.notify("请先录音或导入音频")
		return false
	if is_instance_valid(_audio_importer) and not _prepared_audio.is_empty() and _audio_importer.is_prepared(_audio_path,host.api.storage_scope()): return true
	return await _prepare_audio(_audio_path)

func _listen() -> void:
	if not _generation_active(_generation): return
	_stop_record()
	_stop_preview()
	if not await _ensure_prepared_audio(): return
	var stream := AudioStreamWAV.load_from_file(str(_prepared_audio.previewPath))
	if stream == null:
		host.notify("试听音频不可用，请重新选择文件。")
		return
	_preview = AudioStreamPlayer.new()
	_preview.stream = stream
	host.add_child(_preview)
	_hold_music(_preview)
	var preview: AudioStreamPlayer = _preview
	preview.finished.connect(func():
		if _preview == preview: _stop_preview())
	_preview.play()

func _stop_preview() -> void:
	if is_instance_valid(_preview):
		_preview.stop()
		_preview.queue_free()
	_preview = null

func _upload() -> void:
	var generation := _generation
	if not _generation_active(generation): return
	_stop_record()
	_stop_preview()
	if not await _ensure_prepared_audio() or not _generation_active(generation): return
	if is_instance_valid(_status_label):
		_status_label.text = "主动上传中，请稍候…"
	var selected_generation := _audio_generation
	var response: Dictionary = await host.api.upload_audio(str(_prepared_audio.previewPath), course_id, _operation_id(), str(_prepared_audio.sourceSha256))
	if response.ok and selected_generation == _audio_generation and _generation_active(generation): _audio_path = ""
	await _handle_job_response(response, generation)

func _course_name() -> String:
	for course in host.content.get("courses",[]):
		if course.courseId == course_id: return str(course.name)
	return course_id

func _operation_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var s := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [s.substr(0, 8), s.substr(8, 4), s.substr(12, 4), s.substr(16, 4), s.substr(20, 12)]

func _watch_panel(panel: VBoxContainer, generation: int) -> void:
	var next_scope := str(host.api.storage_scope())
	_stop_record()
	_stop_preview()
	_cancel_audio_preparation(not _panel_scope.is_empty() and _panel_scope != next_scope)
	if not _panel_scope.is_empty() and _panel_scope != next_scope: _job = {}
	_panel_root = weakref(panel)
	_panel_api = weakref(host.api)
	_panel_session = str(host.api.session_key())
	_panel_scope = next_scope
	panel.tree_exiting.connect(func():
		if _generation == generation:
			_stop_record()
			_stop_preview()
			_cancel_audio_preparation()
			_generation += 1)

func _generation_active(generation: int) -> bool:
	if generation != _generation or not is_instance_valid(host) or host.is_queued_for_deletion() or not is_instance_valid(host.api) or _panel_api == null or _panel_api.get_ref() != host.api:
		return false
	if _panel_root == null or _panel_session != str(host.api.session_key()) or _panel_scope != str(host.api.storage_scope()):
		return false
	var ancestor: Node = _panel_root.get_ref()
	if not is_instance_valid(ancestor): return false
	while is_instance_valid(ancestor):
		if ancestor.is_queued_for_deletion(): return false
		ancestor = ancestor.get_parent()
	return true

func _course_reward_notice() -> String:
	var rewards: Dictionary = host.content.get("rules", {}).get("rewards", {})
	var limit := clampi(int(rewards.get("courseDailyLimit", 3)), 0, 3)
	if limit == 0:
		return "当天课程奖励关闭，仍可练习并查看解析。游戏GPA与真实教务成绩无关。"
	return "每课每日首次通过可领%d星石、编队每人%d经验；每天最多领取%d门课程奖励。游戏GPA与真实教务成绩无关。" % [int(rewards.get("courseStones", 50)), int(rewards.get("courseXp", 20)), limit]

func _audio_preflight(path: String) -> String:
	var extension := path.get_extension().to_lower()
	if not extension in ["wav", "mp3", "m4a", "mp4", "flac", "ogg", "webm"]:
		return "不支持的音频格式"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "音频不可读"
	var size := file.get_length()
	file.close()
	if size == 0 or size > 100 * 1024 * 1024:
		return "音频大小必须为1字节至100MB"
	return ""

func _source_name(source: String) -> String:
	return {"sample": "内置示例", "manual": "手工文本", "live": "实时模型", "rule": "规则摘录"}.get(source, source)

func _input_name(source: String) -> String:
	return {"sample": "内置示例", "manual": "手工转写", "live": "用户音频"}.get(source, source)

func _status_name(status: String) -> String:
	return {"waiting": "等待处理", "uploading": "上传中", "transcribing": "转写中", "awaiting_confirmation": "等待确认转写", "generating": "生成中", "succeeded": "已完成", "failed": "失败，可重试", "cancelled": "已取消"}.get(status, status)

func _review_cache_path(user_id: String, selected_course_id: String, expected_scope: String = "") -> String:
	if user_id.is_empty() or selected_course_id.is_empty(): return ""
	var scope := str(host.api.storage_scope(user_id)) if expected_scope.is_empty() else expected_scope
	return "user://study_review/v2/%s/%s.json" % [scope, selected_course_id.sha256_text()]

func _valid_integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and value >= minimum and value <= maximum

func _valid_review_questions(value: Variant, minimum: int = 5) -> bool:
	if not value is Array or value.size() < minimum or value.size() > REVIEW_CACHE_LIMIT:
		return false
	var ids: Dictionary = {}
	for item in value:
		if not item is Dictionary:
			return false
		for field in ["questionId", "kind", "prompt", "explanation"]:
			if not item.get(field) is String or item[field].is_empty():
				return false
		if item.questionId.length() > 80 or ids.has(item.questionId) or item.prompt.length() > 2000 or item.explanation.length() > 3000:
			return false
		ids[item.questionId] = true
		if not item.kind in ["single", "boolean"] or not item.get("options") is Array or item.options.size() < 2 or item.options.size() > 6:
			return false
		if item.kind == "boolean" and item.options.size() != 2:
			return false
		var options: Dictionary = {}
		for option in item.options:
			if not option is String or option.is_empty() or option.length() > 1000 or options.has(option):
				return false
			options[option] = true
		if not _valid_integer(item.get("answer"), 0, item.options.size() - 1) or not _valid_integer(item.get("version"), 1, 1000000) or not item.get("reviewed") is bool:
			return false
		if not item.get("sources") is Array or item.sources.is_empty() or item.sources.size() > 100:
			return false
		for source in item.sources:
			if not source is String or source.is_empty() or source.length() > 80:
				return false
	return true

func _load_review_cache(user_id: String, selected_course_id: String) -> Dictionary:
	var path := _review_cache_path(user_id, selected_course_id)
	if path.is_empty() or not FileAccess.file_exists(path):
		var legacy_path := "user://study_review/%s_%s.json" % [user_id.sha256_text(),selected_course_id.sha256_text()]
		if FileAccess.file_exists(legacy_path):
			return {"ok":false,"error":"旧版复习缓存缺少服务地址归属，已原样保留待核对，不自动迁移；请在当前服务重新学习。"}
		return {"ok": false, "error": "本机没有当前服务与账号的已学题缓存；请联网完成一次答题后再复习。"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 2 * 1024 * 1024:
		return {"ok": false, "error": "本机复习缓存无法读取。"}
	var parser := JSON.new()
	var parse_result := parser.parse(file.get_as_text())
	file.close()
	if parse_result != OK:
		return {"ok": false, "error": "本机复习缓存已损坏，无法使用；请联网答题后更新。"}
	var data: Variant = parser.data
	if not data is Dictionary or data.get("schemaVersion") != REVIEW_CACHE_VERSION or data.get("scope") != str(host.api.storage_scope(user_id)) or data.get("userId") != user_id or data.get("courseId") != selected_course_id or not _valid_review_questions(data.get("questions")):
		return {"ok": false, "error": "本机复习缓存已损坏或不属于此账号，无法使用；请联网答题后更新。"}
	return {"ok": true, "questions": data.questions, "error": ""}

func _save_review_cache(questions: Array, selected_course_id: String, expected_user_id: String, expected_scope: String = "") -> bool:
	if expected_scope.is_empty(): expected_scope = str(host.api.storage_scope(expected_user_id))
	if expected_user_id.is_empty() or str(host.api.user_id) != expected_user_id or str(host.api.storage_scope()) != expected_scope or not _valid_review_questions(questions) or questions.size() != 5:
		return false
	var merged: Array = questions.duplicate(true)
	var ids: Dictionary = {}
	for question in merged:
		ids[question.questionId] = true
	var old := _load_review_cache(expected_user_id, selected_course_id)
	if old.ok:
		for question in old.questions:
			if not ids.has(question.questionId) and merged.size() < REVIEW_CACHE_LIMIT:
				merged.append(question)
	var path := _review_cache_path(expected_user_id, selected_course_id, expected_scope)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"schemaVersion": REVIEW_CACHE_VERSION, "scope": expected_scope, "userId": expected_user_id, "courseId": selected_course_id, "questions": merged}))
	file.flush()
	var result := file.get_error()
	file.close()
	if result != OK:
		DirAccess.remove_absolute(temporary)
		return false
	return DirAccess.rename_absolute(temporary, path) == OK

func _start_offline_review(parent: VBoxContainer) -> void:
	_offline_review = true
	_review_user_id = str(host.api.user_id)
	_review_scope = str(host.api.storage_scope())
	host.label("离线复习，不发奖、不修改云端成绩。仅使用此账号已经学过并保存在本机的题目。", parent)
	var cache := _load_review_cache(_review_user_id, course_id)
	if not cache.ok:
		host.label(cache.error, parent)
		host.button("重试联网课程", parent, func(): open(course_id))
		return
	_paper = {"questions": cache.questions.slice(0, 5), "courseId": course_id}
	_answers.assign([-1, -1, -1, -1, -1])
	_answers_box = VBoxContainer.new()
	parent.add_child(_answers_box)
	_draw_questions(_paper.questions, _answers_box, false)
	host.button("提交本地复习（无奖励）", parent, _submit)
	host.button("重试联网课程", parent, func(): open(course_id))

func _open_offline_only() -> void:
	if _panel_root != null and not _generation_active(_generation): return
	_generation += 1
	var panel: VBoxContainer = host.open_panel("离线复习 · " + _course_name())
	_watch_panel(panel, _generation)
	_start_offline_review(panel)

func _submit_offline() -> void:
	if str(host.api.user_id) != _review_user_id or str(host.api.storage_scope()) != _review_scope:
		host.notify("账号或服务已切换，请重新进入课程。")
		return
	if not _valid_review_questions(_paper.get("questions")):
		host.notify("本机复习题目不可用，请重新进入课程。")
		return
	var score := 0
	for i in range(5):
		if _answers[i] == int(_paper.questions[i].answer):
			score += 20
	_generation += 1
	var panel: VBoxContainer = host.open_panel("离线复习结果 · " + _course_name())
	_watch_panel(panel, _generation)
	host.label("本次本地练习：%s分。离线复习不发星石、不发经验，也不修改云端成绩。" % score, panel)
	_draw_questions(_paper.questions, panel, true)
	host.button("再练一次（无奖励）", panel, _open_offline_only)
	host.button("返回联网课程", panel, func(): open(course_id))

func checkpoint_local() -> void:
	_stop_record()
	_stop_preview()
	_cancel_audio_preparation()

func dispose() -> void:
	_generation += 1
	_stop_record()
	if is_instance_valid(_recorder): _recorder.queue_free()
	_recorder = null
	_stop_preview()
	_cancel_audio_preparation(true)
	if is_instance_valid(_audio_importer): _audio_importer.dispose()

func _hold_music(node: Node) -> Node:
	if not "music" in host or not is_instance_valid(host.music): return null
	var controller: Node = host.music
	var reason := "audio:" + str(node.get_instance_id())
	controller.suspend(reason)
	node.tree_exiting.connect(func():
		if is_instance_valid(controller): controller.release(reason))
	return controller
