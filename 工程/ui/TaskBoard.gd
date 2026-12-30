@tool
extends RefCounted
## 1200 × 680 的前方看板只显示读数与解释。按钮、测量状态与记录分别由操作区和实验模块持有。
const Plot=preload("res://ui/TaskPlot.gd")
const Config=preload("res://config/Tasks.gd")
const Detector=preload("res://physics/Detection.gd")
const LIGHT=Plot.LIGHT
const SUB=Plot.SUB
const CYAN=Plot.CYAN
const GOLD=Plot.GOLD
const PURPLE=Plot.VIOLET
const GRID=Plot.GRID
const PANEL=Color("102e46")
const TITLES={"d":"晶面间距与峰位","wavelength":"波长与峰位","n":"晶面层数与峰宽","darks":"两个暗点","unknown":"未知样品鉴定","scan":"采样步长与峰高","count":"计数时间与波动"}
const FIXED={"d":"λ = 0.154 nm      N = 16","wavelength":"d = 0.200 nm      N = 16","n":"d = 0.200 nm      λ = 0.154 nm","darks":"d = 0.200 nm      λ = 0.154 nm      N = 16","unknown":"一级衍射      λ = 0.154 nm","scan":"N = 32      θ = 18° 至 27°","count":"背景 10 次/秒      峰顶净信号 1000 次/秒"}
const STATE={"run":"采集中","pause":"已暂停","stop":"已停止","done":"已完成"}

static func draw(p):
	var s=p.s
	var q=s.tasks
	if s.stage!="task" or not TITLES.has(q.code):return
	if not p.has_meta(&"_task_plot"):p.set_meta(&"_task_plot",Plot.new())
	var plot=p.get_meta(&"_task_plot")
	p.box(14,14,1172,652,Plot.BACK,22)
	p.box(45,38,7,38,CYAN,3)
	p.txt(TITLES[q.code],70,56,40,LIGHT,680,0,366)
	p.txt(s.sample if q.code=="unknown" else "模拟对照",451,58,26,CYAN,580,0,146)
	p.txt(FIXED[q.code],1149,57,25,SUB,580,1,548)
	p.line(45,96,1154,96,GRID,2.)
	p.line(809,117,809,557,GRID,2.)
	match q.code:
		"d","wavelength","n":comparison(p,plot,s,q)
		"darks":darks(p,plot,s,q)
		"unknown":unknown(p,plot,s,q)
		"scan":scan(p,plot,q)
		"count":counts(p,plot,s,q)

static func footer(p,text:String):
	p.box(40,577,1120,70,PANEL,12)
	p.txt(text,600,611,29,LIGHT,580,.5,1078)

static func metric(p,y,label:String,value:String,col=LIGHT):
	p.txt(label,839,y,25,SUB,580,0,308)
	p.txt(value,839,y+49,37,col,680,0,310)

static func preset(family:String,value:float)->String:
	if family=="n":return "N = %d 层"%int(value)
	return ("d" if family=="d" else "λ")+" = %.3f nm"%value

