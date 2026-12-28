extends RefCounted
## 沿 Y 轴正交投影，+X 向右、−Z 向上。白点和横向位移同身边的立体波形一致。
## 金色曲线是相干合成后的场。右表只读完整晶体的相对光强，与可见的层数无关。
const F=preload("res://scenes/CrestFrame.gd")
const Spot=preload("res://ui/Signal.gd")
const Lab=preload("res://experiment/Lab.gd")
const BASE=Color("071b30")
const GRID=Color("2c4d69")
const INK=Color("effaff")
const MUTE=Color("abcbe1")
const CYAN=F.CYAN
const LILAC=F.VIOLET
const GOLD=F.GOLD
const SCALE=398./F.PERIOD
const X1=1335.
const BASELINE=225.
const REF=BASELINE
const TOTAL=845.
const ROW0=250.
const DY=66.
const TOP=155.
const BOTTOM=657.

static func _arrow(c,x,y,dx,dy,tint:Color,w=4.):
	var a=Vector2(x,y)
	var b=Vector2(dx,dy)
	if a.distance_to(b)<.1:return
	var d=a.direction_to(b)
	var end=b-d*minf(24.,.53*a.distance_to(b))
	var wing=Vector2(-d.y,d.x)*minf(14.,.37*a.distance_to(b))
	c.draw_line(a,end,tint,w,true)
	c.draw_colored_polygon(PackedVector2Array([end+wing,b,end-wing]),tint)

static func _spot(c,x,y,r):
	Spot.draw_spot(c,Vector2(x,y),r,c.meter_fraction*100.)
	c.draw_arc(Vector2(x,y),r,0.,TAU,96,Color("42718c"),3.,true)

static func _meter(c):
	var center=1618.
	c.stroke(1450.,145.,1450.,928.,GRID,3.)
	c.caption("16 层光强",center,198,40,INK,.5)
	_spot(c,center,353,128.)
	var y0=532.
	var y1=793.
	var x=center-39.
	var fill=(y1-y0)*c.meter_fraction
	c.draw_rect(Rect2(x-41,y0-7.,82.,y1-y0+14.),Color("15334b"))
	c.draw_rect(Rect2(x-41,y0-7.,82.,y1-y0+14.),Color("7091a8"),false,3.,true)
	for i in 5:
		var y=y1-(y1-y0)*i/4.
		c.stroke(x+49,y,x+68,y,MUTE,2.5)
		if i%2==0:c.caption(str(i*25),x+80,y+10,32,MUTE)
	if fill>0.:
		c.draw_rect(Rect2(x-33,y1-fill,66.,fill),Color("ffbb4c"))
		c.draw_rect(Rect2(x-33,y1-fill,66.,minf(6.,fill)),Color("fff4b2"))
	c.caption(Lab.pct(c.s.signal_value),center,893,51,GOLD,.5)

static func _header(c,title,info):
	c.draw_rect(Rect2(0.,0.,1800.,8.),Color("52e7eb"))
	c.caption(title,48,83,56,INK)
	c.caption(info,1751,81,45,F.CYAN,1.)
	c.stroke(42.,119.,1758.,119.,GRID,3.)

static func overhead(s,i:int,phase:float,relative:float,anchor:=X1)->Vector2:
	# 横向间距按 d cos θ 投影，纵向按一周期 398 像素展开。缩短第 10 层显示间距不改变相位。
	var step=76.*(s.d/.2)*cos(deg_to_rad(s.theta))/.923
	return Vector2(anchor-i*step,REF-SCALE*F.crest_distance(i,relative,phase))

static func _ring(c,at):
	c.draw_circle(at,25.,BASE,true,-1.,true)
	c.draw_arc(at,25.,0.,TAU,56,CYAN,6.,true)
	c.draw_circle(at,10.,INK,true,-1.,true)

static func _point(c,at:Vector2,tint:Color,r:=14.):
	c.draw_circle(at,2.1*r,Color(tint,.115),true,-1.,true)
	c.draw_circle(at,1.43*r,Color(tint,.30),true,-1.,true)
	c.draw_circle(at,r,tint,true,-1.,true)
	c.draw_circle(at,r*.65,INK,true,-1.,true)

static func _track(c,f,i,anchor,tint,width,mark):
	var pt=overhead(c.s,i,f.phase,f.relative,anchor)
	var p=PackedVector2Array()
	var tone=PackedColorArray()
	var amplitude=19. if anchor==X1 else 42.
	for j in 81:
		var y=lerpf(TOP,BOTTOM,j/80.)
		var a=TAU*(REF-y)/(F.PERIOD*SCALE)+f.phase+(i-1)*f.relative
		p.append(Vector2(pt.x+amplitude*(cos(a)-1.),y))
		tone.append(Color(tint,.8+.2*cos(a)))
	c.draw_polyline(p,Color(tint,.11),width*2.7,true)
	c.draw_polyline_colors(p,tone,width,true)
	if mark:
		if i==1:_ring(c,pt)
		else:_point(c,pt,tint,16. if i==9 else 12.)
	return pt

