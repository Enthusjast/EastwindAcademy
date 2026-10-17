extends Node
signal network_changed(is_offline: bool)

var base_url := "http://127.0.0.1:8787"
var token := ""
var user_id := ""
var pending: Dictionary = {}
var offline := false

func _ready() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		base_url = str(config.get_value("network", "url", base_url))
	if FileAccess.file_exists("user://pending.json"):
		var data: Variant = _parse_json(FileAccess.get_file_as_string("user://pending.json"))
		if data is Dictionary:
			pending = data

func new_operation_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0,8),hex.substr(8,4),hex.substr(12,4),hex.substr(16,4),hex.substr(20,12)]

func _save_pending() -> void:
	var file := FileAccess.open("user://pending.json", FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(pending))


func _parse_json(text: String) -> Variant:
	var parser := JSON.new()
	if parser.parse(text) != OK: return null
	return parser.data

func _error_message(data: Variant) -> String:
	if data is Dictionary:
		var detail: Variant = data.get("error", {})
		if detail is Dictionary and detail.get("message", null) is String:
			return str(detail.message).substr(0, 500)
		if data.get("message", null) is String:
			return str(data.message).substr(0, 500)
	return "服务器响应异常，请检查服务地址。"

func _set_offline(value: bool) -> void:
	if offline != value:
		offline = value
		network_changed.emit(value)

func _fingerprint(operation: String, body: Dictionary, params: Dictionary) -> String:
	var data := body.duplicate(true)
	data.erase("operationId")
	return (operation + JSON.stringify(data) + JSON.stringify(params)).sha256_text()

func _cache_path(operation: String, params: Dictionary) -> String:
	var directory := "user://response-cache/" + user_id.sha256_text()
	DirAccess.make_dir_recursive_absolute(directory)
	return directory + "/" + (operation + JSON.stringify(params)).sha256_text() + ".json"

func _cacheable(operation: String) -> bool:
	return not user_id.is_empty() and operation in ["save", "courses", "paper", "mistakes", "aiJobs", "aiJob"]

func _network_failure(operation: String, params: Dictionary) -> Dictionary:
	_set_offline(true)
	if _cacheable(operation):
		var path := _cache_path(operation, params)
		if FileAccess.file_exists(path):
			var data: Variant = _parse_json(FileAccess.get_file_as_string(path))
			if ApiContracts.validate_response(operation, data):
				return {"ok":true,"data":data,"error":"","offline":true}
	return {"ok":false,"error":"连接中断；仅可使用已缓存内容进行无奖励复习。重连后先查询未完成操作。","offline":true}

func _remember_response(operation: String, params: Dictionary, data: Variant) -> void:
	if not _cacheable(operation): return
	var file := FileAccess.open(_cache_path(operation, params), FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(data))