static func comparison(p,plot,s,q):
	var rows=q.comparison_rows()
	var caption="等待基准组"
	if rows:
		var last=rows[-1]
		caption="%s    %d / %d 点"%[STATE[last.state],last.points.size(),last.size]
	if q.code=="n" and rows and rows[-1].state=="done":caption="标尺连接 50% 处的交点"
	if q.manual_mode:caption="紫色散点    手动复测"
	Plot.axes(p,caption)
	for i in rows.size():
		var r=rows[i]
		var col=Plot.COLORS[i]
		plot.curve(p,r,i)
		var y=133+156*i
		if i:p.line(839,y-31,1147,y-31,GRID,2.)
		p.line(839,y,865,y,col,5.)
		p.txt(preset(q.code,r.preset),880,y,26,col,680,0,178)
		p.txt("示意",1105,y,24,SUB,580,.5,81)
		Plot.condition(p,r,col,y+65)
		if r.state=="done":
			if q.code=="n":Plot.width_mark(p,r,i)
			else:Plot.marker(p,r.best,col,i)
			p.txt("实测 θ  %.2f°"%r.best.theta,839,y+50,29,LIGHT,680,0,216)
			var extra="探测臂 2θ %.2f°"%r.best.arm
			if q.code=="n":extra="2θ 峰宽  %.3f°"%r.width2theta if r.width2theta>0. else "暂缺半高全宽"
			p.txt(extra,839,y+96,25,SUB,580,0,219)
		else:
			if r.points:Plot.cursor(p,r.points[-1],col)
			p.txt("扫至 θ  %.2f°"%r.points[-1].theta if r.points else "准备采集",839,y+50,26,LIGHT,680,0,216)
			p.txt("最高  %.2f%%"%r.best.intensity if r.best else "等待首个采样点",839,y+96,24,SUB,580,0,219)
	if q.manual_mode:
		plot.scatter(p,q.manual_points,PURPLE)
		Plot.cursor(p,s.reading(),PURPLE)
		var record=q.manual_runs.back()
		if record.peak:
			var peak=Plot.coord(record.peak.arm,record.peak.intensity)
			p.draw_arc(peak,16.,0.,TAU,36,PURPLE,3.,true)
		if record.dark:
			Plot.marker(p,record.dark,PURPLE,1)
			var diff=Plot.angle_difference(record.peak.theta-rows.back().best.theta)
			metric(p,462,"手测与自动峰位差   "+("|Δθ|" if diff.begins_with("<") else "Δθ"),diff,PURPLE)
			footer(p,"手动复测的亮峰在 θ %.3f°，右侧第一暗点在 θ %.3f°。"%[record.peak.theta,record.dark.theta])
		else:
			metric(p,462,"手动复测   θ %.2f°"%s.theta,s.pct(s.signal_value),PURPLE)
			footer(p,"亮峰已标记在 θ %.3f°。继续增大角度，找到右侧第一个谷底。"%record.peak.theta if record.peak else "转动手轮，比较紫色实测点和自动扫描曲线。")
	elif rows.size()==2 and rows[0].state=="done" and rows[1].state=="done":
		if q.code=="n" and rows[0].width2theta>0. and rows[1].width2theta>0.:
			metric(p,462,"2θ 半高全宽变化","%+.3f°"%(rows[1].width2theta-rows[0].width2theta),GOLD)
		elif q.code!="n":
			Plot.peak_shift(p,rows[0],rows[1])
			metric(p,462,"峰位偏移   Δθ","%+.2f°"%(rows[1].best.theta-rows[0].best.theta),GOLD)
		footer(p,{"d":"晶面间距越大，同一波长达到一级衍射峰所需的角度越小。","wavelength":"晶面间距不变时，波长越长，一级峰越靠近大角度一侧。","n":"晶面层数越多，相位偏差累积得越快，主峰越窄。"}[q.code])
	else:
		metric(p,462,"晶面角步长","0.01°",CYAN)
		footer(p,"比较主峰两侧 50% 强度处的间隔，观察峰宽怎样变化。" if q.code=="n" else "横轴是探测臂角 2θ。比较两组峰顶的位置，留意峰位偏移方向。")

static func darks(p,plot,s,q):
	var zoom=s.arm>=46. and s.signal_value<=6.
	var lo=46. if zoom else 30.
	var top=6. if zoom else 100.
	Plot.axes(p,"暗区放大    0–6%" if zoom else "青点为实测，金点为当前值",lo,top)
	if zoom:plot.valley(p,q.bench_points)
	else:plot.scatter(p,q.bench_points,CYAN)
	Plot.cursor(p,s.reading(),GOLD,lo,top)
	metric(p,131,"实时强度    θ %.3f°"%s.theta,s.pct(s.signal_value),GOLD)
	for i in 2:
		var m=q.marks[i]
		var y=271+152*i
		var color=[CYAN,PURPLE][i]
		p.line(839,y-29,1147,y-29,GRID,2.)
		p.txt(["第一暗点","第二暗点"][i],839,y,26,color,680)
		if m:
			Plot.marker(p,m,color,i,lo,top)
			p.txt("θ  %.4f°"%m.theta,839,y+51,33,LIGHT,680)
			p.txt("1、9 层相差 %.1f°"%m.metrics.pair,839,y+99,25,SUB,580,0,310)
		else:
			p.txt("等待标记",839,y+55,29,SUB,580)
	if q.marks[1]:footer(p,"两处都很暗，第 1、9 层却分别接近反相和同相。请比较全部 16 层。")
	elif q.marks[0]:footer(p,"继续增大角度。越过低矮的小峰后，找到第二个谷底。")
	else:footer(p,"向大角度一侧转过亮峰，找到强度最先降到接近零的位置。")