static func _ruler(c,left,right):
	c.draw_rect(Rect2(left,REF-13.,right-left,26.),Color(.36,.84,1.,.095))
	c.stroke(left,REF,right,REF,Color("7fa6b9"),2.8)

static func _total(c,f,pair:=false):
	c.stroke(42.,736.,1408.,736.,GRID,2.)
	var mag=F.pair_magnitude(f.relative)*.5 if pair else f.amp/16.
	var phase=F.pair_argument(1,f.relative) if pair else f.phase_k
	c.caption("两层合波" if pair else "16 层合波",49.,TOTAL+14.,43,GOLD)
	c._spatial(293.,1394.,TOTAL,68.*mag,phase+f.phase,GOLD,7.5)

static func _arrival(c,f):
	# 仍是同一幅 16 层出射俯视图。向前多显示一个周期，让同发的圆点也落在图内。
	_header(c,"出射波俯视图    ·    波峰几乎对齐","θ  %.3f°"%c.s.theta)
	const WL=239.
	const Y=455.
	const ORIGIN=1110.
	var step=62.*cos(deg_to_rad(c.s.theta))/.923
	c.stroke(131.,Y,1195.,Y,Color("85acc3"),3.)
	c.draw_rect(Rect2(131.,Y-15.,1064.,30.),Color(CYAN,.10))
	_arrow(c,79.,473.,79.,290.,CYAN,6.)
	c.caption("出射",79.,548.,36,CYAN,.5)
	c.caption("层号",79.,705.,34,MUTE,.5)
	for i in 16:
		var x=ORIGIN-i*step
		var p=PackedVector2Array()
		var tint=F.color_of(i)
		var selected=i in [0,1]
		for k in 91:
			var y=lerpf(TOP,BOTTOM,k/90.)
			var phi=TAU*(Y-y)/WL+f.rows[i]
			p.append(Vector2(x+15.*(cos(phi)-1.),y))
		c.draw_polyline(p,Color(tint,.95 if selected else .55),9. if selected else 6.,true)
		var q=Vector2(x,Y+f.rows[i]*WL/TAU)
		if i==0:
			var lead=q+Vector2.UP*WL
			_point(c,lead,INK,17.)
			var poly=PackedVector2Array()
			for d in [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]:poly.append(q+d*21.)
			c.draw_colored_polygon(poly,GOLD)
			c.draw_dashed_line(Vector2(x+52.,lead.y),Vector2(x+52.,q.y),GOLD,4.,13.,true,true)
			for v in [lead.y,q.y]:c.stroke(x+32.,v,x+72.,v,GOLD,3.)
			c.caption("同时出发",1207.,lead.y+12.,39,INK)
			c.caption("一个波长",1207.,(q.y+lead.y)*.5+12.,38,GOLD)
			c.caption("后一波峰",1207.,q.y+12.,39,GOLD)
		elif i==1:_ring(c,q)
		else:_point(c,q,tint,10.)
		c.caption(str(i+1),x,705.,39 if selected else 33,tint,.5)
	_total(c,f)

static func _overview(c,f,id):
	var locating=id=="look_ready" or id=="look"
	var title="出射波俯视图"
	var detail="θ  %.3f°"%c.s.theta
	if locating:title="第 2 层与第 10 层相隔八层"
	elif id in ["restore","restored"]:title="16 层出射波峰"
	_header(c,title,detail)
	_ruler(c,144.,1402.)
	_arrow(c,85.,458.,85.,286.,CYAN,6.)
	c.caption("出射",85.,526.,37,CYAN,.5)
	c.caption("层号",85.,705.,35,MUTE,.5)
	for i in 16:
		var tone=F.color_of(i)
		var accent=i in [1,9]
		if locating and not accent:tone=Color("3f5980")
		var loc=_track(c,f,i,X1,tone,11. if accent else 7.,true)
		c.caption(str(i+1),loc.x,705.,43 if accent else 35,tone,.5)
	if locating:
		var a=overhead(c.s,9,0.,f.relative).x
		var b=overhead(c.s,1,0.,f.relative).x
		c.draw_rect(Rect2(a-25,537,b-a+50,112),Color(BASE,.94))
		c.stroke(a,560,b,560,INK,3.)
		for i in 9:
			var x=lerpf(a,b,i/8.)
			c.stroke(x,550,x,570,INK,3.)
		c.caption("相隔 8 个晶面间距",(a+b)*.5,624,38,INK,.5)
	_total(c,f)

