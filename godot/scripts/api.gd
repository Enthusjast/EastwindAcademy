extends Node
const ServiceUrl = preload("res://scripts/service_url.gd")
signal network_changed(is_offline: bool)
const PENDING_FILE := "user://pending-scoped-v2.json"
const MIGRATION_NOTICE := "旧版缓存及待确认操作缺少服务地址归属，已原样保留，不会自动迁移或重放。请确认原服务地址后，在原服务中按操作编号核对结果；不要把旧余额或成绩导入其他服务。"
var base_url := "http://127.0.0.1:8787"
var token := ""
var user_id := ""
# Keys include both the stable service/account scope and the operation UUID.
var pending: Dictionary = {}
var legacy_pending: Dictionary = {}
var offline := false
var _private_cache_epochs: Dictionary = {}
var _pending_read_error := false

func _ready() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		base_url = str(config.get_value("network", "url", base_url))
	_reload_pending()
	if FileAccess.file_exists("user://pending.json"):
		var legacy: Variant = _parse_json(FileAccess.get_file_as_string("user://pending.json"))
		if legacy is Dictionary: legacy_pending = legacy
	# Keep the old files untouched: their service cannot be inferred from a new login.
	var note := FileAccess.open("user://storage-migration-v2.txt", FileAccess.WRITE)
	if note: note.store_string(MIGRATION_NOTICE + "\n新版待确认操作：pending-scoped-v2.json；新版缓存及请求目录均以服务与账号scope隔离。\n")

func service_url() -> String:
	return base_url.strip_edges().trim_suffix("/")

func storage_scope(owner: Variant = null) -> String:
	return (service_url() + "\n" + (user_id if owner == null else str(owner))).sha256_text()

func session_key() -> String:
	# Token participates only in the in-memory session fence, never in disk state.
	return (storage_scope() + "\n" + token).sha256_text()

func new_operation_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0,8),hex.substr(8,4),hex.substr(12,4),hex.substr(16,4),hex.substr(20,12)]

func _parse_json(text: String) -> Variant:
	var parser := JSON.new()
	if parser.parse(text) != OK: return null
	return parser.data

func _reload_pending() -> bool:
	if not FileAccess.file_exists(PENDING_FILE):
		pending = {}
		_pending_read_error = false
		return true
	var data: Variant = _parse_json(FileAccess.get_file_as_string(PENDING_FILE))
	if not data is Dictionary or data.get("schemaVersion") != 2 or not data.get("records") is Dictionary:
		_pending_read_error = true
		return false
	for key in data.records:
		var record: Variant = data.records[key]
		if not record is Dictionary or not record.get("scope") is String or not record.get("operationId") is String or not record.get("userId") is String or not record.get("operation") is String or not record.get("fingerprint") is String or key != str(record.scope) + ":" + str(record.operationId):
			_pending_read_error = true
			return false
	pending = data.records
	_pending_read_error = false
	return true

func _save_pending() -> bool:
	if _pending_read_error: return false
	var file := FileAccess.open(PENDING_FILE + ".tmp", FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify({"schemaVersion":2,"records":pending}))
	file.flush()
	var result := file.get_error()
	file.close()
	if result != OK: return false
	return DirAccess.rename_absolute(PENDING_FILE + ".tmp", PENDING_FILE) == OK

func _pending_key(operation_id: String, scope: String = "") -> String:
	return (storage_scope() if scope.is_empty() else scope) + ":" + operation_id

func _remember_pending(context: Dictionary, operation_id: String, operation: String, fingerprint: String) -> bool:
	if not _reload_pending(): return false
	var key := _pending_key(operation_id,context.scope)
	if pending.has(key) and (pending[key].get("operation") != operation or pending[key].get("fingerprint") != fingerprint): return false
	pending[key] = {"scope":context.scope,"operationId":operation_id,"operation":operation,"userId":context.owner,"fingerprint":fingerprint}
	return _save_pending()

func _forget_pending(operation_id: String, scope: String) -> void:
	# Reload before a mutation so another API instance/scope is never removed by an old response.
	if not _reload_pending(): return
	pending.erase(_pending_key(operation_id, scope))
	_save_pending()

func _matching_pending(context: Dictionary, fingerprint: String) -> String:
	_reload_pending()
	for record in pending.values():
		if record.get("scope", "") == context.scope and record.get("userId", "") == context.owner and record.get("fingerprint", "") == fingerprint:
			return str(record.operationId)
	return ""

