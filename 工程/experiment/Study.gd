extends RefCounted
## 会话级测量本。每个变量有独立的基准组，绝不把主实验的扫描区间当作新测量。
const Optics=preload("res://physics/diffraction.gd")
const FAMILIES=["d","wavelength","n"]
const TITLES={"d":"晶面间距","wavelength":"X 射线波长","n":"实际层数"}
const SYMBOLS={"d":"d","wavelength":"λ","n":"N"}
const VALUES={"d":[.200,.240],"wavelength":[.135,.154,.168],"n":[8.,16.,32.]}
const COLORS=[Color("07756f"), Color("c16614"), Color("6c50bd")]
var primary={}
var groups={}
var variable:=""
var key:=""
var overlay:=true
var comparing:=false
var previous_peak:={}
var previous_dark:={}

static func code(family:String, value:float)->String:
	if family=="d" and value==.24:return "B"
	return family+"_"+str(roundi(value*(1. if family=="n" else 1000.)))

static func unit(family:String, value:float)->String:
	return "%d 层"%int(value) if family=="n" else "%.3f nm"%value

func unlocked()->bool:
	return not primary.is_empty()

func current():
	return groups.get(key,{})

func snapshot_main(s)->Dictionary:
	var snapshot={"best":s.best,"history":s.history,"attempts":s.attempts,"events":s.events,
		"snapshot":s.snapshot,"peak":s.peak,"dark":s.dark,"restored":s.restored,"theta":s.theta,
		"spans":s.spans.A.duplicate(true),"entry":s.entry}
	snapshot.make_read_only()
	return snapshot

func save_main(s):
	if unlocked():return
	primary=s.first_run if s.first_run else snapshot_main(s)

func stash(s):
	if not key or key!=s.sample or not groups.has(key):return
	var g=groups[key]
	# 进入晶格只观察，不把微观调角补入实验台的扫描记录。
	if s.stage!="explore_micro":g.theta=s.theta
	g.best=s.best
	g.history=s.history
	g.attempts=s.attempts
	g.events=s.events
	g.spans=s.spans[key]

func restore(s)->bool:
	if not unlocked() or s.hold:return false
	stash(s)
	key=""
	variable=""
	comparing=false
	s.stage="result"
	s.sample="A"
	s.d=Optics.SPACING
	s.wavelength=Optics.LAMBDA
	s.n=Optics.N
	s.k=s.n
	s.theta=primary.theta
	s.best=primary.best
	s.history=primary.history
	s.attempts=primary.attempts
	s.events=primary.events
	s.snapshot=primary.snapshot
	s.peak=primary.peak
	s.dark=primary.dark
	s.restored=primary.restored
	s.observed_dark=true
	s.return_started=true
	s.point=0
	s.hover=0
	s.compare9=false
	s.frozen=false
	s.slow=false
	s.ghost=false
	s.highlight_symbol=""
	s.say("主实验记录已保留，可继续选择对照条件。")
	return true

func select(s,family:String,value:float,fresh:=false,legacy:=false)->bool:
	var params=Optics.preset(family,value)
	if not unlocked() or params.is_empty() or s.hold:return false
	stash(s)
	variable=family
	key=code(family,value)
	comparing=false
	s.d=params.d
	s.wavelength=params.wavelength
	s.n=params.n
	s.sample=key
	s.k=2
	s.point=0
	s.hover=0
	s.compare9=false
	s.frozen=false
	s.ghost=false
	s.slow=false
	s.highlight_symbol=""
	s.show_planes=true
	s.stage="bscan" if legacy else "explore"
	if fresh or not groups.has(key):
		s.theta=primary.restored.theta if legacy else 18.
		var first=s.reading()
		first.make_read_only()
		groups[key]={"key":key,"family":family,"preset":value,"settings":params,"theta":s.theta,"best":first,"spans":[[s.theta,s.theta]],"attempts":[],"events":[],"peak":{},"dark":{},"history":-1}
		if key=="B":s.peak_b={}
	var g=groups[key]
	s.theta=g.theta
	s.spans[key]=g.spans
	s.attempts=g.attempts
	s.events=g.events
	s.history=g.history
	s.best=g.best
	s.snapshot={}
	s.say("只改变%s，转动手轮扫描亮峰及两侧。"%TITLES[family])
	return true

func items()->Array:
	var rows=[]
	if variable.is_empty():return rows
	for i in VALUES[variable].size():
		var value=VALUES[variable][i]
		var id=code(variable,value)
		if groups.has(id) and (overlay or comparing or id==key):rows.append(groups[id])
	return rows

func color(g:Dictionary)->Color:
	return COLORS[VALUES[g.family].find(g.preset)]

func mark(s,kind:String)->bool:
	var g=groups[key]
	var ok=s.signal_value>=99. if kind=="peak" else (not g.peak.is_empty() and absf(s.theta-Optics.dark_angle(s.d,s.wavelength,s.n))<=.04 and s.signal_value<=.1)
	var msg="已标亮峰。继续增大角度，找右侧第一个谷底。" if ok else "本次未达 99%，试着回转，再微调。"
	if kind=="dark":
		msg="已标首暗点。进入晶格比较两层和全部晶面的波。" if ok else "先标亮峰，再找紧邻其右边的第一个暗点。"
	var point=s.reading()
	point.merge({"kind":kind,"ok":ok,"reason":msg})
	point.make_read_only()
	s.attempts.append(point)
	s.history=s.attempts.size()-1
	if ok:
		g[kind]=point
		if kind=="peak":
			g.dark={}
			if key=="B":s.peak_b=point
	stash(s)
	s.say(msg)
	return ok

func enter(s)->bool:
	if s.stage!="explore" or s.hold:return false
	stash(s)
	s.snapshot=s.reading()
	s.snapshot.make_read_only()
	s.reset_lesson()
	s.stage="explore_micro"
	s.k=2
	s.frozen=false
	s.slow=false
	s.ghost=false
	s.compare9=false
	s.point=0
	s.hover=0
	s.say("比较两层，再展开至 %d 层。台面曲线已保留。"%s.n)
	return true

func leave(s):
	if s.stage!="explore_micro" or s.hold:return
	# 返回进入时的实测值，避免将未扫过的角度连成线。
	s.stage="explore"
	s.theta=groups[key].theta
	s.k=2
	s.hover=0
	s.point=0
	s.ghost=false
	s.compare9=false
	s.frozen=false
	s.slow=false
	s.highlight_symbol=""
	s.say("已回到进入晶格前的角度，继续扫描或比较各组。")

func summary(s)->Dictionary:
	stash(s)
	var rows={}
	for id in groups:
		var g=groups[id]
		rows[id]={"conditions":g.settings,"peak":g.peak,"dark":g.dark,"best":g.best,"spans":g.spans,"attempts":g.attempts,"width2theta":Optics.measured_width(g.settings,g.spans)}
	return rows
