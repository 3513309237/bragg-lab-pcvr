extends Control
## 同一图框、同一时刻与同一纵轴。立体线段及相位箭头由 WaveLesson 提供。
const Lab=preload("res://experiment/Lab.gd")
const TYPE=preload("res://assets/NotoSansSC.ttf")
const CYAN=Color("62ecff")
const VIOLET=Color("d4a4ff")
const GOLD=Color("ffcd70")
const INK=Color("effaff")
const MUTE=Color("accadf")
const GRID=Color("345674")
const SAMPLES=240
var arrow_segments=[]
var s
var last_revision=-1
var clock:float=-1.
var reference_distance:float
var head=FontVariation.new()
var model
var instants={}
var previous_delta=INF
var cyan_line=PackedVector2Array()
var violet_line=PackedVector2Array()
var gold_line=PackedVector2Array()
var filling=PackedVector2Array()

func _ready():
	size=Vector2(1200,492)
	head.base_font=TYPE
	head.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):610}

# 主实验采用空间截面。时间项为 −ωt，横轴为 +kx，波峰随时钟向右传播。
# 准备一组固定的正余弦采样，逐行只变换相位与振幅，不把瞬时位移当成光强。
const Wave=preload("res://physics/WaveFrame.gd")
const Crest=preload("res://scenes/CrestFrame.gd")
const CrestPlot=preload("res://ui/CrestPlot.gd")
const SEGMENTS=192
var cosines=PackedFloat64Array()
var sines=PackedFloat64Array()
var trace=PackedVector2Array()
var guided_mode=0
var meter_fraction=0.
var total_fraction=0.
var row_phases=PackedFloat64Array()
var spatial_wavelength:=-1.
const PLOT_WIDTH=3.*Wave.Optics.LAMBDA

func _prepare_spatial():
	# 两层图的横向视野固定为 0.462 nm。当前波长只改变周期宽度。
	if spatial_wavelength==s.wavelength:return
	spatial_wavelength=s.wavelength
	trace.resize(SEGMENTS+1)
	cosines.resize(SEGMENTS+1)
	sines.resize(SEGMENTS+1)
	for j in SEGMENTS+1:
		var a=TAU*(float(j)/SEGMENTS-.5)*PLOT_WIDTH/spatial_wavelength
		cosines[j]=cos(a)
		sines[j]=sin(a)

func _spatial(x0:float,x1:float,y:float,amp:float,angle:float,c:Color,width:float,mark:=false):
	var a=cos(angle)*amp
	var b=sin(angle)*amp
	var dx=(x1-x0)/SEGMENTS
	stroke(x0,y,x1,y,GRID,1.65)
	for j in SEGMENTS+1:
		trace[j]=Vector2(x0+dx*j,y-a*cosines[j]+b*sines[j])
	if c==GOLD:draw_polyline(trace,Color(GOLD,.13),width+9.,true)
	draw_polyline(trace,c,width,true)
	if mark:
		var center=Vector2((x0+x1)*.5,y-a)
		draw_circle(center,10.,Color("081c30"))
		draw_circle(center,7.,c,true,-1.,true)

func _two_waves(f):
	caption("同一时刻的振动",38,56,38)
	var stretch=s.tour.cue.begins_with("lambda")
	var comparing=stretch and s.wavelength>Wave.Optics.LAMBDA+.00001
	var aligned=s.tour.cue in ["angle","bragg"] and absf(f.relative)<.005*TAU
	var legend="光向右传播  →" if s.stage=="bragg_task" else "固定时刻    位置  →"
	if comparing:legend="浅色轮廓为原波形"
	if aligned:legend="两列波的波峰对齐"
	caption(legend,1158,54,32,Color("75f1b9") if aligned else MUTE,1.)
	stroke(36,78,1164,78)
	var x0=201.
	var x1=930.
	var center=(x0+x1)*.5
	stroke(center,95,center,470,Color(INK,.65),2.7)
	var old_phase=-TAU*Wave.cursor(clock,reference_distance,Wave.Optics.LAMBDA)
	var old_delta=Wave.Optics.phase(s.theta,s.d,Wave.Optics.LAMBDA)
	for j in 3:
		var color=[CYAN,VIOLET,GOLD][j]
		var y=[142.,257.,389.][j]
		var amount=[f.a,f.b,f.sum][j]
		var ph=[f.phase,f.phase+f.relative,f.phase+f.phase_k][j]
		caption(["第 1 层","第 2 层","合成波"][j],38,y+13,37,color)
		if comparing:
			for k in SEGMENTS+1:
				var v=float(k)/SEGMENTS
				var phi=old_phase+TAU*(v-.5)*PLOT_WIDTH/Wave.Optics.LAMBDA
				var first=cos(phi)
				var second=cos(phi+old_delta)
				var value=first if j==0 else second if j==1 else first+second
				trace[k]=Vector2(lerpf(x0,x1,v),y-41.*value)
			draw_polyline(trace,Color(color,.36),3.8,true)
		_spatial(x0,x1,y,41.*(f.amp if j==2 else 1.),ph,color,6. if j==2 else 5.,true)
		caption("%+.2f"%(0. if absf(amount)<.005 else amount),1156,y+14,42,color,1.)
	caption("+",1068,211,39,MUTE,.5)
	# 三个数分别舍入到百分位，合成波始终使用未舍入的位移。
	caption("≈",1068,329,43,MUTE,.5)

