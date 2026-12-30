extends RefCounted
## 射线只落在可操作的矩形上。拖动捕获后保留沿轨投影，忽略纵向误差。
const TRACK=Rect2(36,410,648,158)
const ENDS=Vector2(68.,652.)
const RES=Vector2(720.,1000.)
var captures={}
var blocked={"L":true,"R":true}

static func scrub_fraction(pixel:Vector2)->float:
	return clampf(inverse_lerp(ENDS.x,ENDS.y,pixel.x),0.,1.)

static func project(screen:Node3D,size:Vector2,start:Vector3,dir:Vector3):
	if not screen or not start.is_finite() or not dir.is_finite():return null
	var normal=screen.global_basis.z.normalized()
	if absf(normal.dot(dir))<.0001:return null
	var pos=Plane(normal,screen.global_position).intersects_ray(start,dir)
	if pos==null:return null
	var p=screen.to_local(pos)
	var pixel=(Vector2(p.x,-p.y)/size+Vector2(.5,.5))*RES
	return {"pos":pos,"pixel":pixel}

static func hit(screen,size,panel,start,dir,captured=false)->Dictionary:
	var result=project(screen,size,start,dir)
	if result==null:return {}
	var px=result.pixel
	if captured:
		var u=scrub_fraction(px)
		result.button="timeline"
		result.pos=screen.to_global(Vector3((lerpf(ENDS.x,ENDS.y,u)/720.-.5)*size.x,(.5-TRACK.get_center().y/1000.)*size.y,0.))
		return result
	if not Rect2(Vector2.ZERO,RES).has_point(px):return {}
	result.button=panel.hit(px)
	if not result.button:return {}
	return result

func take(hand:String,what:String)->bool:
	if not hand or not what or captures.has(hand) or what in captures.values():return false
	if captures and not (what in ["sample","door"] and captures.values()[0] in ["sample","door"]):return false
	captures[hand]=what
	return true

func release(hand:String):
	captures.erase(hand)

func cancel():
	captures.clear()
	blocked={"L":true,"R":true}
