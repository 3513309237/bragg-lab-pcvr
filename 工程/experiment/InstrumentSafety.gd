extends RefCounted
## 机柜的唯一物理状态。距离以全行程的比例表示。即使 UI 隐藏或事件交错，所有写入仍由本模块校验。
const SNAP=.90
const ASSIST_TRAVEL=.30
const REVERSE_TRAVEL=.04
const DOOR_SECONDS=.64
const TRAVEL_SECONDS=.72
var door:=0.0
var powered:=false
var sample_id:=0
var required_id:=0
var required_name:=""
var unknown:=false
var location:="rack"
var carrier:=""
var door_owner:=""
var carrier_position:=0.
var seated:bool:
	get:return location=="slot" and carrier_position==1.0
var returned:=false
var revision:=0
var message:=""
var off_count:=0
var on_count:=0
var _eject:=false
var _before:="rack"
var _anchor:=0.
var _tip:=0.
var _slide_to:=-1.
var _slide_from:=0.
var _slide_elapsed:=0.
var _eject_on_arrival:=false
var _needs_release:=false
var _previous_id:=0

func reset(is_unknown:=false,index:=0,label:=""):
	door=0.
	powered=false
	sample_id=index
	required_id=index
	required_name=label
	unknown=is_unknown
	location="rack"
	carrier=""
	door_owner=""
	carrier_position=0.
	returned=false
	off_count=0
	on_count=0
	_eject=false
	_before="rack"
	_anchor=0.
	_tip=0.
	_slide_to=-1.
	_slide_from=0.
	_slide_elapsed=0.
	_eject_on_arrival=false
	_needs_release=false
	_previous_id=0
	_accept()

func returned_safely()->bool:
	return returned and location=="rack" and sample_id==required_id and not powered and not carrier and not _eject and carrier_position==0. and on_count>0 and off_count==on_count and (opened() or closed())

func next_specimen(index:int,label:String)->bool:
	# 交接时保留门的位置与助滑状态。误放、中断、退样未完成均不能清除本轮联锁。
	if unknown or not returned_safely() or index not in [0,1,2] or index==required_id:return false
	required_id=index
	required_name=label
	sample_id=index
	_previous_id=index
	_before="rack"
	on_count=0
	off_count=0
	returned=false
	return _accept()

func door_moving()->bool:
	return _slide_to>=0.

func closed()->bool:
	return door==0. and door_owner.is_empty() and not door_moving() and not _needs_release

func opened()->bool:
	return door==1. and door_owner.is_empty() and not door_moving() and not _needs_release

func can_power()->bool:
	return seated and closed() and carrier.is_empty() and not _eject and (unknown or sample_id==required_id)

func status()->String:
	if powered:return "正在出束"
	if _needs_release:return "请重抓后松手"
	if door_moving():return "正在开门" if _slide_to==1. else "正在关门"
	if not closed():return "柜门未关闭"
	if location!="slot":return "样品已归还" if returned else "未装样"
	if not seated:return "送样中"
	return "已关闭" if off_count>0 else "准备就绪"

func _accept()->bool:
	message=""
	revision+=1
	return true

func _deny(reason:String)->bool:
	message=reason
	revision+=1
	return false

func _hand(hand:String)->bool:
	return hand in ["L","R","mouse"]

func power(on:bool)->bool:
	if on:
		if not closed():return _deny("请将防护门拉到最左端并松开把手。")
		if location!="slot":return _deny("请先将样品装入中央样品槽。")
		if not seated or _eject:return _deny("请等样品台到达中心位置。")
		if not can_power():return _deny("联锁尚未就绪，请检查样品和柜门。")
		if not powered:on_count+=1
	else:
		if powered:off_count+=1
	powered=on
	return _accept()

func take(hand:String,index:=0)->bool:
	if not _hand(hand) or hand==door_owner or carrier:return _deny("这只手正在操作其他部件，请先松开。")
	if powered:return _deny("正在出束，先按绿色 Power Off。")
	if index<0 or index>2:return _deny("请选择样品架上的有效编号。")
	if not unknown and index!=required_id:
		return _deny("本轮请拿发光的%s。"%required_name if required_name else "请选择样品架上的有效编号。")
	if not opened():return _deny("先向右拉开防护门并松开把手，等柜门完全打开。")
	if returned:return _deny("样品已归还，请关闭空柜门。")
	if location=="slot":
		if carrier_position>0. or not _eject:return _deny("等待托架移到前方再取样。")
	if location!="rack" and index!=sample_id:return _deny("请先归还当前样品。")
	if location not in ["rack","slot"]:return _deny("已有样品在手中。")
	_previous_id=sample_id
	_before=location
	carrier=hand
	sample_id=index
	location="hand"
	return _accept()

