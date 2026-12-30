extends SceneTree
## 不经过菜单直接向仪器发送握姿和射线，同时校验物理状态、引导与模型。
const Safety=preload("res://experiment/InstrumentSafety.gd")
const Lab=preload("res://experiment/Lab.gd")
var checks=0
var failures=[]
var observations=[]
var root3d
var bay
var lab
var safety
var guide
var ray=Vector3(0,1.42,.50)

func _init():
	call_deferred("run")

func verify(ok:bool,note:String):
	checks+=1
	if not ok:
		if failures.size()<15:printerr("FAIL ",note)
		failures.append(note)

func cycle(i:int,unknown:bool):
	var a=Safety.new()
	a.reset(unknown)
	var prefix=("U-0"+str(i+1) if unknown else "A")+" "
	verify(not a.power(true) and a.message!="",prefix+"空槽拒绝开机")
	verify(not a.take("bad",0) and not a.take("R",-1) and not a.take("L",3),prefix+"错误身份与编号")
	if not unknown:verify(not a.take("R",1),prefix+"不允许跨样品")
	verify(not a.take("R",i) and a.location=="rack",prefix+"闭门不能取样")
	verify(a.grasp_door("R") and not a.grasp_door("L"),prefix+"把手唯一持有者")
	verify(not a.slide_door("L",.95) and not a.slide_door("R",NAN) and a.door==0.,prefix+"拒绝另一手及非法行程")
	verify(a.slide_door("R",.22) and a.release_door("R") and a.door==.22 and not a.take("L",i),prefix+"短行程松手不能取样")
	verify(not a.power(true) and a.grasp_door("L") and a.slide_door("L",.901),prefix+"重抓卡位")
	verify(not a.opened() and not a.take("R",i) and a.door==1.,prefix+"把手未释放阻止取样")
	verify(a.release_door("L") and a.opened(),prefix+"松手确认开门")
	verify(a.take("R",i) and not a.grasp_door("R") and not a.grasp_door("L") and not a.take("L",i),prefix+"双手不可交叉操作")
	verify(not a.drop("R","tray") and a.location=="rack" and not a.returned,prefix+"旧落点无效")
	verify(a.take("L",i) and not a.drop("L","slot",false) and a.location=="rack",prefix+"断追踪归位")
	verify(a.take("R",i) and a.drop("R","slot"),prefix+"直接装槽")
	verify(not a.power(true) and not a.grasp_door("L") and not a.tick(-.1) and not a.tick(NAN),prefix+"运动互锁")
	a.tick(.36)
	verify(is_equal_approx(a.carrier_position,.5) and not a.take("L",i),prefix+"托架中点联锁")
	a.tick(.38)
	verify(a.seated and not a.power(true),prefix+"就位开门禁止出束")
	verify(a.grasp_door("L") and a.slide_door("L",.099) and not a.power(true),prefix+"把手未释放禁止出束")
	verify(a.release_door("L") and a.closed() and a.power(true),prefix+"闭锁出束")
	verify(not a.grasp_door("L") and not a.take("R",i) and a.closed(),prefix+"出束禁止开门取样")
	verify(a.power(false) and not a.powered and a.grasp_door("L") and a.slide_door("L",1.) and a.release_door("L",false),prefix+"提前关机开门")
	a.tick(.9)
	verify(a.seated and not a.power(true) and a.grasp_door("R") and a.slide_door("R",0.) and a.release_door("R") and a.power(true),prefix+"重新关门恢复出束")
	verify(a.power(false) and a.off_count==2 and a.on_count==2,prefix+"重复开关计数")
	verify(a.grasp_door("L") and a.slide_door("L",.91) and a.release_door("L"),prefix+"卸样开门")
	verify(not a.take("L",i) and not a.grasp_door("R"),prefix+"托架返回中禁止交叉操作")
	a.tick(.8)
	verify(a.take("R",i) and not a.drop("R","invalid") and a.location=="slot",prefix+"未对准归位")
	verify(a.take("L",i) and not a.drop("L","tray") and not a.returned and a.location=="slot",prefix+"卸样误放恢复到槽")
	verify(a.take("L",i) and not a.drop("L","slot") and a.location=="slot",prefix+"卸样后禁止重新插入")
	verify(a.take("R",i) and a.drop("R","rack") and a.returned,prefix+"归还原架")
	verify(a.grasp_door("R") and a.slide_door("R",0.) and a.release_door("R") and not a.power(true) and a.closed(),prefix+"关闭空柜")

func sync_state():
	guide.poll(lab)
	root3d.refresh(lab,0.)

func setup():
	lab=Lab.new()
	safety=lab.safety
	guide=lab.guide
	guide.begin(lab)
	sync_state()
	verify(not bay.begin(lab,"L",ray,ray.direction_to(bay.samples[0].global_position)), "定位前不接管射线")
	guide.go(lab,"open")
	sync_state()

