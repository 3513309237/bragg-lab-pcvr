extends RefCounted
## 实验数值独立于三维模型。角度始终使用双精度标量，模型只接收显示值。
const Config=preload("res://config/Tuning.gd")
const Diffraction = preload("res://physics/diffraction.gd")
const Study=preload("res://experiment/Study.gd")
const Tasks=preload("res://experiment/Tasks.gd")
var safety=preload("res://experiment/InstrumentSafety.gd").new()
var guide=preload("res://experiment/ExperimentGuide.gd").new()
var tasks=Tasks.new()
var study=Study.new()
var lesson="pair"
var propagation=false
var time_cursor=-1.
var split_loops=false
var scrubbing=false
var preview_mode=false

# 演示不写扫描轨迹和个人成绩。快照只保存用户标记的角度，播放不改两端读数。
const SWEEP_SECONDS=9.0
var sweep_seconds:=0.
var sweep_fraction:float:
	get:return sweep_seconds/SWEEP_SECONDS

var tour=preload("res://experiment/OpticalTour.gd").new()
var fine_ratio:=Config.FINE_RATIO
var powder=preload("res://experiment/Powder.gd").new()
var first_run:Dictionary={}
var crest_only:=false
var auto_turn:=true

func sync_powder():
	if stage!="powder":return
	theta=powder.arm*.5
	wavelength=powder.WAVELENGTH
	revision+=1

func advance_powder(dt:float):
	if stage!="powder" or guide.step!="powder":return
	if powder.phase=="scanning" and (not safety.powered or not safety.can_power()):return
	if powder.advance(dt):
		sync_powder()
		if powder.phase=="unload":guide.go(self,"power_off")


func begin_sweep()->bool:
	if stage!="micro" or not safety.powered or hold or not peak or not dark or not snapshot:return false
	if not guide.active or guide.step!="path" or tour.cue!="return_lab" or absf(snapshot.theta-dark.theta)>1e-9:return false
	_clear_observation()
	sweep_seconds=0.
	time_cursor=-1.
	slow=false
	compare9=false
	propagation=false
	point=2
	hover=0
	k=n
	lesson="chain"
	guide.go(self,"sweep")
	tour.set_cue(self,"launch")
	say("在亮峰处，跟随第 2 层的光波。")
	return true

func advance_sweep(dt:float):
	tour.tick(self,dt)

func begin_restore()->bool:
	if guide.step!="cancelled" or not observed_dark or not snapshot or theta!=snapshot.theta or not safety.powered:return false
	frozen=false
	time_cursor=-1.
	guide.go(self,"restore")
	tour.set_cue(self,"restore")
	say("反向转动手轮，使光屏恢复明亮。")
	return true

func reset_lesson():
	tour=preload("res://experiment/OpticalTour.gd").new()
	sweep_seconds=0.
	propagation=false
	lesson="pair"
	time_cursor=-1.
	split_loops=false
	scrubbing=false

const LAMBDA = Diffraction.LAMBDA
const N = Diffraction.N
const DARK = 24.14595611317658
var theta:float
var d:float
var sample:String
var stage:String
var hint:String
var spans:Dictionary
var events:Array
var attempts:Array
var peak:Dictionary
var dark:Dictionary
var peak_b:Dictionary
var hold:Dictionary
var near_control=""
var snapshot:Dictionary
var restored:Dictionary
var return_started=false
var observed_dark=false
var n:int=N
var wavelength:float=LAMBDA
var best:Dictionary
var compare9:=false:
	set(value):
		if compare9!=value:
			compare9=value
			revision+=1
var show_planes:=true:
	set(value):
		if show_planes!=value:
			show_planes=value
			revision+=1
var highlight_symbol:="":
	set(value):
		if highlight_symbol!=value:
			highlight_symbol=value
			revision+=1
var slow:=false:
	set(value):
		if slow!=value:
			slow=value
			revision+=1
var k:int
var hover:int
var ghost:=false:
	set(value):
		if ghost!=value:
			ghost=value
			revision+=1
var frozen:=false:
	set(value):
		if frozen!=value:
			frozen=value
			revision+=1
var entry:String
var prediction:String
var history:int
var point:int
var revision:int=0
var signal_value:float:
	get: return powder.signal_value if stage=="powder" else intensity(theta,d,wavelength,n)
