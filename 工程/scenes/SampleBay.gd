extends Node3D
## 玻璃门沿 X 轴推拉，松手并完全开启后方可取样。
const TRAVEL=.52
const SLOT=Vector3(0,1.345,-.675)
const START=Vector3(-.551,1.111,-.462)
const STRIDE=.150
const INK=Color("112e3d")
const MINT=Color("58efc8")
const GOLD=Color("ffca69")
const ICE=Color("c8ecff")
const RED=Color("ff3128")
const LIME=Color("20c672")
var host
var lid:Node3D
var handle:Node3D
var slot:Node3D
var power_on:Node3D
var power_off:Node3D
var shuttle:Node3D
var samples=[]
var tabs=[]
var white_powders=[]
var warning=[]
var indicator_strip=[]
var led
var status
var rack_caption
var sample_label
var beacon
var guide_ring={}
var guide_labels={}
var carrier:=""
var door_owner:=""
var sample_direct=false
var door_direct=false
var door_start_x=0.
var door_start=0.
var valid=false
var landing=""
var carried=Vector3.ZERO
var last_theta=-INF
var last_pose_theta=-INF
var last_safety
var press_timer=0.
var pressed=""
var demo
var feedback=""
var last_target=""
var last_step=""
var last_idle=false
var last_status=""
var last_simulated=false
var last_on=false
var last_location=""
var last_seen=-1
var cutaway=true
var shield_parts=[]
var shield_normal=[]
var shield_ghost
var actual_id=-1
var grip_delta=Vector3.ZERO
var rack_highlights=[]
var marked
var vis
var indicator

func rest(index:int)->Vector3:
	return START-Vector3.RIGHT*STRIDE*index

func build(h):
	host=h
	lid=$SlidingGuard
	handle=$SlidingGuard/Handle
	slot=$Slot
	# 样品架和旧暂放台共用 GLB。仅隐藏暂放台、支柱、铭牌和挡边。
	for part in $SampleRack.find_children("*","MeshInstance3D",true,false):
		if part.name.begins_with("LoadRack_Tray") or part.name.begins_with("LoadRack_Lip_"):
			part.hide()
	power_on=$PowerOn
	power_off=$PowerOff
	shuttle=$Car
	samples.append($Cassette)
	for i in range(1,3):
		var obj=preload("res://assets/models/SampleCassette.glb").instantiate()
		add_child(obj)
		obj.position=rest(i)
		samples.append(obj)
	for i in 3:
		var opacity=Color("ffffff")
		var number=h.label(samples[i],Vector3(0,-.046,.042),"A",46,.00052,opacity)
		tabs.append(number)
		var powder=h.cyl(samples[i],Vector3(0,.002,0),.045,.004,h.mat(Color("f6f6f4")),"y",40)
		powder.name="SealedPowder"
		white_powders.append(powder)
		powder.hide()
		var halo=h.light_ring(self,rest(i)+Vector3(0,-.029,.05),.081,.0024)
		halo.hide()
		rack_highlights.append(halo)
	demo=preload("res://assets/models/SampleCassette.glb").instantiate()
	add_child(demo)
	h.label(demo,Vector3(0,-.046,.042),"SIM",40,.00046,ICE)
	demo.hide()
	rack_caption=h.label(self,Vector3(-.701,.986,-.383),"样 品 架     /     A",44,.000578)
	h.label(self,Vector3(-.002,.975,-.410),"Power On",44,.000432)
	h.label(self,Vector3(.112,.975,-.410),"Power Off",44,.000432)
	status=h.label(self,Vector3(.055,1.135,-.412),"未装样",46,.000512,MINT)
	led=h.ball(self,Vector3(-.035,1.136,-.411),.0056,h.mat(MINT,true))
	# 近侧重复警示，身高较低时无需抬头找柜顶信号塔。
	h.box(self,Vector3(.055,1.173,-.424),Vector3(.114,.017,.031),h.mat(INK))
	for i in 2:
		indicator_strip.append(h.box(self,Vector3(.055+(i-.5)*.050,1.173,-.406),Vector3(.046,.010,.005),h.mat(INK)))
		var light=h.cyl(self,Vector3(-.724,2.2025+i*.055,-.758),.047,.045,h.mat(INK),"y",44)
		warning.append(light)
	beacon=OmniLight3D.new()
	add_child(beacon)
	beacon.light_color=Color("ff982b")
	beacon.light_energy=.48
	beacon.omni_range=.52
	beacon.position=Vector3(-.724,2.23,-.63)
	beacon.hide()
	var m=StandardMaterial3D.new()
	m.albedo_color=Color("0a9860")
	m.roughness=.44
	for obj in power_off.find_children("*","MeshInstance3D",true,false):
		if "Key_Ready" in obj.name:obj.material_override=m
	indicator=h.group(self,Vector3(0,1.920,-.489),"SimulationLabel")
	h.box(indicator,Vector3.ZERO,Vector3(.559,.073,.006),h.mat(INK,true))
	h.label(indicator,Vector3(0,0,.004),"模拟对照    /    独立预装",48,.00072,MINT)
	indicator.hide()
	for item in [["handle",handle,.062],["slot",slot,.108],["power_on",power_on,.0465],["power_off",power_off,.0465]]:
		var key=item[0]
		var parent=item[1]
		var ring=h.light_ring(parent,Vector3(0,-.033,.052) if key=="slot" else Vector3(0,0,.023),item[2],.0031)
		if key=="handle":ring.scale=Vector3(.78,1.,1.94)
		elif key in ["power_on","power_off"]:ring.position=Vector3(0,.002,.010)
		ring.visible=false
		guide_ring[key]=ring
	var tag=h.group(self,Vector3(0,1.456,-.565),"SlotLabel")
	h.box(tag,Vector3.ZERO,Vector3(.284,.061,.007),h.mat(INK,true))
	sample_label=h.label(tag,Vector3(0,0,.005),"中央装样槽",42,.00071,GOLD)
	guide_labels.slot=tag
	var hint=h.group(handle,Vector3(0,.164,.003),"DoorDirection")
	h.box(hint,Vector3.ZERO,Vector3(.26,.061,.007),h.mat(INK,true))
	marked=h.label(hint,Vector3(0,0,.005),"向右拉开  →",42,.00069,GOLD)
	guide_labels.handle=hint
	vis=h.group(self,Vector3.ZERO,"DropTarget")
	var focus=h.light_ring(vis,Vector3(0,-.029,.052),.082,.0028)
	focus.material_override=h.mat(MINT,true)
	vis.hide()
	# 教学透视仅弱化遮住光路的门框，中止出束后清晰显示可操作把手。
	shield_ghost=h.mat(Color(.50,.78,.88,.075),true)
	for mesh in lid.find_children("*","MeshInstance3D",true,false):
		if mesh.mesh is ArrayMesh:
			shield_parts.append(mesh)
			shield_normal.append(mesh.material_override)
	set_cutaway(true)

