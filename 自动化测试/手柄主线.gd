extends SceneTree
## 无实体设备的端到端操作。仅送入追踪姿态、手柄输入与帧时间，不使用预览数据或调用业务动作。
## 使用 --headless --xr-mode off --script <本脚本绝对路径> -- <输出目录> --simulate。
## 追加 --essentials 可仅注册右手，等待自然穿梭和原理页阅读，最后检查七项探索入口。
const HIGH=XRPose.XR_TRACKING_CONFIDENCE_HIGH
const START=Transform3D(Basis.IDENTITY,Vector3(0.,1.60,0.))

class SimulatedGame extends "res://main.gd":
	func experiment_interface()->XRInterface:
		return XRServer.primary_interface

	var actions=[]
	var triggers=[]
	func report_event(kind:String,payload={}):
		super.report_event(kind,payload)
		if kind=="action":actions.append(payload.id)
		elif kind=="trigger":triggers.append(payload.by+"/"+payload.hit)

class LocalTracking extends XRInterfaceExtension:
	signal session_focussed
	signal session_visible
	signal session_begun
	var head=START
	func _get_name()->StringName:return &"HeadlessControllerTest"
	func _is_initialized()->bool:return true
	func _initialize()->bool:return true
	func _uninitialize()->void:pass
	func _get_capabilities()->int:return XRInterface.XR_STEREO
	func _get_render_target_size()->Vector2:return Vector2(32,32)
	func _get_view_count()->int:return 2
	func _get_camera_transform()->Transform3D:return head
	func _get_transform_for_view(_view:int,base:Transform3D)->Transform3D:return base*head
	func _get_projection_for_view(_view:int,_aspect:float,_near:float,_far:float)->PackedFloat64Array:
		return PackedFloat64Array([1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.])
	func get_session_state():return OpenXRInterface.SESSION_STATE_FOCUSED
	func get_display_refresh_rate():return 0.

var sim=LocalTracking.new()
var head=XRPositionalTracker.new()
var hands={"L":XRControllerTracker.new(),"R":XRControllerTracker.new()}
var game
var checks=0
var failed=[]
var evidence={"device":false,"openxr":false,"steps":[],"captures":[],"interlocks":[],"wheel":[],"models":[],"secondary":[],"sweep":[],"buttons":[],"simulation":"XRControllerTracker + XRCamera3D"}
var presses=0
var output=""
var frame_count=0
var flight_ms=-1
var essentials=false
var nonessential_input=false
var manual_view_change=false
var stations=[]
var tour_order=[]
var powder_order=[]
var stage_order=[]
var before_powder={}
const CUES=["intro","path_ready","incident","exit","triangles","join","bragg","space_ready","space","space_peak","space_back","space_hold","lambda_ready","lambda","lambda_hold","angle_ready","angle","angle_hold","return_lab","launch","ride","aligned","turn_ready","turn","turn_hold","look_ready","look","opposed","pairs_ready","pairs","collect","sum","restore","restored"]
const POWDER=["intro","load","scanning","unload","load","scanning","unload","load","scanning","unload","compare","answer","evidence","identified"]

func _init():call_deferred("run")
func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failed.append(what)
		printerr("FAIL ",what)

func frames(n:=2):
	for j in n:await process_frame

func tick():
	# 主程序将按墙钟计时。仅固定实验画面的采样时刻，让低速运行也能验证同一帧的跳过按钮。
	if not essentials and flight_ms>=0 and game.lab.stage=="flight":
		game.flight_start=Time.get_ticks_msec()-flight_ms
	game._process(1./60.)
	frame_count+=1
	var step=game.lab.guide.step
	if essentials:
		var h=game.controls.R.grip
		if h.get_is_active() and (h.get_float("grip")!=0. or h.is_button_pressed("secondary") or h.get_vector2("stick")!=Vector2.ZERO):nonessential_input=true
		if game.nav.targeting or game.nav.walking or game.panel.diagnostic or game.panel.menu not in ["","orientation"]:manual_view_change=true
		if game.lab.microscopic and (game.instrument.observation.factor!=1. or game.instrument.observation.holder):manual_view_change=true
		if not stations or stations.back()!=game.lab.point:stations.append(game.lab.point)
	var s=game.lab
	if s.stage=="micro" and s.tour.cue and (not tour_order or tour_order.back()!=s.tour.cue):
		tour_order.append(s.tour.cue)
		evidence.cues.append({"cue":s.tour.cue,"frame":frame_count,"theta":s.theta,"spacing":s.d,"wavelength":s.wavelength,"percent":s.signal_value})
	if s.stage=="powder" and (not powder_order or powder_order.back()!=s.powder.phase):
		powder_order.append(s.powder.phase)
		evidence.powder.append({"phase":s.powder.phase,"frame":frame_count,"arm":s.arm,"powered":s.safety.powered,"progress":s.powder.progress})
	if step not in ["front","safety","interlude","report","task","select"] and not s.study.unlocked():
		var stage=("II/" if s.stage=="powder" else "I/")+str(s.guide.current(s)[0]+1)
		if not stage_order or stage_order.back()!=stage:stage_order.append(stage)
	if not evidence.steps or step!=evidence.steps.back().step:
		evidence.steps.append({"frame":frame_count,"step":step,"chapter":s.guide.current(s)[0]+1,"theta":s.theta,"signal":s.signal_value,"powered":s.safety.powered,"location":s.safety.location,"door":s.safety.door,"report_unlocked":s.study.unlocked()})
		check(s.study.unlocked()==(step=="report" or evidence.has("report")),"报告仅在安全收尾后开放 "+step)

func move_head(value:Transform3D):
	sim.head=value
	head.set_pose("default",value,Vector3.ZERO,Vector3.ZERO,HIGH)
	await frames()
	tick()

