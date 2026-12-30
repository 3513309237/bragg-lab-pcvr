extends RefCounted
## 单一教学进度。操作许可、手轮、右板和报告共用此状态。
const CHAPTERS=["准备实验","测量亮暗","布拉格方程","跟随波峰","手动复亮","安全收尾","个人报告","自由探索"]
# 章节、标题、当前操作、回看摘要、唯一推进动作、按钮文案。
const POWDER_CHAPTERS=["测量石英","测量方解石","测量样品 X","对照三份图谱","鉴别未知样品"]
const CARDS={
	"interlude":[5,"实验一完成","不同晶体的晶面间距组合不同。比较衍射峰，就能寻找未知样品中的晶相。","实验一的三次读数已保存。","startPowder","开始实验二"],
	"powder":[0,"鉴别未知白色粉末","根据衍射图谱判断样品 X 中有哪些晶相。","实验二 · XRD 物相鉴别","",""],
	"front":[0,"确认正前方","自然站立，平视舒适的方向。","已校准正前方。","confirmFront","确认正前方"],
	"safety":[0,"实验安全须知","请先阅读防护与联锁说明。","装样关门后才可开启射线。","acceptSafety","我已了解，开始实验"],
	"open":[0,"拉开防护门","抓住把手向右拉，松手让门滑到位。","门完全打开后才能取样。","",""],
	"pick":[0,"拿起样品 A","抓住左侧样品架上发光的样品。","只拿一块样品。","",""],
	"load":[0,"放入中央槽","把样品移到发光的装样槽，松手。","托架会自动送入样品。","",""],
	"close":[0,"关闭防护门","抓住把手向左拉，松手让门滑到位。","防护门关闭后才可开启射线。","",""],
	"power":[0,"开启射线","按仪器上的红色 Power On。","出束时防护门自动锁定。","",""],
	"peak":[1,"找到最亮的位置","转动大轮寻找亮峰，用小轮微调。","相对光强达到 99% 后可标记亮峰。","peak","标记亮峰"],
	"peak_reason":[1,"光斑达到最亮","各层散射波的波峰几乎对齐，叠加后振幅最大，光强也最大。","各层散射波几乎同相，叠加后光强最大。","findDark","继续"],
	"dark":[1,"找到第一个暗点","继续增大角度 θ，用小轮微调到第一个谷底。","记录紧邻亮峰的第一个暗点。","dark","标记暗点"],
	"pair":[1,"光斑由亮变暗","角度改变了各层散射波的光程差，波叠加后几乎相互抵消。","转动晶体改变了光程差，光斑变暗。","fly","继续"],
	"flight":[2,"沿光束进入晶体","看前方逐渐显现的晶面。","有色光束代表不可见的 X 射线。","skip","跳过穿梭"],
	"path":[2,"观察两列波相加","同一时刻，青色波和紫色波的振动相加，得到金色波。","来自相邻晶面的两列波在同一时刻相加。","screenSite","继续"],
	"sweep":[3,"观察波峰逐层错开","从亮峰转到暗点，观察 16 列反射波上的发光波峰。","转动晶体时，各层波峰逐渐错开。","",""],
	"cancelled":[3,"光斑变暗的原因","转动晶体改变了相邻两层的光程差。波峰逐层错开，16 层波叠加后几乎抵消。","光程差改变，16 层散射波几乎相互抵消。","beginRestore","继续"],
	"restore":[4,"让光斑重新亮起","减小角度 θ，用微调轮让光屏重新变亮。","16 层的波峰逐渐对齐。","",""],
	"restored":[4,"光斑重新变亮","相邻晶面的光程差重新接近一个波长，各层散射波再次同相增强。","光程差接近一个波长，各层同相增强。","result","返回实验室"],
	"power_off":[5,"关闭射线","按仪器上的绿色 Power Off。","警示灯熄灭后才能开门。","",""],
	"unlock":[5,"拉开防护门","抓住把手向右拉，松手让门滑到位。","托架自动将样品送到前方。","",""],
	"remove":[5,"取出样品","抓住托架送出的样品。","取样时保持射线关闭。","",""],
	"return":[5,"归还样品","放回左侧样品架的原位，松手。","按对应编号归还样品。","",""],
	"empty":[5,"关好空柜门","抓住把手向左拉，松手关门。","样品归还后，关紧空柜门。","",""],
	"report":[6,"实验完成","测量结果已显示在左侧。","已关闭射线、归还样品并关好柜门。","study","自由探索"],
	"select":[7,"自由探索","一次只改变一个实验条件。","七项任务独立记录。","",""],
	"task":[7,"研究任务","一次只调节一个条件。","保留实际测得的数据。","",""]
}
const PHYSICAL=["open","pick","load","close","power","power_off","unlock","remove","return","empty"]
const MEASURING=["peak","peak_reason","dark","pair"]
const MICRO=["path","sweep","cancelled","restore","restored"]
var active=false
var step="front"
var history=[]
var resume_step=""
var finished=false
var summary_page:=0
var unknown_finishing=false
var time_touched=false
var notice=""
var last_safety=-1
var last_activity=0
var idle=false
var label_time=-1.
var stage_since=0
var safety_log=[]
var quality_note=""
var failed_attempt=false