func pick(hand:String,node:Node3D,direct=false):
	var p=node.global_position
	var grip=p if direct else null
	var consumed=bay.begin(lab,hand,ray,ray.direction_to(p),grip)
	verify(consumed,"命中 "+str(node.name)+" "+hand+" "+guide.step)
	sync_state()

func move(hand:String,p:Vector3,direct=false):
	bay.move_active(lab,hand,ray,ray.direction_to(p),p if direct else null)
	sync_state()

func release(hand:String,commit=true):
	bay.release_active(lab,hand,commit)
	sync_state()

func door(hand:String,signum:float,direct=false):
	var origin=bay.handle.global_position
	pick(hand,bay.handle,direct)
	verify(bay.busy(hand),"把手所有权")
	move(hand,origin+Vector3.RIGHT*signum*bay.TRAVEL*.94,direct)
	release(hand)

func session(hand:String,direct:bool):
	setup()
	var other="L" if hand=="R" else "R" if hand=="L" else "mouse"
	pick(hand,bay.power_on)
	verify(not safety.powered and safety.message!="" and guide.step=="open","空槽按钮提醒")
	pick(hand,bay.samples[0],direct)
	verify(safety.location=="rack" and not bay.busy(hand) and guide.step=="open" and bay.guide_ring.handle.visible,"先开门再抓样")
	var origin=bay.handle.global_position
	pick(other,bay.handle,direct)
	verify(bay.busy(other),"抓住把手")
	move(other,origin+Vector3(.26,.04,0.),direct)
	release(other,false)
	bay.tick(lab,.8)
	verify(absf(safety.door-.5)<.001 and guide.step=="open" and not safety.door_moving(),"丢追踪停于半开")
	door(other,.36,direct)
	verify(safety.door_moving() and guide.step=="open" and bay.marked.text.contains("正在开门"),"助滑中保持开门引导")
	bay.tick(lab,.04)
	sync_state()
	verify(is_equal_approx(bay.lid.position.x,safety.door*bay.TRAVEL),"柜门模型同步")
	bay.tick(lab,.8)
	sync_state()
	verify(safety.opened() and guide.step=="pick" and bay.rack_highlights[0].visible and lab.tasks.cue=="door","柜门打开引导取样")
	pick(hand,bay.samples[0],direct)
	verify(guide.step=="load" and safety.carrier==hand and bay.guide_ring.slot.visible,"持样即引导装槽")
	move(hand,bay.to_global(Vector3(-.548,1.347,-.45)),direct)
	verify(not bay.valid and not bay.vis.visible,"旧暂放台位置已无落点")
	release(hand)
	verify(safety.location=="rack" and guide.step=="pick","误放回架")
	pick(hand,bay.samples[0],direct)
	move(hand,bay.slot.global_position,direct)
	release(hand,false)
	verify(safety.location=="rack" and not bay.vis.visible and guide.step=="pick","悬停槽上丢失追踪")
	pick(hand,bay.samples[0],direct)
	if hand=="mouse":
		release(hand)
		verify(safety.location=="rack" and guide.step=="pick","单击样品不自动装入")
		pick(hand,bay.samples[0],direct)
	move(hand,bay.slot.global_position,direct)
	verify(bay.valid and bay.landing=="slot","装样目标")
	release(hand)
	verify(safety.location=="slot" and guide.step=="close" and not safety.seated,"装样托架运动")
	for i in 74:
		bay.tick(lab,.01)
		sync_state()
		verify(not safety.powered,"送样期间禁止出束")
	verify(bay.samples[0].global_transform.is_equal_approx(root3d.crystal.global_transform),"样品归入真实测角中心")
	door(other,-.36,direct)
	verify(safety.door_moving() and not safety.can_power() and guide.step=="close","关门滑行中禁止出束")
	bay.tick(lab,.8)
	sync_state()
	verify(guide.step=="power" and safety.can_power(),"联锁闭合")
	pick(hand,bay.power_on,direct)
	verify(safety.powered and bay.beacon.visible and root3d.beam.visible and guide.step=="peak","模拟射线与警示灯")
	verify(bay.warning[0].material_override==bay.indicator_strip[0].material_override and bay.warning[1].material_override==bay.indicator_strip[1].material_override,"近侧警示和塔灯同步")
	root3d.laboratory.set_cutaway(false)
	sync_state()
	verify(not root3d.beam.visible and bay.beacon.visible and safety.powered,"实体视图关教学光路，保留出束警示")
	root3d.laboratory.set_cutaway(true)
	sync_state()
	verify(root3d.beam.visible and safety.powered,"教学透视恢复")
	bay.tick(lab,.066)
	verify(bay.power_on.position.z<-.405,"开机柱塞按下")
	pick(other,bay.handle,direct)
	verify(safety.closed() and safety.powered,"手柄不能开锁")
	pick(hand,bay.power_off,direct)
	verify(not safety.powered and not bay.beacon.visible and not root3d.beam.visible and guide.step=="power","提前关闭")
	verify(is_equal_approx(bay.power_on.position.z,-.397),"快速交替复位红键")
	bay.tick(lab,.065)
	verify(bay.power_off.position.z<-.405,"关机柱塞按下")
	pick(other,bay.power_on,direct)
	verify(safety.powered and guide.step=="peak","重新开机")
	bay.tick(lab,.25)
	verify(is_equal_approx(bay.power_off.position.z,-.397) and is_equal_approx(bay.power_on.position.z,-.397),"快速交替复位绿键")
	# 本用例独立验证装卸，主线的寻峰与复亮由流程验收覆盖。
	guide.go(lab,"power_off")
	sync_state()
	pick(other,bay.power_off,direct)
	verify(guide.step=="unlock" and not safety.powered,"关机")
	door(hand,1.,direct)
	verify(guide.step=="remove" and safety.opened(),"卸样开门")
	bay.tick(lab,.8)
	sync_state()
	pick(other,bay.samples[0],direct)
	verify(guide.step=="return" and safety.carrier==other,"取回样品")
	move(other,bay.to_global(bay.rest(0)),direct)
	release(other)
	verify(guide.step=="empty" and safety.returned and safety.location=="rack","归还原架")
	# 不伪造尚未产生的学生测量。物理闭门独立于正式报告解锁。
	guide.active=false
	verify(safety.grasp_door(other) and safety.slide_door(other,.05) and safety.release_door(other),"关闭空柜")
	verify(not lab.study.unlocked(),"独立机柜验收无成绩")
	observations.append({"hand":hand,"direct":direct,"closings":safety.off_count,"returned":safety.returned,"closed":safety.closed()})

