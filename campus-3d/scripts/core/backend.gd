extends Node
## 后端同步层（可选）。后端不可用时自动退回本地存档，游戏仍可运行。
## 规划书要求：服务端为正式依据；断网只开放无奖励练习。
## 用法：Backend.enabled 为 true 时登录/结算走 HTTP；失败自动降级并提示。

const BASE := "http://127.0.0.1:8766"

signal state_synced(state: Dictionary)
signal sync_failed(reason: String)

var enabled := false
var token := ""
var online := false
var last_error := ""
var _pending: Array = []
var _checking := false

func _ready() -> void:
	probe()

func probe() -> void:
	if _checking:
		return
	_checking = true
	var req := HTTPRequest.new()
	req.timeout = 3.0
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		online = code == 200 and body.size() > 0
		enabled = online
		_checking = false
		req.queue_free()
		if not online:
			last_error = "后端未启动"
	)
	var err := req.request(BASE + "/health")
	if err != OK:
		online = false
		enabled = false
		_checking = false
		last_error = "无法连接后端"
		req.queue_free()

func _post(path: String, payload: Dictionary, callback: Callable) -> void:
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		var data: Dictionary = {}
		if body.size() > 0:
			var parsed = JSON.parse_string(body.get_string_from_utf8())
			if parsed is Dictionary:
				data = parsed
		if code >= 200 and code < 300:
			callback.call(true, data)
		else:
			last_error = str(data.get("detail", "请求失败(%d)" % code))
			callback.call(false, data)
		req.queue_free()
	)
	var err := req.request(BASE + path, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		last_error = "请求无法发出"
		callback.call(false, {})
		req.queue_free()

func register(username: String, password: String, callback: Callable) -> void:
	_post("/v1/auth/register", {"username": username, "password": password}, func(ok: bool, data: Dictionary) -> void:
		if ok and data.has("token"):
			token = str(data["token"])
			online = true
			enabled = true
			state_synced.emit(data.get("state", {}))
		callback.call(ok, data)
	)

func login(username: String, password: String, callback: Callable) -> void:
	_post("/v1/auth/login", {"username": username, "password": password}, func(ok: bool, data: Dictionary) -> void:
		if ok and data.has("token"):
			token = str(data["token"])
			online = true
			enabled = true
			state_synced.emit(data.get("state", {}))
		callback.call(ok, data)
	)

func push_state(state: Dictionary) -> void:
	if not enabled or token == "":
		return
	_post("/v1/state", state, func(ok: bool, _d: Dictionary) -> void:
		if not ok:
			sync_failed.emit(last_error)
	)

func submit_course(course_id: String, score: int, callback: Callable) -> void:
	if not enabled:
		callback.call(false, {"detail": "离线模式：本次练习不发放奖励"})
		return
	_post("/v1/course/submit", {"course_id": course_id, "score": score}, callback)

func gacha(count: int, op_id: String, callback: Callable) -> void:
	if not enabled:
		callback.call(false, {"detail": "离线模式：无法抽卡"})
		return
	_post("/v1/gacha", {"count": count, "op_id": op_id}, callback)

func finish_battle(payload: Dictionary, callback: Callable) -> void:
	if not enabled:
		callback.call(false, {"detail": "离线模式：本场不计奖励"})
		return
	_post("/v1/battle/finish", payload, callback)

func finish_experiment(data: Dictionary, callback: Callable) -> void:
	if not enabled:
		callback.call(false, {"detail": "离线模式：实验成绩仅本地记录"})
		return
	_post("/v1/experiment/finish", {"data": data}, callback)
