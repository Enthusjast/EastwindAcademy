extends RefCounted
## Validate the complete API authority before credentials, files or UUIDs are used.
static func allowed(value: String) -> bool:
	for byte in value.to_utf8_buffer():
		if byte <= 32 or byte == 127: return false
	var pattern := RegEx.new()
	pattern.compile("(?i)^(https?)://(\\[[0-9a-f:.]+\\]|[^/?#:\\s\\\\@]+)(?::([0-9]{1,5}))?(/[^?#\\s\\\\]*)?$")
	var parsed := pattern.search(value)
	if parsed == null: return false
	var host := parsed.get_string(2).to_lower()
	if host.begins_with("[") and not host.substr(1,host.length() - 2).is_valid_ip_address(): return false
	var port := parsed.get_string(3)
	if not port.is_empty() and (port.to_int() < 1 or port.to_int() > 65535): return false
	return parsed.get_string(1).to_lower() == "https" or host in ["localhost","127.0.0.1","[::1]"]
