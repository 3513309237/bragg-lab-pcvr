extends Control
## 桌面预览。分组按体验顺序排列，快捷键仍照原有 1～9 对应关系。
const P=preload("res://experiment/Preview.gd")
const FONT=preload("res://assets/NotoSansSC.ttf")
const INK=Color("edf6ff")
const FAINT=Color("afc6da")
const SEA=Color("77e2cf")
const CYAN=Color("7bd8ff")
const LILAC=Color("d5b7ff")
const GOLD=Color("ffd18a")
const BASE=Color("071625")
const COLUMNS=[[9,0,10,11,1,2],[3,12,4,13,14,15],[16,17,5,6,7,8]]
const TITLES=["实验室与测量","晶体内观察与装样","读谱、报告与探索"]
const COLORS=[SEA,CYAN,GOLD]
const DESIGN=Vector2(1440,900)
var hitboxes=[]
var hot=-1
var scale_ui=1.
var start_at=Vector2.ZERO
var glyph

func _ready():
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	glyph=FontVariation.new()
	glyph.base_font=FONT
	glyph.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):580}
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func pick(pos):
	var pt=(pos-start_at)/scale_ui
	for j in hitboxes.size():
		if hitboxes[j].has_point(pt):return j
	return -1

func move(pos):
	var i=pick(pos)
	if i!=hot:
		hot=i
		queue_redraw()

func txt(content,x,y,size_px,col=INK):
	draw_string(glyph,Vector2(x,y),content,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,col)

func box(r,colour,radius=16,edge=null):
	var b=StyleBoxFlat.new()
	b.bg_color=colour
	b.set_corner_radius_all(radius)
	if edge:
		b.set_border_width_all(2)
		b.border_color=edge
	draw_style_box(b,r)

func path(pts,c,w=2.5):
	draw_polyline(PackedVector2Array(pts),c,w,true)

func symbol(which:String,r:Vector2,c:Color):
	# 每个图标都是矢量线条，菜单在不同桌面分辨率下使用同一套坐标命中。
	match which:
		"front":
			draw_arc(r,19.,0.,TAU,48,c,2.3,true)
			for i in 4:
				var a=Vector2.from_angle(i*PI*.5)
				draw_line(r+a*12.,r+a*27.,c,2.5,true)
			draw_circle(r,3.,GOLD)
		"room":
			for off in [0.,10.,20.]:
				var a=r+Vector2(0,off-10.)
				path([a+Vector2(-26,0),a+Vector2(0,-14),a+Vector2(26,0),a+Vector2(0,14),a+Vector2(-26,0)],c)
		"load":
			box(Rect2(r+Vector2(-22,-20),Vector2(44,40)),Color(c,.05),4,c)
			draw_line(r+Vector2(-2,-20),r+Vector2(-2,20),c,2.)
			draw_line(r+Vector2(6,-6),r+Vector2(6,6),GOLD,3.)
			path([r+Vector2(-19,0),r+Vector2(-6,0)],GOLD)
			path([r+Vector2(-11,-5),r+Vector2(-6,0),r+Vector2(-11,5)],GOLD)
		"vertical":
			var a=r+Vector2(0,8)
			path([a-Vector2(26,0),a,a+Vector2(22,-26)],c)
			path([a,a+Vector2(26,0)],Color(c,.6),1.7)
			draw_arc(a,15.,-.88,0.,14,GOLD,2.,true)
			draw_circle(a,4.,GOLD)
		"peak","scan","match","report":
			var pts=[]
			for k in 55:
				var f=(k-27.)*.164
				var v=pow(sin(f)/f,2.) if k!=27 else 1.
				pts.append(r+Vector2(k-27.,16.-40.*v))
			path(pts,c)
			if which=="scan":
				for k in range(4,53,8):draw_circle(pts[k],3.1,CYAN)
		"fly":
			for j in 3:
				draw_arc(r+Vector2(11.-j*8.,-8.+j*6.),9.+j*5.,0.,TAU,40,Color(c,1.-j*.23),2.,true)
			draw_circle(r+Vector2(11.,-8.),4.,GOLD)
		"overview":
			for j in 3:
				var y=-4.+10.*j
				draw_line(r+Vector2(-25,y),r+Vector2(25,y),Color(c,.6),1.7,true)
			path([r+Vector2(-24,-19),r+Vector2(0,-4),r+Vector2(24,-19)],GOLD)
			path([r+Vector2(-24,-9),r+Vector2(0,6),r+Vector2(24,-9)],c)
		"pair":
			for j in 2:
				var pts=[]
				for k in 55:pts.append(r+Vector2(k-27.,16.*sin(k*.14+j*PI)))
				path(pts,CYAN if j==0 else LILAC)
			draw_line(r+Vector2(-27,0),r+Vector2(27,0),GOLD,2.,true)
		"chain","darks":
			var one=which=="chain"
			for j in (1 if one else 2):
				var center=r+Vector2(0 if one else 29*j-14.5,0)
				var v=[]
				for n in 9:v.append(center+Vector2.from_angle(TAU*(n+.5)/8.)*(22. if one else 13.))
				path(v,SEA if j==0 else LILAC)
				for p in v:draw_circle(p,2.4,c)
		"restore":
			draw_arc(r,20.,-2.64,2.43,45,c,2.6,true)
			path([r+Vector2(-18,-21),r+Vector2(-18,-9),r+Vector2(-7,-11)],c)
			draw_circle(r,6.,GOLD)
		"closing":
			draw_arc(r+Vector2(0,2),20.,-.98,4.12,45,SEA,3.3,true)
			draw_line(r+Vector2(0,-24),r+Vector2(0,2),SEA,3.5,true)
		"unknown","powder":
			for j in 3:
				var a=r+Vector2(-24+j*18,14.-j*5.)
				box(Rect2(a+Vector2(0,-22),Vector2(13,30)),Color(c,.12),3,c)
				draw_line(a+Vector2(2,-27),a+Vector2(11,-27),c,3.)
		"count":
			for j in 8:
				var a=r+Vector2(-24+7*j,19)
				draw_line(a,a-Vector2(0,[7,14,23,38,34,21,14,7][j]),c,4.4,true)

