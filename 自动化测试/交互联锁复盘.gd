extends SceneTree
## 仅用临时 XR 追踪器驱动应用的握姿、瞄准、扳机和窗口事件。
## 预览会话只负责准备每条路径的起点。定位、装卸、探测、读谱、反算和恢复走正式输入。
## --headless --xr-mode off --fixed-fps 90 --path 工程 --script <本文件> -- <输出目录> --simulate
## 本项没有头显，也不提交渲染帧。
const Preview=preload("res://experiment/Preview.gd")

class LabScene extends "res://main.gd":
	func experiment_interface()->XRInterface:
		return XRServer.primary_interface

class InputSession extends XRInterfaceExtension:
	signal session_focussed
	signal session_visible
	signal session_begun
	var focused=true
	var head=Transform3D.IDENTITY
	var rendered=0
	func _get_name()->StringName:return &"InterlockInputTest"
	func _get_capabilities()->int:return XRInterface.XR_STEREO
	func _is_initialized()->bool:return true
	func _initialize()->bool:return true
	func _uninitialize()->void:pass
	func _get_render_target_size()->Vector2:return Vector2(16,16)
	func _get_view_count()->int:return 2
	func _get_camera_transform()->Transform3D:return head
	func _get_transform_for_view(_view:int,base:Transform3D)->Transform3D:return base*head
	func _pre_draw_viewport(_target:RID)->bool:return false
	func _post_draw_viewport(_target:RID,_rect:Rect2)->void:rendered+=1
	func get_session_state():
		return OpenXRInterface.SESSION_STATE_FOCUSED if focused else OpenXRInterface.SESSION_STATE_VISIBLE
	func get_display_refresh_rate():return 0.

var sim=InputSession.new()
var game
var head=XRPositionalTracker.new()
var checks=0
var errors=[]
var output=""
var origin=Transform3D.IDENTITY
var confidence=XRPose.XR_TRACKING_CONFIDENCE_HIGH

func _init():call_deferred("run")

func frames(n=3):
	for i in n:await process_frame
func pose(t,level=XRPose.XR_TRACKING_CONFIDENCE_HIGH):
	sim.head=t
	head.set_pose("default",t,Vector3.ZERO,Vector3.ZERO,level)
var hands={}
var state
var bay
var safety
var guide
var task
var cases=[]
var fail_cap=20
var case_name=""


func ensure(value,tag):
	checks+=1
	if value:return
	var data={"id":case_name,"test":tag,"step":guide.step,"door":safety.door,"location":safety.location,"sample":safety.sample_id,"power":safety.powered,"message":safety.message,"carrier":safety.carrier,"handle":safety.door_owner,"capture":game.router.captures.duplicate(),"button":game.latest_target.duplicate(),"hold":state.hold.duplicate(),"menu":game.panel.menu}
	errors.append(data)
	if errors.size()<=fail_cap:printerr("FAIL ",JSON.stringify(data))

func send_input(id,physical,point,trigger=0.,grip=0.):
	var h=hands[id]
	var inverse=game.rig.global_transform.affine_inverse()
	var held=inverse*Transform3D(Basis.IDENTITY,physical)
	var ray=inverse*Transform3D(Basis.IDENTITY,physical).looking_at(point,Vector3.UP)
	h.set_pose("grip",held,Vector3.ZERO,Vector3.ZERO,confidence)
	h.set_pose("aim",ray,Vector3.ZERO,Vector3.ZERO,confidence)
	h.set_input("trigger",float(trigger))
	h.set_input("grip",float(grip))

func touch(id,point,trigger=0.):
	send_input(id,point,point+Vector3(.025,-.04,-.75),trigger)
	await frames(3)

func clear_hand(id):
	var point=Vector3(-.2 if id=="L" else .2,1.26,.4)
	send_input(id,point,point+Vector3(-3 if id=="L" else 3,2,0.))

func rest():
	for id in hands:clear_hand(id)
	await frames(4)

