extends RefCounted
## 只在明确确认时写入参考系。校准高度、观察位和系统通知都不改变基准。
var reference:=Transform3D.IDENTITY
var initial_floor:=Vector3.ZERO
var initial_height:=0.
var initial_yaw:=0.
var generation:=0
var system_events:=0

static func yaw_of(head:Transform3D)->float:
	var f=-head.basis.z
	return atan2(-f.x,-f.z)

func confirm(head:Transform3D)->bool:
	if not head.is_finite() or Vector2(head.basis.z.x,head.basis.z.z).length()<.2:return false
	initial_floor=Vector3(head.origin.x,0.,head.origin.z)
	initial_height=head.origin.y
	initial_yaw=yaw_of(head)
	var rotation=Basis(Vector3.UP,-initial_yaw)
	reference=Transform3D(rotation,-(rotation*initial_floor))
	generation+=1
	return true

func origin_for(foot:Vector3,height_adjust:float,head:Vector3)->Transform3D:
	# 落脚时只平移原点。头在当前位置的朝向绝不参与操作台的定位。
	var local=reference*head
	return Transform3D(Basis.IDENTITY,foot+Vector3.UP*height_adjust-Vector3(local.x,0,local.z))*reference

func system_change():
	system_events+=1

static func facing_card(head:Transform3D)->Transform3D:
	var yaw=Basis(Vector3.UP,yaw_of(head))
	return Transform3D(yaw,head.origin+yaw*Vector3(0,-.075,-1.08))
