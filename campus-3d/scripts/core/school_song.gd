extends RefCounted
## Local-only preference: never put a personal filesystem path in a player's
## cloud state. Authorised recordings can also ship as a normal project asset.
const LOCAL_PREFERENCE = "user://campus_music.cfg"
const MAX_BYTES = 48 * 1024 * 1024

static func decode(path: String) -> AudioStream:
	if path.is_empty() or not FileAccess.file_exists(path): return null
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null: return null
	var length := file.get_length()
	if length < 12 or length > MAX_BYTES: return null
	var head := file.get_buffer(12)
	var stream: AudioStream
	match path.get_extension().to_lower():
		"wav":
			if head.slice(0,4).get_string_from_ascii() != "RIFF" or head.slice(8,12).get_string_from_ascii() != "WAVE": return null
			stream = AudioStreamWAV.load_from_file(path)
		"ogg":
			if head.slice(0,4).get_string_from_ascii() != "OggS": return null
			stream = AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			stream = AudioStreamMP3.load_from_file(path)
	return stream if stream != null and stream.get_length() > 0 else null

static func select(path: String, preference := LOCAL_PREFERENCE) -> bool:
	if decode(path) == null: return false
	var cfg := ConfigFile.new()
	cfg.set_value("audio","recording",path)
	return cfg.save(preference) == OK

static func resolve(bundled: String, preference := LOCAL_PREFERENCE) -> AudioStream:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(preference) and cfg.load(preference) == OK:
		var stream := decode(str(cfg.get_value("audio","recording","")))
		if stream != null: return stream
	if bundled.begins_with("res://") and ResourceLoader.exists(bundled):
		return load(bundled) as AudioStream
	return null
