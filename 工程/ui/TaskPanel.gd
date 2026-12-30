@tool
extends RefCounted
## 右侧只显示本步允许的操作。下方公共工具栏、前方曲线和仪器安全由各自的画布负责。
const C=preload("res://config/Tasks.gd")
const Study=preload("res://experiment/Study.gd")
const Detector=preload("res://physics/Detection.gd")
const Plot=preload("res://ui/TaskPlot.gd")
const PALE=Color("eef6f5")
const NIGHT=Color("0c293e")
const MINT=Color("81ecd0")
const SNOW=Color("ecf6ff")
const HONEY=Color("ffd185")
const AIM={
	"d":"增大晶面间距，峰向哪边移动？",
	"wavelength":"改变波长，峰顶会移向哪一侧？",
	"n":"晶面层数改变时，峰宽怎样变？"
}
const NOTE={
	"d":"保持波长和层数不变，比较峰顶位置。",
	"wavelength":"保持间距和层数不变，比较峰顶位置。",
	"n":"固定间距和波长，比较两侧 50% 交点的距离。"
}

static func draw(p):
	var q=p.s.tasks
	var number=C.CODES.find(q.code)+1
	p.box(36,36,9,40,p.TEAL,4)
	p.txt(C.TITLES[q.code],62,56,37,p.INK,680,0,336)
	var source="编号样品" if q.code=="unknown" else "模拟对照"
	p.txt("%s    %02d / 07"%[source,number],683,56,25,p.TEAL,580,1,274)
	p.line(36,108,684,108)
	match q.code:
		"d","wavelength","n":compare(p,q)
		"darks":
			if p.s.microscopic:inside(p,q)
			else:darks(p,q)
		"unknown":unknown(p,q)
		"scan":scan(p,q)
		"count":count(p,q)

static func instruction(p,title,explain):
	p.txt(title,36,166,39,p.INK,680,0,649)
	p.txt(explain,36,232,28,p.SUB,580,0,648)

static func hint(p,y,text):
	p.box(36,y,648,78,PALE,15)
	p.txt(text,360,y+39,26,p.TEAL,580,.5,612)

static func pair_keys(p,id1,title1,id2,title2,y,style1=0,style2=0):
	p.key(id1,title1,36,y,316,82,style1)
	p.key(id2,title2,368,y,316,82,style2)

static func metrics(p,left,a,right,b,y=293):
	p.box(36,y,648,153,NIGHT,19)
	p.txt(left,65,y+39,25,MINT,580,0,280)
	p.txt(a,65,y+97,37,SNOW,680,0,279)
	p.line(360,y+24,360,y+129,Color("34536a"))
	p.txt(right,390,y+39,25,MINT,580,0,270)
	p.txt(b,390,y+97,37,HONEY,680,0,270)

static func wheel(p,action,label,back="",back_label=""):
	var s=p.s
	metrics(p,"晶面角 θ","%.3f°"%s.theta,"当前强度",s.pct(s.signal_value))
	p.txt("已测最高   "+s.pct(s.best.intensity),37,486,26,p.INK,580,0,309)
	p.txt("2θ    %.3f°"%s.arm,683,486,26,p.INK,580,1,306)
	pair_keys(p,"minus","−  0.01°","plus","+  0.01°",530)
	hint(p,638,s.tasks.note)
	if back:pair_keys(p,action,label,back,back_label,746,1,3)
	else:p.key(action,label,36,746,648,82,1)

static func progress(p,r):
	var fraction=(r.points.size()-1.)/(r.size-1.)
	metrics(p,"已采集点数","%d / %d"%[r.points.size(),r.size],"当前晶面角 θ","%.2f°"%p.s.theta)
	p.box(37,489,646,15,p.EDGE,7)
	if fraction>0.:p.box(37,489,maxf(4.,646.*fraction),15,p.TEAL,7)
	p.txt("θ   %.0f°"%r.points[0].theta,37,544,25,p.SUB,580)
	p.txt("%.1f%%"%(100.*fraction),360,544,28,p.TEAL,680,.5)
	p.txt("27°",683,544,25,p.SUB,580,1)
	hint(p,608,p.s.tasks.note)
	if r.state=="stop":p.key("do_run","重新扫描，另存一轮",36,741,648,87,1)
	else:pair_keys(p,"do_pause","继续扫描" if r.state=="pause" else "暂停扫描","do_stop","停止并保留",746,1,2)

