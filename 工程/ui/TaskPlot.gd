@tool
extends RefCounted
## 每块画布独立缓存投影。只根据每轮实采点追加，换轮次时清空对应槽位。
const Optics=preload("res://physics/diffraction.gd")
const Config=preload("res://config/Tasks.gd")
const Dots=preload("res://ui/SampleDots.gd")
const X=112.
const Y=185.
const W=660.
const H=276.
const BASE=Y+H
const GRID=Color("294b63")
const AXIS=Color("789aad")
const SUB=Color("b7cfdf")
const LIGHT=Color("ecf8ff")
const CYAN=Color("61e7f4")
const GOLD=Color("ffca69")
const VIOLET=Color("d4a9ff")
const PEACH=Color("ff9f97")
const BACK=Color("0b2035")
const COLORS=[CYAN,GOLD,VIOLET,PEACH]
var curves={}
var theory=PackedVector2Array()
var samples=Dots.new()
var wheel_samples=Dots.new()
var valley_samples=Dots.new()
var valley_points=[]
var last_points=null
var processed=0
const BIN_COUNT=49
var count_snapshot={}

# 数字低于半个末位时给出绝对差的上界。原始停点、实验判定和 CSV 不参与舍入。
static func angle_difference(degrees:float,precise:=false)->String:
	if degrees==0.:return "0.0000°" if precise else "0.000°"
	if absf(degrees)<(.00005 if precise else .0005):
		return "< 0.0001°" if precise else "< 0.001°"
	return ("%+.4f°" if precise else "%+.3f°")%degrees

static func coord(arm:float,intensity:float,lo:=30.,top:=100.)->Vector2:
	return Vector2(X+W*(arm-lo)/(54.-lo),BASE-H*intensity/top)

static func axes(p,caption:String,lo:=30.,top:=100.):
	p.txt("归一化强度 / %",55,129,27,LIGHT,580)
	p.txt(caption,785,129,25,SUB,580,1,495)
	var steps=8 if lo==46. else 6
	for i in steps+1:
		var a=lerpf(lo,54.,float(i)/steps)
		var u=coord(a,0.,lo).x
		p.line(u,Y,u,BASE,GRID,1.6)
		p.txt(str(int(a)),u,489,25,SUB,580,.5)
	var ticks=[0,2,4,6] if top==6. else [0,25,50,75,100]
	for v in ticks:
		var row=coord(lo,v,lo,top).y
		p.line(X,row,X+W,row,AXIS if v==0 else GRID,2.,v==50)
		p.txt(str(v),X-15,row,24,SUB,580,1)
	p.line(X,Y,X,BASE,AXIS,2.)
	p.txt("探测臂角 2θ（°）",X+W*.5,539,27,SUB,580,.5)

func curve(p,run:Dictionary,slot:int):
	var pts=run.points
	var row=curves.get(slot,{})
	if not row or not is_same(row.source,pts) or row.xy.size()>pts.size():
		row={"source":pts,"xy":PackedVector2Array()}
		curves[slot]=row
	for i in range(row.xy.size(),pts.size()):
		row.xy.append(coord(pts[i].arm,pts[i].intensity))
	if row.xy.size()>1:
		p.draw_polyline(row.xy,COLORS[slot],4.5,true)
	elif row.xy.size()==1:
		p.dot(row.xy[0].x,row.xy[0].y,4.5,COLORS[slot])

static func marker(p,m:Dictionary,col:Color,kind:=0,lo:=30.,top:=100.):
	if not m:return
	var pt=coord(m.arm,m.intensity,lo,top)
	if kind==1:
		p.draw_rect(Rect2(pt-Vector2(9,9),Vector2(18,18)),col,false,3.,true)
	elif kind==2:
		p.dot(pt.x,pt.y,7.,col)
	else:
		p.draw_arc(pt,10.,0.,TAU,32,col,3.,true)

static func cursor(p,m:Dictionary,col:Color,lo:=30.,top:=100.):
	if not m:return
	var pt=coord(m.arm,m.intensity,lo,top)
	p.line(pt.x,Y-4,pt.x,BASE,col,2.,true)
	marker(p,m,col,2,lo,top)

func grid_scan(p,run:Dictionary,index:int):
	# 仅离散采样实验的横轴是 36～54°。点阵共用固定的投影，不在采样点之间连线。
	samples.draw(p,run,Vector2(X,BASE),Vector2(W/18.,-H/100.),[7.,5.,4.,3.][index],COLORS[index])

func theory_line(p):
	if theory.is_empty():
		for i in int(W)+1:
			var angle=36.+i*18./W
			theory.append(coord(angle,Optics.intensity(angle*.5,.2,.154,32),36.))
	p.draw_polyline(theory,SUB,3.,true)

