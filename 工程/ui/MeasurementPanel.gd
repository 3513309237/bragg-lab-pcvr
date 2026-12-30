@tool
extends Control
## 同一个面板纹理同时支持桌面坐标和 VR 射线命中。
const Lab=preload("res://experiment/Lab.gd")
const StudyPanel=preload("res://ui/StudyPanel.gd")
const TYPE=preload("res://assets/NotoSansSC.ttf")
const INK=Color("17383d")
const SUB=Color("5a7377")
const TEAL=Color("086c65")
const EDGE=Color("dae6e5")
const GOLD=Color("e89b32")
const ORANGE=Color("ad5906")
const DEEP=Color("113e40")
const SignalSpot=preload("res://ui/Signal.gd")
const Config=preload("res://config/Tuning.gd")
const Travel=preload("res://interaction/Locomotion.gd")
const TaskPanel=preload("res://ui/TaskPanel.gd")
const FocusPanel=preload("res://ui/FocusPanel.gd")
var capture_layout=false
var text_rects=[]
var compact=true
var night=false
var nav
var calibration

func tone(c:Color)->Color:
	if not night:return c
	match c.to_html(false):
		"ffffff":return Color("0a2034")
		"17383d","113e40":return Color("e9f5ff")
		"5a7377":return Color("aec8da")
		"086c65":return Color("79eed4")
		"ad5906":return Color("ffce7c")
		"dae6e5":return Color("31506a")
		"e7f2f0","eef6f5","eef5f8","eff7f4","f2f7f7","eff6f5","f2f5f5":return Color("14344c")
		"f1f6f6":return Color("16344b")
		"ffefd1":return Color("51391b")
	return c
var menu:=""
var quality:=1
var export_note=""
var volume:=.62
var room:=.32
var teaching:=.49
var effects:=.65
var muted:=false
var explain=false
var cutaway=true
var s
var actions=[]
var hot=""
var diagnostic=false
var zoom_phase=false
var vr=false
var info=[]
var fonts={}
var curves={}
var scan_cache={}
var sample_dots=preload("res://ui/SampleDots.gd").new()
var theory_curve=PackedVector2Array()
# 2θ 总图的各横坐标固定，只对已扫描区间的整数像素缓存函数值。
# 实际端点和放大图仍用原始角度计算，缓存与已测最高值完全独立。
func curve_sample(value,settings,index,cache):
	if index<0:return Lab.intensity(value*.5,settings.d,settings.wavelength,settings.n)
	if not cache.has(index):cache[index]=Lab.intensity(value*.5,settings.d,settings.wavelength,settings.n)
	return cache[index]
var arrows=[]
func pick_arrow(id:String):return int(id.get_slice("_",1)) if id.begins_with("arrow_") else 0
var last=-1
var pending=false
var end_screen=false
var teleport_text="观察点"

func _ready():
	if Engine.is_editor_hint():
		s=Lab.new()
		nav=Travel.new()
	size=Vector2(720,1000)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	for weight in [480,580,680]:
		var f=FontVariation.new()
		f.base_font=TYPE
		f.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
		fonts[weight]=f

func box(x,y,w,h,color,r=0,border=null):
	var b=StyleBoxFlat.new()
	b.bg_color=tone(color)
	b.set_corner_radius_all(r)
	if border!=null:
		b.set_border_width_all(2)
		b.border_color=tone(border)
	draw_style_box(b,Rect2(x,y,w,h))

func txt(value,x,y,sz=26,color=INK,weight=580,align=0,max_w=680):
	sz=roundi(sz*Config.FONT_SCALE)
	var font=fonts[weight]
	var text=str(value)
	var width=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	if width>max_w:
		sz=maxi(12,floori(sz*max_w/width))
		width=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	var pos=Vector2(x-width*align,y+(font.get_ascent(sz)-font.get_descent(sz))*.5)
	if capture_layout:
		text_rects.append({"caption":text,"px":sz,"rect":Rect2(pos.x,pos.y-font.get_ascent(sz),width,font.get_height(sz)),"limit":max_w})
	draw_string(font,pos,text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,Color.WHITE if color==Color.WHITE else tone(color))

func line(x,y,u,v,col=EDGE,w=2,dashed=false):
	col=tone(col)
	if dashed:draw_dashed_line(Vector2(x,y),Vector2(u,v),col,w,6,true,true)
	else:draw_line(Vector2(x,y),Vector2(u,v),col,w,true)

func dot(x,y,r,col):
	draw_circle(Vector2(x,y),r,col,true,-1,true)

func key(id,title,x,y,w,h,style=0,disabled=false):
	var bg=Color("e7f2f0")
	var fg=TEAL
	var border=null
	if disabled:
		bg=Color("f2f5f5")
		fg=Color("869da1")
	elif style==1:
		bg=TEAL
		fg=Color("072439") if night else Color.WHITE
	elif style==2:
		bg=Color("ffefd1")
		fg=ORANGE
	elif style==3:
		bg=Color.WHITE
		fg=SUB
		border=EDGE
	if hot==id and not disabled:border=GOLD
	box(x,y,w,h,bg,14,border)
	txt(title,x+w*.5,y+h*.5-1,27,fg,580,.5,w-14)
	if not disabled:actions.append({"id":id,"rect":Rect2(x,y,w,h),"title":title})