static func compare(p,q):
	var run=q.comparison.current()
	var key=q.code
	if q.model_active(p.s):
		model(p,q)
		return
	var unit=Study.unit(key,q.selected)
	var base=q.selected==q.BASE[key]
	var label=Study.SYMBOLS[key]+" = "+unit
	if q.manual_mode:
		var record=q.manual_runs.back()
		if record.state=="done":
			instruction(p,"手动复测已完成","比较手动标记和自动采样得到的峰位。")
			metrics(p,"手动峰角 θ","%.4f°"%record.peak.theta,"自动峰角 θ","%.2f°"%run.best.theta)
			p.txt("第一暗点    θ %.4f°"%record.dark.theta,36,528,31,p.INK,680)
			var note="示例数据不会保存。" if p.s.preview_mode else "两份记录会分别导出。"
			var diff=Plot.angle_difference(record.peak.theta-run.best.theta,true)
			hint(p,604,("峰角绝对差 " if diff.begins_with("<") else "峰角差为 ")+diff+"。"+note)
			p.key("do_auto","回到自动对照",36,742,648,86,1)
		else:
			var peak=record.state=="measure"
			instruction(p,"手动复测亮峰" if peak else "手动复测首个暗点",label+"    ·    紫色散点为本次手动读数。")
			wheel(p,"do_peak" if peak else "do_dark","标记亮峰" if peak else "标记第一暗点","do_auto","返回自动对照")
		return
	if run.state!="done":
		var name="扫描基准样品 A" if base else "扫描新的对照条件"
		if run.state=="pause":name="扫描已暂停"
		if run.state=="stop":name="已保留本轮实测点"
		instruction(p,name,label+"    ·    每次增加 0.01°")
		progress(p,run)
		return
	var rows=q.comparison_rows()
	instruction(p,AIM[key] if base else "比较两组实测峰宽" if key=="n" else "比较两组实测峰位",NOTE[key])
	if base:
		metrics(p,"基准样品 A",label,"基准 2θ 峰宽" if key=="n" else "基准峰角 θ","%.3f°"%run.width2theta if key=="n" else "%.2f°"%run.best.theta)
	else:
		var ref=rows[0]
		var a=Study.unit(key,ref.preset)
		var info="  ·  2θ 峰宽" if key=="n" else "  ·  峰角 θ"
		metrics(p,a+info,"%.3f°"%ref.width2theta if key=="n" else "%.2f°"%ref.best.theta,unit+info,"%.3f°"%run.width2theta if key=="n" else "%.2f°"%run.best.theta)
	if key=="n":
		p.txt("选择"+C.TITLES[key]+"后自动扫描",36,492,26,p.INK,580,0,648)
	else:
		p.key("do_model","进入晶体，拖动调间距" if key=="d" else "进入晶体，拖动调波长",36,461,648,70,1)
	var options=Study.VALUES[key]
	var w=(648.-(options.size()-1)*12.)/options.size()
	for i in options.size():
		var v=options[i]
		var caption=Study.unit(key,v)
		if key!="n":caption="扫描 "+caption
		p.key("do_value_"+str(i),caption,36+i*(w+12.),544,w,74,2 if q.selected==v else 0)
	hint(p,636,q.note)
	if base or q.concluded:pair_keys(p,"do_manual","手动复测本组","do_run","重扫本组",746,3,3)
	else:pair_keys(p,"do_conclude","查看结论","do_manual","手动复测本组",746,1,3)