func begin(s):
	active=true
	step="front"
	history.clear()
	resume_step=""
	finished=false
	summary_page=0
	unknown_finishing=false
	safety_log.clear()
	last_safety=-1
	failed_attempt=false
	time_touched=false
	notice=""
	touch()
	s.revision+=1

func touch():
	last_activity=Time.get_ticks_msec()
	idle=false

func current(s)->Array:
	var a=CARDS[step].duplicate()
	if step=="interlude":
		if summary_page==0:
			return [5,"为什么会出现亮峰？","相邻晶面的光程差接近一个波长，16 层散射波几乎同相。","各层波峰对齐，光斑最亮。","nextSummary","继续"]
		return [5,"为什么只转一点就会变暗？","相邻层的相位差逐层累积，使各层波几乎抵消。反转晶体后，波峰再次对齐。","光程差改变，16 层波先相消又恢复增强。","startPowder","开始实验二"]
	if step in ["path","sweep","cancelled"]:
		var caption=s.tour.caption(s)
		a[1]=caption[0]
		a[2]="".join(caption.slice(1))
		a[3]=a[2]
		a[4]=s.tour.action_id()
		a[5]=s.tour.action_label()
	if s.stage=="powder":
		a[0]=powder_page(s)
		if step=="powder":
			var card=powder_card(s)
			a[1]=card[0]
			a[2]="".join(card[1])
			a[3]=a[2]
			a[4]=card[2]
			a[5]=card[3]
		else:
			var p=s.powder
			var name="样品 X" if p.round_index==2 else p.sample_name()
			match step:
				"pick":
					a[1]="拿起"+name
					a[2]="抓住架上发光的"+name+"。"
				"power":
					a[1]=("继续扫描" if p.progress>0. else "扫描")+name
					a[2]="按红色 Power On 自动续扫。" if p.progress>0. else "按红色 Power On 即开始扫描。"
				"power_off":
					a[1]="扫描完成，请关闭射线"
					a[2]="按绿色 Power Off，等警示灯熄灭。"
				"remove":a[1]="取出"+name
				"return":a[1]="归还"+name
			a[3]=name+" · "+a[2]
	if s.crest_only and step=="restored":
		a[4]="restartCrest"
		a[5]="再体验一次"
	if s.safety.unknown and step in PHYSICAL:
		a[0]=7
		if step=="pick":
			a[1]="选取一块编号样品"
			a[2]="从样品架抓取 U-01、U-02 或 U-03。"
		elif step=="power_off":a[2]="核对完毕，按绿色按钮关闭射线。"
	if step in ["open","close","unlock","empty"]:
		if s.safety.door_moving():
			a[1]="正在开门" if s.safety.assist_direction()>0. else "正在关门"
			a[2]="等防护门停稳。"
		elif s.safety.door_owner:
			if s.safety.assist_direction()!=0. or s.safety.door==(1. if step in ["open","unlock"] else 0.):
				a[2]="松开把手，让防护门停稳。"
			else:a[2]="继续向右拉。" if step in ["open","unlock"] else "继续向左拉。"
	if step=="close" and not s.safety.seated:
		a[1]="正在送样"
		a[2]="等托架将样品送到中央。"
	if step=="remove" and s.safety.carrier_position>0.:
		a[1]="正在退样"
		a[2]="等托架移到前方。"
	if step=="peak" and s.best and s.best.intensity>85. and s.theta>s.best.theta and s.signal_value<99.:
		a[2]="已越过亮峰，反向微调到最亮。"
	if step=="dark" and s.theta>s.DARK+.04:a[2]="已越过第一个暗点，反向微调。"
	if step=="restore" and s.signal_value>=99.:
		a[2]="已达到亮峰，松开手轮。" if s.hold else "重新抓住手轮，再松手确认。"
	return a