func run():
	for i in 4:cycle(maxi(0,i-1),i!=0)
	root3d=load("res://scenes/World.tscn").instantiate()
	root.add_child(root3d)
	root3d.build(false)
	bay=root3d.bay
	verify(not bay.has_node("Tray") and not bay.guide_ring.has("tray"),"无旧暂放台或光圈")
	var hidden=0
	for part in bay.get_node("SampleRack").find_children("*","MeshInstance3D",true,false):
		if part.name.begins_with("LoadRack_Tray") or part.name.begins_with("LoadRack_Lip_"):
			hidden+=1
			verify(not part.visible,"隐藏旧台面及配件 "+str(part.name))
		else:
			verify(part.visible,"保留样品架及电源 "+str(part.name))
	verify(hidden==5,"旧台面和挡边全部识别")
	for hand in ["L","R","mouse"]:
		for direct in [false,true]:
			if hand=="mouse" and direct:continue
			session(hand,direct)
	setup()
	for h in [1.01,1.19,1.33,1.51]:
		for x in [-.21,.21]:
			var pos=Vector3(x,h,-.16)
			for node in [bay.samples[0],bay.handle,bay.power_on,bay.power_off]:
				var key=bay.target(lab,pos,pos.direction_to(node.global_position),pos)
				var expected="handle" if node==bay.handle else "sample" if node==bay.samples[0] else "power_on" if node==bay.power_on else "power_off"
				verify(key==expected,"低手位 "+str(pos)+" 应命中 "+expected+" 实际 "+key)
	for i in 3:
		safety.reset(true)
		sync_state()
		var item=bay.samples[i]
		verify(item.visible and bay.tabs[i].text=="U-0%d"%(i+1),"未知编号准备")
		door("L",1.)
		var aim=item.global_position+Vector3(0,-.031,.005)
		verify(bay.target_position(lab,ray,ray.direction_to(aim)).distance_to(aim)<.001,"编号样品光点与落点一致")
		pick("L",item)
		verify(safety.sample_id==i and safety.location=="hand","编号样品射线")
		move("L",bay.to_global(bay.rest((i+1)%3)))
		verify(not bay.valid,"不能放错编号架位")
		release("L",false)
		verify(safety.location=="rack" and item.position.is_equal_approx(bay.rest(i)),"编号误放回原位")
	safety.reset()
	lab.stage="task"
	lab.tasks.code="scan"
	guide.go(lab,"task")
	sync_state()
	verify(bay.demo.visible and not bay.samples[0].visible and root3d.beam.visible and not bay.beacon.visible,"模拟环境独立光路")
	verify(not bay.begin(lab,"L",ray,ray.direction_to(bay.power_on.global_position)) and safety.closed() and safety.location=="rack" and not safety.powered,"模拟环境不触动主机")
	var report={"checks":checks,"failures":failures,"sessions":observations,"safetyCycles":4,"naturalRayTargets":32}
	print(JSON.stringify(report))
	var f=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("safety.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  "))
	f.close()
	root3d.queue_free()
	await process_frame
	quit(1 if failures else 0)