func set_cutaway(enabled:bool):
	cutaway=enabled
	if not lid:return
	# 首次调用发生于实验室材质应用之前，保留最终着色器。
	for i in shield_parts.size():
		var obj=shield_parts[i]
		if obj.material_override!=shield_ghost:shield_normal[i]=obj.material_override
		if "SlideGlass" in obj.name:obj.visible=not enabled
		else:obj.material_override=shield_ghost if enabled and last_on else shield_normal[i]

func busy(hand:String)->bool:
	return not hand.is_empty() and (hand==carrier or hand==door_owner)

func _point(start:Vector3,dir:Vector3,z:float):
	if not start.is_finite() or not dir.is_finite():return null
	var hit=Plane(global_basis.z.normalized(),to_global(Vector3(0,0,z))).intersects_ray(start,dir)
	if hit==null:return null
	return to_local(hit)

func _inside(start:Vector3,dir:Vector3,point:Vector3,w:float,h:float)->bool:
	var hit=_point(start,dir,point.z)
	if hit==null:return false
	return absf(hit.x-point.x)<=w and absf(hit.y-point.y)<=h and (hit-point).length()<.35

func _closest(s,start:Vector3,dir:Vector3,grip=null)->Dictionary:
	if not s.guide.instrument_enabled(s) or s.guide.simulation(s):return {}
	var a=s.safety
	var candidates=[
		["power_on",power_on.position,.051,.057,.072,0],
		["power_off",power_off.position,.051,.057,.072,0],
		["handle",to_local(handle.global_position),.068,.113,.109,0]]
	if a.location!="hand" and (a.location!="slot" or a.opened()):
		var many=(a.unknown or s.stage=="powder") and a.location=="rack"
		for i in (3 if many else 1):
			var idx=i if many else a.sample_id
			var p=samples[idx].position+Vector3(0,-.031,.005)
			candidates.append(["sample",p,.073,.071,.092,idx])
	var best=INF
	var result={}
	# 近抓跟随真实握姿，远指和桌面仅依赖射线。装饰网格不参与命中。
	for item in candidates:
		var center:Vector3=item[1]
		var distance=to_local(grip).distance_to(center) if grip!=null else INF
		var direct=distance<=item[4]
		if not direct and not _inside(start,dir,center,item[2],item[3]):continue
		var score=distance if direct else 1.+to_local(start).distance_to(center)
		if score<best:
			best=score
			result={"key":item[0],"direct":direct,"id":item[5],"where":center}
	return result

func target(s,start:Vector3,dir:Vector3,grip=null)->String:
	return _closest(s,start,dir,grip).get("key","")