func _error_message(data: Variant) -> String:
	if data is Dictionary:
		var detail: Variant = data.get("error", {})
		if detail is Dictionary and detail.get("message", null) is String: return str(detail.message).substr(0, 500)
		if data.get("message", null) is String: return str(data.message).substr(0, 500)
	return "服务器响应异常，请检查服务地址。"

func _set_offline(value: bool) -> void:
	if offline != value:
		offline = value
		network_changed.emit(value)

func _request_context() -> Dictionary:
	var scope := storage_scope()
	return {"session":session_key(),"scope":scope,"epoch":int(_private_cache_epochs.get(scope,0)),"owner":user_id,"token":token,"url":service_url()}

func _stale_request(context: Dictionary, operation: String) -> Dictionary:
	if is_queued_for_deletion() or context.session != session_key():
		return {"ok":false,"code":"SESSION_CHANGED","error":"账号或服务已切换，请重新打开页面。"}
	if (operation.begins_with("ai") or operation == "operation") and int(context.epoch) != int(_private_cache_epochs.get(context.scope,0)):
		return {"ok":false,"code":"CACHE_CHANGED","error":"纪要记录已变化，请刷新后重试。"}
	return {}

func _invalidate_job_cache(context: Dictionary, job_id: String) -> void:
	_private_cache_epochs[context.scope] = int(_private_cache_epochs.get(context.scope,0)) + 1
	for path in [_cache_path("aiJobs",{},context.scope),_cache_path("aiJob",{"jobId":job_id},context.scope)]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	# Explicit deletion also removes old, unscoped local copies of this private job.
	# Ordinary reads and upgrades still never assign legacy content to a service.
	var legacy_directory := "user://response-cache/" + str(context.owner).sha256_text()
	for entry in [["aiJobs",{}],["aiJob",{"jobId":job_id}]]:
		var legacy_path: String = legacy_directory + "/" + (str(entry[0]) + JSON.stringify(entry[1])).sha256_text() + ".json"
		if FileAccess.file_exists(legacy_path): DirAccess.remove_absolute(legacy_path)

func _fingerprint(operation: String, body: Dictionary, params: Dictionary) -> String:
	var data := body.duplicate(true)
	data.erase("operationId")
	return (operation + JSON.stringify(data) + JSON.stringify(params)).sha256_text()

func _cache_path(operation: String, params: Dictionary, scope: String = "") -> String:
	var directory := "user://response-cache/v2/" + (storage_scope() if scope.is_empty() else scope)
	return directory + "/" + (operation + JSON.stringify(params)).sha256_text() + ".json"

func _cacheable(operation: String) -> bool:
	return not user_id.is_empty() and operation in ["save","courses","paper","mistakes","aiJobs","aiJob"]

func _network_failure(operation: String, params: Dictionary, context: Dictionary = {}) -> Dictionary:
	if context.is_empty(): context = _request_context()
	var stale := _stale_request(context,operation)
	if not stale.is_empty(): return stale
	_set_offline(true)
	stale = _stale_request(context,operation)
	if not stale.is_empty(): return stale
	if _cacheable(operation):
		var path := _cache_path(operation,params,context.scope)
		if FileAccess.file_exists(path):
			var saved: Variant = _parse_json(FileAccess.get_file_as_string(path))
			if saved is Dictionary and saved.get("schemaVersion") == 2 and saved.get("scope") == context.scope and saved.get("operation") == operation and saved.get("paramsHash") == JSON.stringify(params).sha256_text() and ApiContracts.validate_response(operation,saved.get("data")):
				return {"ok":true,"data":saved.data,"error":"","offline":true}
	return {"ok":false,"error":"连接中断；仅可使用当前服务与账号的缓存进行无奖励复习。旧版未归属缓存保留待核对，不自动迁移。","offline":true}

func _remember_response(operation: String, params: Dictionary, data: Variant, context: Dictionary = {}) -> void:
	if context.is_empty(): context = _request_context()
	if not _cacheable(operation) or not _stale_request(context,operation).is_empty(): return
	var path := _cache_path(operation,params,context.scope)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file: file.store_string(JSON.stringify({"schemaVersion":2,"scope":context.scope,"operation":operation,"paramsHash":JSON.stringify(params).sha256_text(),"data":data}))