func hand(id:String,where:Vector3,target:Vector3,trigger:=0.,squeeze:=0.):
	var h=hands[id]
	var inv=game.rig.global_transform.affine_inverse()
	var pose=Transform3D(Basis.IDENTITY,where)
	h.set_pose("grip",inv*pose,Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_pose("aim",inv*pose.looking_at(target,Vector3.UP),Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_input("trigger",float(trigger))
	if not essentials:h.set_input("grip",float(squeeze))
	await frames()
	tick()
	await frames(1)

func rest(id:String):
	var v=1. if id=="R" else -1.
	var o=game.camera.global_position+Vector3(v*.2,-.42,-.19)
	await hand(id,o,o+Vector3(v*1.8,.41,.53))

func step_is(expected:String)->bool:
	var actual=game.lab.guide.step
	check(actual==expected,"期望 "+expected+"，实际 "+actual)
	return actual==expected

func secondary(side:String,id:String,menu:String):
	var n=game.actions.size()
	hands[side].set_input("secondary",true)
	await frames()
	for i in 12:tick()
	hands[side].set_input("secondary",false)
	await frames()
	tick()
	var emitted=game.actions.slice(n)
	evidence.secondary.append({"side":side,"name":"Y" if side=="L" else "B","ticks_down":12,"emitted":emitted,"menu":game.panel.menu})
	check(emitted==[id] and game.panel.menu==menu,side+" 长按仅在按下时产生一次 "+id)
	presses+=1
	evidence.buttons.append(side+"/secondary")

func panel_target(id:String):
	for item in game.panel.actions:
		if item.id==id:
			var p=item.rect.get_center()
			return game.control_surface().to_global(Vector3((p.x/720.-.5)*game.PANEL_SIZE.x,(.5-p.y/1000.)*game.PANEL_SIZE.y,0.))
	check(false,"缺少按钮 "+id+" / "+game.lab.guide.step+" / "+game.panel.menu)
	return null

func click(id:String,side:="R")->bool:
	await frames()
	tick()
	var target=panel_target(id)
	if target==null:return false
	var eye=game.camera.global_position
	var o=eye+Vector3(0,-.32,0.)+(target-eye).normalized()*.19
	await hand(side,o,target)
	check(game.panel.hot==id,"按键命中 "+id+"，实际 "+game.panel.hot)
	if game.panel.hot!=id:return false
	await hand(side,o,target,1.)
	await rest(side)
	presses+=1
	evidence.buttons.append(side+"/"+id)
	return true

func body(side:String)->Vector3:
	return game.camera.global_position+Vector3(.135 if side=="R" else -.135,-.32,-.145)

func target_down(side:String,kind:String,point:Vector3):
	var o=body(side)
	await hand(side,o,point)
	var actual=game.latest_target[side]
	check(actual==kind,"射线悬停 "+kind+"，实际 "+actual)
	await hand(side,o,point,1.)
	evidence.captures.append({"side":side,"expected":kind,"hover":actual,"capture":game.router.captures.get(side,""),"distance_m":o.distance_to(point),"origin":str(o),"target":str(point),"step":game.lab.guide.step})
	presses+=1
	evidence.buttons.append(side+"/"+kind)

func safety_denial(kind:String):
	var s=game.lab
	var a=s.safety
	var before=[a.powered,a.door,a.location,s.guide.step]
	var bay=game.instrument.bay
	await target_down("R",kind,bay.power_on.global_position if kind=="power_on" else bay.handle.global_position)
	var message=a.message
	await rest("R")
	var after=[a.powered,a.door,a.location,s.guide.step]
	check(before==after and message!="" and not game.busy(),"联锁阻止 "+kind)
	evidence.interlocks.append({"action":kind,"message":message,"before":before,"after":after})

func slide(opening:bool):
	var bay=game.instrument.bay
	var a=game.lab.safety
	var start=bay.handle.global_position
	await target_down("R","handle",start)
	check(bay.door_owner=="R" and a.door_owner=="R" and not bay.door_direct and game.router.captures.get("R")=="door","右扳机远指拉门")
	var travel=bay.global_basis.x*bay.TRAVEL*(1. if opening else -1.)
	for i in range(1,7):await hand("R",body("R"),start+travel*float(i)/10.,1.)
	check(absf(a.door-(.6 if opening else .4))<.001,"防护门沿射线移动 60%")
	await rest("R")
	check(a.door_moving() and not game.busy(),"松开门把手后助滑")
	for i in 66:
		if not a.door_moving() and (not opening or a.location!="slot" or a.carrier_position==0.):break
		tick()
	check(a.opened() if opening else a.closed(),"门完全到位")
	if opening and a.location=="slot":check(a.carrier_position==0.,"取样前托架到位")

func transfer(load_sample:bool):
	var side="R" if essentials else "L"
	var bay=game.instrument.bay
	var a=game.lab.safety
	var start=bay.samples[a.sample_id].global_position+Vector3(0,-.031,.005)
	var goal=bay.slot.global_position if load_sample else bay.to_global(bay.rest(a.sample_id))
	var destination="slot" if load_sample else "rack"
	await target_down(side,"sample",start)
	check(bay.carrier==side and a.carrier==side and not bay.sample_direct and game.router.captures.get(side)=="sample",side+" 扳机远指抓样品 "+game.lab.sample)
	step_is("load" if load_sample else "return")
	for i in range(1,7):await hand(side,body(side),start.lerp(goal,i/6.),1.)
	check(bay.valid and bay.landing==destination,"样品对准 "+destination)
	await rest(side)
	check(a.location==destination and not game.busy(),"放下样品 "+destination)
	if load_sample:
		for i in 48:
			if a.seated:break
			tick()
		check(a.seated,"送样到测角中心")
	elif game.lab.guide.step=="pick":
		check(not a.powered and a.opened() and game.lab.guide.safety_log.back().returned and game.lab.guide.safety_log.back().carrier_home,"旧样已归还，托架在原位")
	else:check(a.returned and not a.powered,"关机后样品已归还")

func power(on:bool):
	var bay=game.instrument.bay
	await target_down("R","power_on" if on else "power_off",bay.power_on.global_position if on else bay.power_off.global_position)
	check(game.lab.safety.powered==on and game.lab.safety.message=="","机柜实体电源 "+str(on))
	await rest("R")

func calibrate():
	var prior=game.lab.reading()
	await move_head(Transform3D(Basis.IDENTITY,Vector3(0.,1.35,0.)))
	await secondary("L","tools","tools")
	if not await click("settings"):return
	if not await click("height","L"):return
	var eye=game.camera.global_position.y
	var right=eye-game.vr_screen.global_position.y
	var left=eye-game.board.global_position.y
	evidence["height"]={"tracking_m":game.camera.position.y,"adjust_m":game.nav.height_adjust,"eye_m":eye,"left_drop_m":left,"right_drop_m":right}
	check(absf(game.nav.height_adjust-.25)<.0001 and absf(eye-1.6)<.0001,"按 1.35 m 眼位校准")
	check(game.board.visible and absf(left-.12)<.001 and absf(right-.12)<.001,"两屏中心低于眼位 12 cm")
	await secondary("R","closeMenu","")
	check(prior==game.lab.reading(),"校准保留读数")

func occlusion():
	await frames()
	tick()
	var id="peak"
	var target=panel_target(id)
	if target==null:return
	var origin=target-game.vr_screen.global_basis.z*.24
	var before=game.lab.attempts.size()
	var ray=origin.direction_to(target)
	var raw=game.Router.hit(game.vr_screen,game.PANEL_SIZE,game.panel,origin,ray)
	check(raw.get("button")==id,"反向射线几何上确实穿过按钮")
	await hand("R",origin,target)
	var actual=game.latest_target.R
	await hand("R",origin,target,1.)
	presses+=1
	evidence.buttons.append("R/back-of-panel")
	await rest("R")
	check(actual!=id and game.lab.attempts.size()==before and game.lab.guide.step=="peak","屏幕后侧不可穿透标记亮峰")
	evidence["occlusion"]={"geometric_hit":raw.get("button",""),"routed_hit":actual,"mark_attempts_delta":game.lab.attempts.size()-before}

func rotate_wheel(kind:String,goal:float):
	var s=game.lab
	var axis=game.instrument.axis_for(kind)
	var radius=.145 if kind=="wheel" else .045
	var ratio=game.Config.COARSE_RATIO if kind=="wheel" else s.fine_ratio
	var angle=deg_to_rad((goal-s.theta)*ratio)
	var start=s.theta
	var steps=maxi(2,ceili(absf(rad_to_deg(angle))/9.))
	await target_down("R",kind,axis.to_global(Vector3.UP*radius))
	var remote=game.controls.R.drag.get("ray",false)
	check(remote and s.hold.get("hand")=="R" and s.hold.get("control")==kind and game.router.captures.get("R")==kind,"右扳机远指抓轮 "+kind)
	for i in range(1,steps+1):
		var t=angle*i/steps
		await hand("R",body("R"),axis.to_global(Vector3(radius*sin(t),radius*cos(t),0.)),1.)
		check(s.hold.get("hand")=="R","转轮时保持抓取 "+kind)
	if s.guide.step=="restore" and s.signal_value>=99.:
		check(s.restored.is_empty() and not s.hold.is_empty(),"复亮达到阈值但仍抓住时不能完成")
	await rest("R")
	tick() # 松开手轮后，下帧开始时由教学流程检查复亮。
	evidence.wheel.append({"control":kind,"ray":remote,"from_deg":start,"to_deg":s.theta,"goal_deg":goal,"ratio":ratio,"signal_percent":s.signal_value,"samples":steps})
	check(not game.busy() and absf(s.theta-goal)<.001,"射线转轮目标 %.3f°，实际 %.5f°"%[goal,s.theta])

func model_controls(site:int):
	var s=game.lab
	var obs=game.instrument.observation
	var model=obs.guided
	var pose=model.global_transform
	var saved=[s.reading(),s.events.size(),s.attempts.size(),s.guide.step,s.point]
	check(s.point==site and obs.mode==site and model.is_visible_in_tree() and not game.board.visible and not game.can_travel(),"主线微观模型可见、无重复看板，固定站位 "+str(site))
	await target_down("L","model",pose.origin)
	check(obs.holder=="L" and game.router.captures.get("L")=="model","左扳机抓取模型")
	for i in range(1,7):await hand("L",body("L"),pose*Vector3(.028*i,.01*i,0.),1.)
	await rest("L")
	var move_m=model.global_position.distance_to(pose.origin)
	check(not game.busy() and move_m>.15 and move_m<.20,"拖动模型并松开")
	await hand("R",body("R"),model.global_position)
	check(game.latest_target.R=="model","右手命中模型")
	hands.R.set_input("stick",Vector2(0.,1.))
	await frames()
	for i in 14:tick()
	var enlarged=obs.factor
	hands.R.set_input("stick",Vector2(0.,-1.))
	await frames()
	for i in 6:tick()
	hands.R.set_input("stick",Vector2.ZERO)
	await frames()
	tick()
	var reduced=obs.factor
	check(enlarged>1.2 and reduced<enlarged and reduced>1.05,"右摇杆双向缩放")
	await rest("R")
	await secondary("R","bestView","")
	check(obs.factor==1. and model.global_transform.is_equal_approx(pose),"B 还原观察模型")
	check(saved==[s.reading(),s.events.size(),s.attempts.size(),s.guide.step,s.point],"拖动、缩放和复位保留读数及进度")
	evidence.models.append({"site":site,"cue":s.tour.cue,"drag_m":move_m,"enlarged":enlarged,"reduced":reduced,"reset":obs.factor,"pose_reset":model.global_transform.is_equal_approx(pose)})

func hub_check():
	var s=game.lab
	var axis=game.instrument.axis_for("fine")
	var a=s.theta
	await target_down("R","fine",axis.to_global(Vector3.UP*.045))
	for y in [.019,.010,.0,-.009,-.015,-.045]:
		await hand("R",body("R"),axis.to_global(Vector3.UP*y),1.)
		check(s.hold.get("control")=="fine" and game.router.captures.get("R")=="fine","越过轮心保留抓取")
		check(absf(s.theta-a)<.0001,"越过轮心不跳角度")
	await rest("R")
	await secondary("L","tools","tools")
	if not await click("fineRatio"):return
	check(s.fine_ratio==1500. and not game.panel.menu,"切换精调至 1500:1")

# 秒数是单手审读留置时间。双手测试使用短帧以尽快定位边界错误。
const READING={
	"safety":[9,"acceptSafety",["实验安全须知","关紧柜门","先关机，再卸样","归还样品"]],
	"peak_reason":[5,"findDark",["实验原理","波峰几乎对齐","光强也最大"]],
	"pair":[7,"fly",["实验原理","光程差","几乎相互抵消"]],
	"intro":[2,"nextCue",["开始演示布拉格方程","继续"]],
	"path_ready":[2,"nextCue",["下层的光","金色光程","开始播放"]],
	"bragg":[4,"nextCue",["重新对齐","2d sin θ = λ","2d sin θ = nλ"]],
	"space_ready":[2,"nextCue",["拉开两层","保持波长和角度不变","开始播放"]],
	"space_hold":[2,"nextCue",["间距越大","22.64°","18.71°"]],
	"lambda_ready":[2,"nextCue",["拉长一个波长","保持晶面间距和角度不变","开始播放"]],
	"lambda_hold":[2,"nextCue",["波长越长","22.64°","24.83°"]],
	"angle_ready":[2,"nextCue",["光线与晶面","15°","27°","开始播放"]],
	"angle_hold":[2,"nextCue",["光线转动","又逐渐错开"]],
	"return_lab":[3,"screenSite",["回到刚才的实验","转动","进入完整晶体"]],
	"launch":[2,"nextCue",["跟随第二层的光波","右侧第 1 层","开始播放"]],
	"aligned":[3,"nextCue",["多走一个波长","菱形波峰","同相增强"]],
	"turn_ready":[2,"nextCue",["逐层错开","亮峰角度","光程差","反射波","开始播放"]],
	"turn_hold":[2,"nextCue",["一点点错位","多个晶面","第 2 层","第 10 层"]],
	"look_ready":[2,"nextCue",["第 10 层","八次累积","开始播放"]],
	"opposed":[3,"nextCue",["波峰对应一个波谷","大小几乎相等","振幅接近零"]],
	"pairs_ready":[2,"nextCue",["16 层波组成八对","开始播放"]],
	"sum":[4,"beginRestore",["光斑消失的原因","相隔八层","逐层累积"]],
	"restored":[4,"result",["实验原理","光程差","一个波长","同相增强"]],
	"interlude0":[3,"nextSummary",["为什么会出现亮峰","一个波长","继续"]],
	"interlude1":[3,"startPowder",["逐层累积","光斑再次变亮","开始实验二"]],
	"compare":[3,"powderContinue",["比较峰的位置","2θ","进行判断"]],
	"evidence":[3,"powderContinue",["石英和方解石","多个峰位"]],
	"identified":[3,"powderReport",["39.4°","11 个","查看实验报告"]]
}

func page_id()->String:
	var s=game.lab
	if s.guide.step in ["path","sweep","cancelled"]:return s.tour.cue
	if s.guide.step=="interlude":return "interlude"+str(s.guide.summary_page)
	if s.guide.step=="powder":return s.powder.phase
	return s.guide.step

func read_page():
	# 只验证右板实际显示的文字、停留和下一步许可，不据此推断学习效果。
	tick()
	await frames(3)
	var s=game.lab
	var page=page_id()
	if not READING.has(page):
		check(false,"意外的说明页 "+page)
		return
	var criteria=READING[page]
	var lines=game.panel.text_rects.map(func(row):return row.caption)
	var content="".join(lines)
	for word in criteria[2]:check(content.contains(word),page+" 说明包含 "+word+" / "+content)
	var start=Time.get_ticks_msec()
	var old=game.actions.size()
	var before=s.reading()
	var hold_ms=criteria[0]*1000 if essentials else 0
	for i in 4:tick()
	while Time.get_ticks_msec()-start<hold_ms and page_id()==page:
		await process_frame
		tick()
	var elapsed=Time.get_ticks_msec()-start
	check(elapsed>=hold_ms and page_id()==page and before==s.reading(),"等待阅读期间保留说明和读数 "+page)
	check(old==game.actions.size() and game.panel.actions.any(func(item):return item.id==criteria[1]),"无操作时不自动跳页 "+page)
	evidence.pages.append({"step":page,"elapsed_ms":elapsed,"text":lines,"next":criteria[1]})
	print("READ ",page," ms=",elapsed)

func natural_flight():
	var origin=game.flight_start
	var t=game.Config.TRANSITION_SECONDS*1000.
	var last=game.flight_u
	var samples=[]
	var seen=false
	var continuous=last<.1
	while game.lab.stage=="flight" and Time.get_ticks_msec()-origin<t+3000:
		await process_frame
		tick()
		continuous=continuous and game.flight_u>=last and game.flight_start==origin
		seen=seen or game.instrument.flight.visible
		if not samples or game.flight_u-samples.back().fraction>=.09 or game.flight_u==1.:
			samples.append({"ms":Time.get_ticks_msec()-origin,"fraction":game.flight_u,"eye":str(game.camera.global_position)})
		last=game.flight_u
	var elapsed=Time.get_ticks_msec()-origin
	check(continuous and seen and samples.size()>=9 and game.flight_u==1. and elapsed>=t,"穿梭进度递增，自然到达终点")
	check(flight_ms==-1 and not game.actions.has("skip") and game.flight_paused_ms==0,"穿梭不跳过、不暂停、不改时钟")
	evidence["flight"]={"ms":elapsed,"configured_ms":t,"samples":samples,"paused_ms":game.flight_paused_ms,"continuous":continuous}
	print("FLIGHT ms=",elapsed," end=",game.flight_u)

const ROUTE=["d","wavelength","n","darks","scan","count","unknown"]
func open_choices():
	var s=game.lab
	var book=s.study.primary.duplicate(true)
	if not await click("study") or not step_is("select"):return
	await frames(2)
	var ids=game.panel.actions.filter(func(item):return item.id.begins_with("task_")).map(func(item):return item.id)
	check(ids.size()==7 and ROUTE.all(func(code):return ids.has("task_"+code)),"选择页显示七项入口")
	# 编号样品进入后需完整装卸才能返回，因此最后核实该入口。
	for code in ROUTE:
		var id="task_"+code
		var step="open" if code=="unknown" else "task"
		if not await click(id) or not step_is(step):return
		await frames()
		var title=s.tasks.C.TITLES[code]
		var entered=s.tasks.code==code and s.tasks.visits.get(code,false)
		check(entered and s.study.primary==book,title+" 打开且不覆盖主实验报告")
		evidence.choices.append({"id":id,"title":title,"opened":entered,"step":s.guide.step,"stage":s.stage})
		if code=="unknown":
			check(s.safety.unknown and not s.safety.powered and s.safety.closed() and s.safety.location=="rack","编号样品从关机待开门开始")
		elif not await click("study") or not step_is("select"):return

func until_cue(id:String,limit:int)->bool:
	var s=game.lab
	for i in limit:
		if s.tour.cue==id and game.restore_fade<0.:break
		tick()
		if i%15==0:await frames(1)
	check(s.tour.cue==id and game.restore_fade<0.,"期望阶段 "+id+"，实际 "+s.tour.cue)
	if s.tour.cue!=id:return false
	await read_page()
	return true

func tour():
	var s=game.lab
	var marked=[s.peak.duplicate(),s.dark.duplicate(),s.attempts.size(),s.events.size()]
	check(s.point==1 and s.tour.cue=="intro" and not game.board.visible and not game.can_travel(),"进入斜视双层模型")
	await read_page()
	if not await click("nextCue") or not await until_cue("path_ready",2):return
	if not await click("nextCue") or s.tour.cue!="incident":return
	if not essentials:
		if not await click("pausePair"):return
		var still=s.tour.clock
		await model_controls(1)
		check(s.frozen and s.tour.clock==still,"暂停时辅助操作保留光程演示进度")
		if not await click("pausePair"):return
	if not await until_cue("bragg",492):return
	check(absf(s.theta-s.peak.theta)<.0001,"光程拼接时已回到个人亮峰")
	for stage in ["space_ready","space_hold","lambda_ready","lambda_hold","angle_ready","angle_hold","return_lab"]:
		if not await click("nextCue") or not await until_cue(stage,700):return
		match stage:
			"space_hold":check(s.d==.200 and s.wavelength==.154 and s.theta==s.peak.theta,"恢复间距时保持角度")
			"lambda_hold":check(s.d==.200 and s.wavelength==.168 and s.theta==s.peak.theta,"增大波长时保持角度")
			"return_lab":
				check(s.theta==s.dark.theta and s.signal_value<=.1 and not s.tour.timed(),"回到实验时等待读板")
	if not await click("screenSite") or not step_is("sweep"):return
	check(s.k==16 and s.n==16 and s.lesson=="chain" and s.tour.cue=="launch" and s.point==2,"实测亮峰预读")
	await read_page()
	check(s.signal_value>=99. and s.theta==s.peak.theta and not game.board.visible and not game.can_travel(),"飞行从个人亮峰出发")
	if not await click("nextCue") or s.tour.cue!="ride":return
	if not essentials:
		for i in 45:tick()
		if not await click("pauseSweep"):return
		var held=s.tour.u
		for i in 14:tick()
		check(s.frozen and s.tour.u==held and held>0. and held<1.,"随波飞行中途暂停")
		if not await click("skipRide"):return
		check(s.tour.cue=="aligned" and not s.frozen,"跳过飞行停在原理页")
		if not await click("replaySweep"):return
		check(s.tour.cue=="ride" and s.tour.u<.1,"从飞行起点重播")
	var moving=s.tour.elapsed
	var flight_frames=0
	var stable_view=game.camera.global_transform
	for i in 672:
		if s.tour.cue!="ride":break
		if i%15==0:await frames(1)
		tick()
		check(s.theta==s.peak.theta and s.signal_value>=99. and s.k==16,"飞行时所有晶面按实测亮峰计算")
		flight_frames+=1
	check(s.tour.cue=="aligned" and absf(11.-moving-flight_frames/60.)<.018,"完整入射及出射 11 秒自然结束")
	evidence["ride"]={"frames":flight_frames,"remaining_seconds":11.-moving,"replayed":not essentials,"skipped_once":not essentials}
	if not await until_cue("aligned",2):return
	if not await click("nextCue") or not await until_cue("turn_ready",36):return
	var guided=game.instrument.observation.guided
	var top=guided.overhead
	check(top.is_visible_in_tree() and not game.instrument.detector_surface.is_visible_in_tree() and not guided.crest.is_visible_in_tree(),"预读直接显示俯视光路")
	if not essentials:await model_controls(2)
	if not await click("nextCue") or s.tour.cue!="turn":return
	var previous=s.theta
	var hold_frames=0
	for i in 670:
		if s.tour.cue!="turn":break
		if i%15==0:await frames(1)
		tick()
		check(s.theta>=previous-1.e-9 and s.theta<=s.dark.theta+.00001 and s.k==16,"16 层转角连续且在实测范围内")
		check(stable_view.is_equal_approx(game.camera.global_transform),"角度重放相机固定")
		check(top.is_visible_in_tree() and top.peaks.size()==16 and absf((top.peaks[1].y-top.peaks[9].y)/top.period-8.*(.4*sin(deg_to_rad(s.theta))/.154-1.))<1.e-5,"第二层与第十层按个人角度逐帧错开")
		previous=s.theta
		if s.tour.elapsed>=4.5 and s.tour.elapsed<=6.5:
			hold_frames+=1
			check(absf(s.theta-(s.dark.theta+s.peak.theta)*.5)<.00001,"中点转角停留")
			check(s.signal_value>39. and s.signal_value<43.,"实测中点光强约 41%")
		if i%60==0 or s.tour.cue!="turn":
			evidence.sweep.append({"seconds":s.sweep_seconds,"theta":s.theta,"signal":s.signal_value,"layers":s.k})
	check(s.tour.cue=="turn_hold" and absi(hold_frames-120)<=1,"中点停留两秒后到达暗点并定格")
	check(s.sweep_fraction==1. and not s.observed_dark and s.theta==s.dark.theta and s.signal_value<=.1,"到暗点仍须听完相消原理")
	await read_page()
	if not await click("nextCue") or not await until_cue("look_ready",36):return
	check(not top.is_visible_in_tree() and guided.crest.is_visible_in_tree() and s.theta==s.dark.theta,"返回暗点第一人称")
	if not await click("nextCue") or s.tour.cue!="look":return
	if not essentials:
		if not await click("pauseSweep"):return
		var paused=s.tour.clock
		await model_controls(2)
		check(s.frozen and s.tour.clock==paused,"暂停后拖动对比模型不改变合波")
		if not await click("pauseSweep"):return
	if not await until_cue("opposed",508):return
	if not await click("nextCue") or not await until_cue("pairs_ready",2):return
	if not await click("nextCue") or not await until_cue("sum",644):return
	if not step_is("cancelled"):return
	check(s.sweep_fraction==1. and s.observed_dark and s.theta==s.dark.theta and s.signal_value<=.1,"八对合波结束后保留实测暗点")
	check(marked==[s.peak,s.dark,s.attempts.size(),s.events.size()],"全程演示不写入个人测量")

func powder_experiment():
	var s=game.lab
	var a=s.safety
	var p=s.powder
	await read_page()
	if not await click("nextSummary"):return
	await read_page()
	if not await click("startPowder") or not step_is("powder"):return
	check(p.phase=="intro" and s.sample=="石英" and not s.study.unlocked() and s.first_run==before_powder,"进入实验二先测石英")
	var bay=game.instrument.bay
	check(bay.tabs.map(func(tab):return tab.text)==["X","石英","方解石"] and bay.white_powders.all(func(item):return item.is_visible_in_tree()),"出现三份已封装白色粉末")
	if not await click("powderStart") or not step_is("open"):return
	for j in 3:
		check(p.round_index==j and a.sample_id==[1,2,0][j] and p.progress==0. and not p.peaks,"三轮均从指定样品和空白图谱开始")
		if not essentials:await safety_denial("power_on")
		if j==0:await slide(true)
		else:check(a.opened() and not a.powered,"下一个样品沿用打开的柜门")
		if not step_is("pick"):return
		await transfer(true)
		if not step_is("close"):return
		await slide(false)
		if not step_is("power"):return
		await power(true)
		if not step_is("powder"):return
		check(a.powered and p.powered and p.phase=="scanning" and p.arm>=18. and s.wavelength==.15406,"装好样品后开机即扫")
		if not essentials:await safety_denial("handle")
		var last=p.arm
		var brightest=0.
		for i in 920:
			if p.phase!="scanning":break
			if i%15==0:await frames(1)
			tick()
			check(p.arm>last and absf(s.theta*2.-p.arm)<.00001 and p.arm<=52. and s.arm==p.arm,"探测臂持续转动")
			check(a.powered and a.closed() and s.signal_value==p.intensity(s.arm) and game.board.visible and not s.can_turn,"扫描光强、图谱与联锁同步")
			if i%60==0 or p.phase=="unload":evidence.scan.append({"sample":s.sample,"arm":s.arm,"fraction":p.progress,"signal":s.signal_value})
			last=p.arm
			brightest=maxf(brightest,p.signal_value)
		check(p.phase=="unload" and p.progress==1. and p.arm==52. and brightest>80. and p.peaks.size()==[5,7,11][j],"扫描结束，完整标峰")
		if not step_is("power_off"):return
		await power(false)
		if not step_is("unlock"):return
		await slide(true)
		if not step_is("remove"):return
		await transfer(false)
		if j==2:
			if not step_is("empty"):return
			await slide(false)
			if not step_is("powder"):return
		else:
			if not step_is("pick"):return
			check(a.opened() and not s.guide.safety_log.back().shut,"直接换样")
		check(p.scans.size()==j+1 and s.guide.safety_log.size()==j+2 and not s.study.unlocked(),"安全归还后保存独立记录")
	check(s.guide.stowed(s) and p.phase=="compare" and game.board.visible and not p.found,"三谱同轴对照，提交前不显示归属")
	await read_page()
	if not await click("powderContinue") or not await click("powderQuartz"):return
	if not essentials:
		if not await click("powderSubmit"):return
		check(p.phase=="answer" and not p.submissions.back().ok and not p.found and not p.note.is_empty(),"单选后保留判断，不提前显示匹配")
	if not await click("powderCalcite") or not await click("powderSubmit"):return
	check(p.phase=="evidence" and not s.study.unlocked() and s.first_run==before_powder,"鉴别完成，未提前打开报告，实验一读数保持不变")
	await read_page()
	if not await click("powderContinue"):return
	for i in 65:tick()
	await read_page()
	if not await click("powderReport") or not step_is("report"):return
	check(s.study.unlocked() and s.study.primary==before_powder and p.record().points==6801,"统一解锁两次实验数据")
	check(p.record().identified==["石英","方解石"] and p.record().found==p.C_PEAKS and p.record().quartz==p.Q_PEAKS,"报告保留四处特征峰和鉴别结果")
	evidence["powder_result"]=p.record()

func wait_scan()->bool:
	var q=game.lab.tasks
	for i in 370:
		if not q.comparison.busy():break
		tick()
		if i%30==0:await frames(1)
	var current=q.comparison.current()
	var done=current.get("state")=="done" and current.points.size()==1201
	check(done,"完整采集 1201 个点 "+q.code)
	return done

func explore_models():
	var s=game.lab
	var q=s.tasks
	var book=s.study.primary.duplicate(true)
	var powder=s.powder.record().duplicate(true)
	if not await click("study") or not step_is("select"):return
	for key in ["d","wavelength"]:
		if not await click("task_"+key) or not step_is("task"):return
		if not await wait_scan():return
		var baseline=q.comparison.current()
		var saved=baseline.duplicate(true)
		if not await click("do_model"):return
		if not q.model_active(s):
			check(false,"缺失三维交互 "+key)
			return
		await model_controls(1)
		var model=game.instrument.observation.guided.bragg
		var tr=model.TRACKS[key]
		var a=model.to_global(model.grip_center)
		var b=model.to_global(tr[1])
		var value=s.get(key)
		var other=s.wavelength if key=="d" else s.d
		var theta=s.theta
		var origin=body("R")
		# 到达下一档附近时丢失手柄，不能把未松手的预览条件写入实验。
		await target_down("R","variable",a)
		check(game.router.captures.get("R")=="variable" and game.knob_owner=="R","绿色控制点命中 "+key)
		await hand("R",origin,a.lerp(b,.82),1.)
		check(q.model_dragging and absf(s.get(key)-lerpf(value,tr[3],.82))<1.e-6,"连续预览 "+key)
		hands.R.invalidate_pose("aim")
		await frames(2)
		tick()
		check(not q.model_dragging and not game.busy() and s.get(key)==value,"丢失射线撤销预览 "+key)
		await hand("R",origin,a,1.)
		check(not game.busy() and not q.model_dragging,"恢复追踪时不自动重新抓取 "+key)
		await rest("R")
		await frames(2)
		tick()
		await target_down("R","variable",a)
		for i in range(1,11):
			var u=.088*i
			await hand("R",origin,a.lerp(b,u),1.)
			check(q.model_dragging and absf(s.get(key)-lerpf(value,tr[3],u))<1.e-6,"沿绿色刻度拖动 "+key)
			check(s.theta==theta and other==(s.wavelength if key=="d" else s.d),"只改变所选条件 "+key)
		await hand("R",origin,a.lerp(b,.88),0.)
		await rest("R")
		check(q.model_preset==tr[3] and s.get(key)==tr[3] and q.selected==value and not game.busy(),"松手吸附最近档位，独立于基准扫描 "+key)
		if not await click("do_model_align"):return
		for i in 26:tick()
		await secondary("L","tools","tools")
		var paused=s.theta
		for i in 60:tick()
		check(q.model_aligning and s.theta==paused and paused!=theta,"Y 菜单暂时停止对齐 "+key)
		await secondary("R","closeMenu","")
		for i in 155:
			if not q.model_aligning:break
			tick()
		var predicted=rad_to_deg(asin(s.wavelength/(2.*s.d)))
		check(not q.model_aligning and absf(s.theta-predicted)<1.e-8 and absf(s.signal_value-100.)<1.e-7,"角度重现一级亮峰 "+key)
		if not await click("do_model_scan") or not await wait_scan():return
		var scan=q.comparison.current()
		check(scan.preset==tr[3] and absf(scan.best.theta-predicted)<=.00501 and saved==baseline,"另存新扫描，保留基准，峰位吻合 "+key)
		if not await click("do_conclude"):return
		if not await click("do_model") or not await click("do_bench"):return
		check(q.completed.get(key,false) and q.concluded and s.stage=="task","返回实验台保留探索记录 "+key)
		if not await click("study") or not step_is("select"):return
		check(s.study.primary==book and s.powder.record()==powder,"双实验报告数据完好 "+key)
		evidence.tasks.append({"family":key,"baseline":value,"preset":scan.preset,"predicted":predicted,"measured":scan.best.theta,"points":scan.points.size()})
	if not await click("mainReport") or not step_is("report"):return
	check(s.study.primary==book and s.powder.record()==powder and game.board.visible,"重开原报告未重复实验")

const SEQUENCE=["front","safety","open","pick","load","close","power","peak","peak_reason","dark","pair","flight","path","sweep","cancelled","restore","restored","power_off","unlock","remove","return","empty","interlude","powder","open","pick","load","close","power","powder","power_off","unlock","remove","return","pick","load","close","power","powder","power_off","unlock","remove","return","pick","load","close","power","powder","power_off","unlock","remove","return","empty","powder","report"]

func experiment():
	var s=game.lab
	var a=s.safety
	check(not s.preview_mode and s.theta==18. and not a.powered and a.location=="rack","空柜开始，无预览数据")
	if not step_is("front") or not await click("confirmFront"):return
	if not step_is("safety"):return
	check(game.anchor.generation==1 and game.control_surface()==game.safety_card,"开场定位后显示安全须知")
	await read_page()
	if not await click("acceptSafety","R" if essentials else "L") or not step_is("open"):return
	if not essentials:await safety_denial("power_on")
	await slide(true)
	if not step_is("pick"):return
	await transfer(true)
	if not step_is("close"):return
	await slide(false)
	if not step_is("power"):return
	await power(true)
	if not step_is("peak"):return
	if not essentials:
		await safety_denial("handle")
		await calibrate()
	await rotate_wheel("wheel",22.62)
	if not essentials:await hub_check()
	await rotate_wheel("fine",22.642)
	check(s.signal_value>=99.,"亮峰达到 99%")
	if not essentials:await occlusion()
	if not await click("peak") or not step_is("peak_reason"):return
	await read_page()
	if not await click("findDark") or not step_is("dark"):return
	await rotate_wheel("wheel",24.12)
	await rotate_wheel("fine",24.132)
	check(s.signal_value<=.1 and absf(s.theta-s.DARK)<.04,"落在第一暗点")
	if not await click("dark") or not step_is("pair"):return
	await read_page()
	if not await click("fly") or not step_is("flight"):return
	if essentials:await natural_flight()
	else:
		flight_ms=1700
		evidence["flight_skip_sample_ms"]=flight_ms
		tick()
		check(game.instrument.flight.visible and s.stage=="flight","进入光束后可跳过")
		if not await click("skip","L"):return
		flight_ms=-1
	if not step_is("path"):return
	await tour()
	if not step_is("cancelled"):return
	if not await click("beginRestore"):return
	for frame in 32:tick()
	if not step_is("restore"):return
	await rotate_wheel("wheel",22.78)
	if not step_is("restore"):return
	await rotate_wheel("fine",22.64)
	if not step_is("restored"):return
	check(s.signal_value>=99. and s.restored and s.return_started,"反向手动调节至 99% 以上")
	await read_page()
	if not await click("result") or not step_is("power_off"):return
	check(a.powered and not s.study.unlocked(),"关机前报告上锁")
	await power(false)
	if not step_is("unlock"):return
	await slide(true)
	if not step_is("remove"):return
	await transfer(false)
	if not step_is("empty"):return
	await slide(false)
	if not step_is("interlude"):return
	check(s.guide.stowed(s) and s.guide.safety_log.size()==1 and not s.study.unlocked() and not s.first_run.is_empty(),"样品 A 已归还，暂存三次读数，最终报告仍锁定")
	before_powder=s.first_run.duplicate(true)
	await powder_experiment()
	if not step_is("report"):return
	check(a.on_count==1 and a.off_count==1 and not a.powered and a.closed() and a.location=="rack" and a.returned,"仅有效开关机一次，柜门和样品均已复位")
	check(s.guide.finished and s.study.unlocked() and s.guide.safety_log.size()==4 and s.guide.safety_log.all(func(item):return item.on==1 and item.off==1 and item.returned and item.carrier_home) and s.guide.safety_log.map(func(item):return item.shut)==[true,false,false,true],"安全收尾后解锁个人报告")
	check(game.board.visible and game.board.key=="result" and game.board.canvas.s==s,"左屏绑定本次个人报告")
	if s.study.unlocked():
		var book=s.study.primary
		check(book.peak==s.peak and book.dark==s.dark and book.restored==s.restored and book.attempts.size()==2,"报告保存本次手动测得的三组读数")
		evidence["report"]={"peak":book.peak,"dark":book.dark,"restored":book.restored,"safety":s.guide.safety_log,"attempts":book.attempts.size(),"wheel_events":book.events.size()}
		if essentials:await open_choices()
		else:await explore_models()


func run():
	var args=OS.get_cmdline_user_args()
	var runtime=XRServer.find_interface("OpenXR")
	if args.is_empty() or not args.has("--simulate") or DisplayServer.get_name()!="headless" or XRServer.primary_interface or (runtime and runtime.is_initialized()):
		printerr("请使用 --headless --xr-mode off --script <脚本> -- <输出目录> --simulate")
		quit(2)
		return
	output=args[0]
	essentials=args.has("--essentials")
	if essentials:hands.erase("L")
	evidence.merge({"mode":"right-trigger-only" if essentials else "both-hands","choices":[],"pages":[],"cues":[],"powder":[],"scan":[],"tasks":[]})
	DirAccess.make_dir_recursive_absolute(output)
	XRServer.add_interface(sim)
	XRServer.primary_interface=sim
	head.name="head"
	head.type=XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	for side in hands:
		var h=hands[side]
		h.name="left_hand" if side=="L" else "right_hand"
		h.hand=XRPositionalTracker.TRACKER_HAND_LEFT if side=="L" else XRPositionalTracker.TRACKER_HAND_RIGHT
		h.profile="/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(h)
	head.set_pose("default",START,Vector3.ZERO,Vector3.ZERO,HIGH)
	await frames(3)
	game=SimulatedGame.new()
	root.add_child(game)
	game.set_process(false)
	game.audit_mode=true
	game.panel.capture_layout=true
	game.set_process_input(false)
	sim.session_begun.emit()
	sim.session_focussed.emit()
	await frames(3)
	tick()
	check(game.in_vr and game.head_tracking and not game.calibration.persist,"模拟头显、追踪与独立校准")
	if not essentials:await rest("L")
	await rest("R")
	await experiment()
	var reached=evidence.steps.map(func(row):return row.step)
	var expected=SEQUENCE.duplicate()
	if essentials:
		expected.append("select")
		for i in 6:expected.append_array(["task","select"])
		expected.append("open")
		var actions=["acceptSafety","peak","findDark","dark","fly","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","screenSite","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","nextCue","beginRestore","result","nextSummary","startPowder","powderStart","powderContinue","powderQuartz","powderCalcite","powderSubmit","powderContinue","powderReport","study"]
		for code in ROUTE:
			actions.append("task_"+code)
			if code!="unknown":actions.append("study")
		check(game.actions==actions,"全程仅有主线和七项入口操作 "+str(game.actions))
		check(not nonessential_input and hands.keys()==["R"] and not game.controls.L.grip_ok and game.triggers.size()==presses and game.triggers.all(func(id):return id.begins_with("R/")),"仅右手追踪器和扳机")
		check(not manual_view_change and stations==[0,1,2,0] and game.anchor.generation==1 and sim.head==START,"全程不使用辅助，不切换观察位")
		check(evidence.pages.size()==READING.size() and evidence.choices.size()==7,"阅读说明后进入全部任务入口")
		evidence.merge({"stations":stations,"trigger_events":game.triggers,"other_input":nonessential_input,"manual_view_change":manual_view_change,"controllers":hands.keys()})
	else:
		expected.append_array(["select","task","select","task","select","report"])
		check(evidence.tasks.size()==2,"双手探索 d 和 λ")
	var cue_path=CUES.duplicate()
	if not essentials:cue_path=cue_path.slice(0,CUES.find("turn_ready"))+["ride","aligned"]+cue_path.slice(CUES.find("turn_ready"))
	check(tour_order==cue_path,"完整光学段落 "+str(tour_order))
	check(powder_order==POWDER,"完整粉末流程 "+str(powder_order))
	check(stage_order==["I/1","I/2","I/3","I/4","I/5","I/6","II/1","II/2","II/3","II/4","II/5"],"两次实验分步进度 "+str(stage_order))
	evidence["chapters"]=stage_order
	check(reached==expected,"完整顺序，实际 "+str(reached))
	evidence["completed"]=reached==expected
	evidence["input_actions"]=game.actions
	evidence["result"]="pass" if failed.is_empty() else "fail"
	root.use_xr=false
	game.queue_free()
	await frames(3)
	for tracker in [head]+hands.values():XRServer.remove_tracker(tracker)
	XRServer.primary_interface=null
	XRServer.remove_interface(sim)
	evidence.merge({"checks":checks,"failed":failed,"engine":Engine.get_version_info().string,"frames":frame_count,"presses":presses})
	var file=FileAccess.open(output.path_join("仅右手主线.json" if essentials else "手柄主线.json"),FileAccess.WRITE)
	if file==null:
		printerr("输出文件不可写")
		quit(2)
		return
	file.store_string(JSON.stringify(evidence,"  ",true,true))
	file.close()
	print("CONTROLLER_MAIN checks=",checks," failures=",failed.size()," steps=",evidence.steps.size()," presses=",presses)
	quit(0 if failed.is_empty() else 1)