func hit(pos:Vector2)->String:
	if arrows:
		var nearest=11.
		var chosen=""
		for item in arrows:
			var d=Geometry2D.get_closest_point_to_segment(pos,item[0],item[1]).distance_to(pos)
			if d<nearest:
				nearest=d
				chosen="arrow_"+str(item[2])
		if chosen:return chosen
	for item in actions:
		if item.rect.has_point(pos):return item.id
	return ""

func invalidate():
	# 由主循环一起提交重绘与纹理更新，避免输入事件先清空 pending。
	pending=true

func _draw():
	text_rects.clear()
	if not s:return
	# 由实际绘制事件发出纹理更新请求，包含同帧内连续的键盘和手柄操作。
	if not Engine.is_editor_hint():get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	pending=false
	actions.clear()
	arrows.clear()
	last=s.revision
	night=s.microscopic and not diagnostic
	box(0,0,720,1000,Color.WHITE,20)
	var micro=s.microscopic
	var result=s.stage in ["pair","result","bresult"]
	var spacing=s.stage in ["spacing","predict"]
	var title="波的叠加" if micro else "两点记录" if s.stage=="pair" else "我的实验结果" if result else "改变晶面间距" if spacing else "进入晶体" if s.stage=="flight" else "实时测量"
	if menu!="" and not diagnostic:
		if menu in ["orientation","reorient","hands"]:preload("res://ui/CalibrationPanel.gd").draw(self)
		elif menu=="tools":FocusPanel.tools(self)
		else:draw_menu()
		return
	if not diagnostic and s.tasks.active(s):
		TaskPanel.draw(self)
		return
	if not diagnostic and s.stage=="select":
		StudyPanel.choices(self)
		return
	if not diagnostic and s.stage=="compare":
		StudyPanel.compare(self)
		return
	if compact and (s.at_bench or micro) and not diagnostic:
		FocusPanel.draw(self)
		return
	if s.stage=="explore":title=s.Study.TITLES[s.study.variable]
	box(32,36,8,36,TEAL,4)
	if not diagnostic and (s.at_bench or micro):
		key("compact","精简",56,22,117,57,3)
	else:txt(title,56,52,35,INK,680)
	if diagnostic:key("diag","返回实验",538,22,150,57,3)
	elif s.stage!="flight":key("settings","设置",576,22,112,57,3)
	line(32,92,688,92)
	if diagnostic:
		txt("设备与输入",32,148,34,TEAL,680)
		for i in info.size():txt(info[i],32,204+49*i,24,INK,480,0,652)
		if vr:key("align","面向正前方，重新定向",32,813,656,58,3)
		key("diag","回到实验",32,882,656,82,1)
		return
	if result:
		results()
		return
	if s.stage=="flight":
		txt("从你标记的暗点出发",360,273,36,TEAL,680,.5)
		txt("θ "+Lab.deg(s.theta)+"    2θ "+Lab.deg(s.arm),360,369,37,INK,580,.5)
		txt("观察光斑如何展开成晶格。",360,489,31,SUB,480,.5)
		draw_actions(false,false)
		return
	if s.stage=="explore":key("overlay","仅本组" if s.study.overlay else "叠加",278,22,120,57,2 if s.study.overlay else 0)
	elif s.stage=="bench" and s.dark:key("pair","两点记录",252,22,149,57,2)
	elif s.at_bench:key("guide","指南",281,22,117,57,3)
	if micro:key("zoomPhase","看曲线" if zoom_phase else "看箭头",238,22,143,57,3)
	if s.at_bench:key("cutaway","看机柜" if cutaway else "教学透视",410,22,150,57,3)
	if micro:key("planes","隐藏晶面" if s.show_planes else "显示晶面",394,22,165,57,3)
	draw_display(micro,spacing)
	draw_actions(micro,spacing)

func readings():
	box(32,108,656,179,Color("081b30"),16)
	SignalSpot.draw_spot(self,Vector2(113,183),71.,s.signal_value)
	txt("X 射线示意",113,260,20,Color("bfd6e6"),480,.5)
	for item in [[200,"晶面角 θ",Lab.deg(s.theta),139],[353,"探测臂 2θ",Lab.deg(s.arm),149],[510,"%d 层强度"%s.n,Lab.pct(s.signal_value),162]]:
		txt(item[1],item[0],146,23,Color("b6ccde"))
		txt(item[2],item[0],197,36,Color("ffcf75") if item[0]==510 else Color.WHITE,680,0,item[3])
	box(201,237,464,12,Color("29445c"),5)
	if s.signal_value>0.:box(201,237,maxf(.01,4.64*s.signal_value),12,Color("ffca6e"),5)

