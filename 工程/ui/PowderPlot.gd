extends RefCounted
## 坐标约定见 Powder；实验室和桌面均使用同一个 1200 × 680 画布。
const P=preload("res://experiment/Powder.gd")
const Spot=preload("res://ui/Signal.gd")
const TEXT=Color("f2f9ff")
const SUB=Color("b2ccdc")
const TEAL=Color("6ef0d0")
const BLUE=Color("63baff")
const ORANGE=Color("ffb655")
const INK=Color("0d253b")
const GRID=Color("30546c")
const GOLD=Color("ffd074")
const MIX=Color("edf6ff")

static func _px(angle:float,r:Rect2,lo:=P.LO,hi:=P.HI)->float:
	return r.position.x+r.size.x*(angle-lo)/(hi-lo)

static func _py(intensity:float,r:Rect2,maximum:=100.)->float:
	return r.end.y-r.size.y*intensity/maximum

static func _axes(c,r:Rect2,labels:=true,ylabels:=false):
	for h in [100,50,0]:
		var y=_py(h,r)
		c.line(r.position.x,y,r.end.x,y,GRID if h else Color("7198ae"),1.8)
		if ylabels:c.txt(str(h),r.position.x-15,y,24,SUB,480,1)
	for a in [20,25,30,35,40,45,50]:
		var x=_px(a,r)
		c.line(x,r.position.y,x,r.end.y,Color(GRID,.65),1.5)
		if labels:c.txt(str(a),x,r.end.y+26.,24,SUB,580,.5)
	if labels:c.txt("2θ / °",r.position.x+20,r.end.y+26.,24,SUB,580,1)

static func _profile(c,values:PackedFloat64Array,r:Rect2,tint:Color,width:=4.,until:=P.HI,lo:=P.LO,hi:=P.HI,maximum:=100.):
	if values.is_empty() or until<=lo:return
	var start=maxi(0,ceili((lo-P.LO)/P.STEP-1.e-6))
	var stop=mini(P.INTERVALS,floori((minf(until,hi)-P.LO)/P.STEP+1.e-6))
	# 在原采样网格中保留局部峰顶和两端，避免小角度尖峰因屏幕分辨率丢失。
	var stride=maxi(1,floori((hi-lo)/(r.size.x*P.STEP)))
	var points=PackedVector2Array()
	for j in range(start,stop+1):
		if j!=start and j!=stop:
			if values[j]<.001 and values[j-1]<.001 and values[j+1]<.001:continue
			if j%stride!=0 and not (values[j]>=values[j-1] and values[j]>values[j+1]):continue
		points.append(Vector2(_px(P.LO+j*P.STEP,r,lo,hi),_py(values[j],r,maximum)))
	if points.size()>=2:c.draw_polyline(points,tint,width,true)

static func _ring(c,pos:Vector2,col:Color,r:=9.):
	c.draw_circle(pos,r+3.,INK)
	c.draw_circle(pos,r,col)
	c.draw_circle(pos,r*.43,INK)

static func _marker(c,angle:float,values,r:Rect2,tint:Color,rad:=9.):
	var idx=clampi(roundi((angle-P.LO)/P.STEP),0,P.INTERVALS)
	_ring(c,Vector2(_px(angle,r),_py(values[idx],r)),tint,rad)

static func _scan(c,p):
	var live=p.phase=="scanning"
	var done=p.phase=="unload"
	var index=p.round_index
	var tint=[BLUE,ORANGE,MIX][index]
	var name=["石英","方解石","样品 X"][index]
	var state="已标出 %d 个峰"%p.peaks.size() if done else "已扫描  %d%%"%floori(100.*p.progress) if live else "等待续扫" if p.progress>0. else "等待装样"
	c.title_row(name+"   ·   粉末衍射谱",state)
	var curve=p.values()
	if done:
		c.txt(["一种晶体也能产生多个峰","比较方解石与石英的峰位","三轮扫描完成，归还 X 后对照图谱"][index],64,169,34,TEAL,680,0,755)
		c.txt("2θ   18° – 52°",1130,169,30,SUB,580,1)
	elif live:
		Spot.draw_spot(c,Vector2(129,210),72.,p.signal_value)
		for j in 2:
			var x=[275.,720.][j]
			c.txt(["探测臂  2θ","相对强度"][j],x,164,30,SUB)
			c.txt(["%.2f°"%p.arm,"%.2f"%p.signal_value][j],x,229,47,TEXT if j==0 else GOLD,680)
		c.box(276,281,853,8,GRID,4)
		c.box(276,281,maxf(2.,853*p.progress),8,TEAL,4)
	else:
		c.txt("开机后从暂停位置继续" if p.progress>0. else "关好柜门，开机后自动扫描",600,198,36,TEAL,580,.5)
	var top=350. if live else 285.
	var r=Rect2(90,top,1040,566.-top)
	_axes(c,r,true,true)
	if p.progress>0.:
		_profile(c,curve,r,tint,4.5,p.arm)
		for a in p.peaks:_marker(c,a,curve,r,tint,6.5)
		if live:
			var pt=Vector2(_px(p.arm,r),_py(p.signal_value,r))
			c.line(pt.x,r.position.y,pt.x,r.end.y,GOLD,2.6,true)
			_ring(c,pt,GOLD,10.)
	if done:
		var chosen=[[20.85,26.65],[23.02,29.41],[26.65,29.41]][index]
		for j in 2:
			var a=chosen[j]
			var x=_px(a,r)
			var px=x
			if index==2:px+=(-25 if j==0 else 25)
			var py=_py(curve[roundi((a-P.LO)/P.STEP)],r)
			c.line(px,264.,x,py-8.,tint,2.5,true)
			c.box(px-60,216,120,46,Color(tint,.15),10)
			c.txt("%.2f°"%a,px,239,29,tint,680,.5,117)
		c.txt("圆圈标出所有峰顶，数字标出两个重点峰的 2θ。",600,646,26,SUB,480,.5,1090)
	else:
		c.txt("系统随扫描自动标峰    ·    已标出 %d 个峰"%p.peaks.size(),600,646,27,TEAL,580,.5,1090)

