extends RefCounted
## 常用动作和完整仪表共用事件 ID。每步最多三个主要按钮，工具栏始终可用。
const Wave=preload("res://physics/WaveFrame.gd")
const Optics=preload("res://physics/diffraction.gd")
const BLUE=Color("68e2fd")
const PURPLE=Color("d6adff")
const AMBER=Color("ffd17f")
const LIGHT=Color("e8f5ff")
const SOFT=Color("abc4dc")
const DECK=Color("112e47")
const MINT=Color("79efd0")

static func draw(p):
	var s=p.s
	var mic=s.microscopic
	var moved=mic and absf(s.theta-s.snapshot.theta)>1.e-9 and not s.observed_dark and not s.extra
	var title="寻找亮峰" if not s.peak else "寻找暗点" if not s.dark else "走进晶体"
	if mic:title="同点叠波" if s.lesson=="pair" else "逐层合成" if s.k<s.n else "亲手复亮"
	if mic and s.propagation:title="观察传播"
	if s.extra or s.sample=="B":title="对照测量" if not mic else "同点叠波" if s.lesson=="pair" else "逐层合成"
	p.box(32,36,7,36,MINT if mic else p.TEAL,4)
	p.txt(title,56,52,35,LIGHT if mic else p.INK,680)
	p.key("expand","完整仪表",323,20,181,61,3)
	p.key("tools","工具",519,20,168,61,3)
	p.line(32,92,688,92)
	p.readings()
	if not mic:
		p.trace()
		p.axis_summary()
		p.principle(false)
		p.box(32,687,656,81,Color("e8f5f1"),12)
		p.txt(s.display_hint(),50,728,25,p.DEEP,580,0,620)
		if s.extra:
			var g=s.study.current()
			p.key("dark" if g.peak else "peak","标记暗点" if g.peak else "标记亮峰",32,794,656,92,1)
			p.key("studyInside","进入晶格",32,903,319,72)
			p.key("overview","对照曲线",366,903,322,72,3)
		elif s.dark and s.sample=="A" and s.preview_mode:
			p.key("demoPeak","亮峰  θ "+s.deg(s.peak.theta),32,794,318,90,1)
			p.key("demoDark","暗点  θ "+s.deg(s.dark.theta),366,794,322,90,2)
			p.key("fly","沿光束进入",32,903,656,72)
		elif s.dark and s.sample=="A":
			p.key("fly","沿光束进入",32,794,656,92,1)
			p.key("enter","舒适淡入",32,903,319,72)
			p.key("pair","两点记录",366,903,322,72,3)
		else:
			peak_controls(p,s)
		return
	if s.propagation:
		p.txt("从两条光路开始",36,351,34,LIGHT,680)
		p.txt("空间里的青色与紫色波面，来自相邻两层。",36,427,26,SOFT)
		p.txt("两束波平行出射，在同一远场方向叠加。",36,478,26,SOFT)
		p.box(32,548,656,137,DECK,14)
		p.txt("ΔL = 2d sin θ",55,585,32,MINT,680)
		p.txt("金色两段相加，就是较深那层多走的路。",55,645,26,LIGHT)
		p.txt("试着定格，在共同观察面拖动一个周期。",360,733,25,AMBER,580,.5,650)
		p.key("freeze","定格并打开叠波演示",32,784,656,91,1)
		p.key("pairWave","边播放边看",32,893,320,77)
		p.key("slow","恢复常速" if s.slow else "慢放波面",367,893,321,77,3)
		return
	var pair=s.lesson=="pair"
	var phi=Optics.phase(s.theta,s.d,s.wavelength)
	var tip=Optics.chain(s.theta,s.d,s.k,s.wavelength)[-1]
	var mag=sqrt(tip[0]*tip[0]+tip[1]*tip[1])
	var num=s.pair_phase_deg()
	var subtitle="第 1 层  +  第 %d 层"%s.other_layer if pair else "前 %d 层  /  共 %d 层"%[s.k,s.n]
	p.box(32,308,656,251,DECK,17)
	p.txt(subtitle,57,351,29,LIGHT,680)
	p.txt("相位差" if pair else "相邻偏差",57,412,23,SOFT)
	p.txt("%.2f°"%(num if pair else absf(rad_to_deg(phi))),57,472,42,BLUE,680)
	p.txt("两层合振幅" if pair else "已展示层合振幅",351,412,23,SOFT)
	p.txt("%.4f"%(absf(2.*cos(deg_to_rad(num)*.5)) if pair else mag),351,472,42,AMBER,680)
	p.txt("单层振幅为 1    ·    探测器始终计入全部 %d 层"%s.n,57,531,22,SOFT)
	p.box(32,578,656,107,Color("13344a"),14)
	p.txt("此刻的振动   E = E₁ + E₂" if pair and s.other_layer==2 else "此刻的振动   E = E₁ + Eⱼ" if pair else "完整信号   I ∝ |A|²",54,608,25,MINT,680)
	p.txt("拖时间只改变瞬时振动，平均强度不变。" if pair else "箭头首尾相接，起点到终点的距离就是合振幅。",54,652,23,LIGHT,480,0,606)
	hint(p,moved)
	if moved:
		p.key("returnDark","回到我的暗点",32,784,656,91,1)
		p.key("teleport","观察位置",32,893,320,77)
		p.key("back","返回实验台",367,893,321,77,3)
	elif pair:
		p.key("freeze","继续播放" if s.frozen else "定格后拖动时间",32,784,656,91,1)
		p.key("compare","看 1、2 层" if s.compare9 else "看 1、%d 层"%s.opposed_layer,32,893,320,77,2)
		p.key("viewChain","展开相位箭头",367,893,321,77)
	elif s.k<s.n:
		p.key("reveal","按住逐层显示    %d / %d"%[s.k,s.n],32,784,656,91,1)
		p.key("less","退一层",32,893,320,77,0,s.k==2)
		p.key("viewPair","回看两列波",367,893,321,77,3)
	else:
		p.key("back" if s.extra else "result","回到对照测量" if s.extra else "查看结果" if s.restored else "反转手轮，恢复至 99%",32,784,656,91,1,not s.extra and not s.restored)
		p.key("viewPair","回看两列波",32,893,320,77)
		p.key("returnDark","回到原角" if s.extra else "回到我的暗点",367,893,321,77,3)