func draw_display(micro,spacing):
	readings()
	if spacing:
		spacing_view()
		return
	if explain:
		details(micro)
	elif micro and zoom_phase:
		phasors()
	else:
		trace()
		axis_summary()
	if not explain:
		principle(micro)

func axis_summary():
	var peak=s.peak_b if s.sample=="B" else s.peak
	var dark=s.dark
	if s.extra:
		peak=s.study.current().peak
		dark=s.study.current().dark
	var sub="2θ  峰 "+(Lab.deg(peak.arm) if peak else "—")+"    暗 "+(Lab.deg(dark.arm) if dark else "—")
	if s.microscopic:sub="比较第 1、%d 层    共 %d 层"%[s.other_layer,s.n] if s.lesson=="pair" else "前 %d / %d 层    逐层合成"%[s.k,s.n]
	elif s.sample=="B" and not s.extra:sub="A 峰 2θ "+Lab.deg(s.peak.arm)+"    B 正在扫描"
	txt(sub,33,540,22,TEAL,580,0,316)
	txt("○ 最高 2θ "+Lab.deg(s.best.arm)+"  "+Lab.pct(s.best.intensity),687,540,22,INK,580,1,333)

func details(micro):
	var delta=Lab.Diffraction.path_difference(s.theta,s.d)
	txt("光从哪里多走了一段路？",34,329,29,TEAL,680)
	txt("第 2 层在入射、出射两侧各多走 d sin θ。",34,378,25)
	txt("ΔL = 2d sin θ = %.5f nm = %.4f λ"%[delta,delta/s.wavelength],34,426,27,TEAL,680)
	txt("Δφ = 2π ΔL / λ    多走一个整波长，波峰重新对齐。",34,476,24)
	txt("I ∝ |A|²    先把各层的波相加，再对合振幅取平方。",34,522,24)
	if s.extra or (s.dark and s.sample=="A"):
		txt("高角侧理论首暗点多走 %dλ/%d，相邻偏差 %.2f°，%d 层绕一圈。"%[s.n+1,s.n,360./s.n,s.n],34,568,22,SUB,480,0,652)
	else:
		txt("一级亮峰满足 2d sin θ = λ。θ 是入射束与晶面的夹角。",34,568,22,SUB,480,0,652)
	if micro:
		key("d","间距 d",32,596,124,65,2 if s.highlight_symbol=="d" else 0)
		key("lambda","波长 λ",165,596,117,65,2 if s.highlight_symbol=="lambda" else 0)
		key("delta","光程差 ΔL",292,596,166,65,2 if s.highlight_symbol=="delta" else 0)
	else:txt("d = %.3f nm    λ = %.3f nm"%[s.d,s.wavelength],32,627,24,SUB)
	key("explain","收起原理",473,596,215,65,3)

func principle(micro):
	box(32,567,656,99,Color("eef5f8"),12)
	var eq="探测臂角 = 2θ    ·    d = %.3f nm    λ = %.3f nm"%[s.d,s.wavelength]
	var desc="晶体转 1°，探测臂转 2°。转过峰顶再回调。"
	if micro:
		eq="ΔL = 2d sin θ = %.4f λ"%(Lab.Diffraction.path_difference(s.theta,s.d)/s.wavelength)
		desc="金线是两层之和。拖动时间不改变平均强度。" if s.lesson=="pair" else "金线是前 %d 层的合成，探测器计入全部层。"%s.k
		if s.lesson=="chain" and s.k==s.n:
			eq="I ∝ |A|²    ·    %d 层合成振幅的平方决定强度"%s.n
			desc="箭头越趋同向，合成波越高，信号越亮。"
		if s.compare9 and s.lesson=="pair":
			desc="第 1、%d 层相差 %.1f°。反相时两波相消。"%[s.other_layer,s.pair_phase_deg()]
	elif s.extra:
		eq="d = %.3f nm     λ = %.3f nm     N = %d"%[s.d,s.wavelength,s.n]
		desc="层数越多，主峰越窄。每组峰高各自归一。" if s.study.variable=="n" else "满足 2d sin θ = λ 时，各层同相增强。"
	elif s.dark and s.sample=="A":
		eq="ΔL = 2d sin θ     ·     本人 Δθ = "+Lab.deg(s.delta)
		desc="角度改变了光程差。走进晶体，看看波怎样叠加。"
	elif s.peak or s.sample=="B":
		eq="2d sin θ = nλ    ·    d = %.3f nm    λ = %.3f nm"%[s.d,s.wavelength]
		desc="相邻两层的光程差等于整数个波长时，信号增强。"
	txt(eq,49,595,24,DEEP,680,0,486)
	txt(desc,49,637,22,SUB,480,0,486)
	key("explain","原理",555,585,117,63,3)

