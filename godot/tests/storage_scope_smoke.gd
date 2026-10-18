extends SceneTree
const Api = preload("res://scripts/api.gd")
const PendingOperation = preload("res://characters/pending_operation.gd")
var api: Node
var secondary_url := ""
var primary_url := ""
var gates := ""
var failed := false

class Host extends Node:
	var api: Node
	var save_data: Dictionary

func _initialize() -> void: _run.call_deferred()
func check(value: bool, message: String) -> bool:
	if not value:
		failed = true
		push_error("STORAGE_SCOPE_SMOKE: " + message)
		quit(1)
	return value
func control(action: String, name: String) -> void:
	var req := HTTPRequest.new()
	root.add_child(req)
	req.request(gates + "/__gates/" + action + "/" + name)
	var response: Array = await req.request_completed
	req.queue_free()
	check(response[0] == HTTPRequest.RESULT_SUCCESS and response[1] == 200,"gate control failed")
func recover_later(request: RefCounted, output: Dictionary) -> void:
	output.result = await request.recover()
func write_fixture(path: String, data: Variant) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var text := JSON.stringify(data)
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(text); file.close()
	return text
func _run() -> void:
	primary_url = OS.get_environment("EASTWIND_TEST_URL")
	secondary_url = OS.get_environment("EASTWIND_SCOPE_SECONDARY_URL")
	gates = OS.get_environment("EASTWIND_RESPONSE_GATES_URL")
	if not check(not primary_url.is_empty() and not secondary_url.is_empty() and primary_url != secondary_url,"two real isolated backends required"): return
	api = Api.new(); root.add_child(api)
	api.base_url = primary_url
	var credentials := {"username":OS.get_environment("EASTWIND_SCOPE_USER"),"password":OS.get_environment("EASTWIND_SCOPE_PASSWORD")}
	var auth_a: Dictionary = await api.call_api("login",credentials)
	if not check(auth_a.ok,"primary fixture login failed"): return
	var helper := Api.new(); root.add_child(helper); helper.base_url = secondary_url
	var auth_b: Dictionary = await helper.call_api("login",credentials)
	if not check(auth_b.ok and auth_b.data.userId == auth_a.data.userId,"separate backends must share the same account ID"): return
	helper.queue_free()
	api.user_id = auth_a.data.userId; api.token = auth_a.data.accessToken
	var scope_a: String = api.storage_scope()
	var private_job: Dictionary = await api.call_api("aiText",{"operationId":api.new_operation_id(),"courseId":"calculus","transcriptText":"服务甲独有的私有课堂资料，服务乙数据库中不含这份转写。"})
	var listing_a: Dictionary = await api.call_api("aiJobs")
	if not check(private_job.ok and listing_a.ok and listing_a.data.jobs.size() == 1,"primary private job was not created/cached"): return
	api.base_url = secondary_url; api.token = auth_b.data.accessToken
	var scope_b: String = api.storage_scope()
	if not check(scope_a != scope_b,"service addresses share storage scope"): return
	var uncached: Dictionary = api._network_failure("aiJobs",{})
	if not check(not uncached.ok,"primary offline cache was exposed by another service"): return
	var listing_b: Dictionary = await api.call_api("aiJobs")
	if not check(listing_b.ok and listing_b.data.jobs.is_empty(),"secondary database contains primary private data"): return
	api.base_url = primary_url; api.token = auth_a.data.accessToken
	var offline_a: Dictionary = api._network_failure("aiJobs",{})
	if not check(offline_a.ok and offline_a.data == listing_a.data,"original service cannot read its own cache"): return
	# The exact same UUID in two independent databases must have independent metadata.
	var id: String = api.new_operation_id()
	var body := {"operationId":id,"courseId":"calculus"}
	var fingerprint: String = api._fingerprint("aiSample",body,{})
	if not check(api._remember_pending(api._request_context(),id,"aiSample",fingerprint),"primary pending write failed"): return
	api.base_url = secondary_url; api.token = auth_b.data.accessToken
	if not check((await api.recover_pending()).is_empty(),"secondary recovered a primary operation"): return
	if not check(api._remember_pending(api._request_context(),id,"aiSample",fingerprint),"secondary pending write failed"): return
	if not check(api.pending.has(api._pending_key(id,scope_a)) and api.pending.has(api._pending_key(id,scope_b)),"same UUID overwrote another service's record"): return
	var result_b: Dictionary = await api.call_api("aiSample",body)
	if not check(result_b.ok and api.pending.has(api._pending_key(id,scope_a)) and not api.pending.has(api._pending_key(id,scope_b)),"secondary acknowledgement removed primary metadata"): return
	api.base_url = primary_url
	var relogged: Dictionary = await api.call_api("login",credentials)
	if not check(relogged.ok,"primary relogin failed"): return
	auth_a = relogged
	api.token = auth_a.data.accessToken
	if not check(api.storage_scope() == scope_a,"token refresh changed persistent namespace"): return
	var result_a: Dictionary = await api.call_api("aiSample",body)
	if not check(result_a.ok and result_a.data.jobId != result_b.data.jobId,"reconnected primary did not use its own UUID and database"): return
	var pending_text := FileAccess.get_file_as_string(Api.PENDING_FILE)
	if not check(not pending_text.contains(api.token) and not pending_text.contains(credentials.password) and not pending_text.contains("transcriptText"),"persistent metadata includes credentials or classroom text"): return
	# A real 404 is captured after lookup but before PendingOperation can retry.
	api.base_url = gates + "/hold/scoped-retry"
	var host := Host.new(); host.api = api; host.save_data = {"userId":api.user_id}; root.add_child(host)
	var request := PendingOperation.new(host,"scoped-retry")
	request.pending = {"operation":"aiSample","body":{"operationId":api.new_operation_id(),"courseId":"programming"},"params":{}}
	if not check(request._save(),"exact gameplay request could not be saved"): return
	var saved_request := FileAccess.get_file_as_string(request.path)
	var output: Dictionary = {}
	recover_later(request,output)
	await control("ready","scoped-retry")
	if failed: return
	api.base_url = secondary_url; api.token = auth_b.data.accessToken
	await control("release","scoped-retry")
	for index in range(300):
		if output.has("result"): break
		await create_timer(0.01).timeout
	if not check(output.has("result") and output.result.get("code","") == "SESSION_CHANGED","late 404 was allowed to retry into a different service"): return
	if not check(FileAccess.get_file_as_string(request.path) == saved_request,"old pending request changed after a service switch"): return
	listing_b = await api.call_api("aiJobs")
	if not check(listing_b.ok and listing_b.data.jobs.size() == 1 and listing_b.data.jobs[0].jobId == result_b.data.jobId,"404 recovery created a job in the wrong database"): return
	# Legacy files have no authoritative origin. Keep them byte-for-byte without replay.
	var legacy_id: String = api.new_operation_id()
	var legacy_pending := {legacy_id:{"operation":"aiSample","userId":api.user_id,"fingerprint":fingerprint}}
	var old_pending := write_fixture("user://pending.json",legacy_pending)
	var legacy := Api.new(); root.add_child(legacy)
	legacy.base_url = secondary_url; legacy.user_id = api.user_id; legacy.token = api.token
	if not check(legacy.legacy_pending.has(legacy_id) and (await legacy.recover_pending()).is_empty(),"legacy operation was silently assigned to a service"): return
	if not check(FileAccess.get_file_as_string("user://pending.json") == old_pending,"legacy operation file was rewritten"): return
	var legacy_params := {"jobId":private_job.data.jobId}
	var old_cache := "user://response-cache/%s/%s.json" % [api.user_id.sha256_text(),("aiJob" + JSON.stringify(legacy_params)).sha256_text()]
	var old_cache_text := write_fixture(old_cache,private_job.data)
	if not check(not legacy._network_failure("aiJob",legacy_params).ok and FileAccess.get_file_as_string(old_cache) == old_cache_text,"legacy private cache was migrated or removed"): return
	var old_request_path := "user://oldscope_%s_request.json" % api.user_id.sha256_text()
	var old_request_text := write_fixture(old_request_path,{"operation":"aiSample","body":{"operationId":legacy_id,"courseId":"calculus"},"params":{}})
	var legacy_request := PendingOperation.new(host,"oldscope")
	var legacy_response: Dictionary = await legacy_request.recover()
	if not check(legacy_response.get("code","") == "LEGACY_SCOPE_UNKNOWN" and FileAccess.get_file_as_string(old_request_path) == old_request_text,"unscoped gameplay request was replayed or destroyed"): return
	api.base_url = primary_url; api.token = auth_a.data.accessToken
	var deleted: Dictionary = await api.call_api("aiDelete",{},legacy_params)
	if not check(deleted.ok and not FileAccess.file_exists(old_cache),"explicit deletion retained an old private cache copy"): return
	legacy.queue_free(); host.queue_free(); api.queue_free()
	await process_frame; await process_frame
	print("STORAGE_SCOPE_SMOKE PASS: two real databases with the same account ID, independent caches/UUIDs, relogin recovery, late-404 fence and preserved legacy files")
	quit(0)
