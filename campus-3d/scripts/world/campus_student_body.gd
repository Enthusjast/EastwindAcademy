extends Node3D
## Driver for the independently editable Blender student. All articulation
## lives below the CharacterBody3D, never changes speed/collision/projected size.
const MODEL = preload("res://assets/voxel_campus/student.glb")
var model: Node3D
var joints: Dictionary = {}
var home: Dictionary = {}
var eyes: MeshInstance3D
var closed_eyes: MeshInstance3D
var fabrics: Array[MeshInstance3D] = []
var phase := 0.0
var intensity := 0.0
var run_blend := 0.0
var idle_clock := 0.0
var active_color := ""
var pose := "idle"
var turn_load := 0.0
var turn_lead := 0.0
const WALK_CYCLE_M := 1.43
const RUN_CYCLE_M := 2.44
const WALK_CONTACT := .535
const RUN_CONTACT := .34

func _ready() -> void:
	model = MODEL.instantiate()
	add_child(model)
	for id in ["StudentRig","Pelvis","Spine","Neck","HipL","HipR","KneeL","KneeR",
			"AnkleL","AnkleR","ShoulderL","ShoulderR","ElbowL","ElbowR","WristL","WristR"]:
		var joint: Node3D = model.find_child(id,true,false)
		assert(joint != null,"Missing student joint: "+id)
		joints[id] = joint
		home[id] = joint.position
	eyes = model.find_child("PixelEyes",true,false)
	closed_eyes = model.find_child("ClosedEyes",true,false)
	for node: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		fabrics.append(node)
	dress("72c9ad")
	_apply_pose()

func dress(color: String) -> void:
	if color == active_color or not Color.html_is_valid(color): return
	active_color = color
	# Only the three fabric swatches inherit the captain's colour.
	var tint := Color("115275").lerp(Color(color),.56)
	var dyes := {"JacketShade":tint.darkened(.34),"JacketLight":tint.lightened(.29),"JacketCloth":tint}
	var dyed: Dictionary = {}
	for node: MeshInstance3D in fabrics:
		for i in node.mesh.get_surface_count():
			var original := node.mesh.surface_get_material(i) as StandardMaterial3D
			if not original: continue
			var slot := original.resource_name
			if not dyed.has(slot):
				var mat := original.duplicate() as StandardMaterial3D
				if dyes.has(slot): mat.albedo_color = dyes[slot]
				mat.roughness = 1.0
				mat.metallic_specular = 0.0
				dyed[slot] = mat
			node.set_surface_override_material(i,dyed[slot])

func face(direction: Vector3) -> void:
	if Vector2(direction.x,direction.z).length_squared() > .001:
		rotation.y = atan2(direction.x,direction.z)

func step(displacement: Vector3, delta: float, running: bool) -> void:
	if delta <= 0: return
	idle_clock = fmod(idle_clock+delta,120.0)
	var movement := Vector2(displacement.x,displacement.z)
	var distance := movement.length()
	# Respawning, viewpoint changes and transfers are not oversized strides.
	var moving := distance > .05*delta and distance < maxf(.5,8.0*delta)
	var heading_error:=0.0
	if moving:
		heading_error=angle_difference(rotation.y,atan2(movement.x,movement.y))
		rotation.y += clampf(heading_error,-delta*9.0,delta*9.0)
		phase = fposmod(phase+distance/lerpf(WALK_CYCLE_M,RUN_CYCLE_M,run_blend)*TAU,TAU)
	elif intensity>.001:
		# Recover the raised foot into the next contact instead of freezing a
		# knee halfway up when the controller stops.
		var next_contact:=ceilf((phase-.00001)/PI)*PI
		phase=fposmod(move_toward(phase,next_contact,delta*12.0),TAU)
	turn_load=lerpf(turn_load,clampf(heading_error,-1,1) if moving else 0.0,1.0-exp(-delta*7.0))
	turn_lead=lerpf(turn_lead,clampf(heading_error,-.65,.65),1.0-exp(-delta*20.0))
	intensity = move_toward(intensity,1.0 if moving else 0.0,delta*(6 if moving else 3.8))
	run_blend = move_toward(run_blend,1.0 if running and moving else 0.0,delta*6)
	pose = ("run" if running else "walk") if moving else "idle"
	_apply_pose()

## Deterministic sample for pose plates/foot clearance checks, not a separate
## animation authored only for screenshots. The live walk calls the same solver.
func pose_at(direction: Vector3, cycle: float, amount: float, running: bool) -> void:
	face(direction)
	phase = fposmod(cycle,TAU)
	intensity = clampf(amount,0,1)
	run_blend = 1.0 if running else 0.0
	turn_load=0
	turn_lead=0
	idle_clock = 0
	pose = ("run" if running else "walk") if amount>0 else "idle"
	_apply_pose()