func drop(hand:String,destination:String,commit:=true)->bool:
	if not carrier or carrier!=hand:return false
	carrier=""
	var error=""
	if not commit:
		error="抓取中断，样品已回到原位。"
	elif destination not in ["slot","rack"]:
		error="请对准高亮区域松手，样品已回到原位。"
	elif destination=="slot":
		if powered or not opened():error="将防护门完全拉开并松手，再装样。"
		elif _before=="slot":error="已卸样，请放回对应样品架。"
	if error:
		location=_before
		sample_id=_previous_id
		return _deny(error)
	location=destination
	if destination=="slot":
		carrier_position=0.
		_eject=false
		returned=false
	if destination=="rack":
		returned=_before=="slot"
		_eject=false
	return _accept()

func grasp_door(hand:String)->bool:
	if powered:return _deny("正在出束，柜门已锁定。先按绿色 Power Off。")
	if carrier:return _deny("请先放好手中的样品，再移动柜门。")
	if not _hand(hand) or door_owner:return _deny("请用空闲的手拉动把手。")
	if location=="slot" and (carrier_position<1. or _eject):
		return _deny("等待托架停稳，取出样品后再关门。" if _eject else "请等样品送入测角中心。")
	door_owner=hand
	# 助滑中可随时抓停。新一段行程从当前门位算起。
	_slide_to=-1.
	_eject_on_arrival=false
	_needs_release=false
	_anchor=door
	_tip=door
	return _accept()

func slide_door(hand:String,fraction:float)->bool:
	if powered or not door_owner or hand!=door_owner or not is_finite(fraction):return false
	var pos=clampf(fraction,0.,1.)
	# 记录最近一段连续推拉的极值。小幅回抖不改变助滑方向，明确反向后重新累计。
	var direction=signf(_tip-_anchor)
	if direction*(pos-_tip)<=-REVERSE_TRAVEL:
		_anchor=_tip
		_tip=pos
	elif direction*(pos-_tip)>=0.:
		_tip=pos
	# 只有靠近目标端时才吸附。仍逐帧接收位置，反拖可直接离开端点。
	if pos>=SNAP and _anchor<SNAP:pos=1.
	elif pos<=1.-SNAP+.00000001 and _anchor>1.-SNAP:pos=0.
	if pos==door:return false
	door=pos
	return _accept()

func assist_direction()->float:
	if door_moving():return signf(_slide_to-_slide_from)
	if not door_owner or absf(_tip-_anchor)<ASSIST_TRAVEL-.000001:return 0.
	return signf(_tip-_anchor)

func release_door(hand:String,eject:=true,commit:=true)->bool:
	if not door_owner or hand!=door_owner:return false
	var direction=assist_direction()
	door_owner=""
	# 失焦或断追踪不代为开关门，已到端点也须重新确认后才允许下一步。
	if not commit:
		_needs_release=door==0. or door==1.
		return _accept()
	if door<=1.-SNAP+.00000001:door=0.
	elif door>=SNAP:door=1.
	elif direction!=0.:
		_slide_from=door
		_slide_to=1. if direction>0. else 0.
		_slide_elapsed=0.
		_eject_on_arrival=eject
	if eject and opened() and location=="slot" and not powered:_eject=true
	return _accept()

func tick(dt:float)->bool:
	if powered or not is_finite(dt) or dt<=0.:return false
	var gliding=door_moving()
	if gliding:
		# 保持松手时的起点，按剩余行程减速。仅把到站后的剩余时间交给退样托架。
		var duration=DOOR_SECONDS*absf(_slide_to-_slide_from)
		_slide_elapsed+=dt
		if _slide_elapsed<duration:
			var t=_slide_elapsed/duration
			door=lerpf(_slide_from,_slide_to,t*(2.-t))
			revision+=1
			return true
		dt=_slide_elapsed-duration
		door=_slide_to
		_slide_to=-1.
		if _eject_on_arrival and opened() and location=="slot":_eject=true
		_eject_on_arrival=false
		_accept()
	if location!="slot" or dt<=0.:return gliding
	var destination=0. if _eject else 1.
	if destination==carrier_position:return gliding
	carrier_position=move_toward(carrier_position,destination,dt/TRAVEL_SECONDS)
	revision+=1
	if carrier_position==destination:message=""
	return true

## 只用于独立预览和自动化验收。仍走真实联锁，不开放 UI 跳步。
func prepare_example(index:=0)->bool:
	if not opened() and (not grasp_door("R") or not slide_door("R",1.) or not release_door("R")):return false
	if not take("L",index) or not drop("L","slot"):return false
	tick(1.)
	if not grasp_door("R") or not slide_door("R",0.) or not release_door("R"):return false
	return power(true)
