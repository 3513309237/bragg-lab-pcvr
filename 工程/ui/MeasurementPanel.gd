@tool
extends Control
## 同一个面板纹理同时支持桌面坐标和 VR 射线命中。
const Lab=preload("res://experiment/Lab.gd")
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
var scan_cache={}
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
	# 编辑器预览，正式运行时由 GuidedPanel 绘制教学页面。
	txt("晶面之间",360,403,54,TEAL,680,.5)
	txt("布拉格衍射与 XRD 物相鉴别",360,516,34,INK,580,.5)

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
	var marks=[s.best,s.peak,s.dark]
	var col=tone(TEAL)
	var optics={"d":s.d,"wavelength":s.wavelength,"n":s.n}
	var cache_key=int(w)
	if not scan_cache.has(cache_key):scan_cache[cache_key]={}
	var cache=scan_cache[cache_key]
	for span in s.spans.A:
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
			if val<bottom or j==n:
				if pts.size()>1:draw_polyline(pts,col,3.5,true)
				elif pts.size()==1:dot(pts[0].x,pts[0].y,3.,col)
				pts.clear()
	var u=px.call(s.arm)
	line(u,y-3,u,y+h,GOLD,2.,true)
	for m in marks:
		if not m or m.arm<lo or m.arm>hi or m.intensity<bottom:continue
		var c=Vector2(px.call(m.arm),py.call(m.intensity))
		if not m.has("kind"):draw_arc(c,10.,0.,TAU,36,tone(INK),2.5,true)
		elif m.kind=="dark":draw_rect(Rect2(c-Vector2(9,9),Vector2(18,18)),tone(TEAL),false,3.)
		else:draw_polyline(PackedVector2Array([c+Vector2(0,-12),c+Vector2(12,0),c+Vector2(0,12),c+Vector2(-12,0),c+Vector2(0,-12)]),tone(ORANGE),3.,true)
	dot(u,py.call(s.signal_value),6.5,GOLD)

func draw_menu():
	box(32,36,8,36,TEAL,4)
	txt("保存本次报告" if menu=="saved" else "视角与设备",56,52,35,INK,680)
	key("closeMenu","返回实验",515,22,173,57,3)
	line(32,92,688,92)
	if menu=="saved":
		txt(export_note,360,318,30,TEAL,680,.5,654)
		txt("关闭预览后，请从正式实验入口重新测量。" if s.preview_mode else "报告包含亮峰、暗点、手动复亮和物相鉴别结果。",360,424,24,INK,480,.5,654)
		txt("三份粉末图谱另存为同名 SVG 和 CSV 文件。",360,488,24,SUB,480,.5,654)
		key("closeMenu","返回结果",32,860,656,93,1)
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
	txt("观察与定位",32,133,26,TEAL,680)
	if vr:
		key("height","校准站高",32,168,210,69)
		key("align","重新定向",254,168,210,69)
	else:
		if s.stage=="micro" or s.guide.step=="report":txt("当前视角已对准实验内容",32,202,26,SUB)
		else:key("roam","返回环视  F" if nav.walking else "第一人称漫游  F",32,168,432,69)
	key("bestView","最佳位置",476,168,212,69)
	key("recall","返回操作位" if s.microscopic else "回到仪器前",32,253,320,69)
	key("readings","测量记录",367,253,321,69)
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