func call_api(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	if not ApiContracts.ENDPOINTS.has(operation):
		return {"ok": false, "error": "未知接口"}
	if not (base_url.begins_with("https://") or base_url.begins_with("http://127.0.0.1:") or base_url.begins_with("http://localhost:")):
		return {"ok": false, "error": "远程服务必须使用 HTTPS"}
	var endpoint: Dictionary = ApiContracts.ENDPOINTS[operation]
	var path: String = endpoint.path
	for key in params:
		path = path.replace(":" + key, str(params[key]).uri_encode())
	var headers := PackedStringArray()
	if not endpoint.method in ["GET", "DELETE"]:
		headers.append("Content-Type: application/json")
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var op_id := str(body.get("operationId", ""))
	var fingerprint := _fingerprint(operation, body, params)
	if not op_id.is_empty():
		for previous_id in pending.keys():
			var previous: Dictionary = pending[previous_id]
			if previous.get("userId", "") == user_id and previous.get("fingerprint", "") == fingerprint:
				op_id = previous_id
				body["operationId"] = op_id
				var known: Dictionary = await call_api("operation", {}, {"operationId":op_id})
				if known.ok:
					pending.erase(op_id)
					_save_pending()
					var stored: Variant = known.data.result
					if stored is Dictionary and stored.get("deleted", false):
						return {"ok":false,"error":"该操作的私有内容已删除"}
					if ApiContracts.validate_response(operation, stored):
						return {"ok":true,"data":stored,"error":"","recovered":true}
				if not known.ok and int(known.get("status", 0)) != 404:
					return known
				break
		pending[op_id] = {"operation":operation,"userId":user_id,"fingerprint":fingerprint}
		_save_pending()
	var request := HTTPRequest.new()
	request.timeout = 25.0
	add_child(request)
	var methods := {"GET": HTTPClient.METHOD_GET, "POST": HTTPClient.METHOD_POST, "PUT": HTTPClient.METHOD_PUT, "DELETE": HTTPClient.METHOD_DELETE}
	var err := request.request(base_url + path, headers, methods[endpoint.method], "" if endpoint.method in ["GET", "DELETE"] else JSON.stringify(body))
	if err != OK:
		request.queue_free()
		return _network_failure(operation, params)
	var result: Array = await request.request_completed
	request.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS:
		return _network_failure(operation, params)
	_set_offline(false)
	var data: Variant = _parse_json(result[3].get_string_from_utf8())
	if result[1] < 200 or result[1] >= 300:
		if not op_id.is_empty() and result[1] < 500:
			pending.erase(op_id)
			_save_pending()
		return {"ok": false, "error": _error_message(data), "status": result[1]}
	if not ApiContracts.validate_response(operation, data):
		return {"ok": false, "error": "响应字段不完整，请更新客户端", "status": result[1]}
	if not op_id.is_empty():
		pending.erase(op_id)
		_save_pending()
	_remember_response(operation, params, data)
	return {"ok": true, "data": data, "error": ""}

func recover_pending() -> Array:
	var recovered: Array = []
	for op_id in pending.keys():
		if pending[op_id].get("userId", "") != user_id:
			continue
		var result: Dictionary = await call_api("operation", {}, {"operationId": op_id})
		if result.ok:
			recovered.append(result.data)
			pending.erase(op_id)
	_save_pending()
	return recovered

func upload_audio(path: String, course_id: String, operation_id: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {"ok": false, "error": "无法打开音频"}
	if file.get_length() > 100 * 1024 * 1024:
		return {"ok": false, "error": "音频超过100MB"}
	var ext := path.get_extension().to_lower()
	if not ext in ["wav", "mp3", "ogg", "flac", "m4a", "mp4", "webm"]:
		return {"ok": false, "error": "不支持该音频格式"}
	var file_bytes := file.get_buffer(file.get_length())
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(file_bytes)
	var fingerprint := ("upload:" + course_id + digest.finish().hex_encode()).sha256_text()
	for previous_id in pending.keys():
		var previous: Dictionary = pending[previous_id]
		if previous.get("userId", "") == user_id and previous.get("fingerprint", "") == fingerprint:
			operation_id = previous_id
			var known: Dictionary = await call_api("operation", {}, {"operationId":operation_id})
			if known.ok and ApiContracts.validate_response("aiUpload", known.data.result):
				pending.erase(operation_id)
				_save_pending()
				return {"ok":true,"data":known.data.result,"error":"","recovered":true}
			if not known.ok and int(known.get("status", 0)) != 404: return known
			break
	var boundary := "Eastwind" + new_operation_id().replace("-", "")
	var prefix := "--%s\r\nContent-Disposition: form-data; name=\"courseId\"\r\n\r\n%s\r\n--%s\r\nContent-Disposition: form-data; name=\"operationId\"\r\n\r\n%s\r\n--%s\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"classroom.%s\"\r\nContent-Type: application/octet-stream\r\n\r\n" % [boundary, course_id, boundary, operation_id, boundary, ext]
	var payload := prefix.to_utf8_buffer()
	payload.append_array(file_bytes)
	file_bytes.clear()
	payload.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	file.close()
	var req := HTTPRequest.new()
	req.timeout = 180.0
	add_child(req)
	pending[operation_id] = {"operation":"aiUpload","userId":user_id,"fingerprint":fingerprint}
	_save_pending()
	var err := req.request_raw(base_url + "/v1/ai/upload", ["Authorization: Bearer " + token, "Content-Type: multipart/form-data; boundary=" + boundary], HTTPClient.METHOD_POST, payload)
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "上传连接失败"}
	var result: Array = await req.request_completed
	req.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS:
		_set_offline(true)
		return {"ok": false, "error": "上传中断；请查询操作结果后重试"}
	_set_offline(false)
	var data: Variant = _parse_json(result[3].get_string_from_utf8())
	if result[1] != 200:
		if result[1] < 500:
			pending.erase(operation_id)
			_save_pending()
		return {"ok": false, "error": _error_message(data)}
	if not ApiContracts.validate_response("aiUpload", data):
		return {"ok": false, "error": "上传响应格式错误"}
	pending.erase(operation_id)
	_save_pending()
	return {"ok": true, "data": data, "error": ""}