func _recover_known(context: Dictionary, operation: String, operation_id: String) -> Dictionary:
	var known: Dictionary = await call_api("operation",{}, {"operationId":operation_id})
	var stale := _stale_request(context,operation)
	if not stale.is_empty(): return stale
	if known.ok:
		var stored: Variant = known.data.result
		if stored is Dictionary and stored.get("deleted",false):
			_forget_pending(operation_id,context.scope)
			return {"ok":false,"status":410,"code":"RESOURCE_DELETED","error":"该操作的私有内容已删除"}
		if ApiContracts.validate_response(operation,stored):
			_forget_pending(operation_id,context.scope)
			return {"ok":true,"data":stored,"error":"","recovered":true}
		return {"ok":false,"error":"原操作结果与当前接口不一致，已保留编号供核对。"}
	return known

func call_api(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	var context := _request_context()
	if not ApiContracts.ENDPOINTS.has(operation): return {"ok":false,"error":"未知接口"}
	if not ServiceUrl.allowed(str(context.url)):
		return {"ok":false,"code":"INVALID_SERVICE_URL","error":"服务地址须使用 HTTPS，或本机 localhost、127.0.0.1、[::1] 的 HTTP；不能包含登录信息、查询参数或片段。"}
	body = body.duplicate(true)
	params = params.duplicate(true)
	var endpoint: Dictionary = ApiContracts.ENDPOINTS[operation]
	var path: String = endpoint.path
	for key in params: path = path.replace(":" + key,str(params[key]).uri_encode())
	var headers := PackedStringArray()
	if not endpoint.method in ["GET","DELETE"]: headers.append("Content-Type: application/json")
	if not str(context.token).is_empty(): headers.append("Authorization: Bearer " + str(context.token))
	var op_id := str(body.get("operationId",""))
	if not op_id.is_empty():
		var fingerprint := _fingerprint(operation,body,params)
		var previous_id := _matching_pending(context,fingerprint)
		if not previous_id.is_empty():
			op_id = previous_id
			body.operationId = op_id
			var known := await _recover_known(context,operation,op_id)
			var stale := _stale_request(context,operation)
			if not stale.is_empty(): return stale
			if known.ok or int(known.get("status",0)) != 404: return known
		if not _remember_pending(context,op_id,operation,fingerprint):
			return {"ok":false,"error":"待确认操作文件无法安全读取或写入，已停止提交；原文件保留待核对。"}
	var request := HTTPRequest.new()
	request.timeout = 25.0
	add_child(request)
	var methods := {"GET":HTTPClient.METHOD_GET,"POST":HTTPClient.METHOD_POST,"PUT":HTTPClient.METHOD_PUT,"DELETE":HTTPClient.METHOD_DELETE}
	var err := request.request(str(context.url) + path,headers,methods[endpoint.method],"" if endpoint.method in ["GET","DELETE"] else JSON.stringify(body))
	if err != OK:
		request.queue_free()
		return _network_failure(operation,params,context)
	var result: Array = await request.request_completed
	request.queue_free()
	var stale := _stale_request(context,operation)
	if not stale.is_empty(): return stale
	if operation == "aiDelete" and result[0] == HTTPRequest.RESULT_SUCCESS and result[1] in [200,404]:
		_invalidate_job_cache(context,str(params.get("jobId","")))
		# The deletion itself advanced the private-content fence.
		context.epoch = int(_private_cache_epochs.get(context.scope,0))
	if result[0] != HTTPRequest.RESULT_SUCCESS: return _network_failure(operation,params,context)
	_set_offline(false)
	stale = _stale_request(context,operation)
	if not stale.is_empty(): return stale
	var data: Variant = _parse_json(result[3].get_string_from_utf8())
	if result[1] < 200 or result[1] >= 300:
		if not op_id.is_empty() and result[1] < 500: _forget_pending(op_id,context.scope)
		return {"ok":false,"error":_error_message(data),"status":result[1]}
	if not ApiContracts.validate_response(operation,data): return {"ok":false,"error":"响应字段不完整，请更新客户端","status":result[1]}
	if not op_id.is_empty(): _forget_pending(op_id,context.scope)
	_remember_response(operation,params,data,context)
	return {"ok":true,"data":data,"error":""}

func recover_pending() -> Array:
	var context := _request_context()
	var recovered: Array = []
	_reload_pending()
	for key in pending.keys():
		if not _stale_request(context,"operation").is_empty(): break
		var record: Dictionary = pending[key]
		if record.get("scope","") != context.scope or record.get("userId","") != context.owner: continue
		var result: Dictionary = await call_api("operation",{}, {"operationId":record.operationId})
		if not _stale_request(context,"operation").is_empty(): break
		if result.ok:
			recovered.append(result.data)
			_forget_pending(str(record.operationId),context.scope)
	return recovered

func upload_audio(path: String, course_id: String, operation_id: String, source_sha256: String = "") -> Dictionary:
	var context := _request_context()
	if not ServiceUrl.allowed(str(context.url)):
		return {"ok":false,"code":"INVALID_SERVICE_URL","error":"服务地址须使用 HTTPS，或本机 localhost、127.0.0.1、[::1] 的 HTTP；不能包含登录信息、查询参数或片段。"}
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null: return {"ok":false,"error":"无法打开音频"}
	if file.get_length() > 100 * 1024 * 1024: return {"ok":false,"error":"音频超过100MB"}
	var ext := path.get_extension().to_lower()
	if not ext in ["wav","mp3","ogg","flac","m4a","mp4","webm"]: return {"ok":false,"error":"不支持该音频格式"}
	var file_bytes := file.get_buffer(file.get_length())
	file.close()
	if source_sha256.is_empty():
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(file_bytes)
		source_sha256 = digest.finish().hex_encode()
	if source_sha256.length() != 64 or not source_sha256.is_valid_hex_number(false): return {"ok":false,"error":"音频来源校验失败，请重新选择文件。"}
	var fingerprint := ("upload:" + course_id + source_sha256.to_lower()).sha256_text()
	var previous_id := _matching_pending(context,fingerprint)
	if not previous_id.is_empty():
		operation_id = previous_id
		var known := await _recover_known(context,"aiUpload",operation_id)
		var stale := _stale_request(context,"aiUpload")
		if not stale.is_empty(): return stale
		if known.ok or int(known.get("status",0)) != 404: return known
	if not _remember_pending(context,operation_id,"aiUpload",fingerprint): return {"ok":false,"error":"无法安全保存上传操作编号；原记录保留待核对。"}
	var boundary := "Eastwind" + new_operation_id().replace("-","")
	var prefix := "--%s\r\nContent-Disposition: form-data; name=\"courseId\"\r\n\r\n%s\r\n--%s\r\nContent-Disposition: form-data; name=\"operationId\"\r\n\r\n%s\r\n--%s\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"classroom.%s\"\r\nContent-Type: application/octet-stream\r\n\r\n" % [boundary,course_id,boundary,operation_id,boundary,ext]
	var payload := prefix.to_utf8_buffer()
	payload.append_array(file_bytes)
	file_bytes.clear()
	payload.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var req := HTTPRequest.new()
	req.timeout = 180.0
	add_child(req)
	var err := req.request_raw(str(context.url) + "/v1/ai/upload",["Authorization: Bearer " + str(context.token),"Content-Type: multipart/form-data; boundary=" + boundary],HTTPClient.METHOD_POST,payload)
	if err != OK:
		req.queue_free()
		return _network_failure("aiUpload",{},context)
	var result: Array = await req.request_completed
	req.queue_free()
	var stale := _stale_request(context,"aiUpload")
	if not stale.is_empty(): return stale
	if result[0] != HTTPRequest.RESULT_SUCCESS: return _network_failure("aiUpload",{},context)
	_set_offline(false)
	stale = _stale_request(context,"aiUpload")
	if not stale.is_empty(): return stale
	var data: Variant = _parse_json(result[3].get_string_from_utf8())
	if result[1] != 200:
		if result[1] == 409 and data is Dictionary and data.get("error",{}).get("code","") == "OPERATION_CONFLICT":
			# A pre-upgrade raw upload may have committed while the new client prepared WAV.
			var known := await _recover_known(context,"aiUpload",operation_id)
			var stale_after_lookup := _stale_request(context,"aiUpload")
			if not stale_after_lookup.is_empty(): return stale_after_lookup
			if known.ok: return known
		if result[1] < 500: _forget_pending(operation_id,context.scope)
		return {"ok":false,"error":_error_message(data),"status":result[1]}
	if not ApiContracts.validate_response("aiUpload",data): return {"ok":false,"error":"上传响应格式错误"}
	_forget_pending(operation_id,context.scope)
	return {"ok":true,"data":data,"error":""}
