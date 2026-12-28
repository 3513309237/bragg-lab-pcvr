extends RefCounted
## 以第 2 层散射原子为原点，沿光路的有向里程在散射前为负、散射后为正。
## 下标 0、1、9 分别代表第 1、2、10 层。长度只在此处从 nm 换算为场景米。
const D=preload("res://physics/diffraction.gd")
const REF=1
const COMPARE=9
const SCALE=7.5
const LEG=5.5*D.LAMBDA*SCALE
const RIDE_LEG=4.9
const REST=.8
const FADE=.4
const RIDE_SECONDS=2.*RIDE_LEG+REST+FADE
const LOCATE=1.8
const COMPRESS=2.
const FOLLOW=4.5
const LOOK_SECONDS=LOCATE+COMPRESS+FOLLOW
const AMPLITUDE=.182
const TAPER=.36
const CLOSE_GAP=1.44
const LEVEL=-.69
const GAIN=3.
const EXTEND=2.85
const LEFT=Vector3.LEFT
const RIGHT=Vector3.RIGHT
const UP=Vector3.UP

var period:float
var spacing:float
var half_extra:float
var delta:float
var angle:float
var incident:=Vector3.FORWARD
var outgoing:Vector3
var normal:Vector3
var tangent:Vector3
var origin:Vector3
var relative_pose:Basis
var incoming_view:=true
var fade:=0.
var distance:=0.
var progress:=0.
var following:=0.
var squeeze:=0.
var turn:=0.
var physical_turn:=0.
var visible_turn:=0.
var contrast:=false
var layer:=0
var opacity:=1.
var optical_time:=0.
var cue:=""

# 统一启停，两列波使用同一里程。散射点停住时，所有波和发光标记都定格。
static func eased_run(t:float)->float:
	var v=clampf(t,0.,1.)
	const RAMP=.15
	if v<RAMP:return .5*v*v/RAMP/(1.-RAMP)
	if v>1.-RAMP:return 1.-.5*(1.-v)*(1.-v)/RAMP/(1.-RAMP)
	return (v-.5*RAMP)/(1.-RAMP)

static func of(s):
	var j=new()
	j.configure(s)
	return j

func configure(s):
	period=s.wavelength*SCALE
	spacing=s.d*SCALE
	angle=deg_to_rad(s.theta)
	half_extra=spacing*sin(angle)
	delta=D.phase(s.theta,s.d,s.wavelength)
	outgoing=Vector3(sin(2.*angle),0.,-cos(2.*angle))
	normal=Vector3(cos(angle),0.,sin(angle))
	tangent=Vector3(sin(angle),0.,-cos(angle))
	cue=s.tour.cue
	var t:float=s.tour.elapsed
	var first=cue in ["launch","ride"]
	if cue=="launch":t=0.
	incoming_view=first and t<RIDE_LEG+REST+FADE*.5
	if first:
		var a=eased_run(t/RIDE_LEG)
		var b=eased_run((t-RIDE_LEG-REST-FADE)/RIDE_LEG)
		distance=LEG*(a+b-1.)
		fade=1.-smoothstep(.025,.5,absf((t-RIDE_LEG-REST)/FADE-.5))
	else:
		distance=LEG
	if cue=="look":
		opacity=1.-smoothstep(.38,.96,t) if t<.96 else smoothstep(.96,1.62,t)
		layer=0 if t<.96 else COMPARE
		squeeze=smoothstep(LOCATE,LOCATE+COMPRESS,t)
		following=eased_run((t-LOCATE-COMPRESS)/FOLLOW)
	elif cue in ["opposed","pairs_ready","pairs","collect","sum"]:
		layer=COMPARE
		squeeze=1.
		following=1.
	elif cue in ["restore","restored"]:
		layer=0
	contrast=layer==COMPARE and squeeze>=1.
	distance+=following*period*2.
	progress=distance+LEG
	optical_time=progress/period
	# 光学模型始终用真实 θ。示意增益只传给遥远的环境，永不写入相机或 XR 校准。
	physical_turn=2.*(angle-deg_to_rad(s.peak.get("theta",s.theta)))
	visible_turn=physical_turn*GAIN if s.auto_turn and not s.tour.is_overhead() else 0.
	turn=0. if incoming_view else 2.*angle-physical_turn+visible_turn
	relative_pose=Basis.IDENTITY if incoming_view else Basis(UP,2.*angle)
	origin=point(REF,distance,true)

func center(i:int)->Vector3:
	return normal*((REF-i)*spacing)

func offset(i:int)->float:
	return (i-REF)*half_extra

func phase(i:int)->float:
	return (i-REF)*delta

func axis(q:float)->Vector3:
	return incident if q<0. else outgoing

func field(q:float)->Vector3:
	return axis(q).cross(UP)

func height_at(i:int,q:float)->float:
	return AMPLITUDE*cos(TAU*(q-distance+offset(i))/period)*smoothstep(0.,TAPER,absf(q))

func point(i:int,q:float,wave:=false)->Vector3:
	var pos=center(i)+axis(q)*q
	return pos+field(q)*height_at(i,q) if wave else pos

func project(i:int,pos:Vector3)->Vector3:
	# 压缩只影响出射系的 X，整套晶面、原子、散射点和两段波随之平移。
	var p=relative_pose*(pos-origin)+UP*LEVEL
	if i==COMPARE:p.x+=squeeze*((COMPARE-REF)*spacing*cos(angle)-CLOSE_GAP)
	return p

func position_at(i:int,q:float,wave:=false)->Vector3:
	return project(i,point(i,q,wave))

func simultaneous(i:int,behind:=0)->Vector3:
	return position_at(i,distance-offset(i)-behind*period,true)

func section(i:int,wave:=false)->Vector3:
	return position_at(i,distance+offset(i),wave)

func path(i:int)->Dictionary:
	var h=offset(i)
	return {"start":position_at(i,-LEG-h),"point":position_at(i,0.),
		"finish":position_at(i,LEG+h),"entry":LEG+h,"run":LEG+h,"phase":phase(i)}

# 使用双精度的实部、虚部直接求和，避免在第一暗点将实测残差强制归零。
static func measure(s)->Dictionary:
	var delta_phi=D.phase(s.theta,s.d,s.wavelength)
	var x=0.
	var y=0.
	var phases=PackedFloat64Array()
	for i in s.k:
		var phi=(i-REF)*delta_phi
		phases.append(phi)
		x+=cos(phi)
		y+=sin(phi)
	return {"phase":0.,"relative":delta_phi,"rows":phases,"tip":[x,y],
		"amp":sqrt(x*x+y*y),"phase_k":atan2(y,x),"value_k":x,"delta":8.*delta_phi,
		"a":1.,"b":cos(8.*delta_phi),"sum":1.+cos(8.*delta_phi),"pair_amp":2.*absf(cos(4.*delta_phi))}
