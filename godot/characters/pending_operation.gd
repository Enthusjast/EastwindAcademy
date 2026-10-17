extends RefCounted
## No credentials are stored. A retry reuses the original UUID and exact request.
var host: Variant
var path: String
var pending: Dictionary = {}

func _init(owner_host: Variant, category: String) -> void:
	host = owner_host
	path = "user://%s_%s_request.json" % [category, str(host.save_data.get("userId", "guest")).sha256_text()]
	if FileAccess.file_exists(path):
		var loaded: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if loaded is Dictionary: pending = loaded

func perform(operation: String, body: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	if not pending.is_empty(): return {"ok": false, "error": "上次操作尚待确认，请先查询或重试原操作。"}
	var request_body = body.duplicate(true)
	request_body.operationId = host.api.new_operation_id()
	pending = {"operation": operation, "body": request_body, "params": params.duplicate(true)}
	if not _save():
		pending = {}
		return {"ok": false, "error": "无法保存操作编号，请检查用户目录可写后重试。"}
	return _finish(await host.api.call_api(operation, request_body, params), str(request_body.operationId))

func recover() -> Dictionary:
	if pending.is_empty(): return {"ok": true, "empty": true, "data": {}}
	var original = pending.duplicate(true)
	var operation_id = str(original.body.operationId)
	var lookup: Dictionary = await host.api.call_api("operation", {}, {"operationId": operation_id})
	if lookup.ok:
		var result: Dictionary = {"ok": true, "data": lookup.data.result}
		return _finish(result, operation_id)
	if int(lookup.get("status", 0)) == 404:
		return _finish(await host.api.call_api(str(original.operation), original.body, original.params), operation_id)
	return lookup

func _finish(response: Dictionary, operation_id: String) -> Dictionary:
	var matches = str(pending.get("body", {}).get("operationId", "")) == operation_id
	if matches and (response.get("ok", false) or (int(response.get("status", 0)) >= 400 and int(response.get("status", 0)) < 500)):
		pending = {}
		_save()
	return response

func _save() -> bool:
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(pending))
	return file.get_error() == OK
