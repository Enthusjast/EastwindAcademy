extends RefCounted
## 本地规则纪要 / 出题（无模型服务时的降级路径）。
##
## 规划书第 5 章允许"无文本模型时使用明确标注的规则摘要"，但禁止用固定示例冒充识别结果。
## 这里只根据用户粘贴/校正的文本做句子抽取、数字填空和关键词填空，
## 生成结果必须标注 generated_by = "local_rules_v1"。

const MAX_QUESTIONS := 5
const STOP_CHARS := "的了是在和与也就都而及其这那有为对从到把被让给很更最不没可要会能"
const STOP_WORDS := [
	"我们", "你们", "他们", "这个", "那个", "可以", "就是", "然后", "所以", "因为",
	"如果", "但是", "以及", "一个", "什么", "没有", "进行", "通过", "这些", "那些",
	"不是", "可能", "需要", "应该", "老师", "同学", "今天", "大家", "时候", "这样",
]

static func build(course_title: String, text: String) -> Dictionary:
	var clean := text.strip_edges()
	var sentences := split_sentences(clean)
	if sentences.size() < 3 or clean.length() < 20:
		return {"error": "文本太短，至少需要 3 句、20 字以上。"}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(clean)
	var terms := top_terms(clean, 10)
	# 双语课堂：中文术语之外再补英文词，否则全英文段落抽不到填空关键词。
	for word in english_terms(clean, 8):
		if not terms.has(word):
			terms.append(word)
	var questions: Array = []
	var used: Dictionary = {}
	var used_answers: Dictionary = {}

	# 1) 数字填空：优先带单位的数字，答案唯一且可核对
	for sentence in sentences:
		if questions.size() >= 2:
			break
		var num := first_number(sentence)
		if num.is_empty() or used.has(sentence):
			continue
		var blank: String = _replace_first(sentence, num, "____")
		if blank == sentence:
			continue
		var options := number_options(num, rng)
		if options.size() < 3:
			continue
		options = _shuffle(options, rng)
		used_answers[num] = true
		questions.append({
			"question": "填空：" + blank,
			"type": "numeric_fill",
			"options": options,
			"answer": options.find(num),
			"explanation": "原文给出的数值是 " + num + "。",
			"source": _clip(sentence),
		})
		used[sentence] = true

	# 2) 关键词填空：从高频词里挑，干扰项用同段其他术语
	var term_pool: Array = []
	for term in terms:
		if not term_pool.has(term):
			term_pool.append(term)
	for sentence in sentences:
		if questions.size() >= 4:
			break
		if used.has(sentence):
			continue
		var hit := ""
		for term in term_pool:
			if used_answers.has(term) or term.length() < 2:
				continue
			var at: int = sentence.find(term)
			if at < 0 or at + term.length() > sentence.length() - 2:
				continue
			if _occurrences(sentences, term) < 2:
				continue
			hit = term
			break
		if hit.is_empty():
			continue
		var blank: String = _replace_first(sentence, hit, "____")
		if blank == sentence:
			continue
		var options: Array = [hit]
		for term in term_pool:
			if options.size() >= 4:
				break
			if term != hit and not options.has(term):
				options.append(term)
		while options.size() < 3:
			options.append("以上都不是" if options.size() == 2 else "材料未提及")
		options = _shuffle(options, rng)
		questions.append({
			"question": "填空：" + blank,
			"type": "term_fill",
			"options": options,
			"answer": options.find(hit),
			"explanation": "原文关键词是「" + hit + "」。",
			"source": _clip(sentence),
		})
		used[sentence] = true
		used_answers[hit] = true

	# 3) 判断题：先只出"被改错"的陈述（有区分度），不够 5 题再补原样陈述
	for pass_index in range(2):
		for sentence in sentences:
			if questions.size() >= 5:
				break
			if used.has(sentence):
				continue
			var changed: String = sentence
			var num := first_number(sentence)
			if not num.is_empty():
				changed = _replace_first(sentence, num, _perturb_number(num))
			else:
				for term in term_pool:
					if sentence.find(term) < 0:
						continue
					var swap := ""
					for other in term_pool:
						if other != term and sentence.find(other) < 0 and str(other).length() >= 2:
							swap = str(other)
							break
					changed = _replace_first(sentence, term, swap if not swap.is_empty() else "该概念")
					break
			var is_true: bool = changed == sentence
			if pass_index == 0 and is_true:
				continue
			questions.append({
				"question": "判断：" + changed,
				"type": "true_false",
				"options": ["正确", "错误"],
				"answer": 0 if is_true else 1,
				"explanation": "原文：" + sentence,
				"source": _clip(sentence),
			})
			used[sentence] = true

	if questions.size() < MAX_QUESTIONS:
		return {"error": "可用句子不足，只能生成 %d 题，请补充课堂文本。" % questions.size()}
	# 出题自检：选项必须互不相同、答案下标必须落在选项内，否则宁可少一题也不给错题。
	var verified: Array = []
	var stems: Dictionary = {}
	for q in questions:
		var options_check: Array = q.get("options", [])
		if options_check.size() < 2:
			continue
		var duplicate_option := false
		var seen_option: Dictionary = {}
		for opt in options_check:
			var key := str(opt)
			if seen_option.has(key):
				duplicate_option = true
				break
			seen_option[key] = true
		if duplicate_option:
			continue
		var answer_index := int(q.get("answer", -1))
		if answer_index < 0 or answer_index >= options_check.size():
			continue
		var stem := str(q.get("question", ""))
		if stem.is_empty() or stems.has(stem):
			continue
		stems[stem] = true
		verified.append(q)
	if verified.size() < MAX_QUESTIONS:
		return {"error": "可用句子不足，自检后只剩 %d 题，请补充课堂文本。" % verified.size()}
	questions = verified

	var key_points: Array = []
	for sentence in sentences:
		if key_points.size() >= 4:
			break
		if first_number(sentence).is_empty() and terms.is_empty():
			continue
		key_points.append({"text": _clip(sentence), "source": _clip(sentence)})
	if key_points.is_empty():
		for i in range(mini(3, sentences.size())):
			key_points.append({"text": _clip(sentences[i]), "source": _clip(sentences[i])})

	var summary := ""
	for i in range(mini(2, sentences.size())):
		summary += sentences[i]
		if summary.length() >= 80:
			break
	if summary.length() < 30 and sentences.size() > 0:
		summary += sentences[0]
	return {
		"title": course_title + " · 本地规则纪要",
		"summary": summary.substr(0, 180),
		"course_id": "",
		"questions": questions.slice(0, MAX_QUESTIONS),
		"key_points": key_points,
		"generated_by": "local_rules_v1",
		"source_text": clean,
		"notice": "本地规则生成，未调用语音/语言模型；题目只做字面填空与真假判断。",
	}