static func model(p,q):
	var s=p.s
	var spacing=q.code=="d"
	var parameter=s.get(q.code)
	var current=Study.unit(q.code,parameter)
	var reading="%.4f nm"%parameter if not spacing and q.model_dragging else current
	var options=Study.VALUES[q.code]
	var delta=q.model_peak(s)-s.theta
	var moved=q.model_preset!=q.selected
	var align=absf(delta)>.005
	var title="拖动左侧绿色圆点" if spacing else "拖动上方绿色圆点"
	var text="上下拖动，观察两段金色光程。" if spacing else "左右拖动，观察相邻波峰的距离。"
	if p.vr:text="按住右手扳机，上下拖动改变间距。" if spacing else "按住右手扳机，左右拖动改变波长。"
	if q.model_dragging:
		title="观察金色光程" if spacing else "观察相邻波峰"
		text="松手后，圆点会停在最近的刻度。"
	elif q.model_aligning:
		title="观察两把标尺"
		text="只改变角度，让金色光程等于一个波长。"
	elif align:
		title="让两列波重新对齐"
		text="观察上方金色光程和一个波长的长短。"
	elif moved:
		title="两列波重新对齐"
		text="回到实验台扫描，验证一级亮峰的位置。"
	instruction(p,title,text)
	metrics(p,"晶面间距 d" if spacing else "入射波长 λ",reading,"当前晶面角 θ","%.3f°"%s.theta)
	var w=(648.-(options.size()-1)*12.)/options.size()
	for i in options.size():
		var v=options[i]
		p.key("do_model_preset_"+str(i),Study.unit(q.code,v),36+i*(w+12.),473,w,73,2 if q.model_preset==v else 0,q.model_dragging or q.model_aligning)
	if q.model_dragging:
		hint(p,578,"拖动只预览变化，原测量记录保持不变。")
	elif q.model_aligning:
		hint(p,578,"金色光程逐渐接近一个波长。")
	elif align:
		p.key("do_model_align","减小角度，重新对齐" if delta<0. else "增大角度，重新对齐",36,578,648,82,1)
	else:
		hint(p,578,"模型预测的一级亮峰角为 %.3f°。"%q.model_peak(s) if moved else "也可点选不同刻度，观察光程差。")
	if moved and not q.model_dragging and not q.model_aligning:
		p.key("do_model_scan","回到实验台，扫描 "+current,36,730,648,90,3 if align else 1)
	else:
		p.txt("已测条件    "+Study.unit(q.code,q.selected),360,765,30,p.SUB,580,.5,648)

static func darks(p,q):
	if not q.marks[1]:
		if not q.marks[0]:
			instruction(p,"寻找第一暗点","越过亮峰。沿增角方向找到第一个谷底。")
			wheel(p,"do_mark_0","标记第一暗点")
		else:
			instruction(p,"寻找第二暗点","第一暗点 θ %.3f°。越过小峰，找下一处谷底。"%q.marks[0].theta)
			wheel(p,"do_mark_1","标记第二暗点","do_mark_0","重标第一暗点")
		return
	instruction(p,"比较两个暗点","两处的整体信号都很弱。单看两层也一样吗？")
	metrics(p,"第一暗点","θ %.4f°"%q.marks[0].theta,"第二暗点","θ %.4f°"%q.marks[1].theta)
	pair_keys(p,"do_mark_0","重标第一暗点","do_mark_1","重标第二暗点",472,3,3)
	pair_keys(p,"minus","−  0.01°","plus","+  0.01°",564)
	hint(p,659,"当前 θ %.3f°    强度 %s"%( [p.s.theta,p.s.pct(p.s.signal_value)] ))
	p.key("do_look_0","进入共同光屏，比较两次测量",36,754,648,78,1)