static func unknown(p,plot,s,q):
	if q.loaded<0:
		p.txt("等待装样与开机",424,302,45,LIGHT,680,.5)
		p.txt("未采集",424,379,30,SUB,580,.5)
		metric(p,186,"已知波长","0.154 nm",CYAN)
		metric(p,349,"一级衍射条件","2d sin θ = λ")
		footer(p,"装入编号样品，关好防护门并开启模拟射线。")
		return
	var m=q.measured
	Plot.axes(p,"手轮实测    金点为当前值" if not m else "圆圈标出已测亮峰")
	plot.scatter(p,q.bench_points,CYAN)
	if not m:
		Plot.cursor(p,s.reading(),GOLD)
		Plot.marker(p,s.best,LIGHT)
		metric(p,131,"当前探测臂角 2θ","%.3f°"%s.arm,CYAN)
		metric(p,284,"当前强度",s.pct(s.signal_value),GOLD)
		metric(p,437,"实测最高强度",s.pct(s.best.intensity))
		footer(p,"用手轮寻找一级峰，达到 99% 后标记亮峰。空心圆表示已测最高值。")
		return
	Plot.marker(p,m,GOLD)
	p.txt("标记的探测臂角",839,134,26,SUB,580)
	p.txt("2θ = %.4f°"%m.arm,839,186,33,LIGHT,680,0,312)
	p.line(839,227,1147,227,GRID,2.)
	p.txt("晶面角",839,265,26,SUB,580)
	p.txt("θ = %.4f°"%m.theta if q.calc!="arm" else "θ = 2θ ÷ 2",839,315,33,CYAN,680,0,312)
	p.line(839,353,1147,353,GRID,2.)
	p.txt("d = λ / (2 sin θ)",839,393,27,SUB,580)
	p.txt("%.6f nm"%q.estimate if q.calc in ["estimate","answer"] else "待反算",839,447,34,GOLD,680,0,312)
	if q.calc=="answer" and q.solutions and q.solutions[-1].sample==s.sample:
		var solution=q.solutions[-1]
		p.txt("真值  %.3f nm"%solution.true_d,839,521,28,LIGHT,580)
		footer(p,"反算间距与样品真值相差 %.6f nm。%s"%[solution.error,"本次测量在容差内。" if solution.ok else "可微调后重新测量。"])
	else:
		footer(p,{"arm":"布拉格公式用的是晶面角 θ。先将标记的探测臂角 2θ 减半。","theta":"把测得的晶面角和已知波长代入一级衍射条件，反算晶面间距。","estimate":"这个间距来自你标记的亮峰。核对后可以比较它与样品真值的差异。"}.get(q.calc,"一级峰满足 2d sin θ = λ。"))

static func scan(p,plot,q):
	var r=q.current()
	var latest={}
	for run in q.runs:
		if q.overlay or run.index==r.index:latest[run.step]=run
	var theory=q.theoretical and q.state=="done"
	Plot.axes(p,"彩点为采样值，灰线为理论" if theory else "每个彩点代表一次采样",36.)
	if theory:plot.theory_line(p)
	for i in range(Config.STEPS.size()-1,-1,-1):
		var step=Config.STEPS[i]
		if latest.has(step):plot.grid_scan(p,latest[step],i)
	if r and r.best:Plot.marker(p,r.best,LIGHT,0,36.)
	p.txt("θ 步长",838,133,25,SUB,580)
	p.txt("已测最高",1147,133,25,SUB,580,1)
	for i in Config.STEPS.size():
		var step=Config.STEPS[i]
		var y=189+73*i
		var col=Plot.COLORS[i]
		var item=latest.get(step,{})
		p.dot(844,y,6.,col)
		p.txt("%.2f°"%step,862,y,27,col,680)
		p.txt("%.3f%%"%item.best.intensity if item and item.best else "—",1147,y,30,LIGHT,680,1,182)
		p.line(839,y+37,1147,y+37,GRID,1.5)
	if r:
		p.txt("%s   %d / %d 点"%[STATE[r.state],r.points.size(),r.size],839,483,24,SUB,580,0,310)
		p.txt("本轮最高  2θ %.2f°"%r.best.arm if r.best else "等待采样",839,533,27,LIGHT,680,0,310)
	else:
		p.txt("待采样    θ 步长 %.2f°"%Config.STEPS[q.scan_index],839,494,26,LIGHT,580,0,310)
	if q.state in ["pause","stop"]:footer(p,"只保留已经采集的点。空白位置还没有测量，不能当作零强度。")
	elif q.state=="done":footer(p,"步长过大时，最高采样点可能偏离真正的峰顶。试着比较不同步长。")
	else:footer(p,"改变步长时，晶体和波长保持不变。观察采到的最高点是否落在峰顶。")

