extends RefCounted
## 引导只有表内的连续镜头能自动切换。等待读板时即使传入很长的帧也停在原位。
## 所有教学角度均从 A2 的读数重新算出，绝不写回标记、曲线或探索记录。
const D=preload("res://physics/diffraction.gd")
const Journey=preload("res://physics/CrestJourney.gd")
const TIMED={
	"incident":[1.5,"exit"],"exit":[1.5,"triangles"],"triangles":[1.5,"join"],"join":[3.5,"bragg"],
	"space":[3.2,"space_peak"],"space_peak":[1.2,"space_back"],"space_back":[2.8,"space_hold"],
	"lambda":[4.0,"lambda_hold"],"angle":[7.0,"angle_hold"],
	"ride":[Journey.RIDE_SECONDS,"aligned"],"turn":[11.0,"turn_hold"],
	"look":[Journey.LOOK_SECONDS,"opposed"],"pairs":[7.0,"collect"],"collect":[3.4,"sum"]
}
const NEXT={
	"intro":"path_ready","path_ready":"incident","bragg":"space_ready","space_ready":"space",
	"space_hold":"lambda_ready","lambda_ready":"lambda","lambda_hold":"angle_ready",
	"angle_ready":"angle","angle_hold":"return_lab",
	"launch":"ride","aligned":"turn_ready","turn_ready":"turn",
	"turn_hold":"look_ready","look_ready":"look","opposed":"pairs_ready","pairs_ready":"pairs"
}
const RESTART={
	"incident":"incident","exit":"incident","triangles":"incident","join":"incident","bragg":"incident",
	"space":"space","space_peak":"space","space_back":"space","space_hold":"space",
	"lambda":"lambda","lambda_hold":"lambda","angle":"angle","angle_hold":"angle",
	"ride":"ride","aligned":"ride","turn":"turn","turn_hold":"turn","look":"look",
	"opposed":"look","pairs":"pairs","collect":"pairs","sum":"pairs"
}
const PAIR=["intro","path_ready","incident","exit","triangles","join","bragg",
	"space_ready","space","space_peak","space_back","space_hold","lambda_ready","lambda","lambda_hold",
	"angle_ready","angle","angle_hold","return_lab"]
const D_WIDE=.240
const LONG_WAVE=.168
const MIN_ANGLE=15.
const MAX_ANGLE=27.
var cue:=""
var u:=1.0
var elapsed:=0.0
var clock:=0.0

func is_overhead()->bool:
	return cue in ["turn_ready","turn","turn_hold"]

func timed()->bool:
	return TIMED.has(cue)

func action_id()->String:
	if cue=="return_lab":return "screenSite"
	if cue=="sum":return "beginRestore"
	if cue in ["ride","turn","look"]:return "skipRide"
	return "nextCue" if cue in NEXT else ""

func action_label()->String:
	match cue:
		"launch":return "开始播放"
		"ride","look":return "跳过飞行"
		"return_lab":return "进入完整晶体"
		"turn":return "跳过动画"
		"sum":return "亲手恢复亮峰"
	if cue.ends_with("_ready"):return "开始播放"
	return "继续" if cue in NEXT else ""

func progress()->float:
	match cue:
		"incident":return elapsed/8.
		"exit":return (1.5+elapsed)/8.
		"triangles":return (3.+elapsed)/8.
		"join":return (4.5+elapsed)/8.
		"space":return elapsed/7.2
		"space_peak":return (3.2+elapsed)/7.2
		"space_back":return (4.4+elapsed)/7.2
		"pairs":return elapsed/10.4
		"collect":return (7.+elapsed)/10.4
	return u

func set_cue(s,id:String):
	cue=id
	elapsed=0.
	u=0. if timed() else 1.
	s.frozen=false
	if id in ["intro","launch","incident","ride"]:clock=0.
	if id=="sum":
		s.observed_dark=true
		s.guide.go(s,"cancelled")
	elif id in ["pairs","collect"] and s.guide.step=="cancelled":
		s.observed_dark=false
		s.guide.go(s,"sweep")
	_apply(s)
	s.guide.touch()
	s.revision+=1