static func _compare(c,p):
	var reveal=p.phase=="evidence"
	c.title_row("四处峰位吻合" if reveal else "对照三份图谱","同一横轴   ·   2θ")
	var colors=[BLUE,ORANGE,MIX]
	var curves=[p.quartz,p.calcite,p.mixture]
	var areas=[Rect2(193,156,937,100),Rect2(193,316,937,100),Rect2(193,476,937,100)]
	for a in [20,25,30,35,40,45,50]:
		var x=_px(a,areas[0])
		c.line(x,151,x,576,GRID,1.5,true)
		c.txt("%d°"%a,x,605,24,SUB,580,.5)
	if reveal:
		for i in 2:
			for angle in [p.Q_PEAKS,p.C_PEAKS][i]:
				var x=_px(angle,areas[i])
				c.line(x,areas[i].position.y-8,x,areas[2].end.y,colors[i],3.,true)
	for i in 3:
		var r=areas[i]
		var tint=colors[i]
		c.line(r.position.x,r.end.y,r.end.x,r.end.y,Color("53728a"),2)
		c.txt(["石英","方解石","样品 X"][i],54,r.position.y+28,34,tint,680,0,137)
		c.txt("%d 个峰"%p.scans[i].peaks.size(),54,r.position.y+75,26,SUB,580,0,137)
		_profile(c,curves[i],r,tint,4.)
		for a in p.scans[i].peaks:_marker(c,a,curves[i],r,tint,5.3)
		if i<2:
			var pair=[[20.85,26.65],[23.02,29.41]][i]
			c.txt("%.2f°    %.2f°"%pair,1117,r.position.y+10,28,tint,680,1,397)
			if reveal:
				for a in pair:
					_marker(c,a,curves[i],r,tint,8.)
	if reveal:
		# 白色 X 曲线画完以后再突出证据，避免普通峰顶标记盖住颜色。
		for i in 2:
			for a in [p.Q_PEAKS,p.C_PEAKS][i]:_marker(c,a,p.mixture,areas[2],colors[i],9.)
	c.txt("蓝线和橙线分别连接两份已知样品与 X 的特征峰。" if reveal else "先看横轴位置，再看同一角度上有哪些样品出现峰。",600,650,26,TEAL,580,.5,1110)

static func _overlap(c,p):
	c.title_row("两条相近的峰", "放大  2θ 39.4° 附近")
	var u=smoothstep(0.,1.,p.elapsed)
	var lo=lerpf(P.LO,38.9,u)
	var hi=lerpf(P.HI,39.9,u)
	# 末段仅在局部角度窗口降低纵轴上限，防止整谱峰超出图框。
	var ceiling=lerpf(100.,26.,smoothstep(.81,.99,u))
	var r=Rect2(90,233,1040,321)
	var a=P.two_theta(P.QUARTZ[5][0])
	var b=P.two_theta(P.CALCITE[1][0])
	for item in [[69.,BLUE,"石英  39.456°"],[426.,ORANGE,"方解石  39.402°"],[840.,TEXT,"未知样品 X"]]:
		c.box(item[0],164,39,6,item[1],3)
		c.txt(item[2],item[0]+53,166,30,item[1],680)
	for j in 6:
		var t=lerpf(lo,hi,j/5.)
		var x=_px(t,r,lo,hi)
		c.line(x,r.position.y,x,r.end.y,GRID,1.8)
		c.txt("%.1f°"%t,x,r.end.y+33.,26,SUB,580,.5)
	for item in [[p.quartz,BLUE],[p.calcite,ORANGE],[p.mixture,TEXT]]:
		_profile(c,item[0],r,item[1],4.5,hi,lo,hi,ceiling)
	if u>=.999:
		for item in [[a,8.,BLUE],[b,18.,ORANGE]]:
			var x=_px(item[0],r,lo,hi)
			var y=_py(item[1],r,ceiling)
			c.line(x,y,x,r.end.y,item[2],2.4,true)
			_ring(c,Vector2(x,y),item[2],8.)
	c.txt("两条参考峰仅相差约 0.054°，在样品 X 中合成了一个峰。",600,642,31,TEAL,580,.5,1110)

static func thumbnail(c,r:Rect2):
	var p=c.s.powder
	if p.phase!="identified" or not r.has_area():return
	c.line(r.position.x,r.end.y,r.end.x,r.end.y,GRID,2.)
	_profile(c,p.mixture,r,MIX,3.3)
	for a in P.Q_PEAKS:_marker(c,a,p.mixture,r,BLUE,7.)
	for a in p.found:_marker(c,a,p.mixture,r,ORANGE,7.)

static func draw(c):
	var p=c.s.powder
	match p.phase:
		"compare","answer","evidence":_compare(c,p)
		"identified":_overlap(c,p)
		_:_scan(c,p)