func trace():
	# 固定的 2θ 总轴，靠近峰顶时追加局部放大，不外推未扫区间。
	var zoom=s.signal_value>=94. and (s.sample=="A" or s.extra or (s.stage=="task" and s.tasks.code=="unknown"))
	var width=347. if zoom else 581.
	if s.extra:StudyPanel.key_line(self,315)
	else:
		txt("模拟相对强度 / %",32,315,22,INK,680)
		var legend="● 当前    ○ 最高    ◇ 亮峰    □ 暗点"
		if s.stage=="task":
			legend="● 当前    ○ 最高    □ 已标暗点" if s.tasks.code=="darks" else "● 当前    ○ 已测最高"
		elif s.sample=="B":legend="实线 A     虚线 B"
		txt(legend,685,315,21,TEAL,480,1,430)
	plot_trace(85.,351.,width,116.,30.,54.,0.)
	txt("探测臂角 2θ（°）",85.+width*.5,506,20,SUB,480,.5)
	if zoom:
		box(463,339,225,178,Color("eff6f5"),10)
		txt("局部放大  94–100%",575,357,18,TEAL,580,.5)
		plot_trace(478.,383.,193.,88.,s.arm-.6,s.arm+.6,94.)

func plot_trace(x,y,w,h,lo,hi,bottom):
	var zoom=bottom>0.
	var px=func(a):return x+(a-lo)*w/(hi-lo)
	var py=func(v):return y+(100.-v)*h/(100.-bottom)
	for v in [bottom,(bottom+100.)*.5,100.]:
		var row=py.call(v)
		line(x,row,x+w,row,EDGE,1.6,v>bottom)
		if not zoom:txt(str(int(v)),x-10,row,18,SUB,480,1)
	var count=2 if zoom else 4 if w<400 else 6
	for i in count+1:
		var a=lerpf(lo,hi,float(i)/count)
		var u=px.call(a)
		line(u,y,u,y+h,EDGE,1.)
		txt("%.2f"%a if zoom else str(int(a)),u,y+h+20,17 if zoom else 19,SUB,480,0. if zoom and i==0 else 1. if zoom and i==count else .5)
	var groups=[]
	var marks=[s.best,s.peak,s.dark]
	if s.stage=="task":
		groups=[{"key":s.sample,"spans":s.spans[s.sample],"settings":{"d":s.d,"wavelength":s.wavelength,"n":s.n}}]
		marks=[s.best]+(s.tasks.marks if s.tasks.code=="darks" else [s.tasks.measured])
	elif s.extra or s.stage=="compare":
		groups=s.study.items()
		marks=[s.best,s.study.current().peak,s.study.current().dark]
	else:
		groups=[{"key":"A","spans":s.spans.A,"settings":Lab.Diffraction.preset("d",.2)}]
		if s.sample=="B":
			groups.append({"key":"B","spans":s.spans.B,"settings":Lab.Diffraction.preset("d",.24)})
			marks.append(s.peak_b)
	for group in groups:
		var dashed=group.key=="B" and not group.has("family")
		var col=s.study.color(group) if group.has("family") else ORANGE if dashed else TEAL
		var optics=group.settings
		col=tone(col)
		var cache_key="%s:%d"%[group.key,int(w)]
		if not scan_cache.has(cache_key):scan_cache[cache_key]={}
		var cache=scan_cache[cache_key]
		for span in group.spans:
			var start=maxf(span[0]*2.,lo)
			var finish=minf(span[1]*2.,hi)
			if finish<start:continue
			var pts=PackedVector2Array()
			var first=floori((start-lo)*w/(hi-lo))
			var n=ceili((finish-lo)*w/(hi-lo))-first
			for j in n+1:
				var a=start if j==0 else finish if j==n else lo+(hi-lo)*(first+j)/w
				var val=curve_sample(a,optics,-1 if zoom or j==0 or j==n else first+j,cache)
				if val>=bottom:pts.append(Vector2(px.call(a),py.call(val)))
				if val<bottom or j==n or (dashed and j%14==9):
					if pts.size()>1:draw_polyline(pts,col,3.5,true)
					elif pts.size()==1:dot(pts[0].x,pts[0].y,3.,col)
					pts.clear()
				if dashed and j%14>=10:pts.clear()
	var u=px.call(s.arm)
	line(u,y-3,u,y+h,GOLD,2.,true)
	for m in marks:
		if not m or m.arm<lo or m.arm>hi or m.intensity<bottom:continue
		var c=Vector2(px.call(m.arm),py.call(m.intensity))
		if not m.has("kind"):draw_arc(c,10.,0.,TAU,36,tone(INK),2.5,true)
		elif m.kind=="dark":draw_rect(Rect2(c-Vector2(9,9),Vector2(18,18)),tone(TEAL),false,3.)
		else:draw_polyline(PackedVector2Array([c+Vector2(0,-12),c+Vector2(12,0),c+Vector2(0,12),c+Vector2(-12,0),c+Vector2(0,-12)]),tone(ORANGE),3.,true)
	dot(u,py.call(s.signal_value),6.5,GOLD)