func act(s,id:String)->bool:
	if s.stage!="micro" or not s.safety.powered or s.hold:return false
	if id=="nextCue" and NEXT.has(cue):set_cue(s,NEXT[cue])
	elif id=="skipRide" and cue in ["ride","turn","look"]:set_cue(s,TIMED[cue][1])
	elif id=="replaySweep" and RESTART.has(cue):set_cue(s,RESTART[cue])
	else:return false
	return true

func tick(s,dt:float):
	if s.stage!="micro" or not s.safety.powered or s.frozen or dt<=0. or not is_finite(dt):return
	while dt>0. and timed():
		var segment=TIMED[cue]
		var slice:float=minf(dt,segment[0]-elapsed)
		elapsed+=slice
		if cue=="turn":
			if absf(elapsed-4.5)<1.e-9:elapsed=4.5
			elif absf(elapsed-6.5)<1.e-9:elapsed=6.5
		clock+=slice
		dt-=slice
		u=clampf(elapsed/segment[0],0.,1.)
		_apply(s)
		s.revision+=1
		if u<1.-1e-9:break
		set_cue(s,segment[1])

func _apply(s):
	if not s.peak or not s.dark or cue in ["restore","restored"] or cue.begins_with("explore_"):return
	var a:float=s.peak.theta
	var b:float=s.dark.theta
	var e=smoothstep(0.,1.,u)
	s.d=D.SPACING
	s.wavelength=D.LAMBDA
	s.theta=a
	match cue:
		"intro","path_ready","incident","exit","triangles","return_lab":s.theta=b
		"join":s.theta=lerpf(b,a,smoothstep(1.5,3.5,elapsed))
		"space":s.d=lerpf(D.SPACING,D_WIDE,e)
		"space_peak":s.d=D_WIDE
		"space_back":s.d=lerpf(D_WIDE,D.SPACING,e)
		"lambda":s.wavelength=lerpf(D.LAMBDA,LONG_WAVE,e)
		"lambda_hold":s.wavelength=LONG_WAVE
		"angle_ready":s.theta=MIN_ANGLE
		"angle":
			# 先慢放到理论一级峰，在恰好对齐处停留一秒，再继续到示意终点。
			var peak=D.peak_angle(D.SPACING,D.LAMBDA)
			s.theta=lerpf(MIN_ANGLE,peak,smoothstep(0.,3.6,elapsed)) if elapsed<4.6 else lerpf(peak,MAX_ANGLE,smoothstep(4.6,7.,elapsed))
		"angle_hold":s.theta=MAX_ANGLE
		"turn":
			s.sweep_seconds=clampf(elapsed,0.,4.5)+clampf(elapsed-6.5,0.,4.5)
			s.theta=lerpf(a,b,s.sweep_fraction)
		"turn_hold","look_ready","look","opposed","pairs_ready","pairs","collect","sum":
			s.theta=b
			s.sweep_seconds=s.SWEEP_SECONDS
	if cue in ["launch","ride","aligned","turn_ready"]:s.sweep_seconds=0.

func chapter()->String:
	match cue:
		"intro":return "进入晶体"
		"path_ready","incident","exit","triangles","join","bragg":return "从光程差到布拉格方程"
		"space_ready","space","space_peak","space_back","space_hold":return "改变间距 d    ·    1 / 3"
		"lambda_ready","lambda","lambda_hold":return "改变波长 λ    ·    2 / 3"
		"angle_ready","angle","angle_hold":return "改变角度 θ    ·    3 / 3"
		"return_lab":return "从方程回到实验"
		"launch","ride","aligned":return "第一幕 · 跟随第 2 层"
		"turn_ready","turn","turn_hold":return "第二幕 · 波峰错开"
		"look_ready","look","opposed":return "第三幕 · 两波相消"
	return "第四幕 · 八组相消"

