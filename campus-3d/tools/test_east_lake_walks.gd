extends Node
var preview
var adapter
var checks := 0
var failures := 0

func verify(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("EAST_LAKES "+label)

func surface_name(p: Vector3) -> String:
	var ray = PhysicsRayQueryParameters3D.create(p+Vector3.UP*2,p+Vector3.DOWN*.3)
	ray.exclude = [preview.character.get_rid()]
	var hit: Dictionary = preview.world.get_world_3d().direct_space_state.intersect_ray(ray)
	return str(hit.collider.name) if not hit.is_empty() else ""

func run() -> void:
	Game.profile_path = ""
	Game.state = {"events":{},"settings":{},"guided":true}
	adapter = preload("res://scenes/CampusBlender.tscn").instantiate()
	add_child(adapter)
	preview = adapter.preview
	preview.set_physics_process(false)
	for _i in 4: await get_tree().physics_frame
	var walks: Array = preview.data.get("water_walks",[])
	verify(walks.size()==2,"two actual pedestrian decks")
	for walk in walks:
		var name_id: String = walk.id
		verify(preview.model.find_child(name_id+"_StoneDeck",true,false) is MeshInstance3D,"visible Blender deck "+name_id)
		for reverse in [false,true]:
			var spine: Array = walk.walkline.duplicate()
			if reverse: spine.reverse()
			preview.character.position = preview.design_position(spine[0])+Vector3.UP*.09
			for i in range(1,spine.size()):
				var a: Vector3 = preview.design_position(spine[i-1])
				var b: Vector3 = preview.design_position(spine[i])
				# Sweep the real student capsule continuously across each bend.
				var hit = preview.character.move_and_collide(b-a)
				verify(hit==null,"blocked on "+name_id+" bend "+str(i)+" reverse="+str(reverse))
				if hit != null: break
				for step_i in 6:
					var q=a.lerp(b,float(step_i)/6)
					verify(surface_name(q)=="StoneDeck_"+name_id and adapter.is_walkable(q),"walking and physics agree on "+name_id+" "+str(q))
	for raw in [[610,148],[702,176],[665,179]]:
		var p: Vector3 = adapter.source_to_world(raw)
		verify(surface_name(p).begins_with("WaterBoundary_") and not adapter.is_walkable(p),"water outside decks stays closed "+str(raw))
	for raw in [[552,150],[676,140]]:
		var p: Vector3 = adapter.source_to_world(raw)
		verify(not surface_name(p).begins_with("WaterBoundary_"),"former false water removed "+str(raw))
	verify(preview.model.find_child("EastLake_PavilionWalk_PavilionTiles",true,false) is MeshInstance3D,"pavilion has a native roof mesh")
	var posts: Array = preview.world.find_children("SportsFixture_EastLake_PavilionWalk_pier_*","StaticBody3D",false,false)
	verify(posts.size()==6,"six open-sided pavilion columns")
	for post: StaticBody3D in posts:
		verify(not adapter.is_walkable(post.position) and surface_name(post.position)==str(post.name),"physical column stops the player at its exact position")
	var trees: Array = preview.model.find_children("LakeAvenue_FloweringTree_*","MeshInstance3D",true,false)
	verify(trees.size()>=12,"two blooming rows retained, got "+str(trees.size()))
	print("EAST_LAKE_WALKS checks=",checks," failures=",failures," flowering_trees=",trees.size())
	get_tree().quit(1 if failures else 0)

func _ready() -> void:
	call_deferred("run")