func target_position(s,start:Vector3,dir:Vector3,grip=null)->Vector3:
	# 抓取前 sample_id 仍是上一块样品。光点使用本次命中的编号和表面。
	var hit=_closest(s,start,dir,grip)
	if not hit:return start
	var p=_point(start,dir,hit.where.z)
	return to_global(hit.where if p==null or hit.direct else p)

func _deny(s,reason:String)->bool:
	s.safety.message=reason
	s.safety.revision+=1
	return true

func begin(s,hand:String,start:Vector3,dir:Vector3,grip=null)->bool:
	if busy(hand):return false
	var hit=_closest(s,start,dir,grip)
	if hit.is_empty():return false
	var a=s.safety
	var step=s.guide.step
	s.guide.touch()
	last_target=hit.key
	match hit.key:
		"handle":
			if not a.grasp_door(hand):return true
			door_owner=hand
			door_direct=hit.direct
			door_start=a.door
			var p=to_local(grip) if door_direct else _point(start,dir,to_local(handle.global_position).z)
			door_start_x=p.x if p!=null else hit.where.x
		"sample":
			if step not in ["pick","open","load","remove","return"]:
				return _deny(s,"请按当前提示操作，装入的样品只能在关机后取出。")
			if not a.take(hand,hit.id):return true
			carrier=hand
			sample_direct=hit.direct
			actual_id=hit.id
			carried=samples[actual_id].position
			grip_delta=carried-to_local(grip) if sample_direct else Vector3.ZERO
			valid=false
			landing=""
		"power_on","power_off":
			var on=hit.key=="power_on"
			# 快速交替按键时，前一个柱塞必须先复位。
			if pressed and pressed!=hit.key:
				(power_on if pressed=="power_on" else power_off).position.z=-.397
			pressed=hit.key
			press_timer=.145
			if on and step!="power" and a.can_power():return _deny(s,"请按当前步骤操作，收尾时保持射线关闭。" if not a.powered else "模拟射线已经开启。")
			if not on and not a.powered:return _deny(s,"模拟射线已经关闭。")
			if a.power(on):
				s.tasks.cue="collect" if on else "tap"
				if not on:
					s.release()
					if s.tasks.active(s):s.tasks.interrupt(s)
	refresh(s)
	return true

func move_active(s,hand:String,start:Vector3,dir:Vector3,grip=null):
	if not busy(hand):return
	var a=s.safety
	if door_owner==hand:
		var p=to_local(grip) if door_direct and grip!=null else _point(start,dir,to_local(handle.global_position).z)
		if p!=null and a.slide_door(hand,door_start+(p.x-door_start_x)/TRAVEL):
			lid.position.x=a.door*TRAVEL
			if a.door==0. or a.door==1.:s.tasks.cue="door"
		return
	if carrier!=hand:return
	vis.hide()
	valid=false
	landing=""
	var direct=sample_direct and grip!=null
	var p=to_local(grip)+grip_delta if direct else _point(start,dir,-.404)
	if p==null:return
	var options=[]
	if a.opened() and s.guide.step=="load":
		options.append(["slot",slot.position,.134,.118,.198])
	options.append(["rack",rest(actual_id),.076,.088,.15])
	var nearest=INF
	for option in options:
		var center:Vector3=option[1]
		var probe=p if direct else _point(start,dir,center.z)
		if probe==null:continue
		var delta=probe-center
		if absf(delta.x)<=option[2] and absf(delta.y+.018)<=option[3] and absf(delta.z)<=option[4] and delta.length()<nearest:
			nearest=delta.length()
			landing=option[0]
			valid=true
			carried=center
	if not valid:
		carried=Vector3(clampf(p.x,-1.25,1.19),clampf(p.y,.76,2.06),clampf(p.z,-.394,.33))
	samples[actual_id].position=carried
	vis.visible=valid
	if valid:vis.position=carried

func release_active(s,hand:String,commit:=true):
	var a=s.safety
	if not busy(hand):return
	if hand==door_owner:
		a.release_door(hand,s.guide.step in ["unlock","remove"],commit)
		door_owner=""
	elif hand==carrier:
		if a.drop(hand,landing,commit):s.tasks.cue="sample"
		carrier=""
		actual_id=-1
		landing=""
		valid=false
		vis.hide()
	refresh(s)

func tick(s,dt:float):
	var gliding=s.safety.door_moving()
	if s.safety.tick(dt):
		if gliding and not s.safety.door_moving():s.tasks.cue="door"
		refresh(s)
	if press_timer>0. and is_finite(dt) and dt>0.:
		press_timer=maxf(0.,press_timer-dt)
		var z=-.397-.010*sin(PI*press_timer/.145)
		(power_on if pressed=="power_on" else power_off).position.z=z
		if press_timer==0.:pressed=""