var arm:float:
	get: return powder.arm if stage=="powder" else theta*2.0
var delta:float:
	get: return dark.theta-peak.theta if dark and peak else 0.
var shift:float:
	get: return peak_b.arm-peak.arm if peak and peak_b else 0.
var at_bench:bool:
	get: return stage in ["bench","bscan","explore"]
var microscopic:bool:
	get: return stage in ["micro","explore_micro","inside_task","bragg_task"]
var extra:bool:
	get: return stage in ["explore","explore_micro"]
var opposed_layer:int:
	get: return 1+(n>>1)
var other_layer:int:
	get: return opposed_layer if compare9 else 2
var can_turn:bool:
	get: return not scrubbing and guide.can_angle(self) and ((stage=="task" and not tasks.locked()) or at_bench or (microscopic and stage!="inside_task"))

# 展示选中两层的最短相位差，保持实际测量误差。选层与已揭示层数相互独立。
func pair_phase_deg()->float:
	return absf(wrapf(rad_to_deg(phase(theta,d,wavelength))*(other_layer-1),-180.,180.))

func display_hint()->String:
	if guide.active and stage=="micro":return guide.current(self)[2]
	if not microscopic or k!=2 or stage=="inside_task":return hint
	if stage=="micro" and (not snapshot or absf(theta-snapshot.theta)>1e-9):return hint
	var gap:=pair_phase_deg()
	var relation:="接近反相" if gap>=160. else "接近同相" if gap<=45. else "有相位差"
	return "第 1、%d 层%s（%.1f°）。按住逐层显示。"%[other_layer,relation,gap]

func _init():
	reset()

func reset():
	safety.reset()
	powder=preload("res://experiment/Powder.gd").new()
	first_run={}
	if guide.active:guide.begin(self)
	reset_lesson()
	study=Study.new()
	tasks=Tasks.new()
	theta=18.
	d=Diffraction.SPACING
	n=N
	wavelength=LAMBDA
	sample="A"
	best=reading()
	best.make_read_only()
	stage="bench"
	spans={"A":[[18.,18.]],"B":[]}
	events=[]
	attempts=[]
	peak={}
	dark={}
	peak_b={}
	hold={}
	near_control=""
	restored={}
	snapshot={}
	k=2
	hover=0
	point=0
	ghost=false
	frozen=false
	return_started=false
	observed_dark=false
	compare9=false
	slow=false
	show_planes=true
	highlight_symbol=""
	entry=""
	prediction=""
	history=-1
	say("抓住手轮，寻找信号最强的位置。")

static func deg(angle:float)->String:
	return "%.2f°" % angle

static func pct(value:float)->String:
	if value>1e-13 and value<.01:return "<0.01%"
	return "%.3f%%" % value if value>=98.0 else "%.2f%%" % value

static func phase(t:float,spacing:float,lambda_nm:float=LAMBDA)->float:
	return Diffraction.phase(t,spacing,lambda_nm)

static func intensity(t:float,spacing:float=.2,lambda_nm:float=LAMBDA,layers:int=N)->float:
	return Diffraction.intensity(t,spacing,lambda_nm,layers)

static func chain(t:float,spacing:float,count:int=N,lambda_nm:float=LAMBDA)->Array:
	return Diffraction.chain(t,spacing,count,lambda_nm)

static func samples(segment:Array,spacing:float,lambda_nm:float=LAMBDA,layers:int=N)->Array:
	return Diffraction.samples(segment,spacing,lambda_nm,layers)

func say(msg:String):
	hint=msg
	revision+=1

func reading()->Dictionary:
	return {"sample":sample,"theta":theta,"arm":arm,"intensity":signal_value,"d":d,"wavelength":wavelength,"n":n}

func record(lo:float,hi:float):
	var segs=spans[sample]
	segs.append([minf(lo,hi),maxf(lo,hi)])
	segs.sort_custom(func(a,b):return a[0]<b[0])
	var out=[]
	for seg in segs:
		if not out.is_empty() and seg[0]<=out[-1][1]+1e-12:
			out[-1][1]=maxf(out[-1][1],seg[1])
		else:
			out.append(seg.duplicate())
	spans[sample]=out