static func counts(p,plot,s,q):
	var expected=Detector.expected(s.signal_value,1.)
	var dist=plot.distribution(q.counts,s.theta,expected)
	var lo=dist.lo
	var hi=dist.hi
	var dense=dist.dense
	var x=174.
	var w=581.
	var center=x+w*(expected-lo)/(hi-lo)
	p.txt("θ %.3f°    %s"%[s.theta,"已锁定" if q.position_locked else "待锁定"],53,135,27,LIGHT,680,0,324)
	p.txt("理论计数率  %.1f 次/秒"%expected,778,135,25,SUB,580,1,385)
	p.line(center,179,center,462,LIGHT,2.,true)
	p.txt("实测均值",835,135,24,SUB,580,0,146)
	p.txt("理论波动",1149,135,24,SUB,580,1,150)
	for j in 3:
		var t=Config.TIMES[j]
		var data=dist.groups[j]
		var color=Plot.COLORS[j]
		var y=220+j*100
		p.txt("%.1f 秒"%t if t<1. else "%d 秒"%int(t),48,y-14,26,color,680,0,115)
		p.txt("%d 次"%data.size(),48,y+21,24,SUB,480,0,112)
		if dense:
			var bin_w=w/Plot.BIN_COUNT
			p.line(x,y+34.,x+w,y+34.,GRID,2.)
			for bucket in dist.bins[j]:
				var count=dist.bins[j][bucket]
				var height=70.*float(count)/(data.size()*dist.max_freq)
				p.draw_rect(Rect2(x+bucket*bin_w+1.,y+34.-height,bin_w-2.,height),color)
		else:
			p.line(x,y,x+w,y,GRID,2.)
			var lanes=[]
			# 最近一颗点太近时换行，保持原横坐标。窄分布时缩小点径，避免重叠。
			var diameter=12. if data.size()<=7 else 76./data.size()
			for rate in data:
				var u=x+w*(rate-lo)/(hi-lo)
				var lane=0
				while lane<lanes.size() and u-lanes[lane]<diameter:lane+=1
				if lane==lanes.size():lanes.append(u)
				else:lanes[lane]=u
				var offset=ceili(lane*.5)*diameter*(-1 if lane%2 else 1)
				p.dot(u,y+offset,diameter*.46,color)
		p.txt("%.1f"%(dist.sums[j]/data.size()) if data else "—",836,y,28,color,680,0,139)
		p.txt("%.2f%%"%(100./sqrt(expected*t)),1148,y,27,LIGHT,580,1,155)
	for i in 4:
		var u=x+w*i/3.
		p.line(u,469,u,477,Plot.AXIS,2.)
		p.txt("%.1f"%lerpf(lo,hi,i/3.),u,496,24,SUB,580,.5,141)
	p.line(x,469,x+w,469,Plot.AXIS,2.)
	p.txt("计数率（次/秒）    柱高为频率，虚线为理论值" if dense else "计数率（次/秒）    虚线为理论计数率",435,539,25,SUB,580,.5,710)
	p.txt("均值单位为次/秒",839,493,25,SUB,580,0,310)
	p.txt("波动用相对标准差表示",839,535,25,SUB,580,0,310)
	if not q.position_locked:footer(p,"先锁定测量角度，再改变计数时间。各组只显示这个角度的完整测量。")
	elif q.counting:footer(p,"每完成一次计数才更新图表。比较各组数据围绕虚线的分布。")
	else:footer(p,"计数时间越长，期望计数越多，计数率的相对波动通常越小。")
