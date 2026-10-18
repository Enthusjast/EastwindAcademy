extends RefCounted
## Exact gameplay requests are scoped to service + account; credentials are never saved.
var host: Variant
var path := ""
var pending: Dictionary = {}
var scope := ""
var owner_id := ""
var _api: WeakRef
var _legacy := false
var _invalid := false

func _init(owner_host: Variant, category: String) -> void:
	host = owner_host
	if not is_instance_valid(host) or not is_instance_valid(host.api):
		_invalid = true
		return
	_api = weakref(host.api)
	scope = str(host.api.storage_scope())
	owner_id = str(host.api.user_id)
	path = "user://requests-v2/%s/%s.json" % [scope,category.sha256_text()]
	if FileAccess.file_exists(path):
		var parser := JSON.new()
		var result := parser.parse(FileAccess.get_file_as_string(path))
		var loaded: Variant = parser.data
		if result == OK and loaded is Dictionary and loaded.get("schemaVersion") == 2 and loaded.get("scope") == scope and loaded.get("userId") == owner_id and loaded.get("pending") is Dictionary:
			pending = loaded.pending
			if not pending.is_empty() and not _valid_pending(pending): _invalid = true
		else:
			_invalid = true
		if _invalid: pending = {"invalidStorage":true}
		return
	var old_path := "user://%s_%s_request.json" % [category,owner_id.sha256_text()]
	if FileAccess.file_exists(old_path):
		var parser := JSON.new()
		var result := parser.parse(FileAccess.get_file_as_string(old_path))
		if result != OK or not parser.data is Dictionary or not parser.data.is_empty():
			# Do not infer a service from whichever account happened to log in next.
			_legacy = true
			pending = {"legacyUnscoped":true}

func _valid_pending(value: Dictionary) -> bool:
	return value.get("operation") is String and value.get("body") is Dictionary and value.body.get("operationId") is String and not str(value.body.operationId).is_empty() and value.get("params") is Dictionary and not _has_credentials(value)

func _has_credentials(value: Variant) -> bool:
	if value is Dictionary:
		for key in value:
			if str(key).to_lower() in ["token","accesstoken","access_token","password","authorization","api_key","apikey"]: return true
			if _has_credentials(value[key]): return true
	elif value is Array:
		for item in value:
			if _has_credentials(item): return true
	return false

func _same_owner(expected_session: String = "") -> bool:
	if not is_instance_valid(host) or host.is_queued_for_deletion() or not is_instance_valid(host.api) or _api == null or _api.get_ref() != host.api:
		return false
	if host.api.is_queued_for_deletion() or str(host.api.storage_scope()) != scope or str(host.api.user_id) != owner_id or str(host.save_data.get("userId","")) != owner_id:
		return false
	return expected_session.is_empty() or str(host.api.session_key()) == expected_session

func _blocked() -> Dictionary:
	if not _same_owner(): return {"ok":false,"code":"SESSION_CHANGED","error":"账号或服务已切换，请重新打开页面后恢复原操作。"}
	if _legacy: return {"ok":false,"code":"LEGACY_SCOPE_UNKNOWN","error":"旧操作缺少服务地址归属，文件已保留待核对；不会向当前服务自动重放。请在原服务按操作编号核对结果。"}
	if _invalid: return {"ok":false,"code":"INVALID_PENDING_STORAGE","error":"操作记录无法校验，已保留原文件供核对，未发送请求。"}
	return {}

func perform(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	var blocked := _blocked()
	if not blocked.is_empty(): return blocked
	if not pending.is_empty(): return {"ok":false,"error":"上次操作尚待确认，请先查询或重试原操作。"}
	if _has_credentials(body) or _has_credentials(params): return {"ok":false,"error":"凭据不能写入可恢复操作文件。"}
	var request_body := body.duplicate(true)
	request_body.operationId = host.api.new_operation_id()
	pending = {"operation":operation,"body":request_body,"params":params.duplicate(true)}
	if not _save():
		pending = {}
		return {"ok":false,"error":"无法保存操作编号，请检查用户目录可写后重试。"}
	var session := str(host.api.session_key())
	var response: Dictionary = await host.api.call_api(operation,request_body,params)
	return _finish(response,str(request_body.operationId),session)

func recover() -> Dictionary:
	var blocked := _blocked()
	if not blocked.is_empty(): return blocked
	if pending.is_empty(): return {"ok":true,"empty":true,"data":{}}
	var original := pending.duplicate(true)
	var operation_id := str(original.body.operationId)
	var session := str(host.api.session_key())
	var lookup: Dictionary = await host.api.call_api("operation",{}, {"operationId":operation_id})
	if not _same_owner(session): return {"ok":false,"code":"SESSION_CHANGED","error":"查询期间账号或服务已切换，原操作未补发。"}
	if lookup.ok:
		var result: Variant = lookup.data.result
		if result is Dictionary and result.get("deleted",false):
			return _finish({"ok":false,"status":410,"error":"原操作内容已删除。"},operation_id,session)
		if not ApiContracts.validate_response(str(original.operation),result):
			return {"ok":false,"error":"原操作结果无法校验，已保留编号供核对。"}
		return _finish({"ok":true,"data":result},operation_id,session)
	if int(lookup.get("status",0)) == 404:
		# No await or callback may intervene between this owner check and the retry.
		if not _same_owner(session): return {"ok":false,"code":"SESSION_CHANGED","error":"账号或服务已切换，原操作未补发。"}
		var response: Dictionary = await host.api.call_api(str(original.operation),original.body,original.params)
		return _finish(response,operation_id,session)
	return lookup

func _finish(response: Dictionary, operation_id: String, session: String) -> Dictionary:
	if not _same_owner(session): return {"ok":false,"code":"SESSION_CHANGED","error":"账号或服务已切换，原操作编号仍保留在原账号的服务范围。"}
	var matches := str(pending.get("body",{}).get("operationId","")) == operation_id
	if matches and (response.get("ok",false) or (int(response.get("status",0)) >= 400 and int(response.get("status",0)) < 500)):
		pending = {}
		_save()
	return response

func _save() -> bool:
	if not _same_owner() or _legacy or _invalid: return false
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return false
	var file := FileAccess.open(path + ".tmp",FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify({"schemaVersion":2,"scope":scope,"userId":owner_id,"pending":pending}))
	file.flush()
	var result := file.get_error()
	file.close()
	return result == OK and DirAccess.rename_absolute(path + ".tmp",path) == OK