static func _compare(c,f,_id):
	_header(c,"同一截面上的波峰和波谷","相位差  %.1f°"%absf(wrapf(rad_to_deg(f.relative*8.),-180.,180.)))
	const DIV=803.
	const ANCHOR=805.
	c.stroke(DIV,149.,DIV,705.,GRID,2.)
	_ruler(c,67.,770.)
	var pt=overhead(c.s,9,0.,f.relative,ANCHOR)
	var ring_point=overhead(c.s,1,0.,f.relative,ANCHOR)
	var trough=pt.x+42.*(cos(8.*f.relative)-1.)
	c.stroke(trough,REF,ring_point.x,REF,INK,3.5)
	for i in [1,9]:
		var tone=F.color_of(i)
		var pos=_track(c,f,i,ANCHOR,tone,11.,i==1)
		c.caption("第 %d 层"%(i+1),pos.x,705.,37,tone,.5)
	_arrow(c,407.,496.,407.,330.,CYAN,5.)
	c.caption("出射",407.,554.,40,CYAN,.5)
	c.caption("俯视",407.,706.,35,MUTE,.5)
	_point(c,Vector2(trough,REF),LILAC,17.)
	c.caption("近波谷",pt.x+50.,REF+60.,37,LILAC)
	c.caption("波峰",ring_point.x-74.,REF+60.,37,CYAN,1.)
	var x=1107.
	c.draw_rect(Rect2(x-14.,159.,28.,520.),Color(.6,.9,1.,.10))
	c.stroke(x,163.,x,658.,Color(INK,.68),2.)
	for j in 2:
		var tint=CYAN if j==0 else LILAC
		var phase=f.phase+j*8.*f.relative
		var y=302.+j*247.
		c.caption("第 2 层" if j==0 else "第 10 层",840.,y-92.,37,tint)
		c._spatial(839.,1375.,y,71.,phase,tint,6.)
		_arrow(c,x,y,x,y-71.*cos(phase),tint,11.)
	c.caption("振动对照",x,706.,35,MUTE,.5)
	_total(c,f,true)

static func _pairs(c,f,id):
	var k=F.pair_count(c.s)
	var collapse=F.collecting(c.s)
	var txt="相隔八层的波两两相加" if id in ["pairs_ready","pairs"] else "八组波叠加" if id=="collect" else "16 层散射波几乎抵消"
	_header(c,txt,"θ  %.3f°"%c.s.theta)
	c.caption("前八层",469.,177.,36,CYAN,.5)
	c.caption("后八层",845.,177.,36,LILAC,.5)
	c.caption("两层合波",1233.,177.,36,GOLD,.5)
	var amp=F.pair_magnitude(f.relative)*19.
	for j in 8:
		var i=F.PAIR_ORDER[j]
		var y=ROW0+j*DY
		var selected=j<k
		var t=smoothstep(0.,.62,c.s.tour.elapsed-F.PAIR_START[j]) if id=="pairs" else 1.
		var fg=lerpf(.66,1.,t) if selected else .79 if id=="pairs_ready" else .64
		fg*=1.-.11*collapse
		if selected and j==k-1 and k<8:c.draw_rect(Rect2(39.,y-30.,1362.,60.),Color(CYAN,.084))
		c.caption("%d"%(i+1),87.,y+12.,38,CYAN*fg,.5)
		c.caption("+",162.,y+12.,34,MUTE*fg,.5)
		c.caption("%d"%(i+9),243.,y+12.,38,LILAC*fg,.5)
		c._spatial(330.,608.,y,19.,f.phase+(i-1)*f.relative,CYAN*fg,4.8)
		c.caption("+",661.,y+13.,36,MUTE*fg,.5)
		c._spatial(705.,985.,y,19.,f.phase+(i+7)*f.relative,LILAC*fg,4.8)
		if selected:
			var phase=F.pair_argument(i,f.relative)+f.phase
			c.caption("=",1041.,y+12.,35,MUTE*fg,.5)
			c._spatial(1090.,1376.,y,amp,phase,GOLD*fg,5.)
			if collapse>0. and collapse<.96:
				var down=smoothstep(0.,.64,collapse)
				var across=smoothstep(.64,1.,collapse)
				c._spatial(lerpf(1090.,293.,across),lerpf(1376.,1394.,across),lerpf(y,TOTAL,down),amp,phase,Color(GOLD,.55),4.)
	if collapse>=.96:_total(c,f)
	elif id in ["pairs_ready","pairs"]:
		c.stroke(42.,753.,1408.,753.,GRID,2.)
		c.caption("层号相差 8",48.,860.,39,MUTE)
		c.caption("已配对    %d / 8"%k,1376.,860.,43,GOLD,1.)

static func draw(c,f):
	if c.s.tour.is_overhead():return
	var id=F.cue(c.s)
	c.draw_rect(Rect2(Vector2.ZERO,c.size),BASE)
	_meter(c)
	if id=="aligned":_arrival(c,f)
	elif id=="opposed" or (id=="look" and c.s.tour.elapsed>=F.J.LOCATE+F.J.COMPRESS):_compare(c,f,id)
	elif id in F.GROUPS:_pairs(c,f,id)
	else:_overview(c,f,id)
