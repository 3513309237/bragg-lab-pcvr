extends RefCounted
## 仅管理四幕和复亮的显示。物理角度和波程由 Journey 提供，投影坐标不能写回实验。
const J=preload("res://physics/CrestJourney.gd")
const CYAN=Color("54f2ff")
const VIOLET=Color("e1a5ff")
const GOLD=Color("ffcf68")
const ICE=Color("f3fcff")
const FIRST=Color("7aa7ff")
const LEVEL=J.LEVEL
const SIDE=J.AMPLITUDE
const FIELD=Vector3(SIDE,0.,0.)
const PERIOD=J.D.LAMBDA*J.SCALE
const FRONT=4.05
const TWO=["look_ready","look","opposed"]
const GROUPS=["pairs_ready","pairs","collect","sum"]
const PAIR_ORDER=[1,0,2,3,4,5,6,7]
const PAIR_START=[0.,2.05,3.45,4.9,4.9,4.9,4.9,4.9]

static func cue(s)->String:
	if s.guide.step in ["restore","restored"]:return s.guide.step
	return s.tour.cue if s.tour.cue else "aligned"

static func layers(s)->Array:
	return [1,J.of(s).layer]

static func field_time(_s,_fallback:float)->float:
	# 在跟随系中，第 2 层参考点的相位恒为 0。自由探索使用 WaveFrame 的实验室时钟。
	return 0.

static func crest_distance(index:int,relative:float,phase:=0.)->float:
	# 相对第 2 层的有向纵向坐标。手动调出首暗点范围时选取相邻等价峰。
	var cycles=-((index-J.REF)*relative+phase)/TAU
	if cycles<-.97 or cycles>.12:cycles=wrapf(cycles,-.97,.03)
	return PERIOD*cycles

static func color_of(index:int)->Color:
	if index==J.REF:return CYAN
	if index==J.COMPARE:return VIOLET
	if index==0:return FIRST
	return Color("50c5ea").lerp(Color("ae98ff"),index/15.)

static func tenth_focus(s)->float:
	if cue(s)!="turn":return 0.
	var t=s.tour.elapsed
	return smoothstep(4.12,4.5,t)*(1.-smoothstep(6.5,6.88,t))

static func collecting(s)->float:
	if cue(s)=="sum":return 1.
	return smoothstep(.06,.94,s.tour.u) if cue(s)=="collect" else 0.

static func pair_count(s)->int:
	if cue(s) in ["collect","sum"]:return 8
	if cue(s)!="pairs":return 0
	for i in 8:
		if s.tour.elapsed<PAIR_START[i]:return i
	return 8

static func pair_magnitude(relative:float)->float:
	return absf(2.*cos(4.*relative))

static func pair_argument(index:int,relative:float)->float:
	return (index-J.REF)*relative+atan2(sin(8.*relative),1.+cos(8.*relative))