func go(s,next:String):
	if not CARDS.has(next) or next==step:return
	var old=step
	if old!="front":
		history.append({"step":old,"title":current(s)[1],"observation":current(s)[3],"theta":s.theta if s.safety.powered else null})
	step=next
	stage_since=Time.get_ticks_msec()
	fail_clear()
	if next=="path":time_touched=false
	touch()
	s.revision+=1

func fail_clear():
	notice=""
	failed_attempt=false

func fail(s,reason:String):
	notice=reason
	failed_attempt=true
	s.revision+=1

func can_angle(s)->bool:
	if not active:return true
	if step=="task":
		return s.stage=="task" and (s.tasks.code!="unknown" or s.safety.powered) and not s.tasks.locked()
	if not s.safety.powered:return false
	return (step in ["peak","dark"] and s.stage=="bench") or (step=="restore" and s.point==2 and s.stage=="micro")

func can_scrub(s)->bool:
	if not s.microscopic or s.point!=2:return false
	if step=="task":return s.tasks.has_method("can_scrub") and s.tasks.can_scrub(s)
	return false

func instrument_enabled(s)->bool:
	if not active or s.microscopic or s.stage=="flight":return false
	return step in PHYSICAL or (s.safety.powered and (step in MEASURING or step in ["task","powder"]))

func simulation(s)->bool:
	return s.tasks.active(s) and s.tasks.code!="unknown"

func allowed(s,id:String)->bool:
	if id=="previewMenu":return s.preview_mode and not s.crest_only
	if id=="saveReport":return not s.preview_mode and s.study.unlocked() and not s.safety.unknown
	if not active:return true
	if id=="confirmFront":return step=="front"
	if step=="front":return false
	if step=="flight":return id=="skip"
	if id in ["guide","review","reviewPrev","reviewNext","tools","settings","sound","hands","diag","height","defaults","nearPanel","farPanel","tiltUp","tiltDown","quality0","quality1","quality2","roomMore","roomLess","fxMore","fxLess","eduMore","eduLess","mute","volUp","volDown","align","closeMenu","bestView","recall","roam","boardReset","boardFold","formula","readings","details","cutaway","viewLog","settingsBack"]:return true
	if id=="reset" or id=="requestReset":return step in ["report","select"]
	if id=="end":return step=="report" or (s.crest_only and step=="restored")
	if id in ["nextSummary","startPowder"]:
		return step=="interlude" and s.stage=="interlude" and summary_page==int(id=="startPowder") and not s.first_run.is_empty() and stowed(s)
	if id.begins_with("powder"):
		if s.stage!="powder" or step!="powder" or not s.powder.allowed(id):return false
		if id=="powderReport":return stowed(s) and not s.first_run.is_empty() and _all_stowed(s)
		return true
	if id in ["locations","teleport","land","planes"] or id.begins_with("site_"):return s.stage=="inside_task"
	if id=="pauseSweep":return step=="sweep" and s.tour.timed()
	if id=="replaySweep":return step in ["path","sweep","cancelled"] and s.tour.RESTART.has(s.tour.cue)
	if id in ["nextCue","skipRide","screenSite","beginRestore"] and step in ["path","sweep","cancelled"]:
		return s.tour.action_id()==id
	if id=="autoTurn":return step in ["path","sweep","cancelled"] and not s.tour.is_overhead()
	if id=="fineRatio":return not s.hold and step not in ["front","flight"]
	if id=="pausePair":return step=="path" and s.tour.timed()
	if id in ["zoomPlus","zoomMinus","zoomReset"]:
		return s.microscopic and (step in MICRO or s.point in [1,3,4]) and s.tour.cue not in ["launch","ride"]
	if id in ["plus","minus"]:return can_angle(s)
	if id in ["freeze","slow","timeline","jumpTime"]:return can_scrub(s)
	if id=="remeasure":return step in ["dark","pair"] and s.safety.powered
	if id in ["study","mainReport"]:return s.study.unlocked() and not s.safety.unknown
	if id.begins_with("task_"):return step=="select" and s.study.unlocked()
	if id.begins_with("do_"):return step=="task" and (s.tasks.code!="unknown" or s.safety.powered)
	if id=="finishUnknown":return step=="task" and s.safety.unknown and s.tasks.calc=="answer"
	if id=="enter":return false
	if id=="demoDark" or id=="demoPeak":return s.preview_mode and step=="pair"
	if id=="screenSite" and step=="task" and s.stage=="inside_task":return true
	if current(s)[4]!=id or id=="":return false
	if id=="result":return not s.crest_only and not s.restored.is_empty() and s.observed_dark and s.signal_value>=99.
	return true

