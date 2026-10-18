extends SceneTree
const Api = preload("res://scripts/api.gd")
var api: Node
var gate_url := ""
func _initialize() -> void: call_deferred("_run")
func check(value: bool, message: String) -> bool:
	if not value:
		push_error("NETWORK_SMOKE: " + message)
		quit(1)
	return value
func control(action: String, name: String) -> void:
	var req := HTTPRequest.new()
	root.add_child(req)
	req.request(gate_url + "/__gates/" + action + "/" + name)
	var response: Array = await req.request_completed
	req.queue_free()
	check(response[0] == HTTPRequest.RESULT_SUCCESS and response[1] == 200,"fixture control failed")
func _run() -> void:
	api = Api.new()
	root.add_child(api)
	await process_frame
	if not check(api._error_message({"error":"Not Found","message":"Wrong endpoint"}) == "Wrong endpoint", "plain HTTP error broke client"): return
	gate_url = OS.get_environment("EASTWIND_RESPONSE_GATES_URL")
	var service := gate_url + "/scope/network"
	api.base_url = service
	var login: Dictionary = await api.call_api("register", {"username":"net_" + api.new_operation_id().substr(0,12),"password":"network-test-password-12345"})
	if not check(login.ok,"register failed"): return
	api.token = login.data.accessToken
	api.user_id = login.data.userId
	var original_id: String = api.new_operation_id()
	var body := {"operationId":original_id,"courseId":"calculus","transcriptText":"课堂原文：函数的导数表示局部变化率。此处是自动网络恢复测试资料。"}
	var first: Dictionary = await api.call_api("aiText",body)
	if not check(first.ok,"first operation failed"): return
	# Simulate an operation that committed, but whose acknowledgement was lost.
	api._remember_pending(api._request_context(),original_id,"aiText",api._fingerprint("aiText",body,{}))
	body.operationId = api.new_operation_id()
	var recovered: Dictionary = await api.call_api("aiText",body)
	if not check(recovered.ok and recovered.get("recovered",false) and recovered.data.jobId == first.data.jobId,"lost response created a new task"): return
	var jobs: Dictionary = await api.call_api("aiJobs")
	if not check(jobs.ok and jobs.data.jobs.size() == 1,"retry duplicated private job"): return
	var courses: Dictionary = await api.call_api("courses")
	await control("disconnect","network")
	var cached: Dictionary = await api.call_api("courses")
	if not check(cached.ok and cached.get("offline",false) and cached.data == courses.data,"same-service offline cache failed"): return
	var owner: String = api.user_id
	api.user_id = "another-account"
	var isolated: Dictionary = await api.call_api("courses")
	if not check(not isolated.ok,"account read another account cache"): return
	api.user_id = owner
	api.base_url = gate_url + "/scope/network-other"
	await control("disconnect","network-other")
	isolated = await api.call_api("courses")
	if not check(not isolated.ok,"second service read another service's cache"): return
	api.base_url = service + "/"
	if not check(api.storage_scope() == (service + "\n" + owner).sha256_text(),"trailing slash changed storage namespace"): return
	var pending_id: String = api.new_operation_id()
	var failed: Dictionary = await api.call_api("aiSample",{"operationId":pending_id,"courseId":"calculus"})
	if not check(not failed.ok and api.pending.has(api._pending_key(pending_id)),"failed write did not preserve scoped UUID"): return
	var pending_text := FileAccess.get_file_as_string(Api.PENDING_FILE)
	if not check(not pending_text.contains("transcriptText") and not pending_text.contains("network-test-password") and not pending_text.contains(api.token),"pending operation leaked classroom text or credentials"): return
	await control("connect","network")
	api.base_url = service
	var retry: Dictionary = await api.call_api("aiSample",{"operationId":api.new_operation_id(),"courseId":"calculus"})
	if not check(retry.ok,"reconnected write did not recover UUID"): return
	var known: Dictionary = await api.call_api("operation",{}, {"operationId":pending_id})
	if not check(known.ok and known.data.result.jobId == retry.data.jobId,"reconnect changed UUID"): return
	var removed: Dictionary = await api.call_api("aiDelete",{}, {"jobId":first.data.jobId})
	if not check(removed.ok,"delete failed: " + str(removed)): return
	body.operationId = original_id
	api._remember_pending(api._request_context(),original_id,"aiText",api._fingerprint("aiText",body,{}))
	var deleted: Dictionary = await api.call_api("aiText",body)
	if not check(not deleted.ok,"deleted private content was replayed"): return
	jobs = await api.call_api("aiJobs")
	if not check(jobs.ok and jobs.data.jobs.size() == 1,"deleted task was recreated"): return
	api.queue_free()
	await process_frame
	await process_frame
	print("NETWORK_SMOKE PASS: same-service recovery and offline cache, cross-service/account isolation, scoped UUID and deletion tombstone")
	quit(0)
