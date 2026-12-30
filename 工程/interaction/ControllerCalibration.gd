extends RefCounted
## OpenXR 提供握持、指向姿态。以下数据只作用于网格，单位为度及毫米。
const FILE="user://hands-v181.cfg"
const LABEL=["俯仰角","左右偏转","侧倾角","左右位置","上下位置","前后位置"]
const DEFAULT=[0.,0.,0.,0.,0.,0.]
var values={"L":DEFAULT.duplicate(),"R":DEFAULT.duplicate()}
var selected="R"
var references=[]
var persist=true
var error=false

func restore():
	var cfg=ConfigFile.new()
	if cfg.load(FILE)!=OK:return
	for side in values:
		for i in 6:
			var val=cfg.get_value(side,str(i),0.)
			if (val is float or val is int) and is_finite(val):
				values[side][i]=clampf(val,-60.,60.)

func store_offsets():
	if not persist:return
	var cfg=ConfigFile.new()
	for side in values:
		for i in 6:cfg.set_value(side,str(i),values[side][i])
	error=cfg.save(FILE)!=OK

func local_pose(hand:String)->Transform3D:
	var v=values[hand]
	return Transform3D(Basis.from_euler(Vector3(v[0],v[1],v[2])*PI/180.),Vector3(v[3],v[4],v[5])*.001)

func change(id:String):
	if id in ["hand_L","hand_R"]:
		selected=id.right(1)
		return
	if id=="hand_reset":values[selected]=DEFAULT.duplicate()
	elif id.begins_with("hand_add") or id.begins_with("hand_sub"):
		var i=id.right(1).to_int()
		if i<0 or i>=6:return
		values[selected][i]=clampf(values[selected][i]+(1. if id.begins_with("hand_add") else -1.),-60.,60.)
	else:return
	store_offsets()

static func assemble(parent,inst,hand):
	var sign_x=1. if hand=="R" else -1.
	var model=(preload("res://assets/models/UltraR.glb") if hand=="R" else preload("res://assets/models/UltraL.glb")).instantiate()
	parent.add_child(model)
	var stick=preload("res://assets/models/UltraStick.glb").instantiate()
	model.add_child(stick)
	stick.position=Vector3(sign_x*.0099,.0355,-.040)
	var trigger=preload("res://assets/models/UltraTrigger.glb").instantiate()
	model.add_child(trigger)
	trigger.position=Vector3(0,.015,-.060)
	var grip=(preload("res://assets/models/UltraGripR.glb") if hand=="R" else preload("res://assets/models/UltraGripL.glb")).instantiate()
	model.add_child(grip)
	grip.position=Vector3(-sign_x*.017,-.002,-.005)
	var led=inst.ball(model,Vector3(0,.0357,-.054),.0012,inst.mat(Color("87949c"),true))
	var glow=inst.light_ring(model,Vector3(0,.0354,-.034),.029,.00085)
	glow.rotation.x=0.
	glow.hide()
	var keylist=[]
	for code in ("AB" if hand=="R" else "XY"):
		var keys=[]
		for child in model.find_children("*","MeshInstance3D",true,false):
			if ("Key"+code+"_") in child.name or ("Letter"+code+"_") in child.name:keys.append(child)
		keylist.append(keys)
	return {"marker":model,"stick":stick,"index":trigger,"side":grip,"led":led,"glow":glow,"keys":keylist}

func animate(h,hand:String,pose:Transform3D,active:bool,stick:Vector2):
	h.marker.global_transform=pose*local_pose(hand)
	h.index.rotation.x=-.39*clampf(h.trigger,0,1)
	h.side.position.x=(-1. if hand=="R" else 1.)*(.017-.003*clampf(h.squeeze,0.,1.))
	h.stick.rotation=Vector3(-stick.y*.38,0,-stick.x*.38)
	h.glow.visible=active
	h.led.scale=Vector3.ONE*(.0018 if active else .0012)
	for i in 2:
		var pushed=h.grip.is_button_pressed("primary" if i==0 else "secondary")
		for key in h.keys[i]:key.position.y=-.0017 if pushed else 0.

func display_guide(inst,frame:Transform3D,show:bool):
	if not references and show:
		var guide=inst.group(inst,Vector3.ZERO,"HandsHorizontalGuide")
		inst.line(guide,Vector3(-.44,0,0),Vector3(.44,0,0),.0018,inst.mat(Color("54e6cf"),true))
		for hand in ["L","R"]:
			var o=assemble(guide,inst,hand).marker
			o.position=Vector3(.16 if hand=="R" else -.16,-.035,.009)
			inst.label(guide,o.position+Vector3(0,-.09,0),"左手  X / Y" if hand=="L" else "右手  A / B",34,.00063,Color.WHITE,true)
		inst.label(guide,Vector3(0,.085,0),"将手柄按键面放平，与水平线对照",32,.00068,Color.WHITE,true)
		references=[guide]
	if references:
		references[0].visible=show
		if show:references[0].transform=frame*Transform3D(Basis.IDENTITY,Vector3(0,1.42,-.54))
