extends RefCounted
## 右侧操作屏上的单变量实验选择与曲线比较。复用主实验字型、命中区与 2θ 坐标。
const Study=preload("res://experiment/Study.gd")
const Optics=preload("res://physics/diffraction.gd")
const TASKS=[
	["两相邻晶面沿法线的距离","拉大间距后，亮峰往哪边移动？"],
	["同一晶体，用三种单色波扫描","波长变长时，亮峰是左移还是右移？"],
	["改变实际参与叠加的层数","层数加倍，峰的位置和宽度怎样变？"]]
const DESCRIPTIONS={"d":"间距增大时，同样的光程差只需要更小的角度。","wavelength":"波长增加时，需要更大的晶面角才能再次同相。","n":"层数越多，偏离同相时相位累积越快，主峰越窄。"}
const ZERO=Color("d1ece9")
const BG=Color("eff6f5")

static func choices(p):
	var book=p.s.study
	p.txt("自由探索",53,52,35,p.INK,680)
	p.box(32,36,8,36,p.TEAL,4)
	p.key("mainReport","我的报告",499,22,189,57,3)
	p.line(32,92,688,92)
	p.txt("单变量对照    /    每组保留独立的扫描记录",32,126,23,p.SUB,480,0,650)
	for index in Study.FAMILIES.size():
		var family=Study.FAMILIES[index]
		var y=153+131*index
		p.box(32,y,656,120,BG,16)
		p.txt("%02d"%[index+1],52,y+26,22,p.TEAL,680)
		p.txt(Study.TITLES[family]+"   "+Study.SYMBOLS[family],101,y+26,24,p.INK,680)
		p.txt(TASKS[index][1],669,y+26,20,p.SUB,480,1,306)
		var count=Study.VALUES[family].size()
		var w=(616.-(count-1)*10)/count
		for i in count:
			var value=Study.VALUES[family][i]
			var code=Study.code(family,value)
			var done=book.groups.has(code) and book.groups[code].peak
			var title=Study.unit(family,value)+("  已标" if done else "")
			p.key("preset_"+family+"_"+str(i),title,52+i*(w+10),y+51,w,58,2 if done else 1)
	p.txt("研究任务    /    可任选，可重复",32,579,24,p.SUB,580)
	for j in 4:
		var id=p.s.tasks.C.CODES[j]
		var x=32+335*(j%2)
		var y=613+104*floori(j/2.)
		p.key("task_"+id,"%02d   "%[j+4]+p.s.tasks.C.TITLES[id],x,y,321,88,2 if p.s.tasks.visits.has(id) else 0)
	p.key("sample","动手拉开晶面",32,850,315,77,0)
	p.key("end","结束实验",361,850,327,77,3)
	p.txt("基准组    d = 0.200 nm     λ = 0.154 nm     N = 16",360,968,22,p.SUB,480,.5)

static func selector(p,y):
	var book=p.s.study
	var family=book.variable
	var options=Study.VALUES[family]
	var width=(656.-(options.size()-1)*12)/options.size()
	for i in options.size():
		var value=options[i]
		var id=Study.code(family,value)
		p.key("preset_"+family+"_"+str(i),Study.unit(family,value),32+i*(width+12),y,width,62,1 if id==book.key else 0)

static func controls(p):
	var s=p.s
	var book=s.study
	var g=book.current()
	p.txt(s.hint,32,702,24,p.TEAL,580,0,656)
	p.key("minus","− 0.01°",32,735,145,68)
	p.key("plus","+ 0.01°",188,735,145,68)
	p.key("peak","重标亮峰" if g.peak else "标记亮峰",344,735,166,68,1)
	p.key("dark","重标暗点" if g.dark else "标记暗点",521,735,167,68,1 if g.peak else 0)
	p.key("prev","回看标记",32,816,152,69,3,not s.attempts)
	p.key("studyInside","进入晶格",195,816,153,69,0)
	p.key("overview","对照曲线",359,816,153,69,2)
	p.key("study","换条件",523,816,165,69,3)
	selector(p,902)

static func key_line(p,y):
	var book=p.s.study
	var rows=book.items()
	var width=656./maxi(1,rows.size())
	for i in rows.size():
		var g=rows[i]
		var x=32+i*width
		var col=book.color(g)
		p.line(x,y,x+26,y,col,4.)
		var text=Study.unit(g.family,g.preset)
		if book.key==g.key:text+="  当前"
		p.txt(text,x+36,y,21,col,580,0,width-37)

static func compare(p):
	var s=p.s
	var book=s.study
	var family=book.variable
	p.box(32,36,8,36,p.TEAL,4)
	p.txt(Study.TITLES[family]+"对照",56,52,33,p.INK,680)
	p.key("study","换条件",542,22,146,57,3)
	p.line(32,92,688,92)
	key_line(p,130)
	p.txt("归一化强度 / %",32,179,22,p.SUB)
	p.txt("仅显示各组实际扫过的角度",687,179,22,p.SUB,480,1)
	p.plot_trace(87.,221.,579.,180.,30.,54.,0.)
	p.txt("探测臂角 2θ（°）",376,455,22,p.SUB,480,.5)
	for tag in [[32,Study.SYMBOLS[family]],[225,"标峰 2θ"],[365,"标暗 2θ"],[508,"半高全宽 2θ"]]:p.txt(tag[1],tag[0],500,22,p.TEAL,680)
	var i=0
	for g in book.items():
		var y=549+53*i
		var width=Optics.measured_width(g.settings,g.spans)
		p.line(32,y-26,688,y-26)
		p.txt(Study.unit(family,g.preset),32,y,24,book.color(g),680)
		p.txt(s.deg(g.peak.arm) if g.peak else "—",225,y,24)
		p.txt(s.deg(g.dark.arm) if g.dark else "—",365,y,24)
		p.txt("%.4f°"%width if width>0 else "待扫两侧",508,y,24)
		i+=1
	p.box(32,692,656,96,BG,12)
	p.txt(DESCRIPTIONS[family],48,720,23,p.TEAL,580,0,624)
	p.txt("半高全宽取两侧 50% 交点的 2θ 差。绝对峰强与 N² 成正比。",48,760,21,p.SUB,480,0,624)
	selector(p,808)
	p.key("mainReport","主实验报告",32,889,212,75,3)
	p.key("again","重测本组",255,889,192,75,0)
	p.key("resumeStudy","继续本组",458,889,230,75,1)
