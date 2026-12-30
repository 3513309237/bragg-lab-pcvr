extends SceneTree
const Preview=preload("res://experiment/Preview.gd")
const Report=preload("res://experiment/Report.gd")
const Wave=preload("res://physics/WaveFrame.gd")
var checks=0
var failures=[]
func check(ok,description):
	checks+=1
	if not ok:failures.append(description)

func _initialize():
	var expected={
		"room":["bench","open"],"peak":["pair","pair"],"fly":["flight","flight"],
		"pair":["micro","path"],"chain":["micro","sweep"],"darks":["inside_task","task"],
		"unknown":["task","open"],"scan":["task","task"],"count":["task","task"],
		"front":["bench","front"],"load":["bench","open"],"vertical":["bench","peak"],
		"overview":["micro","path"],"restore":["micro","restore"],"closing":["closing","power_off"],
		"powder":["powder","powder"],"match":["powder","powder"],"report":["result","report"]}
	var student=Preview.Lab.new()
	student.guide.begin(student)
	check(Preview.CHOICES.size()==expected.size(),"完整目录")
	var keys=[]
	for row in Preview.CHOICES:
		var key=row[2]
		check(not key in keys and expected.has(key),"目录索引 "+key)
		keys.append(key)
		check(not Preview.prepare(student,key),"拒绝改写学生 "+key)
		var s=Preview.session()
		check(Preview.prepare(s,key),"构造 "+key)
		check(s.guide.active and s.preview_mode,"引导与标记 "+key)
		check([s.stage,s.guide.step]==expected[key],"入口阶段 "+key+" "+s.stage+" "+s.guide.step)
		check(Report.text(s,"预览")=="","禁止保存 "+key)
		check(not s.guide.allowed(s,"saveReport") and s.guide.allowed(s,"previewMenu"),"示例数据的操作权限 "+key)
		check(not s.hold and not s.scrubbing and not s.safety.door_owner and not s.safety.carrier,"无悬挂操作 "+key)
		if key in ["room","front","load","darks","unknown","scan","count","powder","match","report"]:
			check(not s.safety.powered and s.safety.closed() and s.safety.location=="rack","关闭安全 "+key)
		else:
			check(s.safety.powered and s.safety.seated and s.safety.closed(),"已装样 "+key)
			check(not s.safety.grasp_door("R"),"开门联锁 "+key)
		if key in ["darks","unknown","scan","count"]:
			check(s.study.unlocked() and s.guide.safety_log.size()==4 and s.guide.safety_log[0].returned,"收尾 "+key)
			check(s.tasks.code==key and s.tasks.visits.size()==1,"任务隔离 "+key)
		elif key=="report":check(s.study.unlocked() and s.powder.phase=="identified" and s.guide.finished,"双实验报告")
		else:check(not s.study.unlocked(),"未提前解锁 "+key)
		if key=="peak":
			check(s.theta==s.peak.theta and s.signal_value>=99. and absf(s.dark.intensity-.00903864664)<1.e-7 and not s.can_turn,"亮暗对照")
		if key=="fly":
			check(s.entry=="fly" and s.theta==s.dark.theta,"测量入射")
			s.arrive()
			s.guide.poll(s)
			check(s.point==1 and s.guide.step=="path","抵达初始位置")
		if key=="overview":check(s.point==1 and s.propagation,"总览")
		if key=="pair":
			var v=Wave.measure(s,Wave.seek(.53,Wave.REFERENCE_DISTANCE,s.wavelength),Wave.REFERENCE_DISTANCE)
			check(s.point==1 and not s.frozen and not s.guide.can_scrub(s) and not s.can_turn,"自动演示两列波")
			check(absf(v.u-.53)<.000001 and absf(v.sum)>1.9,"瞬时振动")
		if key=="match":check(s.powder.phase=="compare" and s.powder.scans.size()==3,"三谱对照")
		if key=="pair":check(s.tour.cue=="intro","布拉格预读")
		if key=="chain":check(s.tour.cue=="launch" and s.k==16 and s.point==2 and not s.guide.allowed(s,"reveal") and not s.guide.can_scrub(s),"全层慢放")
		if key=="restore":
			check(s.observed_dark and s.k==16 and not s.restored and s.can_turn,"暗点观察")
			s.drive("grab","R",[0.,.15,0.])
			check(s.adjust(22.64,"wheel"),"亲手复亮")
			s.drive("release","R")
			s.guide.poll(s)
			check(s.guide.allowed(s,"result"),"原理确认")
		if key=="closing":check(s.restored.intensity>=99. and s.safety.powered,"等待主动关机")
		if key=="darks":check(s.point==2 and s.k==16 and s.tasks.marks[1].theta==25.67,"两个暗点")
		if key=="unknown":check(s.safety.unknown and s.tasks.loaded<0 and not s.tasks.visible_signal(),"未知样品未装")
		if key=="scan":check(s.tasks.runs.is_empty() and not s.can_turn,"等待扫描")
		if key=="count":check(s.tasks.seed_source.seed==571142 and s.tasks.counts.is_empty(),"独立种子")
		var clean=Preview.session()
		check(clean!=s and clean.guide.step=="front" and not clean.study.unlocked() and clean.tasks.visits.is_empty() and clean.safety.location=="rack" and clean.attempts.is_empty(),"再次进入 "+key)
	check(not Preview.prepare(Preview.session(),"missing"),"拒绝未知入口")
	check(not student.guide.allowed(student,"previewMenu"),"正式模式没有预览入口")
	check(student.guide.step=="front" and not student.preview_mode and not student.study.unlocked() and student.attempts.is_empty(),"学生初态不变")
	print(JSON.stringify({"checks":checks,"failed":failures,"entries":keys}))
	quit(int(not failures.is_empty()))