func caption(s)->Array:
	# 预读与播放共用正文。变化的量独立画在状态栏和光路中，不打断阅读。
	match cue:
		"intro":return ["开始演示布拉格方程","看相邻两层晶面散射出的光。","晶面间距、波长和入射角","都会影响两列波的叠加。"]
		"path_ready","incident","exit","triangles","join":
			return ["下层的光多走了多远？","下层的光在到达晶面前和离开后，","各多走了一段距离。","看两段金色光程相加，","再与一个波长比较。"]
		"bragg":return ["两列波重新对齐","多走的距离等于一个波长时，","两列波的波峰就能重合。"]
		"space_ready","space","space_peak","space_back":
			return ["拉开两层晶面","保持波长和角度不变。","间距增大，金色光程变长。","要重新达到一级亮峰，","需要减小入射角。"]
		"space_hold":return ["间距越大，峰角越小","波长不变时，比较两种间距","对应的一级亮峰角度。"]
		"lambda_ready","lambda":
			return ["拉长一个波长","保持晶面间距和角度不变。","看相邻波峰的间距逐渐变大，","金色光程保持不变。","要重新达到亮峰，需增大入射角。"]
		"lambda_hold":return ["波长越长，峰角越大","晶面间距不变时，比较两种","波长对应的一级亮峰角度。"]
		"angle_ready","angle":
			return ["改变光线与晶面的夹角","晶面间距和波长都不变。","看光线从 15° 转到 27°。","入射角越大，金色光程越长。","经过一级亮峰时，两列波对齐。"]
		"angle_hold":return ["光线转动，光程差改变","光程差经过一个波长时，","两列波对齐。继续增大入射角，","波峰又逐渐错开。"]
		"return_lab":
			return ["回到刚才的实验","晶体只转动了 %.3f°，"%s.delta,"光斑就从最亮变得几乎看不见。","接下来，进入晶体，跟随光波","亲眼看看发生了什么。"]
		"launch","ride":
			return ["跟随第二层的光波",("示例亮峰" if s.preview_mode else "你测得的亮峰")+"    θ  %.3f°"%s.peak.theta,"两个波峰同时出发。","第 2 层的光要多走一段路。","留意右侧第 1 层的圆点，","它会比你先到达。"]
		"aligned":
			return ["多走一个波长，波峰依然对齐","第 2 层的光多走了约一个波长。","你到达时，第 1 层后面的","菱形波峰与你几乎对齐。","两列波同相增强，光斑接近最亮。"]
		"turn_ready","turn":
			return ["观察波峰逐层错开","现在是示例的亮峰角度。" if s.preview_mode else "现在是你刚才测得的亮峰角度。",
				"转动晶体会改变相邻晶面的光程差。","观察每一层反射波上发光的波峰，","它们会怎样变化？"]
		"turn_hold":return ["一点点错位，逐层累积","相邻两层波峰只错开了一点。","经过多个晶面，这些微小的错位","已经累积成明显的差别。","注意青色的第 2 层和紫色的第 10 层。"]
		"look_ready","look":
			return ["看看左边的第 10 层","相邻晶面只错开约 1/16 个周期。","从第 2 层到第 10 层，","经过八次累积，接近半个周期。","沿白线看，波峰旁出现了波谷。"]
		"opposed":return ["一个波峰对应一个波谷","在相同的传播位置，两列波","振动方向相反，大小几乎相等。","叠加后，振幅接近零。"]
		"pairs_ready","pairs","collect":
			return ["其他晶面也会相互抵消","先看第 2 层和第 10 层。","相隔八层的两列波，","都错开接近半个周期。","看前屏，16 层波组成八对。"]
		"sum":return ["光斑消失的原因","晶体只转动了 %.3f°。"%s.delta,"微小的相位差逐层累积，","相隔八层的波几乎相互抵消。","整块晶体的衍射光强接近零。"]
	return ["观察光路","看发光的波峰。"]
