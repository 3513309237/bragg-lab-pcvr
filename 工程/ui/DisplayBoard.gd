extends "res://ui/MeasurementPanel.gd"
## 仪表只展示物理量和结论。操作集中在右侧，切换与移动不写实验记录。
const Wave=preload("res://physics/WaveFrame.gd")
const PowderPlot=preload("res://ui/PowderPlot.gd")
const Research=preload("res://ui/TaskBoard.gd")
const PAPER=Color("0d253b")
const HIGHLIGHT=Color("67ead2")
const TEXT=Color("edf7ff")
const SECONDARY=Color("a6c3d8")
const WARM=Color("ffcd76")
var clock=0.
func _ready():
	super._ready()
	size=Vector2(1200,680)

func _draw():
	if not s:return
	actions.clear()
	text_rects.clear()
	night=false
	box(0,0,1200,size.y,PAPER,24,Color("38647a"))
	if s.stage=="powder":
		PowderPlot.draw(self)
	elif s.guide.step=="interlude":
		summary()
	elif s.microscopic:
		micro_summary()
	elif s.guide.step=="task":
		Research.draw(self)
	elif s.guide.step=="report" and s.peak and s.dark and not s.safety.unknown:
		if s.powder.phase=="identified":joint_summary()
		else:summary()
	elif s.guide.step=="power_off" and s.safety.unknown:
		title_row("样品鉴定",s.sample)
		txt("按下绿色 Power Off",600,277,59,WARM,680,.5)
		txt("待红黄警示灯熄灭后，开门取出样品。",600,395,40,TEXT,580,.5,1120)
	else:
		scope()

func title_row(label,right):
	box(42,43,9,40,HIGHLIGHT,4)
	txt(label,75,62,42,TEXT,680,0,714)
	txt(right,1150,62,31,HIGHLIGHT,580,1,419)
	line(43,113,1156,113,Color("32566e"))

func scope():
	if not s.safety.powered or not s.safety.can_power():
		var after=s.guide.step in ["unlock","remove","return","empty","select"]
		title_row("探测器待机","射线已关闭")
		txt("测量已结束" if after else "尚未采集信号",600,283,53,TEXT,680,.5)
		txt("读数已保存，按右侧提示完成收尾。" if after and s.guide.step!="select" else "请从右侧选择一项探索。" if after else "装好样品、关上柜门并开机后，光斑会出现在这里。",600,391,38,SECONDARY,580,.5,1110)
		return
	var name_tag="U-%02d"%(s.safety.sample_id+1) if s.safety.unknown else "样品 "+s.sample
	title_row("实时衍射信号","%s     /     %d 层"%[name_tag,s.n])
	SignalSpot.draw_spot(self,Vector2(142,238),87.,s.signal_value)
	for j in 3:
		var x=[284,568,851][j]
		txt(["晶面角 θ","探测臂角 2θ","相对强度"][j],x,177,30,SECONDARY)
		txt(["%.3f°"%s.theta,"%.3f°"%s.arm,s.pct(s.signal_value)][j],x,253,52,WARM if j==2 else TEXT,680,0,285)
	box(283,308,860,11,Color("26435d"),5)
	if s.signal_value>.001:box(283,308,maxf(2.,8.6*s.signal_value),11,HIGHLIGHT,5)
	night=true
	plot_trace(101.,376.,1018.,147.,30.,54.,0.)
	night=false
	txt("探测臂角 2θ  /  °",600,584,25,SECONDARY,580,.5)
	txt("已测最高    2θ %.3f°     %s"%[s.best.arm,s.pct(s.best.intensity)],45,631,29,HIGHLIGHT,680,0,721)
	txt("仅显示扫过的区间",1155,631,26,SECONDARY,480,1)

func summary():
	var rows=[s.peak,s.dark,s.restored]
	title_row("实验一   ·   布拉格衍射原理","安全收尾完成")
	for j in rows.size():
		var y=188.+j*106.
		var v=rows[j]
		SignalSpot.draw_spot(self,Vector2(87,y),39.,v.intensity)
		txt(["亮峰","第一暗点","手动复亮"][j],150,y,35,TEXT,680)
		txt("θ  %.3f°"%v.theta,391,y,35,SECONDARY)
		txt("2θ  %.3f°"%v.arm,665,y,35,SECONDARY)
		txt(s.pct(v.intensity),1150,y,40,WARM,680,1)
	line(47,462,1155,462,Color("32566e"))
	txt("晶面多转 %.3f°，强度下降 %.3f 个百分点。"%[s.delta,s.peak.intensity-s.dark.intensity],600,524,37,HIGHLIGHT,680,.5,1110)
	txt("转动晶体改变光程差。各层波同相时增强，错开后可相互抵消。",600,603,28,SECONDARY,480,.5,1099)

