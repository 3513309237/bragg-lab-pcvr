extends SceneTree
## 在独立机柜上复现手抖、反向拉回、中途重抓、失焦和送退样时序。
const Safety=preload("res://experiment/InstrumentSafety.gd")
var checks:=0
var failures=[]

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		printerr("FAIL ",note)
		failures.append(note)

func stroke(a,path:Array,eject:=true,commit:=true):
	check(a.grasp_door("R"),"抓取 "+str(path))
	for fraction in path:a.slide_door("R",fraction)
	check(a.release_door("R",eject,commit),"释放 "+str(path))

func motion():
	var a=Safety.new()
	stroke(a,[.04,.01,.02])
	check(a.closed() and not a.door_moving() and not a.tick(1.),"轻碰不打开")
	stroke(a,[.23,.21])
	check(a.door==.21 and not a.tick(1.) and not a.take("L"),"短行程不自动开门")
	stroke(a,[.48])
	check(not a.door_moving() and a.door==.48,"行程按每次抓取单独累计")
	stroke(a,[.52,.28,.13])
	check(a.door_moving() and a.assist_direction()<0.,"半开位置反向关门")
	a.tick(.2)
	check(a.closed(),"自动关到位")
	stroke(a,[.035,.012,.067,.28,.31,.29])
	check(a.door_moving() and not a.opened() and not a.take("L"),"起点回抖不锁，末端回抖保留方向")
	var before=a.door
	check(not a.tick(NAN) and not a.tick(-1.) and not a.tick(0.) and a.door==before,"拒绝非法时间")
	a.tick(.08)
	check(a.door>before and a.door<1. and not a.power(true),"助滑过程可见且不能开机")
	check(a.grasp_door("L") and not a.door_moving(),"另一手抓停")
	before=a.door
	check(not a.tick(.9) and a.door==before,"重抓后不漂移")
	check(a.slide_door("L",before-.33) and a.release_door("L"),"重抓反向")
	a.tick(1.)
	check(a.closed(),"反向关门到位")
	check(a.grasp_door("R") and a.slide_door("R",.97) and a.door==1.,"贴近全开端")
	check(not a.take("L") and not a.opened(),"把手未松开前禁止取样")
	check(a.slide_door("R",.84) and a.door==.84,"同次握持从端点反拖")
	a.slide_door("R",.60)
	check(a.release_door("R") and a.assist_direction()<0.,"按最后一段明确推拉方向滑动")
	a.tick(1.)
	check(a.closed(),"从开门端退回关闭")
	stroke(a,[.33],false,false)
	check(not a.tick(1.) and a.door==.33 and not a.take("L"),"未松手即失焦不助滑")
	stroke(a,[.95],false,false)
	check(not a.opened() and not a.take("R"),"端点丢失追踪不默认确认")
	stroke(a,[])
	check(a.opened(),"重抓松手后恢复")
	stroke(a,[.98,.995,.72,.67])
	check(a.door_moving() and a.assist_direction()<0.,"从全开端轻微回抖仍能关门")
	a.reset(1,"石英")
	check(not a.tick(1.) and a.closed() and a.required_name=="石英" and a.required_id==1,"重置取消助滑")

func mechanism(i:int,dt:float):
	var a=Safety.new()
	var sample=["X","石英","方解石"][i]
	a.reset(i,sample)
	var label="%s %.4f s "%[sample,dt]
	stroke(a,[1./3.])
	var last=a.door
	var monotone=true
	for j in 100:
		if not a.door_moving():break
		a.tick(dt)
		monotone=monotone and a.door>last and a.door<=1.
		last=a.door
	check(monotone and a.opened(),label+"开门单调到位")
	check(a.take("L",i) and a.drop("L","slot"),label+"开门后直接装样")
	check(not a.grasp_door("R") and not a.power(true),label+"送入中联锁")
	a.tick(1.)
	stroke(a,[2./3.])
	check(not a.power(true) and a.door_moving(),label+"关门助滑中不出束")
	a.tick(1.)
	check(a.power(true) and not a.grasp_door("R") and a.power(false),label+"停稳后才可出束")
	stroke(a,[.34],false)
	a.tick(2.)
	check(a.opened() and a.seated and not a.take("L",i),label+"提前关机助滑不退样")
	stroke(a,[0.])
	stroke(a,[.36])
	a.tick(.07)
	check(a.seated and not a.take("L",i) and a.door_moving(),label+"开门未到位不退样")
	stroke(a,[.13])
	a.tick(1.)
	check(a.closed() and a.seated,label+"抓停并逆向取消退样")
	stroke(a,[1.],true,false)
	check(not a.tick(1.) and a.seated and not a.opened(),label+"全开端失焦不会启动退样")
	stroke(a,[0.])
	stroke(a,[.4])
	a.tick(.6*Safety.DOOR_SECONDS+.5*Safety.TRAVEL_SECONDS)
	check(a.opened() and is_equal_approx(a.carrier_position,.5),label+"同帧仅用开到位后的剩余时间退样")
	check(not a.take("R",i) and not a.grasp_door("L"),label+"退出中联锁")
	a.tick(.5)
	check(not a.take("R",(i+1)%3) and a.take("R",i),label+"只取原编号")
	check(not a.drop("R","rack",false) and a.location=="slot" and not a.returned,label+"中断回槽")
	check(a.take("L",i) and a.drop("L","rack") and a.returned,label+"归还")
	check(not a.take("R",i),label+"禁止重新装样")
	stroke(a,[.68])
	a.tick(1.)
	check(a.closed() and not a.power(true),label+"空柜关门后保持未通电")

func _init():
	motion()
	for i in 3:
		for dt in [1./120.,1./90.,1./60.,1./30.,.1]:mechanism(i,dt)
	print(JSON.stringify({"checks":checks,"failures":failures}))
	quit(1 if failures else 0)
