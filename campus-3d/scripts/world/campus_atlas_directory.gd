extends RefCounted
## Search the same building inventories that the playable scenes actually load.
## Entries contain no meshes or indoor/doorway claims. Region names are also
## searchable, so e.g. “高新 食堂” does not require memorising a building number.
var entries: Array[Dictionary] = []
var regions: Dictionary
var buses: Dictionary

func configure(region_data: Dictionary, bus_routes: Dictionary) -> void:
	regions = region_data
	buses = bus_routes
	entries.clear()
	for id in regions:
		var config: Dictionary = regions[id]
		var state: SceneState = (load(str(config.scene)) as PackedScene).get_state()
		var source := ""
		for i in state.get_node_property_count(0):
			if state.get_node_property_name(0,i) == &"source_path":
				source = str(state.get_node_property_value(0,i))
				break
		if source.is_empty(): continue
		var model = JSON.parse_string(FileAccess.get_file_as_string(source))
		if not model is Dictionary: continue
		for building in model.get("buildings",[]):
			entries.append(_entry(id,building,"building"))
		for marker in config.markers:
			entries.append(_entry(id,marker,"marker"))

func _entry(id: String, item: Dictionary, kind: String) -> Dictionary:
	var text = str(item.label)+" "+str(regions[id].label)+" "+str(item.id)
	return {"region":id,"id":item.id,"label":item.label,"type":kind,"search":_normal(text)}

func _normal(text: String) -> String:
	return text.to_lower().strip_edges().replace("　"," ").replace("－","-").replace("第一教学楼","教一").replace("一教","教一")

func find_entries(local: String, query: String, category: String) -> Array[Dictionary]:
	var terms = _normal(query).split(" ",false)
	var near: Array[Dictionary] = []
	var far: Array[Dictionary] = []
	for entry in entries:
		if terms.is_empty():
			if entry.region == local and entry.type == category: near.append(entry)
			continue
		var match_all = true
		for term in terms:
			if str(entry.search).find(term) < 0:
				match_all = false
				break
		if not match_all: continue
		if entry.region == local: near.append(entry)
		else: far.append(entry)
	near.append_array(far)
	return near

## A direction is only offered if the game's real transport config allows it.
## Walkable gates win ties, especially East -> Middle -> West.
func itinerary(start: String, destination: String) -> Array:
	if start == destination or not regions.has(start) or not regions.has(destination): return []
	var queue: Array = [start]
	var via: Dictionary = {start:[]}
	var cursor = 0
	while cursor < queue.size():
		var region_id: String = queue[cursor]
		cursor += 1
		var edges: Array = []
		var station_id = ""
		for marker in regions[region_id].markers:
			if marker.kind == "gate":
				edges.append({"to":marker.target,"marker":marker.id,"mode":marker.mode})
			elif marker.kind == "bus": station_id = marker.id
		if not station_id.is_empty():
			for to in buses.get(region_id,[]):
				edges.append({"to":to,"marker":station_id,"mode":"bus"})
		for edge in edges:
			if via.has(edge.to) or not regions.has(edge.to): continue
			var steps: Array = via[region_id].duplicate()
			steps.append(edge)
			if edge.to == destination: return steps
			via[edge.to] = steps
			queue.append(edge.to)
	return []