func update_signal(state,time,distance):
	var explore=state.stage=="bragg_task" and state.point==1 and state.tasks.model_active(state)
	var guided=explore or (state.stage=="micro" and state.guide.active and state.guide.step in state.guide.MICRO)
	var mode=(1 if explore or state.guide.step=="path" else 2) if guided else 0
	if mode==2:time=Crest.field_time(state,time)
	# 相量的闪亮过渡按真实时间消退，即使波动定格也要更新。
	if mode==guided_mode and last_revision==state.revision and s==state and distance==reference_distance and time==clock:
		if not guided and state.lesson=="chain":model.update_chain(state)
		return
	reference_distance=distance
	s=state
	clock=time
	last_revision=s.revision
	guided_mode=mode
	if guided:
		_prepare_spatial()
		arrow_segments=[]
		instants=Crest.J.measure(s) if mode==2 else Wave.measure(s,time,distance)
		row_phases.resize(s.k)
		for j in s.k:row_phases[j]=instants.rows[j] if mode==2 else instants.phase+j*instants.relative
		total_fraction=clampf(instants.amp/s.k,0.,1.)
		meter_fraction=clampf(s.signal_value/100.,0.,1.)
	else:
		model.present(state,time,distance)
		arrow_segments=model.segments if state.lesson=="chain" else []
		instants=model.current
	get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	queue_redraw()

func caption(value,x,y,sz,col=INK,align=0.):
	var w=head.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	draw_string(head,Vector2(x-w*align,y),value,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,col)

func stroke(x,y,u,v,color=GRID,w=2.):
	draw_line(Vector2(x,y),Vector2(u,v),color,w,true)

func curve(y,amplitude,phase,col,dashes=false):
	var pts=PackedVector2Array()
	for j in 145:
		var p=Vector2(747.+j*2.85,y-amplitude*cos(phase-(j-72)*TAU/72.))
		if not dashes or j%8<5:pts.append(p)
		if (dashes and j%8==5) or j==144:
			if pts.size()>1:draw_polyline(pts,col,4.,true)
			pts.clear()
	draw_circle(Vector2(952.2,y-amplitude*cos(phase)),5.,col,true,-1.,true)

func _curves(delta:float):
	if previous_delta==delta:return
	previous_delta=delta
	cyan_line.clear()
	violet_line.clear()
	gold_line.clear()
	filling.clear()
	for j in SAMPLES+1:
		var u=float(j)/SAMPLES
		var x=lerpf(model.RANGE.x,model.RANGE.y,u)
		var a=cos(-u*TAU)
		var b=cos(-u*TAU+delta)
		var h=model.SCALE_PX
		var y=model.ZERO_Y
		cyan_line.append(Vector2(x,y-a*h))
		violet_line.append(Vector2(x,y-b*h))
		gold_line.append(Vector2(x,y-(a+b)*h))
		filling.append(Vector2(x,y))
		filling.append(gold_line[-1])

func _signed(v:float)->String:
	if absf(v)<.00005:return "≈ 0"
	return "%+.4f"%v if absf(v)<.01 else "%+.3f"%v