func setup(key):
	case_name=key
	await rest()
	Preview.reset_data(game)
	# 先恢复初始仪器位。读谱和报告会在显示前用当前看板位置检查脚下净空。
	game.sync()
	state=game.lab
	safety=state.safety
	guide=state.guide
	task=state.tasks
	bay=game.instrument.bay
	ensure(Preview.prepare(state,key),"预览前置 "+key)
	game.sync()
	game.refresh()
	await rest()
	ensure(game.in_vr and game.focused and game.allow_xr_input and game.head_tracking,"追踪有效")
	ensure(not game.controls.L.blocked and not game.controls.R.blocked,"两手已经松开")

func click_button(tag,id="R"):
	var btn={}
	for b in game.panel.actions:
		if b.id==tag:btn=b
	ensure(not btn.is_empty(),"可见按键 "+tag)
	if not btn:return
	var c=btn.rect.get_center()
	var dest=game.control_surface().to_global(Vector3((c.x/720.-.5)*game.PANEL_SIZE.x,(.5-c.y/1000.)*game.PANEL_SIZE.y,0.))
	var origin_p=game.camera.global_position+Vector3(.23 if id=="R" else -.23,-.29,-.16)
	send_input(id,origin_p,dest)
	await frames(3)
	ensure(game.panel.hot==tag,"落点 "+tag)
	send_input(id,origin_p,dest,1.)
	await frames(3)
	send_input(id,origin_p,dest)
	await frames(3)
	await rest()

func grab_sample(id,index):
	var start=bay.samples[index].global_position
	await touch(id,start)
	await touch(id,start,1.)
	ensure(safety.carrier==id and bay.carrier==id and safety.sample_id==index and game.router.captures.get(id)=="sample","握取样品 "+id)

func place_sample(id,dest,where):
	await touch(id,dest,1.)
	ensure(bay.valid and bay.landing==where,"落位 "+where)
	await touch(id,dest,0.)
	ensure(not safety.carrier and not bay.carrier and not game.router.captures.has(id) and safety.location==where,"放样 "+where)
	clear_hand(id)
	await frames(3)

func pull(id,fraction,complete=true):
	var start=bay.handle.global_position
	await touch(id,start)
	await touch(id,start,1.)
	ensure(safety.door_owner==id and bay.door_owner==id and game.router.captures.get(id)=="door","拉门 "+id)
	var end=start+Vector3.RIGHT*bay.TRAVEL*(fraction-safety.door)
	await touch(id,end,1.)
	var expected=1. if fraction>.90 else 0. if fraction<.1 else fraction
	ensure(absf(safety.door-expected)<.001,"门位 "+str(fraction))
	if complete:
		await touch(id,end,0.)
		clear_hand(id)
		await frames(2)
		ensure(not safety.door_owner and not bay.door_owner and not game.router.captures.has(id),"松开把手")

func press_power(id,on,expected):
	var point=(bay.power_on if on else bay.power_off).global_position
	await touch(id,point)
	await touch(id,point,1.)
	ensure(safety.powered==expected and bay.beacon.visible==expected and game.instrument.beam.visible==expected,"电源/警灯/光束 "+str([on,expected]))
	await touch(id,point)
	clear_hand(id)
	await frames(3)

