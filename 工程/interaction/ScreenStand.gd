extends Node3D
## 屏壳绕中心俯仰。支柱始终竖直，圆脚所在的平面固定为实验室或晶体空间地面。
const Travel=preload("res://interaction/Locomotion.gd")
const FOOT_RADIUS=.145
const RIM=.011
var column:Node3D
var body:MeshInstance3D
var face:MeshInstance3D
var piston:MeshInstance3D
var sleeve:MeshInstance3D
var collar:MeshInstance3D
var seal:MeshInstance3D
var arm:MeshInstance3D
var pivot:MeshInstance3D
var foot:MeshInstance3D
var lamp:MeshInstance3D
var dimensions=Vector2.ZERO

func build(inst):
	name="FloorStand"
	var ink=inst.mat(Color("203744"),false,.48)
	var satin=inst.mat(Color("b7c9cf"),false,.68)
	var enamel=inst.mat(Color("e3edef"),false,.15)
	var accent=inst.mat(Color("138c8b"),false,.25)
	var light=inst.mat(Color("5ce3c7"),true)
	body=inst.box(self,Vector3(0,0,-.023),Vector3.ONE,enamel)
	face=inst.box(self,Vector3(0,0,-.005),Vector3.ONE,ink)
	lamp=inst.box(self,Vector3.ZERO,Vector3(.039,.003,.002),light)
	column=inst.group(self,Vector3.ZERO,"TelescopicColumn")
	foot=inst.cyl(column,Vector3(0,.009,0),FOOT_RADIUS,.018,ink)
	foot.name="GroundFoot"
	inst.cyl(column,Vector3(0,.022,0),.135,.01,satin)
	inst.cyl(column,Vector3(0,.03,0),.087,.008,enamel)
	inst.cyl(column,Vector3(0,.048,0),.046,.034,ink)
	inst.cyl(column,Vector3(0,.068,0),.039,.008,accent)
	sleeve=inst.cyl(column,Vector3.ZERO,.031,1.,enamel)
	piston=inst.cyl(column,Vector3.ZERO,.021,1.,satin)
	collar=inst.cyl(column,Vector3.ZERO,.034,.032,ink)
	seal=inst.cyl(column,Vector3.ZERO,.035,.008,accent)
	arm=inst.box(column,Vector3.ZERO,Vector3.ONE,ink)
	pivot=inst.cyl(column,Vector3.ZERO,.032,.081,satin,"x")
	inst.cyl(pivot,Vector3(0,.5,0),.62,.025,accent)
	inst.cyl(pivot,Vector3(0,-.5,0),.62,.025,accent)

static func base_pose(pose:Transform3D,size:Vector2)->Transform3D:
	var normal=Vector3(pose.basis.z.x,0.,pose.basis.z.z).normalized()
	var yaw=Basis(Vector3.UP.cross(normal),Vector3.UP,normal)
	var depth=.077+maxf(0.,pose.basis.y.dot(normal))*.5*size.y
	var foot_center=pose.origin-normal*depth
	foot_center.y=0.
	return Transform3D(yaw,foot_center)

func fit(size:Vector2):
	dimensions=size
	face.scale=Vector3(size.x+.016,size.y+.016,.008)
	body.scale=Vector3(size.x+2.*RIM,size.y+2.*RIM,.029)
	lamp.position=Vector3(size.x*.5-.03,-size.y*.5-.004,.0005)
	var pose=global_transform
	column.global_transform=base_pose(pose,size)
	var height=pose.origin.y
	var joint=minf(.755,height*.67)
	sleeve.scale.y=joint-.071
	sleeve.position.y=(joint+.071)*.5
	collar.position.y=joint
	seal.position.y=joint-.019
	piston.scale.y=height-joint
	piston.position.y=(height+joint)*.5
	pivot.position.y=height
	var length=column.to_local(pose.origin).z-.027
	arm.position=Vector3(0,height,length*.5)
	arm.scale=Vector3(.055,.037,length)

static func clear_foot(point:Vector3,pose:Transform3D,size:Vector2)->bool:
	if not Travel.clear_of_panel(point,pose,size+Vector2.ONE*(2.*RIM),.085):return false
	var offset=base_pose(pose,size).origin-point
	return Vector2(offset.x,offset.z).length()>=Travel.BODY_MARGIN+FOOT_RADIUS

func blocks(start:Vector3,end:Vector3)->bool:
	if not is_visible_in_tree():return false
	var half=dimensions*.5+Vector2.ONE*RIM
	var shell=AABB(Vector3(-half.x,-half.y,-.038),Vector3(2.*half.x,2.*half.y,.039))
	if shell.intersects_segment(to_local(start),to_local(end))!=null:return true
	if not column.is_visible_in_tree():return false
	var p=column.to_local(start)
	var q=column.to_local(end)
	var width=.035
	if AABB(Vector3(-width,.03,-width),Vector3(width*2.,pivot.position.y,width*2.)).intersects_segment(p,q)!=null:return true
	if AABB(arm.position-.5*arm.scale,arm.scale).intersects_segment(p,q)!=null:return true
	var span=q-p
	if absf(span.y)<.000001:return false
	var t=clampf((.022-p.y)/span.y,0.,1.)
	var at=p+t*span
	return absf(at.y-.022)<.023 and Vector2(at.x,at.z).length()<FOOT_RADIUS