static func inside(p,q):
	var s=p.s
	if s.point!=2:
		instruction(p,"共同光屏在观察位 ②","换观察位保留两个暗点的实测角度。")
		if s.point in [1,3,4] and p.has_method("zoom_controls"):p.zoom_controls()
		else:metrics(p,"第一暗点","θ %.4f°"%q.marks[0].theta,"第二暗点","θ %.4f°"%q.marks[1].theta)
		pair_keys(p,"screenSite","返回共同光屏","do_bench","回到测量",746,1,3)
		return
	var r=q.marks[q.dark_index]
	var a=r.metrics
	for j in 2:
		p.key("do_look_"+str(j),"第 %d 暗点   %.3f°"%[j+1,q.marks[j].theta],36+332*j,137,316,75,2 if q.dark_index==j else 0)
	if s.lesson=="pair":
		p.txt("第 1、9 层相位差    %.2f°"%a.pair,36,267,31,p.INK,680,0,642)
		p.txt("拖时间，观察两列波如何相加。" if not q.dark_index else "两层接近同相，为什么整块晶体仍然暗？",36,320,26,p.SUB,580,0,644)
		if p.has_method("draw_timeline"):
			p.txt("时间    %.3f T"%p.time_value,36,371,28,p.TEAL,680)
			p.draw_timeline()
			pair_keys(p,"freeze","继续播放" if s.frozen else "定格","slow","恢复常速" if s.slow else "慢放  ¼ 倍",584,3,3)
		else:
			metrics(p,"两层合振幅","%.5f"%a.pair_amp,"16 层合振幅","%.5f"%a.all,409)
		pair_keys(p,"do_grow","逐层展开到 16 层","do_bench","回到测量",736,1,3)
		return
	metrics(p,"前 8 层合振幅","%.5f"%a.eight,"全部 16 层合振幅","%.5f"%a.all,242)
	p.txt("已显示   %d / 16 层"%s.k,36,444,30,p.INK,680)
	p.txt("每层振幅为 1",682,444,25,p.SUB,580,1)
	for j in 16:p.box(36+j*41,484,33,14,p.TEAL if j<s.k else p.EDGE,5)
	if q.concluded:hint(p,511,q.note)
	else:
		var text="观察箭头怎样逐根连起来。" if q.auto_layers else "展开已暂停，点「重新展开」再观察一次。" if s.k<16 and q.note.begins_with("展开已暂停") else "看看两组怎样分别绕成一圈。" if q.dark_index else "前 8 层还未闭合，16 层接近一圈。"
		p.txt(text,360,546,26,p.TEAL,580,.5,646)
	var y=607 if q.concluded else 590
	var opts=[["pair","两层叠波"],["eight","前 8 层"],["full","看 16 层"],["split","两组并排"]]
	for j in 4:
		var picked=(j==1 and s.k==8 and not q.auto_layers) or (j==2 and s.k==16 and not s.split_loops) or (j==3 and s.split_loops)
		p.key("do_"+opts[j][0],opts[j][1],36+j*165,y,153,70,2 if picked else 0)
	if q.seen_loops[0] and q.seen_loops[1] and not q.concluded:
		pair_keys(p,"do_conclude","查看结论","do_bench","回到测量",737,1,3)
	else:
		pair_keys(p,"do_grow","重新展开" if not q.auto_layers else "从头展开","do_bench","回到测量",737,0,3)

static func unknown(p,q):
	var s=p.s
	if not q.visible_signal():
		instruction(p,"等待仪器就绪","按仪器提示装入样品、关紧防护门并开机。")
		return
	if q.calc=="measure":
		instruction(p,"找出 "+s.sample+" 的亮峰","固定波长 λ = 0.154 nm。将强度调至 99% 以上。")
		wheel(p,"do_peak","标记亮峰，用角度反算间距")
		return
	var action={
		"arm":["先换算晶面角","do_half","将 2θ 除以 2"],
		"theta":["代入一级布拉格条件","do_solve","计算晶面间距"],
		"estimate":["核对反算结果","do_check","与真值核对"],
		"answer":["鉴定结果","finishUnknown","开始安全收尾"]
	}[q.calc]
	instruction(p,action[0],s.sample+"    ·    λ = 0.154 nm    ·    d = λ / (2 sin θ)")
	var m=q.measured
	metrics(p,"实测探测臂角 2θ","%.5f°"%m.arm,"晶面角 θ","待换算" if q.calc=="arm" else "%.5f°"%m.theta)
	if q.calc=="answer":
		var row=q.solutions.back()
		p.txt("反算 d   %.6f nm"%q.estimate,36,510,30,p.INK,680)
		p.txt("真值   %.3f nm"%row.true_d,683,510,28,p.TEAL,580,1)
		p.txt("绝对误差  %.6f nm    ·    容差 0.001 nm"%row.error,36,573,27,p.SUB,580,0,646)
	elif q.calc=="estimate":p.txt("反算 d  =  %.6f nm"%q.estimate,360,537,38,p.TEAL,680,.5,646)
	else:p.txt("θ = 2θ ÷ 2" if q.calc=="arm" else "d = 0.154 nm / (2 sin %.5f°)"%m.theta,360,537,31,p.TEAL,680,.5,646)
	hint(p,634,q.note)
	pair_keys(p,action[1],action[2],"do_retry","重新测量",746,1,3)