func begin():
	var args=OS.get_cmdline_user_args()
	if args.size()!=2 or not args.has("--simulate"):
		printerr("请指定输出目录与 --simulate。")
		return false
	output=args[0]
	var runtime=XRServer.find_interface("OpenXR")
	if DisplayServer.get_name()!="headless" or XRServer.primary_interface or (runtime and runtime.is_initialized()):
		printerr("headless, XR disabled only")
		return false
	XRServer.add_interface(sim)
	XRServer.primary_interface=sim
	head.name="head"
	head.type=XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	hands={"L":XRControllerTracker.new(),"R":XRControllerTracker.new()}
	for id in hands:
		var item=hands[id]
		item.name="left_hand" if id=="L" else "right_hand"
		item.hand=XRPositionalTracker.TRACKER_HAND_LEFT if id=="L" else XRPositionalTracker.TRACKER_HAND_RIGHT
		item.profile="/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(item)
	origin=Transform3D(Basis.IDENTITY,Vector3(0.,1.62,0.))
	pose(origin)
	await frames(3)
	game=LabScene.new()
	root.add_child(game)
	root.use_xr=false
	sim.session_begun.emit()
	sim.session_focussed.emit()
	await rest()
	await frames(8)
	print("driver ",DisplayServer.get_name()," fake interface ",game.xr.get_name()," native XR ",runtime!=null and runtime.is_initialized()," rig ",game.rig.global_transform," head ",game.camera.global_position)
	state=game.lab
	safety=state.safety
	guide=state.guide
	await click_button("confirmFront")
	await rest()
	print("panel ",game.panel.actions.size()," steps ",game.lab.guide.step,"VR ",game.in_vr," headset ",game.head_tracking," controllers ",game.controls.L.grip_ok,"/",game.controls.R.aim_ok)

	return true