func poll(s):
	if not active:return
	var a=s.safety
	if s.stage=="micro" and step=="flight":
		s.point=1
		s.propagation=true
		go(s,"path")
		s.tour.set_cue(s,"intro")
	if step=="restore" and not s.hold and s.restored and s.signal_value>=99. and s.observed_dark:
		go(s,"restored")
		s.tour.set_cue(s,"restored")
	if a.revision!=last_safety:
		last_safety=a.revision
		if a.message:
			fail(s,a.message)
		else:fail_clear()
		touch()
		s.revision+=1
		if step in PHYSICAL or step=="powder" or ((step in MEASURING or step=="task") and not a.powered and not simulation(s)):
			reconcile(s)
	if not idle and Time.get_ticks_msec()-last_activity>12500:
		idle=true
		s.revision+=1

func reconcile(s):
	var a=s.safety
	var before=step
	var powder=s.stage=="powder"
	if powder and not a.powered and s.powder.powered:
		s.powder.power_off()
		s.sync_powder()
		if s.powder.phase=="load":
			go(s,"power")
	if (step in MEASURING or step=="task") and not a.powered and not simulation(s):
		s.release()
		if s.tasks.active(s):s.tasks.interrupt(s)
		# 已核对编号样品后直接按实体关机键，和先点「开始安全收尾」走同一条退样路径。
		if step=="task" and a.unknown and s.tasks.code=="unknown" and s.tasks.calc=="answer":
			resume_step=""
			unknown_finishing=true
			go(s,"unlock")
		else:
			resume_step=step
			go(s,"power")
	if step in ["power_off","unlock","remove","return","empty"]:
		if a.powered:go(s,"power_off")
		elif a.returned and a.location=="rack":
			var row={"sample":s.sample,"unknown":a.unknown,"on":a.on_count,"off":a.off_count,
				"returned":a.returned,"shut":a.closed(),"carrier_home":a.carrier_position==0.}
			if powder:
				var last=s.powder.round_index==2
				if last and not a.closed():
					go(s,"empty")
				elif a.returned_safely() and a.required_id==s.powder.rack_id() and s.powder.returned(row):
					safety_log.append(row)
					if last:
						go(s,"powder")
					else:
						s.sample=s.powder.sample_name()
						if not a.next_specimen(s.powder.rack_id(),s.sample):
							fail(s,"请确认托架已退回，上一份样品已归架。")
							return
						go(s,"pick" if a.opened() else "open")
					s.sync_powder()
			elif a.closed():
				safety_log.append(row)
				if a.unknown:
					s.tasks.leave(s)
					a.reset()
					s.menu_explore()
					unknown_finishing=false
					go(s,"select")
				else:
					s.first_run=s.study.snapshot_main(s)
					s.stage="interlude"
					go(s,"interlude")
			else:go(s,"empty")
		elif a.location=="hand":go(s,"return")
		elif a.opened() and a.location=="slot":go(s,"remove")
		else:go(s,"unlock")
	elif step in ["pick","open","load","close","power"]:
		if a.powered:
			if a.unknown and s.tasks.loaded<0:s.tasks.loaded_unknown(s,a.sample_id)
			if powder:
				if s.powder.power_on():
					s.sync_powder()
					go(s,"powder")
			else:go(s,resume_step if resume_step else "task" if a.unknown else "peak")
			resume_step=""
		elif a.location=="rack":go(s,"pick" if a.opened() else "open")
		elif a.location=="hand":go(s,"load")
		elif a.location=="slot":go(s,"power" if a.closed() and a.seated else "close")
	if before!=step:touch()

func task_start(s,kind:String)->bool:
	if not allowed(s,"task_"+kind) or not s.tasks.start(s,kind):return false
	if kind=="unknown":
		s.safety.reset(true)
		resume_step=""
		go(s,"open")
	else:go(s,"task")
	return true

func conclude_unknown(s):
	if not allowed(s,"finishUnknown"):return
	unknown_finishing=true
	go(s,"power_off")

func to_report(s):
	if not allowed(s,"mainReport"):return
	if s.tasks.active(s):s.tasks.leave(s)
	s.study.restore(s)
	go(s,"report")

func to_menu(s):
	if not allowed(s,"study"):return
	if s.tasks.active(s):s.tasks.leave(s)
	if s.menu_explore():go(s,"select")

