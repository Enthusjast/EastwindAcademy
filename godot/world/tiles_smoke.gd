extends SceneTree
const Campus = preload("res://world/campus.gd")
const AssetCache = preload("res://scripts/asset_cache.gd")
var failed := false

class DelayedAssets extends Node:
	signal finished(texture: Texture2D)
	var asset: Dictionary
	var requested := false
	func definition(_id: String) -> Dictionary: return asset
	func get_texture(_id: String) -> Texture2D:
		requested = true
		return await finished

func _initialize() -> void: call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("TILES_SMOKE: " + message)

func _cache_fixture(cache: Node, version: String, color: Color, declared_width: int = 96) -> void:
	var image := Image.create(96,64,false,Image.FORMAT_RGBA8)
	image.fill(color)
	var bytes := image.save_png_to_buffer()
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	var hash := hashing.finish().hex_encode()
	var directory := "user://asset-cache/" + version
	DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(directory + "/" + hash + ".png", FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	cache.manifest = {"version":version,"assets":[{"assetId":"campus_tiles","type":"tile","path":"tiles.png","width":declared_width,"height":64,"sha256":hash,"temporary":true}]}

func _run() -> void:
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/game.json"))
	content.map.spawn = {"x":1088,"y":1184}
	for spec in content.map.layers:
		if spec.kind == "tiles": spec.assetId = "campus_tiles"
		if spec.layerId == "ground":
			spec.stamps.append({"x":4,"y":4,"width":2,"height":2,"tile":2})
			spec.cells.append({"x":4,"y":4,"tile":-1})
			spec.cells.append({"x":5,"y":4,"tile":4})
		if spec.kind == "collision": spec.regions.append({"x":1760,"y":1280,"width":96,"height":64})
		if spec.kind == "events": spec.interactionRadius = 80
	var campus := Campus.new(content)
	root.add_child(campus)
	await physics_frame
	check(campus.player.position == Vector2(1088,1184), "default spawn comes from content")
	check(not campus.is_walkable(Vector2(1755,1300)) and campus.is_walkable(Vector2(1720,1300)), "configured collision uses player margin")
	var collision = campus.player.move_and_collide(Vector2(0,-1),true)
	campus.player.position = Vector2(1720,1300)
	await physics_frame
	collision = campus.player.move_and_collide(Vector2(100,0),true)
	check(collision != null, "configured collision exists in actual physics space")
	check(is_equal_approx(campus.interaction_radius,80), "configured interaction radius")
	var region := campus.get_node("EventRegions/first_building") as Area2D
	check(region.get_child(0).shape is RectangleShape2D and region.get_child(0).shape.size == Vector2(144,144), "configured event rectangle")
	campus.paused = true
	var position_before: Vector2 = campus.player.position
	var cache := AssetCache.new()
	root.add_child(cache)
	_cache_fixture(cache,"tiles-1",Color("638c68"))
	var first_manifest: Dictionary = cache.manifest.duplicate(true)
	var first: Texture2D = await cache.get_texture("campus_tiles")
	check(first != null, "real cached PNG bytes decode through AssetCache")
	for id in ["ground","buildings","decorations"]:
		check(campus.apply_tile_layer(id,first,cache.definition("campus_tiles")), "valid runtime atlas applies: " + id)
		check(campus.tile_layers[id] is TileMapLayer and not campus.tile_layers[id].get_node("Fallback").visible, "native TileMapLayer replaces fallback: " + id)
	var ground: TileMapLayer = campus.tile_layers.ground
	check(ground.get_cell_source_id(Vector2i(4,4)) == -1, "explicit -1 erases stamped cell")
	check(ground.get_cell_atlas_coords(Vector2i(5,4)) == Vector2i(1,1), "row-major index overrides stamp")
	check(ground.get_cell_atlas_coords(Vector2i(4,5)) == Vector2i(2,0), "remaining stamp cell")
	check(campus.get_node("Labels").visible, "place and entrance labels survive art replacement")
	var original_set: TileSet = ground.tile_set
	var small_image := Image.create(32,32,false,Image.FORMAT_RGBA8)
	var small := ImageTexture.create_from_image(small_image)
	var small_spec: Dictionary = cache.definition("campus_tiles").duplicate(true)
	small_spec.width = 32; small_spec.height = 32
	check(not campus.apply_tile_layer("ground",small,small_spec), "out-of-range tile index rejected")
	check(ground.tile_set == original_set, "rejected replacement leaves previous atlas intact")
	var wrong := small_spec.duplicate(true); wrong.type = "poster"
	check(not campus.apply_tile_layer("ground",small,wrong), "wrong asset kind rejected")
	_cache_fixture(cache,"tiles-2",Color("756078"))
	var second: Texture2D = await cache.get_texture("campus_tiles")
	check(campus.apply_tile_layer("ground",second,cache.definition("campus_tiles")), "new hash/version changes atlas")
	check(ground.tile_set.get_source(0).texture == second and second != first,"new image used")
	cache.manifest = first_manifest
	check(campus.apply_tile_layer("ground",await cache.get_texture("campus_tiles"),cache.definition("campus_tiles")), "old immutable atlas can be restored")
	check(ground.tile_set.get_source(0).texture == first and campus.player.position == position_before, "rollback retains player position")
	_cache_fixture(cache,"tiles-bad",Color("ffffff"),32)
	check(await cache.get_texture("campus_tiles") == null, "decoded dimensions must match manifest")
	check(campus.art_notice().contains("临时"), "test art never claims formal acceptance")
	# A real main controller must discard delayed tile downloads after map/session replacement.
	var host := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(host)
	await process_frame
	host.content = content
	host.api.token = "tile-session-a"; host.api.user_id = "tile-a"
	var delayed := DelayedAssets.new()
	delayed.asset = first_manifest.assets[0]
	host.add_child(delayed); host.assets = delayed; host.map = campus
	host._load_map_assets()
	check(delayed.requested, "main controller started async tile load")
	var replacement := Campus.new(content)
	host.add_child(replacement)
	host.map = replacement
	campus.queue_free()
	await process_frame
	delayed.finished.emit(first)
	await process_frame
	check(replacement.loaded_art.is_empty(), "old map response cannot affect replacement")
	delayed.requested = false
	host._load_map_assets()
	host.api.token = "tile-session-b"; host.api.user_id = "tile-b"
	delayed.finished.emit(first)
	await process_frame
	check(replacement.loaded_art.is_empty(), "old account response cannot affect current map")
	host.queue_free(); cache.queue_free()
	await process_frame
	print("TILES_SMOKE ","FAIL" if failed else "PASS"," · decoded PNG, native cells, collision, atomic replacement, rollback and session guards")
	quit(1 if failed else 0)