static func split_sentences(text: String) -> Array:
	var out: Array = []
	var buffer := ""
	for i in range(text.length()):
		var ch := text.substr(i, 1)
		buffer += ch
		if ch in ["。", "！", "？", "!", "?", "；", ";", "\n"]:
			var s := buffer.strip_edges()
			s = s.trim_suffix("。").trim_suffix("！").trim_suffix("？")
			s = s.trim_suffix("!").trim_suffix("?").trim_suffix("；").trim_suffix(";")
			if s.length() >= 6:
				out.append(s)
			buffer = ""
	var tail := buffer.strip_edges()
	if tail.length() >= 6:
		out.append(tail)
	return out


static func first_number(sentence: String) -> String:
	var re := RegEx.new()
	re.compile("(\\d+(?:\\.\\d+)?)\\s*(m/s²|m/s|kg|km|cm|mm|m|s|%|℃|倍|次|米|秒|千克|分钟|小时)?")
	var offset := 0
	while offset < sentence.length():
		var m := re.search(sentence, offset)
		if m == null:
			return ""
		var value := m.get_string(1)
		var unit := m.get_string(2)
		var tail_index := m.get_end()
		# 公式里的系数（2π、3D、1e5）不适合当填空题答案，跳过继续找带单位的数字
		var tail := sentence.substr(tail_index, 1)
		var tail_code := tail.unicode_at(0) if tail.length() > 0 else 0
		var greek := tail_code >= 0x0370 and tail_code <= 0x03FF
		var latin := (tail_code >= 65 and tail_code <= 90) or (tail_code >= 97 and tail_code <= 122)
		if unit.is_empty() and (greek or latin):
			offset = m.get_end()
			continue
		return value + unit
	return ""