func adjust(target:float,source:String="wheel")->bool:
	if not can_turn or not is_finite(target):return false
	var prev=theta
	theta=clampf(target,15.,27.)
	if prev==theta:return false
	if guide.active:
		guide.touch()
		guide.fail_clear()
	if stage=="task":
		if tasks.code in ["darks","unknown"]:
			record(prev,theta)
			if not best or signal_value>best.intensity:best=reading()
		events.append([stage,source,prev,theta])
		tasks.adjusted(self)
		return true
	if at_bench:
		record(prev,theta)
		if not best or signal_value>best.intensity:
			best=reading()
			best.make_read_only()
		if stage=="explore":
			if not study.current().peak:
				hint="达到 99%，松开手轮后标记亮峰。" if signal_value>=99. else "比较目前信号和已测最高，微调至 99% 以上。"
			else:hint="扫过峰两侧的半高位置，或标记右侧第一暗点。"
		elif sample=="B" or not peak:
			if signal_value>=99.:
				hint="已达到 99%。松手后可标记 B 峰。" if sample=="B" else "已达到 99%。比较峰顶附近读数，松手后标记亮峰。"
			elif best.intensity>=94. and theta>best.theta:
				hint="已越过较强信号。反转大轮，再用小轮微调。"
			else:
				hint="比较当前信号和已测最高，微调到 99% 以上。"
		elif not dark:
			hint="增大角度，寻找紧邻亮峰的第一个谷底。"
	events.append([stage,source,prev,theta])
	if stage in ["explore","bscan"]:study.stash(self)
	if stage=="explore_micro":
		hint="金色波取第 1、%d 层，完整信号计入 %d 层。"%[other_layer,n] if lesson=="pair" else "金色波取前 %d 层，完整信号计入 %d 层。"%[k,n]
	if stage=="micro":
		if not observed_dark:
			_observe_or_prompt()
		elif source in ["wheel","fine","step"]:
			if theta<prev:return_started=true
			if return_started and signal_value>=99.:
				# A5 对所有输入先显示实时结果，只有手轮的有效释放事件能提交。
				if not guide.active:_record_restore()
			elif restored:
				restored={}
				say("已离开峰顶。回转一点，让箭头再次同向。")
		else:
			_clear_observation()
			_observe_or_prompt()
	revision+=1
	return true

func _record_restore():
	if not restored:say("光强已恢复至 99% 以上。")
	restored=reading()
	restored.make_read_only()

func step(signum:int)->bool:
	return not hold and absi(signum)==1 and adjust(theta+signum*.01,"step")

# 轮轴局部坐标为米，+Z 向外。握持预告和实际抓取共用相同的几何判定。
static func can_grab(control:String,x:float,y:float,z:float)->bool:
	if not is_finite(x+y+z):return false
	var r=sqrt(x*x+y*y)
	if control=="fine":return z>=-.023 and z<=.082 and r>=.014 and r<=.071
	return control=="wheel" and z>=-.040 and z<=.105 and r>=.106 and r<=.179

func ready_control(value:String):
	if near_control!=value:
		near_control=value
		revision+=1

# 两个追踪位置的连线若穿过轴心，无法判定使用者想往哪个方向转。
# 轮毂半径取自原 OBJ，旋钮中心帽半径取自 instrument.gd。
static func crosses_hub(g:Dictionary,x:float,y:float,fine:bool)->bool:
	var dx:float=x-g.x
	var dy:float=y-g.y
	var chord_sq=dx*dx+dy*dy
	if chord_sq<1e-14:return false
	var f=clampf(-(g.x*dx+g.y*dy)/chord_sq,0.,1.)
	var nx:float=g.x+dx*f
	var ny:float=g.y+dy*f
	var hub=.012 if fine else .0385
	return nx*nx+ny*ny<hub*hub