func finish():
	var result={"checks":checks,"failed":errors,"cases":cases,"gpuFrames":sim.rendered,"type":"headless XR trackers only, no stereo rendering, no headset"}
	var f=FileAccess.open(output.path_join("交互联锁复盘.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(result,"  ",true,true))
	f.close()
	print("interlock ",checks," failed ",errors.size()," cases ",cases.size()," rendered ",sim.rendered)
	root.use_xr=false
	game.queue_free()
	await frames(4)
	for t in [head,hands.L,hands.R]:XRServer.remove_tracker(t)
	XRServer.primary_interface=null
	XRServer.remove_interface(sim)
	quit(int(not errors.is_empty()))

func loss(who,kind):
	if kind=="head":head.invalidate_pose("default")
	elif kind=="window":game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	elif kind=="session":
		sim.focused=false
		sim.session_visible.emit()
	else:hands[who].invalidate_pose(kind)
	await frames(3)

func unloss(kind):
	if kind=="head":pose(origin)
	if kind=="window":game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	if kind=="session":
		sim.focused=true
		sim.session_focussed.emit()
	await frames(3)

# 持门时另一手取样应被拒绝。恢复后先半按再按到底，只有先松开才应重新捕获。
func dual_case(side,angle,kind):
	await setup("load")
	case_name="双手/"+side+"/"+str(angle)+"/"+kind
	var other="L" if side=="R" else "R"
	await pull(other,angle,false)
	var sample=bay.samples[0].global_position
	await touch(side,sample)
	await touch(side,sample,1.)
	ensure(not safety.carrier and safety.location=="rack" and safety.door_owner==other and guide.step=="open","持门期间另一手不能取样")
	var was=safety.door
	var whole=kind in ["head","window","session"]
	var lost=side if kind in ["grip","aim"] else other
	var channel=kind.trim_suffix("_door")
	await loss(lost,channel)
	ensure(not game.router.captures.has(lost) and not bay.busy(lost) and game.controls[lost].blocked,"失去跟踪释放")
	if whole:ensure(not safety.carrier and not safety.door_owner and not game.router.captures,"失焦释放双手")
	elif lost==other:ensure(not safety.carrier and not safety.door_owner,"持门手丢失")
	else:ensure(safety.door_owner==other and not safety.carrier,"空闲手丢失不解除持门")
	ensure(safety.door==was and not safety.powered,"门扇停住")
	await unloss(channel)
	var now=bay.samples[0].global_position if side==lost else bay.handle.global_position
	await touch(lost,now,.48)
	await touch(lost,now,1.)
	ensure(not bay.busy(lost) and game.controls[lost].blocked,"半按及重新按到底不触发")
	if lost==side:
		# 空闲手失联不妨碍持门手继续拖动，正常松开后允许助滑。
		await touch(other,bay.handle.global_position,0.)
		await frames(50)
	await rest()
	ensure(not safety.carrier and not safety.door_owner and not game.router.captures,"双手松开")
	if lost==other:ensure(safety.door==was and not safety.door_moving(),"失焦停位，无隐式助滑")
	ensure(not safety.powered and safety.location=="rack" and guide.step==("pick" if safety.opened() else "open"),"中断回位")
	if not safety.opened():await pull(side,1.)
	ensure(safety.opened() and guide.step=="pick","重抓并松手确认全开")
	await grab_sample(other,0)
	await touch(side,bay.handle.global_position)
	await touch(side,bay.handle.global_position,1.)
	ensure(not safety.door_owner and safety.carrier==other and safety.opened(),"持样时另一手不能关门")
	clear_hand(side)
	await touch(other,bay.slot.global_position,1.)
	ensure(bay.valid and bay.landing=="slot","悬停槽上")
	await loss(other,channel)
	await unloss(channel)
	await touch(other,bay.samples[0].global_position,.55)
	await touch(other,bay.samples[0].global_position,1.)
	ensure(safety.opened() and safety.location=="rack" and not safety.carrier and not game.router.captures,"悬停丢失不提交")
	await rest()
	await grab_sample(side,0)
	await place_sample(side,bay.slot.global_position,"slot")
	await frames(72)
	await pull(other,.05)
	await press_power(side,true,true)
	ensure(guide.step=="peak" and state.can_turn,"重抓恢复寻峰")
	cases.append({"type":"双手恢复","sampleHand":side,"interrupt":kind,"door":angle,"actual":was,"final":guide.step})

# 提前关机时尝试开门和卸样，验证关门重启后原测量与反算状态逐项不变。
func early(side):
	var other="L" if side=="R" else "R"
	var before=[state.reading(),task.measured.duplicate(true),task.estimate,task.calc,task.records.size(),state.peak.duplicate(true),state.dark.duplicate(true)]
	var old=guide.step
	await press_power(side,false,false)
	ensure(guide.step=="power" and not state.can_turn and guide.resume_step==old,"提前关机")
	await pull(side,.93)
	await frames(78)
	ensure(safety.opened() and safety.seated and guide.step=="close","提前关机后开门不退样")
	await press_power(other,true,false)
	await touch(other,bay.samples[safety.sample_id].global_position)
	await touch(other,bay.samples[safety.sample_id].global_position,1.)
	ensure(safety.seated and not safety.carrier and not safety.powered,"不能提前取出")
	await rest()
	await pull(other,.03)
	await press_power(other,true,true)
	ensure(guide.step==old and before==[state.reading(),task.measured,task.estimate,task.calc,task.records.size(),state.peak,state.dark],"精准恢复步骤和数据")

func closeout(side,index,unknown):
	var other="L" if side=="R" else "R"
	await press_power(other,false,false)
	ensure(guide.step=="unlock" and guide.resume_step=="","进入卸样")
	await press_power(side,true,false)
	await pull(side,.18)
	ensure(guide.step=="unlock" and safety.seated and not safety.powered and not safety.door_moving(),"短拉不能退样")
	await pull(other,.54)
	ensure(guide.step=="unlock" and safety.door_moving() and safety.seated,"退样等待开门到位")
	await frames(38)
	ensure(guide.step=="remove" and safety.opened(),"开门退样")
	await frames(78)
	await grab_sample(other,index)
	ensure(guide.step=="return" and not safety.returned,"取出后尚未归还")
	var handle=bay.handle.global_position
	await touch(side,handle)
	await touch(side,handle,1.)
	ensure(not safety.door_owner and safety.opened() and safety.carrier==other,"归还前不能关门")
	var miss=bay.to_global(Vector3(-.548,1.347,-.45))
	await touch(other,miss,1.)
	ensure(not bay.valid,"旧的暂放位置无效")
	await touch(other,miss)
	ensure(guide.step=="remove" and safety.location=="slot" and not safety.returned,"未放回原架时恢复到槽")
	await rest()
	await grab_sample(side,index)
	await place_sample(side,bay.to_global(bay.rest(index)),"rack")
	var exchange=state.stage=="powder" and state.powder.phase=="load"
	if exchange:ensure(guide.step=="pick" and safety.opened() and guide.safety_log.back().returned and not guide.safety_log.back().shut,"归架后直接换样")
	else:ensure(guide.step=="empty" and safety.returned,"待空柜关门")
	await pull(other,.55,false)
	await loss(other,"window")
	await unloss("window")
	await rest()
	ensure(absf(safety.door-.55)<.001 and (guide.step=="open" and not safety.returned if exchange else guide.step=="empty" and safety.returned),"空柜失焦")
	await pull(other,.96)
	ensure(guide.step==("pick" if exchange else "empty") and safety.opened(),"空柜可重新拉开")
	await press_power(side,true,false)
	await pull(side,.03)
	ensure(safety.closed() and not safety.powered,"安全收尾关门、断电")
	if unknown:
		ensure(guide.step=="select" and state.study.unlocked(),"编号样品归还后返回自由探索")
	elif state.stage=="powder":
		var count=state.powder.scans.size()
		ensure(guide.safety_log.size()==1+count,"归还后记录独立扫描")
		ensure(guide.step==("powder" if count==3 else "open") and state.powder.phase==("compare" if count==3 else "load"),"收尾后进入下轮或读谱")
		ensure(not state.study.unlocked() and not guide.finished and not guide.allowed(state,"powderReport"),"读谱前不展示报告")
	else:
		ensure(guide.step=="interlude" and state.first_run and guide.safety_log.size()==1,"第一次收尾后保留三次读数")
		ensure(not state.study.unlocked() and not guide.allowed(state,"study") and not guide.allowed(state,"saveReport"),"实验一结束仍锁定报告和探索")
	if guide.step!="open":
		await touch(side,bay.handle.global_position)
		await touch(side,bay.handle.global_position,1.)
		ensure(not safety.door_owner and safety.closed(),"完成后不能随意开门")
	await rest()

func rotate_to(side,target):
	var axis=game.instrument.axis_for("wheel")
	var start=axis.to_global(Vector3(0,.155,.025))
	var sweep=deg_to_rad((target-state.theta)*25.)
	var segments=maxi(1,ceili(absf(rad_to_deg(sweep))/12.))
	await touch(side,start)
	await touch(side,start,1.)
	ensure(state.hold.get("hand")==side and state.hold.get("control")=="wheel","抓取粗调轮 "+side)
	var next=start
	for i in range(1,segments+1):
		var angle=sweep*float(i)/float(segments)
		next=axis.to_global(Vector3(.155*sin(angle),.155*cos(angle),.025))
		await touch(side,next,1.)
		ensure(state.hold.get("hand")==side,"转动中持有")
	await touch(side,next)
	await rest()
	ensure(absf(state.theta-target)<.00002 and not state.hold,"手动到达 "+str(target))
func test_main():
	await setup("vertical")
	case_name="主线提前关机"
	await early("L")
	await rotate_to("L",22.64)
	await frames(6)
	await click_button("peak")
	ensure(guide.step=="peak_reason","标峰显示原理")
	await click_button("findDark")
	ensure(guide.step=="dark","标峰")
	await early("R")
	await rotate_to("R",24.15)
	await frames(6)
	await click_button("dark")
	ensure(guide.step=="pair","标暗")
	await early("L")
	cases.append({"type":"主线提前关机","times":safety.off_count,"final":guide.step})
	await setup("closing")
	await closeout("R",0,false)
	cases.append({"type":"主线收尾","final":guide.step})

func test_powder():
	case_name="实验二装样与扫描中断"
	var record=state.first_run.duplicate(true)
	var p=state.powder
	await click_button("nextSummary")
	await click_button("startPowder")
	ensure(guide.step=="powder" and state.sample=="石英" and p.phase=="intro" and not state.study.unlocked(),"进入实验二")
	await click_button("powderStart")
	for r in 3:
		var idx=[1,2,0][r]
		case_name="实验二 "+p.sample_name()
		ensure(guide.step=="open" and not p.powered and p.round_index==r and safety.sample_id==idx,"指定样品")
		await press_power("R",true,false)
		await pull("R",1.)
		for j in 3:
			if j==idx:continue
			await touch("R",bay.samples[j].global_position)
			await touch("R",bay.samples[j].global_position,1.)
			ensure(guide.step=="pick" and safety.location=="rack" and not safety.carrier and not game.busy(),"其他样品不能误装 "+str(j))
			await rest()
		await grab_sample("R",idx)
		await place_sample("R",bay.slot.global_position,"slot")
		await frames(76)
		await press_power("L",true,false)
		await pull("R",0.)
		await press_power("R",true,true)
		ensure(guide.step=="powder" and p.phase=="scanning" and not state.can_turn,"开机开始自动扫描")
		await frames(128)
		ensure(p.progress>0. and p.progress<1. and not guide.allowed(state,"powderContinue"),"扫描中不得跳过")
		await touch("R",bay.handle.global_position)
		await touch("R",bay.handle.global_position,1.)
		ensure(safety.closed() and not safety.door_owner and not game.busy() and p.powered,"扫描时柜门锁定")
		await rest()
		await press_power("L",false,false)
		var stop=[p.arm,p.progress,state.theta]
		ensure(guide.step=="power" and p.phase=="load" and not p.powered and p.signal_value==0.,"中途断电切断光束并停扫")
		await pull("R",1.)
		await frames(78)
		ensure(guide.step=="close" and safety.seated and not safety.powered,"未完成扫描开门不退样")
		await press_power("L",true,false)
		await pull("R",0.)
		ensure([p.arm,p.progress,state.theta]==stop,"断电仍记住角度")
		await press_power("L",true,true)
		ensure(p.phase=="scanning" and p.arm>stop[0] and p.arm-stop[0]<1.,"开机从原位置续扫")
		await loss("R","session")
		var before=p.progress
		await frames(12)
		ensure(p.progress==before,"失去会话焦点后暂停采集")
		await unloss("session")
		await rest()
		await frames(ceili(90.*p.SCAN_SECONDS*(1.-p.progress))+8)
		ensure(guide.step=="power_off" and p.phase=="unload" and p.arm==p.HI and state.first_run==record,"保留第一个实验结果并扫描至终点")
		ensure(p.peaks.size()==[5,7,11][r] and not state.study.unlocked() and not guide.allowed(state,"powderReport"),"自动标峰，安全卸样前不得解锁")
		await closeout("R",idx,false)
		ensure(p.scans.size()==r+1 and not state.study.unlocked(),"退样关门后保留独立模拟谱")
		cases.append({"type":"粉末扫描与续测","stopArm":stop[0],"stopFraction":stop[1],"scan":p.scans[r],"final":p.phase})
		if errors:return
	case_name="读谱中断与双实验报告"
	ensure(p.phase=="compare" and not p.found and guide.stowed(state),"三谱对照不提前显示答案")
	await click_button("powderContinue")
	await click_button("powderQuartz")
	for kind in ["aim","grip","window","session","head"]:
		await loss("R",kind)
		await unloss(kind)
		await rest()
		ensure(p.phase=="answer" and p.quartz_selected and not p.calcite_selected and not p.submissions,"中断不误提交 "+kind)
	await click_button("powderSubmit")
	ensure(p.phase=="answer" and not p.found and not guide.allowed(state,"powderReport") and not state.study.unlocked(),"判断不完整不得进入报告")
	await click_button("powderCalcite")
	await click_button("powderSubmit")
	ensure(p.phase=="evidence" and not state.study.unlocked(),"鉴别后等待第二页")
	await click_button("powderContinue")
	await frames(95)
	ensure(p.phase=="identified" and not state.study.unlocked(),"重叠峰后等待查看报告")
	await click_button("powderReport")
	ensure(guide.step=="report" and guide.finished and state.study.unlocked() and state.study.primary==record,"双实验完成后解锁报告和探索")
	ensure(p.record().get("points")==6801 and p.scans.size()==3 and safety.closed() and not safety.powered,"保留三份扫描数据")
	cases.append({"type":"三谱判断中断与重试","submissions":p.submissions,"scans":p.scans,"final":guide.step})

func test_unknown(index,explicit):
	await setup("unknown")
	case_name="U0"+str(index+1)+"/"+str(explicit)
	var primary=state.study.primary.duplicate(true)
	var side="L" if index==0 else "R"
	var other="L" if side=="R" else "R"
	ensure(guide.step=="open" and not safety.carrier,"编号样品先开门")
	await pull(other,.34)
	ensure(guide.step=="open" and safety.door_moving(),"编号样品开门助滑")
	await frames(48)
	ensure(guide.step=="pick" and safety.opened(),"编号样品开到位")
	await grab_sample(side,index)
	await place_sample(side,bay.slot.global_position,"slot")
	await frames(78)
	await pull(side,.04)
	await press_power(other,true,true)
	ensure(task.loaded==index and safety.sample_id==index and guide.step=="task","样品身份")
	for i in 4:
		ensure(task.calc==["measure","arm","theta","estimate"][i],"计步 "+str(i))
		await early(side)
		if i==0:await rotate_to(other,[21.51,20.49,19.56][index])
		await frames(8)
		await click_button(["do_peak","do_half","do_solve","do_check"][i],other)
	ensure(task.calc=="answer" and task.solutions.size()==1 and not task.completed.has("unknown"),"尚待收尾")
	if explicit:await click_button("finishUnknown")
	await closeout(side,index,true)
	ensure(task.solutions.size()==1 and task.completed.has("unknown") and state.study.primary==primary,"个人报告保留")
	cases.append({"type":"未知样品","index":index+1,"explicit":explicit,"final":guide.step,"resume":["measure","arm","theta","estimate"]})

# 在真实抓握位避开可见面板按键，独立检查隐藏物体是否错误接管扳机。
func check_locked_object(id,pt,label):
	var before=[state.reading(),safety.powered,safety.location,safety.door,guide.step,state.k,state.time_cursor]
	var away=pt+Vector3(-2.,1.2,1.)
	if game.xr_panel_hit(pt,pt.direction_to(away)):away=pt+Vector3(2.,1.2,-1.)
	ensure(not game.xr_panel_hit(pt,pt.direction_to(away)),"射线避开可见按键")
	send_input(id,pt,away)
	await frames(3)
	send_input(id,pt,away,1.)
	await frames(3)
	ensure(not game.busy() and not game.router.captures and not safety.carrier and not safety.door_owner and not state.hold,"拦截 "+label)
	ensure(before==[state.reading(),safety.powered,safety.location,safety.door,guide.step,state.k,state.time_cursor],"只读 "+label)
	await rest()

func audit_overlay(key,ids):
	await setup(key)
	case_name=key+"/"+str(ids)
	hands.L.set_input("secondary",true)
	await frames(3)
	hands.L.set_input("secondary",false)
	await frames(3)
	ensure(game.panel.menu=="tools","左手 Y 打开辅助菜单")
	for id in ids:
		if id!="tools":await click_button(id)
	ensure(game.panel.menu!="" or game.panel.diagnostic,"已打开辅助页")
	var before=game.panel.menu
	for kind in ["wheel","fine"]:
		var radius=.155 if kind=="wheel" else .047
		var pos=game.instrument.axis_for(kind).to_global(Vector3(0,radius,.025))
		await check_locked_object("L",pos,kind)
	await check_locked_object("L",bay.samples[0].global_position,"样品")
	await check_locked_object("R",bay.handle.global_position,"把手")
	await check_locked_object("R",bay.power_on.global_position,"红键")
	await check_locked_object("L",bay.power_off.global_position,"绿键")
	if game.board.visible:await check_locked_object("L",game.board.handle.global_position,"看板")
	if key=="pair":
		var ref=state.time_cursor
		var start=game.camera.global_position+Vector3(.24,-.32,-.16)
		var pt=game.control_surface().to_global(Vector3(-.03,.01,0.))
		var matches=game.xr_panel_hit(start,start.direction_to(pt))
		if matches.get("button","")=="":
			send_input("R",start,pt,1.)
			await frames(5)
			ensure(not game.scrub_owner and state.time_cursor==ref,"隐藏滑轨不命中")
			await rest()
	ensure(game.panel.menu==before,"辅助页未被抢占")
	if game.panel.menu=="reorient":await click_button("cancelFront")
	hands.R.set_input("secondary",true)
	await frames(3)
	hands.R.set_input("secondary",false)
	await frames(3)
	ensure(game.panel.menu=="" and not game.panel.diagnostic,"正常结束辅助页")
	cases.append({"type":"辅助页锁定","stage":key,"menu":ids})

# 安全须知应使用正前方独立面板，原右侧实体面板不应命中。
func test_safety():
	state=game.lab
	safety=state.safety
	guide=state.guide
	task=state.tasks
	bay=game.instrument.bay
	case_name="安全须知"
	ensure(game.safety_card.visible and not game.vr_screen.visible and guide.step=="safety","安全页实体面板隐藏")
	var other=game.vr_screen.to_global(Vector3(0,-.41*game.PANEL_SIZE.y,0.))
	var start=game.camera.global_position+Vector3(.2,-.27,-.16)
	send_input("R",start,other)
	await frames(3)
	ensure(game.panel.hot=="","隐藏面板射线无落点")
	send_input("R",start,other,1.)
	await frames(3)
	ensure(guide.step=="safety" and not safety.powered,"隐藏面板不能确认")
	await rest()
	await check_locked_object("R",bay.samples[0].global_position,"安全页样品")
	await check_locked_object("R",bay.power_on.global_position,"安全页电源")
	await click_button("acceptSafety")
	ensure(guide.step=="open" and not game.safety_card.visible and game.vr_screen.visible,"确认后恢复主面板并引导开门")
	cases.append({"type":"安全须知","final":guide.step})

func test_overlay():
	for key in ["load","vertical","pair","closing","powder","match","report","unknown"]:
		for items in [["settings"],["settings","diag"],["settings","align"],["settings","hands"],["review"],["tools"]]:
			await audit_overlay(key,items)
			if errors:break
		if errors:break

func test_hidden_controls():
	for key in ["load","peak","pair","overview","chain","closing","powder","match","report","unknown","scan"]:
		await setup(key)
		if key=="chain":
			await click_button("nextCue")
			await click_button("pauseSweep")
			ensure(state.frozen,"暂停慢放后核验隐藏控件不会改变读数")
		case_name=key+"/阶段锁定"
		ensure(not state.can_turn,"角度已锁")
		for kind in ["wheel","fine"]:
			var radius=.155 if kind=="wheel" else .047
			var pos=game.instrument.axis_for(kind).to_global(Vector3(0,radius,.025))
			await check_locked_object("L",pos,kind)
		if key in ["pair","overview","chain","powder","match","report","scan"]:
			await check_locked_object("R",bay.power_off.global_position,"隐藏的电源")
			await check_locked_object("R",bay.handle.global_position,"隐藏的把手")
			await check_locked_object("L",bay.samples[0].global_position,"隐藏的样品")
		cases.append({"type":"阶段锁定","stage":key})
		if errors:break
func run():
	if not await begin():
		quit(1)
		return
	await test_safety()
	if errors.is_empty():await test_overlay()
	if errors.is_empty():await test_hidden_controls()
	if errors.is_empty():await test_main()
	if errors.is_empty():await test_powder()
	if errors.is_empty():await test_unknown(0,false)
	if errors.is_empty():await test_unknown(0,true)
	if errors.is_empty():
		for index in [1,2]:
			for via in [true,false]:await test_unknown(index,via)
	if errors.is_empty():
		for side in ["L","R"]:
			for angle in [0.,.50,.905,1.]:
				for event in ["window","session","head","grip","aim","grip_door","aim_door"]:
					await dual_case(side,angle,event)
					if errors:break
				if errors:break
			if errors:break
	await finish()