static func number_options(num: String, rng: RandomNumberGenerator) -> Array:
	var re := RegEx.new()
	re.compile("^(\\d+(?:\\.\\d+)?)(.*)$")
	var m := re.search(num)
	if m == null:
		return []
	var value := float(m.get_string(1))
	var unit := m.get_string(2)
	var values: Array = [value]
	for factor in [0.5, 2.0, 1.5, 3.0]:
		var v: float = value * factor
		if v > 0.0 and not values.has(v):
			values.append(v)
	var out: Array = []
	for v in values:
		var text := _format_number(v) + unit
		if not out.has(text):
			out.append(text)
	if out.size() < 3:
		return []
	var answer := out.find(num)
	if answer < 0:
		out[0] = num
	return out


static func _perturb_number(num: String) -> String:
	var re := RegEx.new()
	re.compile("^(\\d+(?:\\.\\d+)?)(.*)$")
	var m := re.search(num)
	if m == null:
		return num
	var value := float(m.get_string(1))
	return _format_number(value * 2.0) + m.get_string(2)


static func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.1f" % value


static func top_terms(text: String, limit: int) -> Array:
	var counts: Dictionary = {}
	var n := text.length()
	for size in range(2, 5):
		for i in range(0, n - size + 1):
			var gram := text.substr(i, size)
			if not _is_chinese(gram):
				continue
			var bad := false
			for word in STOP_WORDS:
				if gram == word:
					bad = true
					break
			if bad:
				continue
			for ch in STOP_CHARS:
				if gram.find(ch) >= 0:
					bad = true
					break
			if bad:
				continue
			counts[gram] = int(counts.get(gram, 0)) + 1
	var scored: Array = []
	for gram in counts.keys():
		var score := int(counts[gram]) * float(gram.length())
		if int(counts[gram]) >= 2 or str(gram).length() >= 3:
			scored.append([score, gram])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []
	for pair in scored:
		var term := str(pair[1])
		var redundant := false
		for existing in out:
			if str(existing).find(term) >= 0 or term.find(str(existing)) >= 0:
				redundant = true
				break
		if not redundant:
			out.append(term)
		if out.size() >= limit:
			break
	return out


## 英文/缩写术语：面向双语课件，取长度 >= 4 的词，按出现次数排序。
static func _occurrences(sentences: Array, term: String) -> int:
	var total := 0
	for sentence in sentences:
		var at: int = str(sentence).find(term)
		while at >= 0:
			total += 1
			at = str(sentence).find(term, at + term.length())
	return total


static func english_terms(text: String, limit: int) -> Array:
	var re := RegEx.new()
	re.compile("[A-Za-z][A-Za-z\\-]{3,}")
	var counts: Dictionary = {}
	for m in re.search_all(text):
		var word := m.get_string(0)
		var lower := word.to_lower()
		if lower in ["this", "that", "with", "from", "have", "will", "your", "they", "there", "their", "which", "when", "what", "been", "were", "also", "than", "then", "into", "more", "some", "such", "only", "other", "these", "those", "about", "would", "could", "should"]:
			continue
		counts[lower] = int(counts.get(lower, 0)) + 1
	var scored: Array = []
	for word in counts.keys():
		scored.append([int(counts[word]) * str(word).length(), word])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []
	for pair in scored:
		out.append(str(pair[1]))
		if out.size() >= limit:
			break
	return out


static func _is_chinese(text: String) -> bool:
	for i in range(text.length()):
		var code := text.unicode_at(i)
		if code < 0x4E00 or code > 0x9FFF:
			return false
	return true


static func _shuffle(items: Array, rng: RandomNumberGenerator) -> Array:
	var out := items.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


static func _replace_first(text: String, term: String, replacement: String) -> String:
	var index := text.find(term)
	if index < 0:
		return text
	return text.substr(0, index) + replacement + text.substr(index + term.length())


static func _clip(text: String, limit: int = 80) -> String:
	var s := text.strip_edges()
	return s if s.length() <= limit else s.substr(0, limit) + "…"