func draw_actions(micro,spacing):
	if s.stage=="explore":
		StudyPanel.controls(self)
		return
	box(32,679,656,71,Color("eff7f4"),13)
	dot(57,714,6,TEAL)
	txt(s.display_hint(),76,714,24,DEEP,480,0,593)
	if s.stage=="flight":
		key("skip","跳过穿梭，直接到达",32,784,656,84,1)
		key("back","回到实验台",32,883,656,82,3)
	elif spacing:
		if s.stage=="spacing":
			key("spacingDown","减小间距",32,782,198,82)
			key("spacingUp","拉到 0.240 nm",240,782,262,82)
			key("confirm","确认 B",512,782,176,82,1,s.d<.24-1e-9)
		else:
			key("left","预测向左移",32,782,206,82)
			key("right","预测向右移",250,782,206,82)
			key("scanB","直接测量",468,782,220,82,1)
		key("mainReport","回到报告",32,880,316,82,3)
		key("study","自由探索",359,880,329,82,0)
	elif micro:
		key("reveal","按住逐层显示",32,762,221,66,1,s.k==s.n)
		key("less","退一层",263,762,117,66,0,s.k==2)
		key("freeze","继续" if s.frozen else "定格",390,762,99,66,2 if s.frozen else 0)
		key("compare","看 1、2 层" if s.compare9 else "看 1、%d 层"%s.opposed_layer,499,762,189,66,2 if s.compare9 else 0)
		key("returnDark","返回原角" if s.extra else "回到我的暗点",32,838,216,66,2 if not s.observed_dark and absf(s.theta-s.snapshot.theta)>1e-9 else 0)
		key("ghost","原角对照" if s.extra else "暗点对照",258,838,145,66,2 if s.ghost else 0,s.k!=s.n)
		key("slow","常速" if s.slow else "慢放",413,838,110,66,2 if s.slow else 0)
		key("teleport",teleport_text,533,838,155,66,3)
		key("back","回到台面",32,914,172,65,3)
		key("minus","− 0.01°",214,914,131,65)
		key("plus","+ 0.01°",355,914,131,65)
		if s.extra:key("study","换条件",496,914,192,65,1)
		else:key("result","查看结果",496,914,192,65,1,not s.restored or s.k!=s.n)
	else:
		key("minus","− 0.01°",32,781,148,80)
		key("plus","+ 0.01°",191,781,148,80)
		key("peak","标记 B 峰" if s.sample=="B" else "重标亮峰" if s.peak else "标记亮峰",350,781,164,80,1)
		key("dark","重标暗点" if s.dark else "标记暗点",525,781,163,80,1 if s.peak else 0,s.sample=="B")
		key("prev","回看上次",32,876,159,82,3,not s.attempts.any(func(m):return m.sample==s.sample))
		key("reset","重开",202,876,110,82,3)
		if s.sample=="A":
			key("enter","舒适淡入",323,876,175,82,0,not s.dark)
			key("fly","沿光束进入",509,876,179,82,1,not s.dark)
		else:
			key("next","回看下一次",323,876,175,82,3,s.history<0)
			key("study","换条件",509,876,179,82,0)

func map_point(a:float,b:float)->Vector2:
	return Vector2(88+(a-30)*580/24,548-b*1.39)

func chart(offset=0):
	draw_set_transform(Vector2(0,offset))
	txt("相对强度（%）",34,360,25,INK,680)
	txt("扫描曲线     ○ 峰    □ 暗    │ 当前" if s.sample=="A" else "●   样品 A      △   样品 B",686,360,21,TEAL,480,1)
	if s.sample=="B" and s.peak and s.prediction:
		var anchor=map_point(s.peak.arm,100).x
		var destination=anchor+(-32 if s.prediction=="左" else 32)
		line(anchor,395,destination,395,ORANGE,2,true)
		dot(destination,395,6,ORANGE)
		dot(destination,395,4,Color.WHITE)
	for v in [0,50,100]:
		var y=map_point(30,v).y
		txt("100%" if v==100 else str(v),75,y,19,SUB,480,1)
		line(88,y,668,y,EDGE,1.5,v>0)
	for a in [30,34,38,42,46,50,54]:
		var x=map_point(a,0).x
		line(x,409,x,548,Color("e6eded"),1.5)
		txt(a,x,574,20,SUB,480,.5)
	txt("探测臂角 2θ（°）",378,607,20,SUB,480,.5)
	for name_sample in ["A","B"]:
		var col=TEAL if name_sample=="A" else ORANGE
		for seg in s.spans[name_sample]:
			var pts=PackedVector2Array()
			var d=.2 if name_sample=="A" else .24
			pts.append(map_point(2*seg[0],Lab.intensity(seg[0],d)))
			for j in range(floori(seg[0]*100)+1,ceili(seg[1]*100-1e-9)):
				var idx=j if name_sample=="A" else -j
				if not curves.has(idx):curves[idx]=map_point(j/50.,Lab.intensity(j/100.,d))
				pts.append(curves[idx])
			if seg[0]==seg[1]:dot(pts[0].x,pts[0].y,5,col)
			else:
				pts.append(map_point(2*seg[1],Lab.intensity(seg[1],d)))
				if name_sample=="A":draw_polyline(pts,col,4,true)
				else:
					var parts=PackedVector2Array()
					for j in pts.size()-1:
						if j%24<15:parts.append_array(PackedVector2Array([pts[j],pts[j+1]]))
					if parts:draw_multiline(parts,col,3,true)
	var cursor=map_point(s.arm,s.signal_value)
	line(cursor.x,400,cursor.x,548,GOLD,2.5,true)
	dot(cursor.x,cursor.y,10,Color.WHITE)
	dot(cursor.x,cursor.y,8,GOLD)
	for m in [s.peak,s.dark,s.peak_b]:
		if not m:continue
		var u=map_point(m.arm,m.intensity)
		if m.kind=="dark":box(u.x-7,u.y-7,14,14,Color.WHITE,1,TEAL)
		elif m.sample=="B":
			draw_polyline(PackedVector2Array([u+Vector2(-9,8),u+Vector2(0,-8),u+Vector2(9,8),u+Vector2(-9,8)]),ORANGE,3,true)
		else:draw_arc(u,9,0,TAU,32,TEAL,4,true)
	draw_set_transform(Vector2.ZERO)