func _apply_pose() -> void:
	var since := fposmod(idle_clock,8.0)
	var elapsed := since-2.8 if since<5.5 else since-7.16
	closed_eyes.visible = elapsed>.025 and elapsed<.152
	eyes.visible = not closed_eyes.visible
	var power := intensity
	var transfer := sin(phase)
	var twist := cos(phase-.15)
	var breath:=sin(idle_clock*2.05)*(1-power)
	var idle_shift:=sin(idle_clock*.83)*(1-power)
	# Centre rises over the planted walking foot; runners instead compress
	# the loaded knee and rise in flight, twice per stride.
	var run_compression:=.5+.5*cos(phase*2-1.48)
	var drop := lerpf(.046+.060*pow(cos(phase),2),.107+.074*run_compression,run_blend)*power
	var hips: Node3D = joints.Pelvis
	hips.position = home.Pelvis + Vector3(-transfer*lerpf(.032,.021,run_blend)*power+.008*idle_shift,-drop,0)
	hips.rotation = Vector3(0,twist*.095*power,transfer*.037*power+idle_shift*.018)
	joints.Spine.rotation = Vector3(lerpf(.045,.25,run_blend)*power+.013*breath,
		-twist*.265*power+turn_lead*.23,-hips.rotation.z*.80-turn_load*lerpf(.13,.24,run_blend))
	joints.Neck.rotation = Vector3(-.026-.63*joints.Spine.rotation.x+.018*breath,twist*.10*power+turn_lead*.52+.12*idle_shift,
		turn_load*.07-transfer*.018*power+.028*idle_shift)
	joints.Spine.position = home.Spine + Vector3.UP*breath*.006
	for side in ["L","R"]:
		var sign_side := -1.0 if side == "L" else 1.0
		var t := phase+(0.0 if side=="L" else PI)
		var u:=fposmod(t/TAU,1.0)
		var support:=lerpf(WALK_CONTACT,RUN_CONTACT,run_blend)
		var cycle:=lerpf(WALK_CYCLE_M,RUN_CYCLE_M,run_blend)
		var span:=cycle*support
		var lift:=0.0
		var roll:=0.0
		var stride_z:=0.0
		if u<support:
			var s:=u/support
			# Constant backward travel during stance cancels actual root travel.
			stride_z=span*(.5-s)
			roll=-.14*(1.0-smoothstep(0,.27,s))+.34*smoothstep(.64,1,s)
		else:
			var s:=(u-support)/(1.0-support)
			# Equal velocity across toe-off/strike. The swinging shoe trails
			# briefly then passes the supporting leg with a folded knee.
			stride_z=span*(smoothstep(0,1,s)-.5)-cycle*(1-support)*s*(1-s)*(1-2*s)
			lift=pow(maxf(0.0,sin(PI*s)),1.34)*lerpf(.137,.257,run_blend)*(1.19-.38*s)
			roll=lerpf(.34,-.14,smoothstep(.16,.89,s))+.26*sin(PI*s*1.65)*(1-s)
		# Roll from heel to toe with the lowest corner of the physical sole
		# touching the ground; this is not a flat-footed pendulum.
		roll*=power
		var roll_height:=maxf(.193*sin(roll),-.095*sin(roll))+.106*(cos(roll)-1.0)
		var l1 := .37634
		var l2 := .36772
		var target_z := -.007 + stride_z*power
		var target_y := .743 - drop - lift*power-roll_height
		var r := clampf(sqrt(target_y*target_y+target_z*target_z),absf(l1-l2)+.0001,l1+l2-.00001)
		var theta := atan2(target_z,target_y)+acos(clampf((l1*l1+r*r-l2*l2)/(2*l1*r),-1,1))
		var alpha := acos(clampf((l1*l1+l2*l2-r*r)/(2*l1*l2),-1,1))
		var hip: Node3D = joints["Hip"+side]
		var knee: Node3D = joints["Knee"+side]
		hip.rotation.x = -(theta-atan2(.016,.376))
		knee.rotation.x = (PI-alpha) - (atan2(.016,.376)-atan2(-.023,.367))
		joints["Ankle"+side].rotation.x = -hip.rotation.x-knee.rotation.x+roll
		var shoulder: Node3D = joints["Shoulder"+side]
		var arm:=cos(t-.18)
		shoulder.rotation = Vector3(arm*lerpf(.49,.81,run_blend)*power+.024*breath+.06+.052*sign_side*(1-power),
			-sign_side*(.08+.19*run_blend)*power,sign_side*(.019+.076*power+.015*breath))
		joints["Elbow"+side].rotation.x = -.075-power*(.22+run_blend*.69-cos(t-.62)*lerpf(.16,.26,run_blend))+.035*idle_shift*sign_side
		joints["Wrist"+side].rotation = Vector3(.12+power*.15*cos(t-.85),sign_side*(.035+.06*power),sign_side*(breath*.025-.04))