func _pair(f):
	_curves(f.delta)
	var x0=model.RANGE.x
	var x1=model.RANGE.y
	var u=model.cursor_pos
	var cursor=lerpf(x0,x1,u)
	var y=model.ZERO_Y
	var h=model.SCALE_PX
	caption("同一观察点",34,55,36)
	caption("时间   %.2f T"%u,327,54,30,CYAN)
	caption("两层相差   %.1f°"%s.pair_phase_deg(),1162,53,30,INK,1.)
	stroke(894,96,894,409)
	for i in range(-2,3):
		var q=y-i*h
		stroke(x0,q,x1,q,Color("8eafc7") if i==0 else GRID,2.5 if i==0 else 1.4)
		caption("%+d"%i if i else "0",x0-18,q+9,24,MUTE,1.)
	for j in 5:
		var px=lerpf(x0,x1,j*.25)
		stroke(px,y-2*h,px,y+2*h,GRID,1.4)
		caption(["0","¼ T","½ T","¾ T","T"][j],px,416,26,MUTE,.5)
	# 从零时刻到当前游标的有符号轨迹。回拖时同步擦回，余下部分用淡金提示。
	var count=clampi(floori(SAMPLES*u)+1,1,SAMPLES+1)
	if count>1:draw_multiline(filling.slice(0,count*2),Color(GOLD,.108),3.5)
	draw_polyline(gold_line,Color(GOLD,.33),3.5,true)
	draw_polyline(cyan_line,CYAN,4.5,true)
	for j in range(0,SAMPLES,7):
		draw_polyline(violet_line.slice(j,mini(j+5,SAMPLES+1)),VIOLET,4.5,true)
	if u>.00001:
		var traced=gold_line.slice(0,count)
		traced.append(Vector2(cursor,y-h*f.sum))
		draw_polyline(traced,Color(GOLD,.19),13.,true)
		draw_polyline(traced,GOLD,5.5,true)
	stroke(cursor,y-2*h-9,cursor,y+2*h+9,Color(INK,.58),2.5)
	var values=[f.a,f.b,f.sum]
	for i in 3:
		var col=[CYAN,VIOLET,GOLD][i]
		var top=128.+i*104
		if i==1:draw_dashed_line(Vector2(921,top-9),Vector2(976,top-9),col,5.,9.,true,true)
		else:stroke(921,top-9,976,top-9,col,5)
		caption(["第 1 层","第 %d 层"%s.other_layer,"两层相加"][i],995,top,30,col)
		caption(_signed(values[i]),1160,top+48,39,col,1.)
	stroke(32,435,1168,435)
	caption("两层合振幅   %.4f"%f.pair_amp,36,475,28,GOLD)
	caption("%d 层平均强度   %s"%[s.n,Lab.pct(s.signal_value)],1160,475,28,MUTE,1.)

func _phasors(f):
	caption("逐层合成   /   前 %d 层"%s.k,34,55,35)
	var unit=model.unit_pixels
	stroke(445,42,445+unit,42,CYAN,4)
	for x in [445.,445.+unit]:stroke(x,35,x,49,CYAN,3)
	caption("单层 = 1",462+unit,51,25,MUTE)
	caption("%d 层平均强度   %s"%[s.n,Lab.pct(s.signal_value)],1160,53,29,INK,1.)
	stroke(712,94,712,408)
	if s.split_loops:
		caption("1–8 层   实线",202,399,26,CYAN,.5)
		caption("9–16 层   虚线",557,399,26,VIOLET,.5)
	else:
		var tip="第 %d 层  ·  右图白色虚线"%s.hover if s.hover else "第二圈为紫色虚线" if model.lap_size>0 and s.k>model.lap_size else "每根箭头代表一层"
		caption(tip,363,404,26,MUTE,.5)
	caption("相邻偏差  %.2f°   ·   纵轴 ±%d"%[absf(rad_to_deg(f.relative)),s.n],942,125,26,MUTE,.5)
	stroke(747,241,1158,241)
	stroke(952,153,952,330)
	curve(241.,87.*f.amp/s.n,f.phase+f.phase_k,GOLD)
	if s.hover:curve(241.,87./s.n,f.phase+(s.hover-1)*f.relative,Color.WHITE,true)
	caption("合振幅   %.5f"%f.amp,951,389,32,GOLD,.5)
	stroke(32,427,1168,427)
	var note="金色实线从起点直连终点，长度表示合振幅。"
	if s.split_loops:note="两组各自从同一点起算，右图仍表示全部 16 层。"
	elif f.amp<.0000001:note="起点与终点重合，所有箭头刚好闭合。"
	elif f.amp<.25:note="起点与终点接近重合，实测残差为 %.6f。"%f.amp
	elif f.amp>s.k*.993:note="箭头几乎同向，合振幅接近 %d 个单层振幅。"%s.k
	caption(note,600,473,29,GOLD,.5)

func _draw():
	if not s or instants.is_empty():return
	if guided_mode==2:
		CrestPlot.draw(self,instants)
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("071a2bfc"))
	if guided_mode:
		stroke(0,3,size.x,3,CYAN,5)
		_two_waves(instants)

		return
	stroke(0,3,1200,3,CYAN,5)
	stroke(32,77,1168,77)
	if s.lesson=="chain":_phasors(instants)
	else:_pair(instants)