# 所有手柄与桌面模拟共用这一入口。
func drive(event:String,hand:String,xyz:Array=[0.,0.,0.],control:String="wheel")->bool:
	if event in ["lost","release"]:
		if hold.get("hand")==hand:release(event=="release")
		return false
	var x:float=xyz[0]
	var y:float=xyz[1]
	var z:float=xyz[2]
	var r=sqrt(x*x+y*y)
	var a=atan2(x,y)
	if not is_finite(r+z):
		if hold.get("hand")==hand:release()
		return false
	if event=="grab":
		if hold or not can_turn or hand not in ["L","R","mouse"] or not can_grab(control,x,y,z):return false
		near_control=""
		hold={"hand":hand,"control":control,"angle":a,"x":x,"y":y,"ratio":fine_ratio if control=="fine" else Config.COARSE_RATIO}
		revision+=1
		return true
	if event!="move" or hold.get("hand")!=hand:return false
	var fine=hold.control=="fine"
	var behind=z<(-.0265 if fine else -.050)
	if behind or z>(.125 if fine else .17) or r>(.16 if fine else .315):
		release()
		return false
	# 小轮在轮心附近的极角不稳定。保留抓取，离开内圈后用当前点重新定零。
	if fine:
		if r<.014 or (hold.get("hub",false) and r<.018):
			hold.hub=true
			return false
		if hold.get("hub",false) or crosses_hub(hold,x,y,true):
			hold.merge({"hub":false,"angle":a,"x":x,"y":y},true)
			return false
	elif r<.046 or crosses_hub(hold,x,y,false):
		release()
		return false
	var last=hold.angle
	hold.angle=a
	hold.x=x
	hold.y=y
	return adjust(theta+rad_to_deg(atan2(sin(a-last),cos(a-last)))/hold.ratio,hold.control)

func release(commit:=false):
	if not hold:return
	hold={}
	if guide.active and guide.step=="restore" and observed_dark and return_started and signal_value>=99.:
		# 失焦、越界、穿过轮心、丢追踪都不算使用者主动确认。允许在原角度重新抓取松手。
		if commit:_record_restore()
		else:restored={}
	revision+=1

func mark(kind:String)->bool:
	if not guide.allowed(self,kind) or not at_bench or hold or kind not in ["peak","dark"] or (stage=="bscan" and kind=="dark"):return false
	if stage=="explore":return study.mark(self,kind)
	var bright=kind=="peak"
	var ok=signal_value>=99. if bright else (not peak.is_empty() and absf(theta-DARK)<=.04 and signal_value<=.1)
	var reason=("亮峰已记录" if ok else "前后各转一点，比较三个读数。") if bright else ("先标记亮峰，再找右侧的第一个暗点。" if not peak else ("暗点已记录" if ok else "请从亮峰向右找第一个谷底。"))
	var item=reading()
	item.merge({"kind":kind,"ok":ok,"reason":reason})
	item.make_read_only()
	attempts.append(item)
	history=attempts.size()-1
	if ok and sample=="B":
		peak_b=item
		study.current().peak=item
		study.stash(self)
		stage="bresult"
		say("比较两个峰在探测臂角坐标上的位置。")
	elif ok and bright:
		peak=item
		dark={}
		_clear_observation()
		snapshot={}
		say("亮峰已记录。各层散射波几乎同相增强。")
	elif ok:
		dark=item
		_clear_observation()
		snapshot={}
		say("已记录暗点，进入晶体找原因。")
	else:
		say("已保留本次尝试。"+reason)
	return ok

func recall(i:int)->bool:
	if i<0 or i>=attempts.size() or not at_bench or attempts[i].sample!=sample:return false
	var m=attempts[i]
	release()
	theta=m.theta
	history=i
	record(theta,theta)
	say("回看 %d  ·  %s  %s   %s" % [i+1,"已通过" if m.ok else "未通过",deg(theta),pct(m.intensity)])
	return true

func browse(direction:int):
	var ids=[]
	for i in attempts.size():
		if attempts[i].sample==sample:ids.append(i)
	if ids:recall(ids[posmod(ids.find(history)+direction,ids.size())])

func pair():
	if not dark or stage!="bench" or hold:return
	stage="pair"
	point=0
	theta=dark.theta
	say("两点读数保留了你手动停下的位置。")

func enter(fly:bool=false)->bool:
	if not guide.allowed(self,"fly") or not dark or stage not in ["bench","pair"] or hold:return false
	snapshot=dark.duplicate()
	snapshot.make_read_only()
	_clear_observation()
	theta=dark.theta
	ghost=false
	frozen=false
	compare9=false
	slow=false
	show_planes=true
	highlight_symbol=""
	hover=0
	k=2
	point=0
	entry="fly" if fly else "fade"
	stage="flight"
	say("已回到你的暗点。准备观察两条散射路径。")
	return true

