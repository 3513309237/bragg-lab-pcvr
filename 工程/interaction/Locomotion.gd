extends RefCounted
## XZ 地图与人身净空。真实位移由 OpenXR 提供，只有虚拟位移使用边界。
const Config=preload("res://config/Tuning.gd")
const SITES=[Vector3.ZERO,Vector3(1.94,0,-.64),Vector3(-1.45,0,-8.6),Vector3(-1.98,0,-.54),Vector3(-3.67,0,-4.51)]
const TITLES=["晶面之间","总览俯视","共同光屏","入射俯视","出射俯视"]
const NOTES=["看波面从身边穿过晶格","平视完整光路与多层结构","走近看同一点的波相加","看入射角与第一段额外光程","看平行出射与第二段额外光程"]
const TARGETS=[Vector3(0,1.6,-2.65),Vector3(1.94,1.6,-3.84),Vector3(-1.45,1.6,-10.55),Vector3(-1.98,1.6,-3.74),Vector3(-3.67,1.6,-7.71)]
const LAB=Rect2(-4.70,-3.79,9.4,7.36)
const MICRO=Rect2(-7.5,-11.8,16.0,16.4)
# 家具及人身余量，覆盖防护舱、操作台、后排工作台、左柜与出口。
const MACHINES=[Rect2(-1.30,-2.25,2.6,2.13),Rect2(-4.17,-4.05,8.64,1.18),Rect2(-5.,-1.83,1.16,4.48),Rect2(4.38,.82,.63,1.98),Rect2(3.65,-2.73,1.4,3.01)]
# 这些包围盒来自总装模型的实物外沿。落点禁区另含人体余量，手伸进余量仍能指向空地。
const OBJECTS = [
	AABB(Vector3(-1.024,.0,-2.00),Vector3(2.048,2.304,1.64)),
	AABB(Vector3(-.435,.77,-.592),Vector3(.38,.48,.247)),
	AABB(Vector3(.114,.81,-.63),Vector3(.262,.33,.195)),
	AABB(Vector3(-3.91,0.,-3.93),Vector3(8.12,1.485,.765)),
	AABB(Vector3(-4.95,0.,-1.52),Vector3(.76,2.32,3.84)),
	AABB(Vector3(4.69,0.,1.07),Vector3(.29,2.65,1.44)),
	AABB(Vector3(3.90,.0,-2.47),Vector3(.92,1.84,2.28))]
const SCREENS=[Rect2(-2.65,-10.88,2.4,.7)]
const BODY_MARGIN=.27
var position:=Vector3.ZERO
var yaw:=0.
var pitch:=0.
var walking:=false
var targeting:=false
var owner:=""
var landing:=Vector3.ZERO
var valid:=false
var pending:=-1
var inhibit:={"L":true,"R":true}
var height_adjust:=0.
var reach:=1.0
var tilt:=Config.PANEL_TILT
var pulse_count:=0
var both:=false
var marker:Node3D
var ring:MeshInstance3D
var dot:MeshInstance3D
var indicator:Label3D
var line:MeshInstance3D
var ok_material:Material
var no_material:Material
var cooldown_until:=0
var anchors: Array = SITES.duplicate()

static func clear(p:Vector3,inside:bool)->bool:
	if not p.is_finite():return false
	if absf(p.y)>.001:return false
	var pt:=Vector2(p.x,p.z)
	if not (MICRO if inside else LAB).has_point(pt):return false
	for r in (SCREENS if inside else MACHINES):
		if r.has_point(pt):return false
	return true

## 落脚点要给身体留出空间。把面板投到地面，保留偏航、倾角和调节后的实际尺寸。
static func clear_of_panel(foot:Vector3,pose:Transform3D,size:Vector2,depth:=.03)->bool:
	var local=Vector2(foot.x-pose.origin.x,foot.z-pose.origin.z)
	var axis=Vector2(pose.basis.x.x,pose.basis.x.z).normalized()
	var span=Vector2(pose.basis.y.x,pose.basis.y.z).length()*size.y
	var dx=maxf(0.,absf(local.dot(axis))-.5*size.x)
	var dz=maxf(0.,absf(local.dot(axis.orthogonal()))-.5*(span+depth))
	return dx*dx+dz*dz>=BODY_MARGIN*BODY_MARGIN

func setup(host):
	marker=host.group(host,Vector3.ZERO,"TeleportReticle")
	ok_material=host.mat(Color("3fffc3"),true)
	no_material=host.mat(Color("ff715b"),true)
	ring=host.light_ring(marker,Vector3.ZERO,.24,.015)
	ring.rotation=Vector3.ZERO
	dot=host.cyl(marker,Vector3.ZERO,.055,.01,ok_material)
	line=host.cyl(host,Vector3.ZERO,.004,1.,ok_material,"y",8)
	indicator=host.label(marker,Vector3(0,.22,0),"",46,.00145,Color.WHITE,true)
	stop()

func stop():
	targeting=false
	owner=""
	valid=false
	pending=-1
	if marker:marker.hide()
	if line:line.hide()

func preview(host,start:Vector3,dir:Vector3,inside:bool,hand:String):
	targeting=true
	owner=hand
	var dist:float=-start.y/dir.y if dir.y<-.001 else -1.
	landing=start+dir*clampf(dist,0.,Config.MAX_TELEPORT)
	landing.y=0.
	valid=dist>0.05 and dist<=Config.MAX_TELEPORT and clear(landing,inside)
	if not inside and valid:
		# 不能穿过仪器、工作台或橱柜瞄准背后的地面。
		for i in OBJECTS.size():
			var bounds:AABB=OBJECTS[i]
			if i<3:bounds.position.y+=Config.TABLE_LIFT
			if bounds.intersects_segment(start,landing)!=null:
				valid=false
				break
	# 抬手或平指时显示短红线，不投射无穷远光线。
	var show_disc:=dist>.05 and dist<=Config.MAX_TELEPORT
	marker.visible=show_disc
	marker.position=landing+Vector3(0,.023,0)
	indicator.text=("左键确认" if hand=="mouse" else "扣扳机传送") if valid else "不可落脚"
	ring.material_override=ok_material if valid else no_material
	dot.material_override=ring.material_override
	line.material_override=ring.material_override
	host.join(line,start,marker.position if show_disc else start+dir*.50,.0035)

func move(input:Vector2,dt:float,inside:bool,permitted:=Callable()):
	if not walking or input.is_zero_approx():return
	var delta:=Basis(Vector3.UP,yaw)*Vector3(input.x,0,input.y).limit_length(1.)*Config.DESKTOP_SPEED*minf(dt,.05)
	for step in [Vector3(delta.x,0,0),Vector3(0,0,delta.z)]:
		var next=position+step
		if inside:next=SITES[2]+(next-SITES[2]).limit_length(Config.SCREEN_TRAVEL)
		if clear(next,inside) and (not permitted.is_valid() or permitted.call(next)):position=next

func view(camera):
	camera.position=position+Vector3.UP*(Config.EYE_HEIGHT+height_adjust)
	camera.rotation=Vector3(pitch,yaw,0)

func look_at_site(i:int):
	if i<0 or i>=SITES.size():return
	yaw=0.
	pitch=0.
