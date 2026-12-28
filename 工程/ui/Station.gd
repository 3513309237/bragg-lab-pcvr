extends Control
## 只显示已测区间的采集曲线。
const F=preload("res://assets/NotoSansSC.ttf")
const O=preload("res://physics/diffraction.gd")
const M=Color("68f2d3")
const W=Color("e1f3ff")
const G=Color("ffcd79")
const B=Color("456478")
var s
var previous=-1
var last_time=-1000
func update_state(lab):
	if s==lab and (previous==lab.revision or Time.get_ticks_msec()-last_time<66):return
	s=lab
	previous=s.revision
	last_time=Time.get_ticks_msec()
	get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	queue_redraw()

func text(v,x,y,col=W,sz=28):
	draw_string(F,Vector2(x,y),v,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,col)
func xy(ang,value):
	return Vector2(69.+(ang-30.)/24.*655.,314.-value*1.68)
func _draw():
	if not s:return
	draw_rect(Rect2(0,0,768,416),Color("0f2334"))
	draw_rect(Rect2(0,0,768,64),Color("18515b"))
	text("XRD    /    实时采集",28,44,W,32)
	text("示例数据" if s.preview_mode else "模拟实验",603,44,G,27)
	if not s.safety.powered:
		text(s.safety.status()+"    /    未采集",133,234,G,38)
		return
	text("θ  "+s.deg(s.theta),31,114)
	text("2θ  "+s.deg(s.arm),244,114)
	text("I   "+s.pct(s.signal_value),527,114,G)
	for j in 5:
		var v=xy(30.,25.*j)
		draw_line(v,v+Vector2(655.,0.),B,1.5)
	for j in [30,36,42,48,54]:
		var px=xy(j,0.)
		text(str(j),px.x-13,345,W,23)
	for j in [0,50,100]:text(str(j),14,xy(30.,j).y+6,W,21)
	for span in s.spans.get(s.sample,[]):
		var path=PackedVector2Array()
		var size_px=ceili((span[1]-span[0])*47.)
		for j in size_px+1:
			var a=lerpf(span[0],span[1],float(j)/maxi(1,size_px))
			path.append(xy(a*2.,O.intensity(a,s.d,s.wavelength,s.n)))
		if path.size()>1:draw_polyline(path,M,4.,true)
	draw_circle(xy(s.arm,s.signal_value),6.,G)
	text("相对强度  /  %",69,391,M,25)
	text("探测臂角 2θ  /  °",473,391,W,25)
