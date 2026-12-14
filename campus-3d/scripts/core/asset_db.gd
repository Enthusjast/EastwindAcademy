extends Node
## 素材库（autoload AssetDB）
## 规划书 A10：运行时加载、版本+哈希、校验、草稿/发布/回退。
## 存储位置：user://content/ ，不写安装目录。
## 发布后角色海报/精灵在运行时覆盖配置，不改核心代码、不重置玩家进度。

const ROOT := "user://content"
const MANIFEST := "user://content/manifest.json"
const DRAFT := "user://content/draft.json"

const MAX_IMAGE_BYTES := 10 * 1024 * 1024
const MAX_EDGE := 4096
const FRAME_W := 64
const FRAME_H := 64

const SPRITE_ACTIONS := {
	"idle": 4, "walk": 6, "attack": 6, "skill": 8,
	"hit": 3, "guard": 2, "down": 6, "victory": 6,
}

var manifest: Dictionary = {}
var draft: Dictionary = {}

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)
	load_manifest()
	load_draft()

# ---------------- 清单 ----------------
func load_manifest() -> void:
	manifest = {"schema": 1, "version": 0, "entries": {}, "history": []}
	if not FileAccess.file_exists(MANIFEST):
		return
	var f := FileAccess.open(MANIFEST, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary and parsed.has("entries"):
		manifest = parsed

func save_manifest() -> void:
	var f := FileAccess.open(MANIFEST, FileAccess.WRITE)
	if f == null:
		push_error("无法写入素材清单")
		return
	f.store_string(JSON.stringify(manifest, "\t"))
	f.close()

func load_draft() -> void:
	draft = {}
	if not FileAccess.file_exists(DRAFT):
		return
	var f := FileAccess.open(DRAFT, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		draft = parsed

func save_draft() -> void:
	var f := FileAccess.open(DRAFT, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(draft, "\t"))
	f.close()

# ---------------- 查询（供运行时使用） ----------------
func has_entry(role_id: String) -> bool:
	return manifest.get("entries", {}).has(role_id)

func entry(role_id: String) -> Dictionary:
	return manifest.get("entries", {}).get(role_id, {})

func poster_path(role_id: String) -> String:
	var e := entry(role_id)
	if e.is_empty():
		return ""
	var p := str(e.get("poster", {}).get("path", ""))
	if p == "" or not FileAccess.file_exists(p):
		return ""
	return p

func sprite_path(role_id: String) -> String:
	var e := entry(role_id)
	if e.is_empty():
		return ""
	var p := str(e.get("sprite", {}).get("path", ""))
	if p == "" or not FileAccess.file_exists(p):
		return ""
	return p

func sprite_meta(role_id: String) -> Dictionary:
	var e := entry(role_id)
	if e.is_empty():
		return {}
	return e.get("sprite", {})

func version() -> int:
	return int(manifest.get("version", 0))

# ---------------- 校验 ----------------
## 校验图片：真实格式、大小、边长。返回 {ok, error, width, height, format}
func validate_image(path: String, allow_formats: Array = ["png", "jpg", "jpeg", "webp"]) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "文件不存在"}
	var size := FileAccess.get_file_as_bytes(path).size()
	if size <= 0:
		return {"ok": false, "error": "文件为空"}
	if size > MAX_IMAGE_BYTES:
		return {"ok": false, "error": "图片超过 10 MB（%.1f MB）" % (size / 1048576.0)}
	# 检查真实文件头，不只信扩展名
	var head := FileAccess.get_file_as_bytes(path).slice(0, 16)
	var fmt := _detect_format(head, path)
	if fmt == "":
		return {"ok": false, "error": "不是有效图片（拒绝脚本/HTML/SVG/压缩包）"}
	if not allow_formats.has(fmt):
		return {"ok": false, "error": "格式 %s 不被允许（仅 %s）" % [fmt, ", ".join(allow_formats)]}
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return {"ok": false, "error": "图片解码失败，可能已损坏"}
	if img.get_width() > MAX_EDGE or img.get_height() > MAX_EDGE:
		return {"ok": false, "error": "边长超过 %d 像素" % MAX_EDGE}
	return {"ok": true, "error": "", "width": img.get_width(), "height": img.get_height(), "format": fmt}

## 校验精灵图集：必须是 64×64 整数倍，且足够容纳动作帧。
func validate_sprite(path: String, actions: Dictionary = SPRITE_ACTIONS) -> Dictionary:
	var base := validate_image(path, ["png"])
	if not base.get("ok", false):
		return base
	var w := int(base.get("width", 0))
	var h := int(base.get("height", 0))
	if w % FRAME_W != 0 or h % FRAME_H != 0:
		return {"ok": false, "error": "图集尺寸需为 64×64 的整数倍（当前 %d×%d）" % [w, h]}
	var cols := w / FRAME_W
	var rows := h / FRAME_H
	var required_rows := actions.size()
	if rows < required_rows:
		return {"ok": false, "error": "行数不足：需要 %d 行动作，当前 %d 行" % [required_rows, rows]}
	var max_cols := 0
	for count in actions.values():
		max_cols = maxi(max_cols, int(count))
	if cols < max_cols:
		return {"ok": false, "error": "列数不足：最多需要 %d 帧，当前 %d 列" % [max_cols, cols]}
	return {"ok": true, "error": "", "width": w, "height": h, "cols": cols, "rows": rows}

func _detect_format(head: PackedByteArray, path: String) -> String:
	if head.size() >= 8 and head[0] == 0x89 and head[1] == 0x50 and head[2] == 0x4E and head[3] == 0x47:
		return "png"
	if head.size() >= 3 and head[0] == 0xFF and head[1] == 0xD8 and head[2] == 0xFF:
		return "jpg"
	if head.size() >= 12 and head.slice(0, 4).get_string_from_ascii() == "RIFF" \
			and head.slice(8, 12).get_string_from_ascii() == "WEBP":
		return "webp"
	return ""

# ---------------- 草稿 ----------------
func set_draft(role_id: String, field: String, value) -> void:
	if not draft.has(role_id):
		draft[role_id] = {}
	draft[role_id][field] = value
	save_draft()

func get_draft(role_id: String) -> Dictionary:
	return draft.get(role_id, {})

func clear_draft(role_id: String) -> void:
	if draft.has(role_id):
		draft.erase(role_id)
		save_draft()

# ---------------- 发布 / 回退 ----------------
## 发布：把草稿中的图片复制到版本目录，写清单，保留上一版本用于回退。
func publish(role_id: String, display_name: String, skill_mult: float) -> Dictionary:
	var d := get_draft(role_id)
	var poster_src := str(d.get("poster", ""))
	var sprite_src := str(d.get("sprite", ""))
	if poster_src == "" and sprite_src == "" and display_name == "" and skill_mult <= 0.0:
		return {"ok": false, "error": "草稿为空：至少导入海报或精灵"}
	# 校验
	if poster_src != "":
		var pv := validate_image(poster_src, ["png", "jpg", "webp"])
		if not pv.get("ok", false):
			return {"ok": false, "error": "海报校验失败：" + str(pv.get("error", ""))}
	if sprite_src != "":
		var sv := validate_sprite(sprite_src)
		if not sv.get("ok", false):
			return {"ok": false, "error": "精灵校验失败：" + str(sv.get("error", ""))}

	var next_version := version() + 1
	var dir := "%s/%s/v%d" % [ROOT, role_id, next_version]
	DirAccess.make_dir_recursive_absolute(dir)
	var entry_data := entry(role_id).duplicate(true)
	var entry_new := {"version": next_version, "published_at": Time.get_datetime_string_from_system()}

	# 保留旧文件引用，仅替换本次提供的字段
	if entry_data.has("poster"):
		entry_new["poster"] = entry_data["poster"]
	if entry_data.has("sprite"):
		entry_new["sprite"] = entry_data["sprite"]

	if poster_src != "":
		var ext := _ext_of(poster_src)
		var dst := "%s/poster.%s" % [dir, ext]
		if not _copy_file(poster_src, dst):
			return {"ok": false, "error": "海报复制失败"}
		entry_new["poster"] = {"path": dst, "hash": _hash_file(dst), "format": ext}
	if sprite_src != "":
		var dst2 := "%s/sprite.png" % dir
		if not _copy_file(sprite_src, dst2):
			return {"ok": false, "error": "精灵复制失败"}
		var meta := validate_sprite(dst2)
		if not meta.get("ok", false):
			return {"ok": false, "error": "精灵复制后校验失败：" + str(meta.get("error", ""))}
		entry_new["sprite"] = {
			"path": dst2, "hash": _hash_file(dst2),
			"frame_w": FRAME_W, "frame_h": FRAME_H,
			"cols": meta.get("cols", 0), "rows": meta.get("rows", 0),
			"actions": SPRITE_ACTIONS.duplicate(),
		}
	if display_name != "":
		entry_new["display_name"] = display_name
	if skill_mult > 0.0:
		entry_new["skill_mult"] = skill_mult

	# 记录历史（用于回退）
	var previous := {"version": version(), "entries": manifest.get("entries", {}).duplicate(true)}
	var history: Array = manifest.get("history", [])
	history.append(previous)
	if history.size() > 5:
		history = history.slice(history.size() - 5)

	manifest["history"] = history
	manifest["version"] = next_version
	manifest["entries"][role_id] = entry_new
	save_manifest()
	clear_draft(role_id)
	return {"ok": true, "version": next_version, "entry": entry_new}

## 回退到上一个发布版本。
func rollback() -> Dictionary:
	var history: Array = manifest.get("history", [])
	if history.is_empty():
		return {"ok": false, "error": "没有可回退的版本"}
	var last: Dictionary = history.pop_back()
	manifest["history"] = history
	manifest["version"] = int(last.get("version", 0))
	manifest["entries"] = last.get("entries", {})
	save_manifest()
	return {"ok": true, "version": manifest["version"]}

# ---------------- 工具 ----------------
func _ext_of(path: String) -> String:
	var base := path.get_file().to_lower()
	var dot := base.rfind(".")
	if dot < 0:
		return "png"
	var ext := base.substr(dot + 1)
	return ext if ext in ["png", "jpg", "jpeg", "webp"] else "png"

func _hash_file(path: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	while true:
		var chunk := f.get_buffer(65536)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	f.close()
	return ctx.finish().hex_encode().substr(0, 32)

func _copy_file(src: String, dst: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(src)
	if bytes.is_empty():
		return false
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true

## 运行时覆盖：返回合并了素材库覆盖的配置角色。
func apply_override(character: Dictionary) -> Dictionary:
	var id := str(character.get("id", ""))
	if not has_entry(id):
		return character
	var e := entry(id)
	var out := character.duplicate(true)
	if e.has("display_name") and str(e["display_name"]) != "":
		out["name"] = str(e["display_name"])
	if e.has("skill_mult"):
		out["skill_mult"] = float(e["skill_mult"])
	var pp := str(e.get("poster", {}).get("path", ""))
	if pp != "" and FileAccess.file_exists(pp):
		out["poster"] = pp
	var sp := str(e.get("sprite", {}).get("path", ""))
	if sp != "" and FileAccess.file_exists(sp):
		out["sprite"] = sp
	return out