func mark(s,id:String)->bool:
	if not allowed(s,id):return false
	if not s.mark(id):
		fail(s,s.hint)
		return false
	if id=="dark":s.pair()
	go(s,"peak_reason" if id=="peak" else "pair")
	return true

func remeasure(s):
	if not allowed(s,"remeasure"):return
	s.stage="bench"
	s.peak={}
	s.dark={}
	s.snapshot={}
	s._clear_observation()
	go(s,"peak")
	s.say("已有标记保留在回看中。重新测量亮峰。")

func next_summary(s)->bool:
	if not allowed(s,"nextSummary"):return false
	summary_page=1
	touch()
	s.revision+=1
	return true

func stowed(s)->bool:
	var a=s.safety
	return not a.powered and a.closed() and a.returned and a.location=="rack" and not a.carrier

func _prepare_powder_bay(s):
	s.sample=s.powder.sample_name()
	s.safety.reset(false,s.powder.rack_id(),s.sample)

func _all_stowed(s)->bool:
	if safety_log.size()<4 or s.powder.scans.size()!=3:return false
	for i in 4:
		var row=safety_log[i]
		var expected="A" if i==0 else s.powder.SAMPLES[i-1]
		if row.sample!=expected or row.unknown or row.on<1 or row.on!=row.off or not row.returned or not row.get("carrier_home",false):return false
		if i in [0,3] and not row.shut:return false
		if i>0 and row!=s.powder.scans[i-1].get("safety",{}):return false
		if i>0 and s.powder.scans[i-1].sample!=expected:return false
	return true

func powder_page(s)->int:
	match s.powder.phase:
		"compare":return 3
		"answer","evidence","identified":return 4
	return s.powder.round_index

func powder_card(s)->Array:
	var p=s.powder
	match p.phase:
		"intro":return ["怎样辨认白色粉末？",["不同晶体的晶面间距组合不同，","会在不同角度产生衍射峰。","先测石英，再测方解石，最后测 X。","用前两份谱判断 X 中有哪些晶相。"],"powderStart","先测石英"]
		"scanning":
			var rows=[
				["光斑越亮，曲线就越高。","石英有多组间距不同的晶面，","粉末中的晶粒朝向也不同。","所以一种晶体也能产生多个峰。"],
				["看左板圈出的峰。","方解石的晶面间距组合和石英不同，","注意最强峰出现在什么角度。"],
				["看白色曲线上自动标出的峰。","这次测的是未知粉末 X。","收好样品后，用前两份图谱","对照这些峰的位置。"]]
			return ["观察衍射峰",rows[p.round_index],"",""]
		"unload":return ["扫描已完成",["请先关闭射线。"],"",""]
		"compare":return ["比较峰的位置",["三条曲线共用一条 2θ 横轴。","从石英和方解石的峰向下看，","X 在相同位置有没有峰？","比较多处峰位，峰高可以不同。"],"powderContinue","进行判断"]
		"answer":return ["X 中有哪些晶相？",["对照左侧三份图谱，","勾选有证据支持的晶相，可多选。"],"powderSubmit","提交判断"]
		"evidence":return ["X 含石英和方解石",["蓝线标出 X 与石英吻合的两处峰，","橙线标出 X 与方解石吻合的两处峰。","两份已知样品都有多个峰位与 X 吻合，","支持 X 中同时含有这两种晶相。","仅凭峰高不能推算质量分数或纯度。"],"powderContinue","继续"]
		"identified":return ["为什么只看到 11 个峰？",["石英有 5 个峰，方解石有 7 个峰。","在 39.4° 附近，两个峰相距约 0.054°。","本次模拟中，这两个峰合成一个，","所以 X 只有 11 个可见峰。","单看重叠处，无法区分两种晶相。"],"powderReport","查看实验报告"]
	return ["测量粉末",["按提示操作仪器。"],"",""]

func powder_action(s,id:String)->bool:
	if not allowed(s,id):return false
	var p=s.powder
	if id=="startPowder":
		resume_step=""
		p.reset()
		s.stage="powder"
		_prepare_powder_bay(s)
		s.sync_powder()
		go(s,"powder")
		return true
	if not id.begins_with("powder") or not p.act(id):return false
	fail_clear()
	touch()
	if id=="powderStart":go(s,"open")
	elif id=="powderReport":
		if p.record().is_empty():return false
		s.study.save_main(s)
		if not s.study.restore(s):return false
		finished=true
		go(s,"report")
		return true
	s.sync_powder()
	return true