func phasors():
	box(32,300,656,251,Color("f2f7f7"),15)
	var pts=Lab.chain(s.theta,s.d,s.k,s.wavelength)
	var ref=Lab.chain(s.snapshot.theta,s.snapshot.d,s.n,s.snapshot.wavelength)
	var origin=Vector2(162,424)
	# 暗点和当前角度使用同一缩放比例。
	var world=Rect2(Vector2.ZERO,Vector2.ZERO)
	for p in (pts+ref if s.ghost else pts):world=world.expand(Vector2(p[0],-p[1]))
	var mag=minf(127.,minf(335./maxf(1.,world.size.x),201./maxf(1.,world.size.y)))
	origin=Vector2(219,425)-world.get_center()*mag
	if s.ghost:plot_vectors(ref,true,origin,mag)
	plot_vectors(pts,false,origin,mag)
	var tip=Vector2(pts[-1][0],-pts[-1][1])
	txt("前 %d 层  /  共 %d 层"%[s.k,s.n],668,337,26,TEAL,680,1)
	txt("第 %d 层"%s.hover if s.hover else "每根箭头代表一层",668,383,22,SUB,580,1)
	txt("合振幅  %.4f"%tip.length(),668,430,24,ORANGE,680,1)
	txt(("虚线为进入时" if s.extra else "虚线为我的暗点") if s.ghost else "金色线为合成方向",668,483,21,SUB,480,1)
	txt("读数始终汇总 %d 层"%s.n,668,523,21,SUB,480,1)

func plot_vectors(pts,is_ghost,origin,mag):
	var a=origin
	for i in range(1,pts.size()):
		var b=origin+Vector2(pts[i][0],-pts[i][1])*mag
		var col=Color("8f9eaa") if is_ghost else GOLD if s.hover==i else TEAL
		line(a.x,a.y,b.x,b.y,col,2.6 if is_ghost else 7 if s.hover==i else 3.4,is_ghost)
		if not is_ghost:
			arrows.append([a,b,i])
			for signum in [-1,1]:
				var c=b-(b-a).normalized().rotated(signum*.56)*minf(18.,mag*.47)
				draw_line(b,c,tone(col),2.3,true)
		a=b
	if not is_ghost:
		if a.distance_to(origin)>1.:line(origin.x,origin.y,a.x,a.y,ORANGE,2.5,false)
		if a.distance_to(origin)>11.:
			for signum in [-1,1]:
				var tip=a-(a-origin).normalized().rotated(signum*.45)*10.
				draw_line(a,tip,ORANGE,2.5,true)
		dot(origin.x,origin.y,3,INK)
		dot(a.x,a.y,3,GOLD)

func spacing_view():
	txt("晶面间距",32,380,30,INK,680)
	txt("%.3f nm"%s.d,686,380,32,TEAL,680,1)
	var x=226+(s.d-.2)*6500
	for a in [125,x]:
		box(a,420,16,150,TEAL,7)
		for i in 4:dot(a+8,430+i*43,11,Color("7fcdb7"))
	line(145,492,x,492,GOLD,4,true)
	txt("沿法线调节",680,492,23,SUB,580,1)
	txt("角度保持不变，观察间距如何影响强度。",34,628,26,DEEP)

