extends RefCounted
## 固定探测斑。统一显示映射，不按本次扫描结果自动曝光。
const DARK=Color("081b30")
const LIGHT=Color("fff3b1")
static func draw_spot(canvas:CanvasItem,center:Vector2,radius:float,intensity:float):
	var strength:=pow(clampf(intensity/100.,0.,1.),.65)
	canvas.draw_circle(center,radius,DARK)
	for j in range(40,0,-1):
		var x:=j/40.
		var energy:=strength*(.76*exp(-6.6*x*x)+.24*exp(-1.9*x*x))
		var tint:=DARK.lerp(Color("ffaf35"),minf(1.,1.65*energy)).lerp(LIGHT,energy)
		canvas.draw_circle(center,radius*x,tint)
	for axis in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		canvas.draw_line(center+axis*radius*.79,center+axis*radius*.93,Color("7593ae"),2.,true)