func arrive():
	if stage!="flight":return
	reset_lesson()
	theta=snapshot.theta
	k=2
	stage="micro"
	point=1 if guide.active else 0
	if guide.active:guide.poll(self)
	else:_observe_or_prompt()

func _clear_observation():
	observed_dark=false
	return_started=false
	restored={}

func _observe_or_prompt():
	if not snapshot or absf(theta-snapshot.theta)>1e-9:
		say("已离开暗点。点「回到我的暗点」，再看 16 层相消。")
	elif k==n:
		observed_dark=true
		say("反转大轮，接近峰顶再微调至 99%。")
	elif k==2:
		say("按住逐层显示，观察相位差怎样累积。")
	else:
		say("继续揭示。已显示层的波相加，探测器始终计入 16 层。")

func return_dark()->bool:
	if stage=="explore_micro" and snapshot:
		release()
		theta=snapshot.theta
		say("已回到本组进入晶格时的读数。")
		return true
	if stage!="micro" or not snapshot or (guide.active and guide.step!="restore"):return false
	release()
	theta=snapshot.theta
	_clear_observation()
	_observe_or_prompt()
	return true

func reveal(amount:int):
	if not microscopic or stage=="inside_task" or (guide.active and (not guide.allowed(self,"reveal") or amount!=1)):return
	var next:=clampi(k+amount,2,n)
	if next==k:return
	lesson="chain"
	propagation=false
	k=next
	if hover>k:hover=0
	if stage=="explore_micro":
		if k<n:ghost=false
		say("显示前 %d 层，完整强度始终按 %d 层计算。"%[k,n])
		return
	if k<n:
		ghost=false
		_clear_observation()
	_observe_or_prompt()

func display_layer(index:int)->bool:
	if index<1 or index>n:return false
	if propagation:return index<=2
	if microscopic and lesson=="pair":return index==1 or index==other_layer
	return index<=k

func point_at(index:int):
	var i=index if microscopic and display_layer(index) else 0
	if hover!=i:
		hover=i
		revision+=1

func result():
	if not guide.allowed(self,"result") or not observed_dark or not restored or stage!="micro" or k!=n or theta!=restored.theta or signal_value<99.:return
	release()
	point=0
	stage="closing" if guide.active else "result"
	if guide.active:guide.go(self,"power_off")
	else:study.save_main(self)
	say("亮峰时各层同向。暗点时，16 层的贡献接近相消。")

func preview(spacing:float):
	if stage not in ["result","spacing","select"] or not is_finite(spacing) or not study.unlocked():return
	if stage!="spacing":
		study.restore(self)
		k=2
	stage="spacing"
	theta=restored.theta
	d=clampf(spacing,.2,.24)
	say("沿法线拉开晶面。预览时角度不变，扫描曲线暂停记录。")

func confirm():
	if stage!="spacing" or d<.24-1e-9:return
	d=.24
	sample="B"
	best=reading()
	best.make_read_only()
	stage="predict"
	say("间距增大后，新峰会在哪边？可以先预测，也可直接测量。")

func predict(side:String):
	if stage!="predict" or side not in ["左","右",""]:return
	prediction=side
	if not study.select(self,"d",.24,false,true):return
	say(("你的预测是向"+side+"移。" if side else "")+"转动手轮，找到 B 的亮峰。")

func bench():
	if stage=="explore_micro":
		study.leave(self)
		return
	if stage not in ["micro","flight","result","pair"]:return
	release()
	stage="bench"
	point=0
	theta=dark.theta
	hover=0
	_clear_observation()
	highlight_symbol=""
	say("已返回你的暗点。可重新测量或再次进入。")

func menu_explore()->bool:
	if not study.restore(self):return false
	stage="select"
	say("仅改变一个实验条件。各组自动保留本次测量。")
	return true

func choose(family:String, index:int, fresh:=false)->bool:
	if not family in Study.FAMILIES or index<0 or index>=Study.VALUES[family].size():return false
	return study.select(self,family,Study.VALUES[family][index],fresh)

func compare_groups():
	if stage!="explore" or hold:return
	study.stash(self)
	study.comparing=true
	stage="compare"
	say("实线按各自的峰高归一化，仅显示实际扫描区间。")

func return_group(fresh:=false):
	if stage not in ["compare","explore","explore_micro","bresult"]:return
	var g=study.current()
	if g:study.select(self,g.family,g.preset,fresh)