func refresh(s):
	var a=s.safety
	var sim=s.guide.simulation(s)
	var step=s.guide.step
	var on=a.powered or sim
	if last_safety!=a:
		last_safety=a
		press_timer=0.
		pressed=""
		power_on.position.z=-.397
		power_off.position.z=-.397
		last_seen=-1
	if a.carrier!=carrier:
		carrier=a.carrier
		valid=false
		actual_id=a.sample_id if carrier else -1
		vis.hide()
	door_owner=a.door_owner
	var dirty=a.revision!=last_seen or step!=last_step or sim!=last_simulated or last_on!=on or s.guide.idle!=last_idle
	if not dirty and s.theta==last_pose_theta:return
	last_pose_theta=s.theta
	lid.position.x=TRAVEL*(0. if sim else a.door)
	var pos=smoothstep(0.,1.,a.carrier_position)
	var target_origin=to_local(host.crystal.global_position)
	var active=a.location=="slot" and not sim
	# 送样前半程以托架承托，交接给后端磁吸夹座后，托架先退、样品再旋入。
	var travel=minf(.38,pos)*(1.-smoothstep(.41,.78,pos)) if active else 0.
	shuttle.position=slot.position.lerp(target_origin,travel)
	shuttle.visible=not sim
	$Tracks.visible=not sim
	indicator.visible=sim and host.is_xr
	demo.visible=sim
	if sim:
		demo.position=target_origin
		demo.rotation.z=deg_to_rad(s.theta)
	for i in 3:
		var sample=samples[i]
		if dirty:
			var powder=s.stage=="powder"
			sample.visible=not sim and (a.unknown or powder or i==0)
			tabs[i].text=["X","石英","方解石"][i] if powder else "U-0%d"%(i+1) if a.unknown else "A"
			white_powders[i].visible=powder
		if not sample.visible:continue
		var state=a.location if i==a.sample_id else "rack"
		sample.rotation.z=deg_to_rad(s.theta)*smoothstep(.63,.81,pos) if state=="slot" else 0.
		match state:
			"hand":sample.position=carried
			"slot":sample.position=slot.position.lerp(target_origin,pos)
			_:sample.position=rest(i)
	if not dirty:return
	last_seen=a.revision
	last_step=step
	last_idle=s.guide.idle
	if last_on!=on:
		last_on=on
		set_cutaway(cutaway)
	last_simulated=sim
	rack_caption.text="本 轮    /    "+s.powder.sample_name() if s.stage=="powder" else "编号样品    /    U-01  ·  02  ·  03" if a.unknown else "样 品 架     /     A"
	status.text="模拟对照" if sim else a.status()
	status.modulate=GOLD if on else MINT if a.can_power() else ICE
	led.material_override=host.mat(status.modulate,true)
	for i in 2:
		warning[i].material_override=host.mat([GOLD,RED][i],true) if a.powered else host.mat([Color("906733"),Color("792e2e")][i],false)
		indicator_strip[i].material_override=warning[i].material_override
	beacon.visible=a.powered
	for key in guide_ring:guide_ring[key].visible=false
	for halo in rack_highlights:halo.hide()
	for label in guide_labels.values():label.hide()
	if sim or not s.guide.instrument_enabled(s):return
	var target_key=""
	if step=="pick":
		if a.unknown:
			for halo in rack_highlights:halo.show()
		else:rack_highlights[a.required_id].show()
	elif step=="close" and not a.seated:
		guide_labels.slot.visible=true
		sample_label.text="正在送样"
	elif step in ["open","close","unlock","empty"]:
		target_key="handle"
		var direction=a.assist_direction()
		if a.door_moving():
			marked.text="正在开门  →" if direction>0. else "←  正在关门"
		elif a.door_owner and a.door in [0.,1.] and a.door==(1. if step in ["open","unlock"] else 0.):
			marked.text="已到位，请松手"
		elif direction!=0.:
			marked.text="松手开门  →" if direction>0. else "←  松手关门"
		else:
			marked.text="向右拉开  →" if step in ["open","unlock"] else "←  向左关闭"
	elif step in ["load","remove"]:
		target_key="slot"
		sample_label.text="移入中央槽" if step=="load" else "等待送出" if pos>0. else "取出样品"
	elif step=="power":target_key="power_on"
	elif step=="power_off":target_key="power_off"
	elif step=="return":
		rack_highlights[a.sample_id].show()
	if target_key:
		guide_ring[target_key].show()
		if guide_labels.has(target_key):guide_labels[target_key].show()
	var accent=host.mat(Color("fff1a1") if s.guide.idle else GOLD,true)
	for item in guide_ring.values():item.material_override=accent
	for item in rack_highlights:item.material_override=accent