func scatter(p,points:Array,col:Color):
	if points.is_empty():return
	# 手轮没有固定步长。容量按二的幂增长，换组时 SampleDots 重新写入可见实例。
	var buffer={"step":0.,"size":nearest_po2(maxi(32,points.size())),"points":points}
	wheel_samples.draw(p,buffer,coord(36.,0.),Vector2(W/24.,-H/100.),4.,col)

func valley(p,points:Array):
	# 放大高角侧低信号区时，重新投影已经采集的点，保持其原始强度。
	if not is_same(last_points,points) or processed>points.size():
		last_points=points
		processed=0
		valley_points=[]
	for i in range(processed,points.size()):
		var item=points[i]
		if item.arm>=46. and item.intensity<=6.:valley_points.append(item)
	processed=points.size()
	if valley_points.is_empty():return
	var buffer={"step":0.,"size":nearest_po2(maxi(32,valley_points.size())),"points":valley_points}
	valley_samples.draw(p,buffer,coord(36.,0.,46.,6.),Vector2(W/8.,-H/6.),4.,CYAN)

static func width_mark(p,run:Dictionary,slot:int):
	# 宽度来自这一轮采样的两个 50% 交点，在同一刻度上错开标尺以便比较。
	var edges=run.get("half_edges",[])
	if edges.size()!=2:return
	var a=coord(edges[0],50.)
	var b=coord(edges[1],50.)
	var y=a.y+(-17 if slot==0 else 17)
	var col=COLORS[slot]
	p.line(a.x,y,b.x,y,col,3.)
	for pt in [a,b]:
		p.dot(pt.x,pt.y,5.,col)
		p.line(pt.x,pt.y,pt.x,y+(4 if slot else -4),col,2.5)

static func condition(p,run:Dictionary,col:Color,y:float):
	# 两组共用同一比例。间距图只改变平面法向间隔，波长图只改变波峰间隔。
	var x=1067.
	match run.family:
		"d":
			var spacing=run.preset*97.
			for i in 4:
				var row=y+(i-1.5)*spacing
				p.line(x,row,x+78.,row,col,2.)
				for j in 5:p.dot(x+4.+j*17.5,row,3.8,col)
		"wavelength":
			var wave=PackedVector2Array()
			for j in 89:
				wave.append(Vector2(x-4.+j,y-22.*sin(float(j)*TAU/(run.preset*212.))))
			p.line(x-4,y,x+84,y,GRID,2.)
			p.draw_polyline(wave,col,3.,true)
		"n":
			var n=int(run.preset)
			# 固定相邻平面间距，各组从同一高度起算。
			for layer in n:
				var row=y-42.+layer*2.75
				p.line(x,row,x+76.,row,col,1.45)

static func peak_shift(p,a:Dictionary,b:Dictionary):
	# 箭头的横向位置使用实测探测臂角 2θ，不把晶面角 θ 直接标到 2θ 轴上。
	var start=coord(a.best.arm,100.).x
	var end=coord(b.best.arm,100.).x
	var direction=signf(end-start)
	if absf(end-start)<84.:return
	var y=Y+32.
	var from=start+37.*direction
	var to=end-37.*direction
	p.line(from,y,to,y,GOLD,3.)
	p.line(to-10.*direction,y-7,to,y,GOLD,3.)
	p.line(to-10.*direction,y+7,to,y,GOLD,3.)

func distribution(source:Array,theta:float,expected:float)->Dictionary:
	# 计时倒数不改变已完成的统计。每次有新增测量或换位置才重新分组。
	if count_snapshot and is_same(count_snapshot.source,source) and count_snapshot.total==source.size() and count_snapshot.theta==theta:
		return count_snapshot
	var spread=3.5*sqrt(expected/Config.TIMES[0])
	var lo=maxf(0.,expected-spread)
	var hi=expected+spread
	var groups=[[],[],[]]
	var sums=[0.,0.,0.]
	var position=Config.count_position(theta)
	for r in source:
		if Config.count_position(r.theta)!=position:continue
		var index=Config.TIMES.find(r.t)
		lo=minf(lo,r.rate)
		hi=maxf(hi,r.rate)
		groups[index].append(r.rate)
		sums[index]+=r.rate
	var dense=groups.any(func(row):return row.size()>15)
	var bins=[{},{},{}]
	var max_freq=0.
	for j in 3:
		if dense:
			for rate in groups[j]:
				var id=clampi(floori((rate-lo)/(hi-lo)*BIN_COUNT),0,BIN_COUNT-1)
				bins[j][id]=bins[j].get(id,0)+1
				max_freq=maxf(max_freq,float(bins[j][id])/groups[j].size())
		else:groups[j].sort()
	count_snapshot={"source":source,"total":source.size(),"theta":theta,"lo":lo,"hi":hi,
		"groups":groups,"sums":sums,"bins":bins,"dense":dense,"max_freq":max_freq}
	return count_snapshot