func _draw():
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(Vector2.ZERO,size),BASE)
	scale_ui=minf(size.x/DESIGN.x,size.y/DESIGN.y)
	start_at=(size-DESIGN*scale_ui)*.5
	draw_set_transform(start_at,0.,Vector2.ONE*scale_ui)
	txt("晶面之间",58,82,45)
	txt("衍射原理与物相鉴别   /   快速预览",277,79,26,FAINT)
	box(Rect2(1050,31,330,64),Color("1f3546"),15)
	txt("示例数据    ·    不写入报告",1081,73,23,GOLD)
	draw_line(Vector2(60,119),Vector2(1380,119),Color("284757"),2)
	hitboxes.resize(P.CHOICES.size())
	for column in COLUMNS.size():
		var x=60+446*column
		var c=COLORS[column]
		txt("0%d"%(column+1),x+4,174,24,c)
		txt(TITLES[column],x+55,174,29,c)
		for row in COLUMNS[column].size():
			var i=COLUMNS[column][row]
			var y=193+102*row
			var rect=Rect2(x,y,428,92)
			hitboxes[i]=rect
			box(rect,Color("1b3e54") if hot==i else Color("10273b"),15,c if hot==i else Color("233f53"))
			symbol(P.CHOICES[i][2],Vector2(x+46,y+46),c)
			txt(P.CHOICES[i][0],x+93,y+37,27)
			txt(P.CHOICES[i][1],x+94,y+72,21,FAINT)
			if i<9:
				box(Rect2(x+372,y+14,34,34),Color(c,.09),8)
				txt(str(i+1),x+383,y+39,20,c)
			elif hot==i:
				path([Vector2(x+383,y+22),Vector2(x+393,y+32),Vector2(x+383,y+42)],c)
	draw_line(Vector2(60,812),Vector2(1380,812),Color("284757"),2)
	txt("点选任一卡片开始    ·    数字键 1–9 直达标号项目    ·    按 F2 返回目录",60,857,22,FAINT)
	txt("每次从新示例开始",1080,857,21,FAINT)
	txt("V1.8.1",1304,857,22,SEA)
