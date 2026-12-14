extends Node
func _ready() -> void:
	# This scene holds the form open for several frames to render it. Ignore
	# the desktop keyboard and disconnect all submission paths during capture.
	get_viewport().gui_disable_input=true
	Game.profile_path=""
	Game.state={"name":"校园漫步","guided":true,"events":{},"assets":{}}
	var root:=preload("res://main.tscn").instantiate()
	add_child(root)
	for field in root.login_layer.find_children("*","LineEdit",true,false):
		field.set_block_signals(true)
	for button in root.login_layer.find_children("*","BaseButton",true,false):
		button.set_block_signals(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var scene:Control=root.login_layer.get_node("LiveCourtyard")
	var title_ref:WeakRef=weakref(scene)
	assert(not scene.is_processing_input() and not scene.is_physics_processing())
	assert(scene.get_node("NearestPixelDisplay").texture_filter==CanvasItem.TEXTURE_FILTER_NEAREST)
	assert(scene.student_body.visible and scene.character==null)
	await get_tree().create_timer(.48).timeout
	await RenderingServer.frame_post_draw
	if OS.get_cmdline_user_args().has("--capture"):
		var image:=get_viewport().get_texture().get_image()
		var result:=image.save_png("res://tools/qa/voxel_title.png")
		assert(result==OK)
	root._enter_campus()
	await get_tree().process_frame
	await get_tree().process_frame
	assert(title_ref.get_ref()==null)
	assert(root.campus.map_open and root.campus.preview.student_body.visible)
	assert(Game.profile_path=="")
	print("VOXEL_TITLE live courtyard, isolated input, release and campus entry OK")
	get_tree().quit()