func results():
	var both=s.stage=="bresult"
	txt("双样品对照    A 与 B" if both else "样品 A   /   本人记录",32,147,27,TEAL,680)
	for pair in [[34,"标记"],[195,"晶面角 θ"],[365,"探测臂角 2θ"],[563,"强度"]]:txt(pair[1],pair[0],208,22,SUB)
	for i in 2:
		var m=s.peak if i==0 else s.peak_b if both else s.dark
		var y=267+i*72
		line(32,y-35,688,y-35)
		for pair in [[34,m.sample+(" 亮峰" if m.kind=="peak" else " 暗点")],[195,Lab.deg(m.theta)],[365,Lab.deg(m.arm)],[563,Lab.pct(m.intensity)]]:
			txt(pair[1],pair[0],y,26,INK,580,0,130)
	if both:
		chart(60)
		txt("本人峰差  2θB − 2θA   "+Lab.deg(s.shift),32,735,31,TEAL,680)
		txt(("预测向"+s.prediction+"移，" if s.prediction else "晶面间距增大，")+"实测向"+("左" if s.shift<0 else "右")+"移。",32,803,26,SUB)
	else:
		box(32,415,656,155,DEEP,20)
		txt("晶面角差 Δθ",64,492,28,Color("c7ede6"))
		txt(Lab.deg(s.delta),650,487,68,Color.WHITE,680,1)
		if s.stage=="pair":
			txt("理想晶体 A     d = 0.200 nm     λ = 0.154 nm",32,635,26,TEAL,580)
			txt("角度只变化了 "+Lab.deg(s.delta)+"，信号却接近消失。",32,716,27,INK,580)
			txt("下一步，进入自己的暗点，观察波的叠加。",32,778,25,SUB)
			key("back","回到台面",32,881,191,82,3)
			key("enter","舒适淡入",235,881,214,82,0)
			key("fly","沿光束进入",461,881,227,82,1)
			return
		txt("亲手复亮    θ "+Lab.deg(s.restored.theta)+"    2θ "+Lab.deg(s.restored.arm)+"    "+Lab.pct(s.restored.intensity),32,629,28,TEAL,680,0,650)
		txt("亮峰时各层同向。到第一个暗点，相邻两层只",32,700,25,SUB)
		txt("相差一点，但 16 根箭头首尾相接后接近闭合。",32,745,25,SUB)
		txt("理论    θ 峰 22.644°    θ 暗 24.146°    Δθ 1.502°",32,800,23,SUB)
		txt("分别舍入显示，角度差由完整精度的读数计算。",32,839,21,SUB,480)
	key("reset","重新开始",32,881,192,82,3)
	if not both:
		key("sample","拉开晶面",236,881,185,82)
		key("study","自由探索",433,881,255,82,1)
		key("previewMenu" if s.preview_mode else "saveReport","返回预览" if s.preview_mode else "保存报告",275,22,158,57,0)
		key("end","结束",445,22,117,57,3)
	else:
		key("previewMenu" if s.preview_mode else "saveReport","返回预览" if s.preview_mode else "保存报告",373,22,185,57,0)
		key("study","自由探索",236,881,226,82,1)
		key("mainReport","回到报告",474,881,214,82,0)
		key("resumeStudy","继续测 B",416,106,135,66,0)
		key("end","结束",562,106,126,66,3)

