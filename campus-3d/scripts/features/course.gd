extends Control

signal closed
var course_id = "physics"
var course: Dictionary = {}
var questions: Array = []
var index = 0
var answers: Array = []
var content: VBoxContainer
var source_select: OptionButton
var note_sources: Array = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll = ScrollContainer.new()
	AppUI.margin(self, 30).add_child(scroll)
	content = AppUI.column(16)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	for c in Game.config.courses:
		if c.id == course_id:
			course = c
	questions = course.get("questions", []).duplicate(true)
	_intro()

func _clear() -> void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()

func _header(subtitle: String) -> void:
	var line = AppUI.row()
	line.add_child(AppUI.expand(AppUI.label(course.get("title", "课堂") + " / " + subtitle, 26)))
	line.add_child(AppUI.button("返回校园", func(): closed.emit()))
	content.add_child(line)

func _intro() -> void:
	_clear()
	_header("课后复习")
	content.add_child(AppUI.paragraph("每天每门课程首次达到 60 分：50 星石 + 编队每人 20 经验。错题可看解析后重试。本版本使用本机日期与本地存档，不具备联网防作弊能力。"))
	content.add_child(AppUI.label("选择课程资料", 18, AppUI.MINT))
	source_select = OptionButton.new()
	source_select.add_item("已审核示例课程 · 非 AI 实时生成")
	note_sources = []
	for note in Game.state.notes:
		if note.get("course_id", "") == course_id and note.get("questions", []).size() == 5:
			note_sources.append(note)
			source_select.add_item(str(note.get("title", "课堂纪要")) + " · " + str(note.get("generated_by", "")))
	content.add_child(source_select)
	var summary = AppUI.paragraph(course.get("summary", ""), 20, AppUI.INK)
	content.add_child(summary)
	source_select.item_selected.connect(func(i):
		if i == 0:
			questions = course.questions.duplicate(true)
			summary.text = course.summary
		else:
			questions = note_sources[i-1].questions.duplicate(true)
			summary.text = str(note_sources[i-1].get("summary", ""))
	)
	content.add_child(AppUI.button("开始答题 · 共 5 题", func(): index = 0; answers.clear(); _question()))

func _question() -> void:
	_clear()
	_header("%d / %d" % [index+1, questions.size()])
	var q = questions[index]
	content.add_child(AppUI.label("QUESTION %02d" % (index+1), 14, AppUI.MINT))
	content.add_child(AppUI.paragraph(q.question, 26, AppUI.INK))
	var options: Array = []
	for i in range(q.options.size()):
		var b = AppUI.button(char(65+i) + "    " + str(q.options[i]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 56
		content.add_child(b)
		options.append(b)
		b.pressed.connect(func():
			for opt in options:
				opt.disabled = true
			answers.append(i)
			var correct = i == int(q.answer)
			content.add_child(AppUI.label("回答正确" if correct else "再复习一下 · 正确选项 " + char(65+int(q.answer)), 20, AppUI.MINT if correct else AppUI.GOLD))
			content.add_child(AppUI.paragraph(str(q.explanation), 18, AppUI.INK))
			content.add_child(AppUI.paragraph("依据：" + str(q.get("source", "未提供"))))
			content.add_child(AppUI.button("查看成绩" if index == questions.size()-1 else "下一题", func():
				index += 1
				if index < questions.size():
					_question()
				else:
					_result()
			))
		)

func _result() -> void:
	var score = 0
	for i in range(answers.size()):
		if int(answers[i]) == int(questions[i].answer):
			score += 20
	var result = Game.complete_quiz(course_id, score)
	_clear()
	_header("复习记录")
	content.add_child(AppUI.label(str(score) + " 分", 64, AppUI.MINT if score >= 60 else AppUI.GOLD))
	content.add_child(AppUI.label("游戏内 GPA  %.1f" % result.gpa if score >= 60 else "待复习 · 不扣资源", 24))
	content.add_child(AppUI.paragraph("本次获得 %d 星石。%s" % [result.stars, "含一次性新手奖励。" if int(result.stars) > 50 else "当天重复练习不重复领奖。"], 20))
	content.add_child(AppUI.paragraph("这是游戏学习记录，不是真实学校成绩。"))
	content.add_child(AppUI.button("再复习一次", _intro))