static func peak_controls(p,s):
	var dark=s.peak and s.sample=="A"
	p.key("dark" if dark else "peak","标记暗点" if dark else "标记亮峰",32,794,656,92,1)
	p.key("minus","− 0.01°",32,903,319,72)
	p.key("plus","+ 0.01°",366,903,322,72)

static func hint(p,moved):
	var s=p.s
	var text=s.display_hint()
	if s.lesson=="pair":
		text="拖动金色圆点，比较同一时刻的两列波。" if s.frozen else "定格后拖动时间，对比两列波怎样相加。"
	elif s.k<s.n:text="按住逐层显示，留意金色合成箭头的长度。"
	if moved:text="已离开测得的暗点，先返回再展开全部晶面。"
	p.txt(text,360,733,25,AMBER,580,.5,650)

static func tools(p):
	var s=p.s
	p.txt("实验工具",32,60,36,p.INK,680)
	p.key("closeMenu","返回",501,24,182,66,3)
	var rows=[["settings","视角与声音"],["guide","操作指南"],["formula","原理与推导"],["expand","完整仪表"]]
	if s.microscopic:
		rows.append_array([["teleport","六个观察位"],["recall","召回操作台"],["planes","隐藏晶面" if s.show_planes else "显示晶面"],["slow","恢复常速" if s.slow else "慢放波面"],["jumpTime","定格在周期起点"],["back","回到台面"]])
	else:
		rows.append_array([["cutaway","查看机柜" if p.cutaway else "教学透视"],["prev","回看上次标记"],["reset","重新开始"]])
	if s.microscopic and not s.extra:rows.append(["propagate","只看传播"])
	if s.extra:rows.append(["study","换实验条件"])
	for j in rows.size():
		p.key(rows[j][0],rows[j][1],32+335*(j%2),135+130*floori(j/2.),321,102,0,rows[j][0]=="prev" and s.attempts.is_empty())