static func scan(p,q):
	var r=q.current()
	if q.state in ["run","pause"]:
		instruction(p,"扫描已暂停" if q.state=="pause" else "正在逐点采样","θ 步长 %.2f°    ·    晶面层数 N = 32"%r.step)
		progress(p,r)
		return
	var done=q.state=="done"
	var step=C.STEPS[q.scan_index]
	instruction(p,"哪个步长容易错过峰顶？","选择 θ 步长，比较探测器采到的最高强度。")
	p.txt("晶面角步长    /    θ 从 18° 扫至 27°",36,302,27,p.TEAL,580)
	for j in C.STEPS.size():
		p.key("do_step_"+str(j),"%.2f°"%C.STEPS[j],36+j*165,344,153,80,2 if j==q.scan_index else 0)
	if r:
		var label="上轮已停止" if not done else "上轮已完成"
		p.txt("%s    %.2f°    ·    %d 点    ·    最高 %.3f%%"%[label,r.step,r.points.size(),r.best.intensity],36,480,26,p.INK,580,0,648)
	else:p.txt("将采集 %d 个点。每个彩点代表一个实测值。"%Detector.grid_count(step),36,480,26,p.INK,580,0,648)
	if done:
		p.key("do_theory","隐藏理论线" if q.theoretical else "叠加理论线",36,530,316,79,0 if q.theoretical else 1)
	if q.runs.size()>1:
		p.key("do_overlay","仅看本轮" if q.overlay else "叠加各步长",368,530,316,79,0)
	if not done and q.runs.size()<=1:
		p.txt("未采样处保留空白，不会补成连续曲线。",36,560,26,p.SUB,480,0,645)
	hint(p,636,q.note)
	var title="扫描  %.2f°    ·    %d 点"%[step,Detector.grid_count(step)]
	if done and q.theoretical and not q.concluded:pair_keys(p,"do_conclude","查看结论","do_run",title,746,1,0)
	else:p.key("do_run",title,36,746,648,82,0 if done and not q.theoretical else 1)

static func count(p,q):
	var s=p.s
	if not q.position_locked:
		instruction(p,"先选定测量位置","转动手轮，或选择一个位置。锁定后再调时间。")
		metrics(p,"晶面角 θ","%.4f°"%s.theta,"信号强度",s.pct(s.signal_value))
		for i in 3:p.key("do_place_"+str(i),C.COUNT_PLACES[i],36+i*220,478,208,80,2 if q.place==i else 0)
		pair_keys(p,"minus","−  0.01°","plus","+  0.01°",578)
		p.key("do_lock","锁定当前位置    θ %.3f°"%s.theta,36,738,648,90,1)
		return
	var t=C.TIMES[q.time_index]
	var expected=Detector.expected(s.signal_value,t)
	var position=C.COUNT_PLACES[q.place] if q.place>=0 else "手动选位"
	instruction(p,"正在计数" if q.counting else "计时越长，波动越小吗？","位置已锁定    ·    %s    θ %.4f°"%[position,s.theta])
	if q.counting:
		metrics(p,"本次剩余","%.1f 秒"%q.remaining,"含本次还需","%d 次"%q.repetitions)
		p.box(36,494,648,16,p.EDGE,8)
		var elapsed=1.-clampf(q.remaining/t,0.,1.)
		if elapsed>0.:p.box(36,494,648.*elapsed,16,p.TEAL,8)
		p.txt("每次计数 %.1f 秒"%t,360,560,27,p.SUB,580,.5)
		hint(p,630,"停止时只保存已经完成的测量。")
		p.key("do_stop","停止计数",36,746,648,82,2)
		return
	for j in 3:
		var time=C.TIMES[j]
		var label="0.1 秒" if j==0 else "%d 秒"%int(time)
		p.key("do_time_"+str(j),label,36+j*220,292,208,77,2 if q.time_index==j else 0)
	metrics(p,"期望计数","%.1f"%expected,"理论相对标准差","%.2f%%"%(100./sqrt(expected)),395)
	hint(p,568,q.note)
	pair_keys(p,"do_repeat","连续采集 5 次","do_once","采集 1 次",668,1,0)
	p.key("do_unlock","重新选位置",36,764,316,70,3)
	if q.duration_groups(s)>=2 and not q.concluded:p.key("do_conclude","查看结论",368,764,316,70,2)
	else:p.txt("在同一位置比较时长",526,799,24,p.SUB,580,.5,312)
