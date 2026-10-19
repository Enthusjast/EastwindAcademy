extends Node
const ServiceUrl = preload("res://scripts/service_url.gd")

var api: Node
var manifest: Dictionary = {"assets": []}
var memory: Dictionary = {}

func _init(api_node: Node = null) -> void:
	api = api_node

func refresh() -> bool:
	var result: Dictionary = await api.call_api("assets")
	if not result.ok:
		return false
	manifest = result.data
	return true

func definition(asset_id: String) -> Dictionary:
	for asset in manifest.get("assets", []):
		if asset.assetId == asset_id:
			return asset
	return {}

func get_bytes(asset_id: String) -> PackedByteArray:
	var asset := definition(asset_id)
	if not asset.has("sha256"):
		return PackedByteArray()
	var hash: String = asset.sha256
	var directory: String = "user://asset-cache/" + manifest.version
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory + "/" + hash + "." + str(asset.path).get_extension()
	var bytes := PackedByteArray()
	if FileAccess.file_exists(path):
		bytes = FileAccess.get_file_as_bytes(path)
		if _hash(bytes) == hash:
			return bytes
	var service := str(api.base_url).strip_edges().trim_suffix("/")
	if not ServiceUrl.allowed(service): return PackedByteArray()
	var request := HTTPRequest.new()
	request.timeout = 30
	request.body_size_limit = 10 * 1024 * 1024
	add_child(request)
	var error := request.request(service + "/v1/assets/file/" + hash)
	if error != OK:
		request.queue_free()
		return PackedByteArray()
	var result: Array = await request.request_completed
	request.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		return PackedByteArray()
	bytes = result[3]
	if _hash(bytes) != hash:
		return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_buffer(bytes)
	return bytes

func _hash(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()

func get_texture(asset_id: String) -> Texture2D:
	var asset := definition(asset_id)
	if asset.is_empty():
		return null
	var key := str(asset.get("sha256", ""))
	if memory.has(key):
		return memory[key]
	var bytes: PackedByteArray = await get_bytes(asset_id)
	if bytes.is_empty():
		return null
	var picture := Image.new()
	var extension := str(asset.path).get_extension().to_lower()
	var error := ERR_FILE_UNRECOGNIZED
	match extension:
		"png": error = picture.load_png_from_buffer(bytes)
		"jpg", "jpeg": error = picture.load_jpg_from_buffer(bytes)
		"webp": error = picture.load_webp_from_buffer(bytes)
	if error != OK or picture.get_width() != asset.get("width", 0) or picture.get_height() != asset.get("height", 0):
		return null
	var texture := ImageTexture.create_from_image(picture)
	memory[key] = texture
	return texture

func sprite_frames(asset_id: String) -> SpriteFrames:
	var asset := definition(asset_id)
	var texture: Texture2D = await get_texture(asset_id)
	if texture == null or not asset.has("frames") or not asset.has("animations"):
		return null
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for action in asset.animations:
		var spec: Dictionary = asset.animations[action]
		frames.add_animation(action)
		frames.set_animation_speed(action, spec.fps)
		frames.set_animation_loop(action, spec.loop)
		for index in spec.frames:
			if index < 0 or index >= asset.frames.size():
				return null
			var region: Dictionary = asset.frames[index]
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = Rect2(region.x, region.y, region.width, region.height)
			frames.add_frame(action, atlas)
	return frames
