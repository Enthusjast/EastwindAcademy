extends RefCounted
## Published actor sheets have ACTION rows (64 px frames); the dedicated
## overworld sheet has DIRECTION rows. Never interpret one format as the other.
var published: Sprite3D
var native_body: Node3D
var directional: Sprite3D
var has_directional := false
var last_key := "\u0001"
var ranges: Dictionary = {}
var idle_time := 0.0

func setup(host: Node3D, body: Node3D, custom: Sprite3D, has_custom: bool) -> void:
	native_body = body
	directional = custom
	has_directional = has_custom
	published = Sprite3D.new()
	published.name = "PublishedLeaderArtwork"
	published.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	published.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	published.alpha_scissor_threshold = .18
	published.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	published.shaded = false
	host.add_child(published)
	refresh()

func refresh() -> void:
	var team = Game.state.get("team",[])
	var id = str(team[0]) if team is Array and not team.is_empty() else "lin"
	var key = "%s:%d"%[id,AssetDB.version()]
	if key == last_key: return
	last_key = key
	native_body.dress(str(Game.character(id).get("color","72c9ad")))
	published.visible = false
	published.texture = null
	ranges.clear()
	var pp = AssetDB.sprite_path(id) if not has_directional else ""
	if not pp.is_empty() and FileAccess.get_file_as_bytes(pp).size() <= AssetDB.MAX_IMAGE_BYTES:
		var image = Image.load_from_file(pp)
		if image != null and not image.is_empty(): _apply_uploaded(image,AssetDB.sprite_meta(id))
	directional.visible = has_directional
	native_body.visible = not has_directional and not published.visible

func _apply_uploaded(image: Image, metadata: Dictionary) -> void:
	var frame_size = AssetDB.FRAME_W
	var columns = floori(float(image.get_width())/frame_size)
	if columns <= 0 or image.get_width()%frame_size != 0 or image.get_height()%frame_size != 0: return
	var rows = floori(float(image.get_height())/frame_size)
	var actions: Dictionary = metadata.get("actions",AssetDB.SPRITE_ACTIONS)
	var index = 0
	var top = frame_size
	var bottom = 0
	for action in actions:
		if str(action) in ["idle","walk"] and index < rows:
			var count = clampi(int(actions[action]),1,columns)
			ranges[str(action)] = [index,count]
			for col in count:
				var rect = image.get_region(Rect2i(col*frame_size,index*frame_size,frame_size,frame_size)).get_used_rect()
				if rect.has_area():
					top = mini(top,rect.position.y)
					bottom = maxi(bottom,rect.end.y)
		index += 1
	if bottom <= top or not ranges.has("idle"): return
	published.texture = ImageTexture.create_from_image(image)
	published.hframes = columns
	published.vframes = rows
	published.pixel_size = 1.7/float(bottom-top)
	published.position.y = (float(bottom)-frame_size*.5)*published.pixel_size
	published.visible = true
	published.frame = ranges.idle[0]*columns

func step(vector: Vector2, phase: float, delta: float) -> void:
	if not published.visible: return
	idle_time = fposmod(idle_time+delta,120)
	var walk = vector.length_squared()>.0000002 and ranges.has("walk")
	var row: Array = ranges.walk if walk else ranges.idle
	var idx = mini(int(row[1])-1,floori(fposmod(phase,TAU)/TAU*row[1])) if walk else floori(idle_time*3)%int(row[1])
	published.frame = row[0]*published.hframes+idx
	if absf(vector.x)>.0001: published.flip_h = vector.x<0