func joint_summary():
	var p=s.powder
	var r=s.study.primary
	var rows=[r.peak,r.dark,r.restored]
	title_row("两项实验   ·   个人报告" if not s.preview_mode else "两项实验   ·   示例报告","样品均已归还")
	txt("实验一     布拉格衍射原理",49,160,32,HIGHLIGHT,680)
	txt("转过 %.3f°"%(r.dark.theta-r.peak.theta),1151,160,31,WARM,680,1)
	for j in 3:
		var x=57.+j*377.
		var v=rows[j]
		SignalSpot.draw_spot(self,Vector2(x+27,248),25.,v.intensity)
		txt(["亮峰","第一暗点","手动复亮"][j],x+69,220,27,SECONDARY,580)
		txt("%.3f°    %s"%[v.theta,s.pct(v.intensity)],x+69,271,31,TEXT,680,0,295)
	txt("晶体转动改变光程差。各层波峰逐层错开，叠加后光强降低。",51,339,29,SECONDARY,580,0,1100)
	line(45,384,1155,384,Color("32566e"))
	txt("实验二     XRD 物相鉴别",49,430,32,HIGHLIGHT,680)
	txt("匹配结果支持含石英和方解石",1150,430,31,WARM,680,1)
	PowderPlot.thumbnail(self,Rect2(51,478,482,120))
	txt("自动标峰    石英 5   ·   方解石 7   ·   X 11",51,635,24,SECONDARY,580,0,493)
	for j in 2:
		var angles=[p.Q_PEAKS,p.found][j].duplicate()
		angles.sort()
		var col=[PowderPlot.BLUE,PowderPlot.ORANGE][j]
		dot(593,507+j*63,9,col)
		txt(["石英","方解石"][j],621,507+j*63,30,col,680)
		txt("%.2f°     %.2f°"%angles,1147,507+j*63,30,TEXT,580,1)
	txt("第 %d 次判断通过。峰高不代表质量分数。"%p.submissions.size(),584,635,25,SECONDARY,480,0,566)

func micro_summary():
	var f=Wave.measure(s,clock,Wave.REFERENCE_DISTANCE)
	var text=s.guide.current(s)[3]
	var heading="两段额外光程"
	var value="2d sin θ  =  %.4f nm"%s.Diffraction.path_difference(s.theta,s.d)
	if s.point==2:
		if s.lesson=="pair":
			heading="第 1、%d 层    /    瞬时振动"%s.other_layer
			# 使用未舍入的振动值求和，过零时避免显示带负号的零。
			var op="−" if f.b<=-.0005 else "+"
			value="%.3f  %s  %.3f  ≈  %.3f"%[0. if absf(f.a)<.0005 else f.a,op,absf(f.b),0. if absf(f.sum)<.0005 else f.sum]
			text="时间改变瞬时振动。%d 层平均探测强度仍为 %s。"%[s.n,s.pct(s.signal_value)]
		else:
			heading="前 %d 层    /    合振幅"%s.k
			value="%.5f    /    %d"%( [f.amp,s.k] )
			text="第二暗点每八层接近一圈，完整 16 层约两圈。" if s.stage=="inside_task" and s.tasks.dark_index==1 else "所有箭头首尾相接，金色合成箭头连接起点与终点。"
	elif s.point==0:
		heading="晶面之间"
		value="d  =  %.3f nm"%s.d
		text="左右两列波来自相邻晶面，沿相同的出射方向传播。"
	elif s.point in [3,4]:
		heading="入射段光程差" if s.point==3 else "出射段光程差"
		value="d sin θ  =  %.4f nm"%(s.d*sin(deg_to_rad(s.theta)))
		text="入射和出射各贡献一段 d sin θ 的额外光程。"
	txt(heading,46,70,39,HIGHLIGHT,680,0,540)
	txt(value,1151,70,43,WARM,680,1,560)
	line(45,125,1153,125,Color("3e627a"))
	txt(text,600,188,36,TEXT,580,.5,1115)