func draw_menu():
	var sites=menu=="locations"
	box(32,36,8,36,TEAL,4)
	txt("选择观察位置" if sites else "操作指南" if menu=="guide" else "保存本次报告" if menu=="saved" else "视角与设备",56,52,35,INK,680)
	key("closeMenu","返回实验",515,22,173,57,3)
	line(32,92,688,92)
	if menu=="saved":
		txt(export_note,360,318,30,TEAL,680,.5,654)
		txt("关闭预览后，请从正式实验入口重新测量。" if s.preview_mode else "报告包含本次的亮峰、暗点、手动复亮和拓展记录。",360,424,24,INK,480,.5,654)
		txt("已采集的步长和计数数据会另存为同名 CSV。",360,488,24,SUB,480,.5,654)
		key("closeMenu","返回结果",32,860,656,93,1)
		return
	if menu=="guide":
		var chapters=[
			["先找到亮峰","手柄靠近大轮边缘，扣住食指扳机沿圆周转动。" if vr else "鼠标左键拖住大轮边缘，绕轴转动。","转过最亮处再回调，用小轮或 ±0.01° 微调。"],
			["留下两次读数","松开后用射线点「标记亮峰」，再增大晶面角。" if vr else "松开后点「标记亮峰」，再增大晶面角。","在第一个谷底标暗点。标错可回看并重新标记。"],
			["走进晶体","定格后拖时间，再看第 1、9 层并展开箭头。","在自己的暗点看完 16 层，反转大轮，恢复至 99%。"],
			["移动与召回","侧握选地面，绿色时扣扳机确认，松开侧握取消。" if vr else "右键预览，左键确认。F 切换漫游，用 WASD 走动。","设置中可单独校准站高或确认新方向。" if vr else "C 返回操作位，Home 复位，T 打开观察位。"]]
		for i in chapters.size():
			var top=116+175*i
			var row=chapters[i]
			box(32,top,656,158,Color("eef6f5"),15)
			txt("%02d    "%[i+1]+row[0],54,top+31,27,TEAL,680)
			txt(row[1],54,top+80,24,INK,480,0,614)
			txt(row[2],54,top+123,24,INK,480,0,614)
		txt("手轮、透视和可见射线用于教学，真实 X 射线不可见。",360,848,22,SUB,480,.5,650)
		key("closeMenu","返回实验",32,898,656,75,1)
		return
	if menu=="sound":
		txt("声音设置",32,135,27,TEAL,680)
		var rows=[["总音量",volume,"volDown","volUp"],["实验室环境声",room,"roomLess","roomMore"],["操作与穿梭音效",effects,"fxLess","fxMore"],["教学提示音",teaching,"eduLess","eduMore"]]
		for i in 4:
			var y=177.+i*144
			var row=rows[i]
			txt(row[0],32,y,29,INK,680)
			txt("%d%%"%roundi(100*row[1]),686,y,26,TEAL,580,1)
			box(32,y+34,656,10,EDGE,5)
			if row[1]>.0:box(32,y+34,row[1]*656,10,TEAL,5)
			key(row[2],"减小",32,y+51,322,61)
			key(row[3],"增大",366,y+51,322,61)
		txt("关闭声音后，所有测量仍可通过光斑和数字完成。",32,747,24,SUB,480)
		key("mute","取消静音" if muted else "全部静音",32,775,656,73,2 if muted else 0)
		key("settings","返回设置",32,875,656,81,1)
		return
	if sites:
		txt("先选择位置，确认后移动。角度与记录保持不变。",32,133,24,SUB,480)
		for i in Travel.SITES.size():
			var x=32+335*(i%2)
			var y=173+149*floori(i/2.)
			var tone=1 if nav.pending==i else 2 if s.point==i else 0
			key("site_"+str(i),"%02d   %s"%[i+1,Travel.TITLES[i]],x,y,321,75,tone)
			txt(Travel.NOTES[i],x+160,y+102,22,SUB,480,.5,315)
		box(32,626,656,90,Color("f1f6f6"),10)
		var where="待选择" if nav.pending<0 else Travel.TITLES[nav.pending]
		txt("落点    "+where,54,668,27,INK,580)
		key("land","确认落点",456,639,216,64,1,nav.pending<0)
		key("bestView","回到最佳观察位",32,741,322,75,3)
		key("recall","返回操作位",367,741,321,75,3)
		txt("自由传送",34,868,26,TEAL,680)
		txt("按住侧握键指向地面，绿色可落脚，扣扳机确认。" if vr else "右键指向地面，移动鼠标预览，左键确认。",34,914,24,INK)
		txt("松开侧握键取消。移动后可转头和走动。" if vr else "再次右击取消。F 切换漫游，WASD 移动。",34,955,23,SUB)
		return
	txt("观察与定位",32,133,26,TEAL,680)
	if vr:
		key("height","校准站高",32,168,210,69)
		key("align","重新定向",254,168,210,69)
	else:
		if s.stage=="micro" or s.guide.step=="report":txt("当前视角已对准实验内容",32,202,26,SUB)
		else:key("roam","返回环视  F" if nav.walking else "第一人称漫游  F",32,168,432,69)
	key("bestView","最佳位置",476,168,212,69)
	key("recall","返回操作位" if s.microscopic else "回到仪器前",32,253,320,69)
	if s.stage=="inside_task":key("locations","五个观察位",367,253,321,69)
	else:key("readings","测量记录",367,253,321,69)
	txt("头显面板    距离 %d%%    倾角 %d°"%[roundi(nav.reach*100.),roundi(rad_to_deg(nav.tilt))],32,374,25,TEAL,680)
	key("nearPanel","移近",32,412,151,67,3)
	key("farPanel","移远",195,412,151,67,3)
	key("tiltUp","上倾",358,412,151,67,3)
	key("tiltDown","下倾",521,412,167,67,3)
	key("defaults","恢复默认面板",32,496,314,63,3)
	key("hands","校准手柄外观",362,496,326,63,3)
	txt("画质与声音",32,610,26,TEAL,680)
	for i in 3:key("quality"+str(i),["流畅","均衡","精细"][i],32+i*222,644,211,68,1 if quality==i else 0)
	key("sound","声音设置",32,728,263,67)
	key("mute","取消静音" if muted else "静音    ·    总音量 %d%%"%roundi(volume*100.),307,728,381,67,2 if muted else 0)
	txt("左手 Y 打开辅助菜单，右手 B 返回或复位视图。" if vr else "F1 辅助菜单  ·  M 设置  ·  Home 复位视图  ·  F3 诊断",360,840,22,SUB,480,.5,654)
	key("diag","设备诊断",32,882,210,82,3)
	key("guide","操作指南",254,882,210,82,0)
	key("closeMenu","回到实验",476,882,212,82,1)
