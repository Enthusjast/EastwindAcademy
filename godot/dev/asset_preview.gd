extends Control
var bundle := ""
var manifest_hash := ""
var manifest: Dictionary = {}
var sprite: AnimatedSprite2D
var status: Label
var assets: OptionButton
var actions: OptionButton
var frame_slider: HSlider
var visited: Dictionary = {}
var current_id := ""
var required: Dictionary = {}
var audio: AudioStreamPlayer

class Guides extends Node2D:
	func _draw() -> void:
		draw_line(Vector2(-150,0),Vector2(150,0),Color("d7b67d"),1)
		draw_line(Vector2(0,-150),Vector2(0,60),Color("d7b67d"),1)
		draw_circle(Vector2.ZERO,3,Color("e89b85"))

func _ready() -> void:
	if not OS.has_feature("editor"):
		push_error("Preview is only available in editor/developer runs")
		get_tree().quit(1)
		return
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		if args[i] == "--bundle": bundle = args[i + 1]
		if args[i] == "--manifest-hash": manifest_hash = args[i + 1]
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(bundle.path_join("manifest.json")))
	if not parsed is Dictionary or manifest_hash.is_empty():
		get_tree().quit(1)
		return
	manifest = parsed
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(box)
	status = Label.new()
	status.text = "开发素材预览：逐动作播放、拖动帧检查锚点与错帧，再明确确认。"
	box.add_child(status)
	assets = OptionButton.new()
	box.add_child(assets)
	for asset in manifest.assets:
		assets.add_item(asset.assetId)
		if asset.type in ["sprite", "dragon"]:
			required[asset.assetId] = asset.animations.keys()
		else:
			required[asset.assetId] = ["audio" if asset.type == "audio" else ("tiles" if asset.type == "tile" else "poster")]
	actions = OptionButton.new()
	box.add_child(actions)
	var area := Control.new()
	area.custom_minimum_size = Vector2(600, 430)
	box.add_child(area)
	sprite = AnimatedSprite2D.new()
	sprite.position = Vector2(550, 330)
	var guides := Guides.new()
	guides.position = sprite.position
	area.add_child(guides)
	sprite.scale = Vector2(3, 3)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	area.add_child(sprite)
	frame_slider = HSlider.new()
	frame_slider.step = 1
	box.add_child(frame_slider)
	frame_slider.value_changed.connect(func(value: float): sprite.pause(); sprite.frame = int(value))
	var confirm := Button.new()
	confirm.text = "已逐动作检查并确认当前资源"
	confirm.pressed.connect(_confirm)
	box.add_child(confirm)
	assets.item_selected.connect(_load_asset)
	actions.item_selected.connect(_play_action)
	_load_asset(0)

func _load_asset(index: int) -> void:
	var asset: Dictionary = manifest.assets[index]
	current_id = asset.assetId
	if is_instance_valid(audio):
		audio.stop()
		audio.queue_free()
		audio = null
	if asset.type == "audio":
		sprite.visible = false
		actions.clear()
		actions.add_item("audio")
		var stream: AudioStream
		var path: String = bundle.path_join(asset.path)
		match path.get_extension().to_lower():
			"ogg": stream = AudioStreamOggVorbis.load_from_file(path)
			"wav": stream = AudioStreamWAV.load_from_file(path)
			"mp3": stream = AudioStreamMP3.load_from_file(path)
		if stream == null:
			status.text = "音频解码失败：" + asset.path
			return
		audio = AudioStreamPlayer.new()
		audio.stream = stream
		add_child(audio)
		_play_action(0)
		return
	sprite.visible = true
	frame_slider.editable = true
	var image := Image.load_from_file(bundle.path_join(asset.path))
	if image == null:
		status.text = "资源读取失败：" + asset.path
		return
	var texture := ImageTexture.create_from_image(image)
	sprite.centered = false
	if asset.has("anchor"):
		sprite.offset = -Vector2(float(asset.anchor.x),float(asset.anchor.y))
		sprite.scale = Vector2.ONE * (4.0 if asset.type == "sprite" else 1.8)
	elif asset.type == "tile":
		sprite.scale = Vector2(4,4)
		sprite.offset = Vector2(-16,-32)
	else:
		var display_scale := minf(400.0 / image.get_width(),380.0 / image.get_height())
		sprite.scale = Vector2.ONE * display_scale
		sprite.offset = Vector2(-image.get_width() * 0.5,-image.get_height())
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	actions.clear()
	if asset.has("animations"):
		for action in asset.animations:
			var spec: Dictionary = asset.animations[action]
			frames.add_animation(action)
			frames.set_animation_speed(action, spec.fps)
			frames.set_animation_loop(action, true)
			for frame_index in spec.frames:
				var frame: Dictionary = asset.frames[frame_index]
				var atlas := AtlasTexture.new()
				atlas.atlas = texture
				atlas.region = Rect2(frame.x, frame.y, frame.width, frame.height)
				frames.add_frame(action, atlas)
			actions.add_item(action)
	elif asset.type == "tile":
		frames.add_animation("tiles")
		frames.set_animation_speed("tiles", 2)
		for y in range(image.get_height() / 32):
			for x in range(image.get_width() / 32):
				var tile := AtlasTexture.new()
				tile.atlas = texture
				tile.region = Rect2(x*32,y*32,32,32)
				frames.add_frame("tiles",tile)
		actions.add_item("tiles")
	else:
		frames.add_animation("poster")
		frames.add_frame("poster", texture)
		actions.add_item("poster")
	sprite.sprite_frames = frames
	_play_action(0)

func _play_action(index: int) -> void:
	var action := actions.get_item_text(index)
	if action == "audio":
		if is_instance_valid(audio):
			audio.play()
			visited[current_id + ":audio"] = true
		frame_slider.editable = false
		return
	sprite.play(action)
	frame_slider.max_value = sprite.sprite_frames.get_frame_count(action) - 1
	visited[current_id + ":" + action] = true

func _confirm() -> void:
	for asset_id in required:
		for action in required[asset_id]:
			if not visited.has(asset_id + ":" + action):
				status.text = "仍需检查：" + asset_id + " / " + action
				return
	var file := FileAccess.open(bundle.path_join("preview-receipt.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"confirmed":true,"manifestHash":manifest_hash,"checkedActions":visited.keys()}))
		get_tree().quit(0)
