extends SceneTree
func _initialize() -> void: call_deferred("_run")
func _run() -> void:
	var scene := load("res://dev/asset_preview.tscn") as PackedScene
	var preview := scene.instantiate()
	root.add_child(preview)
	await process_frame
	if preview.manifest.is_empty():
		push_error("Asset preview fixture unavailable"); quit(1); return
	preview._confirm()
	if FileAccess.file_exists(preview.bundle.path_join("preview-receipt.json")):
		push_error("Preview accepted before checking all actions"); quit(1); return
	for i in range(preview.manifest.assets.size()):
		preview._load_asset(i)
		for action_index in range(preview.actions.item_count):
			preview._play_action(action_index)
			var action: String = preview.actions.get_item_text(action_index)
			var count: int = preview.sprite.sprite_frames.get_frame_count(action)
			for index in range(count):
				preview.frame_slider.value = index
				await process_frame
				if preview.sprite.sprite_frames.get_frame_texture(action,index) == null:
					push_error("Missing actual preview frame"); quit(1); return
	print("ASSET_PREVIEW_SMOKE PASS: actual frame preview and confirmation guard; automated fixture only")
	preview._confirm()
