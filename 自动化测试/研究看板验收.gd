extends SceneTree
const Preview=preload("res://experiment/Preview.gd")
## 使用实际的 1200×680 展示画布。需要图形模式，建议在独立副本运行。
## Godot --xr-mode off --path 工程 --script <本脚本的绝对路径> -- <输出目录> [--all 或 --summary]
## 默认留存关键画面。--all 保存全部画面，--summary 仍读取帧缓冲但只保存 JSON。
const KEEP=["d-暂停","d-对照1","wavelength-对照2","n-对照2","n-复测完成","采样-步长0",
	"采样-步长3","采样-同组重扫","计数-分布0","计数-频率2","暗点-相差","鉴定-solve","鉴定-check"]
var canvas=preload("res://ui/DisplayBoard.gd").new()
var port=SubViewport.new()
var s=Preview.session()
var q
var out=""
var image:Image
var fails=[]
var labels=[]
var files=[]
var checks=0
var min_font=1000
func verify(result,label):
	checks+=1
	if not result:
		fails.append(label)
		printerr(label)
func _init():
	call_deferred("run")
func frame(tag):
	canvas.queue_redraw()
	port.render_target_update_mode=SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var data=canvas.text_rects
	verify(s.stage=="task" and s.guide.step=="task" and not s.hold,tag+" 应为实验展示步骤")
	var words=[]
	verify(data.size()>=8,tag+" 标题、坐标或读数不全")
	for i in data.size():
		var item=data[i]
		words.append(item.caption)
		var rect=item.rect
		min_font=mini(min_font,item.px)
		verify(item.px>=24,"%s %s 字号 %d"%[tag,item.caption,item.px])
		verify(Rect2(12,12,1176,656).encloses(rect),"%s %s 越界"%[tag,item.caption])
		for j in i:
			var before=data[j]
			verify(not rect.grow(-2.).intersects(before.rect.grow(-2.)),"%s %s 和 %s 重叠"%[tag,item.caption,before.caption])
	var text=" ".join(words)
	if q.code=="unknown":
		verify(text.contains("真值  %.3f nm"%s.d)==(q.calc=="answer"),tag+" 应仅在核对后显示当前样品真值")
	if q.code=="count":
		verify(text.contains("计数率"),tag+" 缺计数率")
	verify(canvas.actions.is_empty(),tag+" 不应设置交互")
	image=port.get_texture().get_image()
	verify(image.get_size()==Vector2i(1200,680),tag+" 看板分辨率")
	var opts=OS.get_cmdline_user_args()
	if "--summary" not in opts and (tag in KEEP or "--all" in opts):
		verify(image.save_png(out.path_join(tag+".png"))==OK,tag+" 文件写入")
		files.append(tag+".png")
	labels.append(tag)
	return text
func init_sheet():
	out=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.add_child(port)
	port.size=Vector2i(1200,680)
	port.transparent_bg=true
	canvas.s=s
	canvas.capture_layout=true
	port.add_child(canvas)
	canvas.size=Vector2(1200,680)
func finish():
	var result={"failed":fails,"checks":checks,"screens":labels,"min_font":min_font,"files":files,
		"font_scale":canvas.Config.FONT_SCALE,"engine":Engine.get_version_info().string,
		"adapter":RenderingServer.get_video_adapter_name(),"viewport":[port.size.x,port.size.y]}
	var file=FileAccess.open(out.path_join("board.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(result,"  "))
	file.close()
	canvas.queue_free()
	port.queue_free()
	await process_frame
	print(JSON.stringify(result))
	quit(int(not fails.is_empty()))

func task(name):
	s.guide.to_menu(s)
	verify(s.guide.task_start(s,name),"进入 "+name)
func press(id):
	verify(s.guide.allowed(s,id),"引导允许 "+id)
	verify(q.act(s,id),"执行 "+id)
func signal_pixels(area:Rect2i):
	# 灰蓝坐标轴的亮度不足 0.7，理论线的饱和度不足 0.2，浅紫色实测点约 0.34。
	var n=0
	for x in range(area.position.x,area.end.x):
		for y in range(area.position.y,area.end.y):
			var c=image.get_pixel(x,y)
			if c.v>.81 and c.s>.27:n+=1
	return n
func run():
	if OS.get_cmdline_user_args().is_empty() or DisplayServer.get_name()=="headless":
		printerr("请使用图形模式并传入一个输出目录。")
		quit(2)
		return
	init_sheet()
	q=s.tasks
	# 两个主实验使用同一个示例会话。编号样品仍通过联锁装样和开机。
	verify(Preview.prepare(s,"report") and s.guide.finished and s.study.unlocked(),"双实验报告")
	var primary=s.study.primary.duplicate(true)
	var powder=s.powder.record().duplicate(true)
	for name in ["d","wavelength","n"]:
		task(name)
		q.tick(s,3.)
		press("do_pause")
		var partial=await frame(name+"-暂停")
		verify(partial.contains("601 / 1201") and partial.contains("已暂停"),name+" 暂停实采点数")
		verify(signal_pixels(Rect2i(103,176,339,291))>250,name+" 暂停左侧须保留曲线")
		verify(signal_pixels(Rect2i(454,176,323,290))==0,name+" 右半图不得补测")
		press("do_pause")
		q.tick(s,3.1)
		await frame(name+"-基准")
		for index in ([1] if name=="d" else [0,2]):
			if name in ["d","wavelength"]:
				var last=q.comparison.current().duplicate(true)
				press("do_model")
				press("do_model_preset_"+str(index))
				press("do_model_align")
				q.tick(s,2.5)
				verify(s.stage=="bragg_task" and q.comparison.current()==last and absf(s.signal_value-100.)<1.e-7,name+" 模型对齐期间基准扫描不变")
				press("do_model_scan")
				verify(s.stage=="task" and q.comparison.busy(),name+" 返回后显示独立扫描")
			else:press("do_value_"+str(index))
			q.tick(s,6.1)
			var report=await frame(name+"-对照"+str(index))
			var expected={"d":["","18.71°"],"wavelength":["19.72°","","24.83°"],"n":["5.330°","","1.324°"]}[name][index]
			verify(report.contains(expected),name+" 实测结果 "+expected)
			verify(report.contains("22.64°"),name+" 保留基准读数")
			verify(report.count("示意")==2,name+" 区分参数示意和实测读数")
		press("do_manual")
		verify(q.manual_mode and s.can_turn,name+" 允许手轮复测")
		var peak=q.comparison.current().best.theta+(-.000000581 if name=="n" else .01)
		var dark=snappedf(s.Diffraction.dark_angle(s.d,s.wavelength,s.n),.01)
		for j in range(1500,roundi(100*peak),7):s.adjust(j/100.)
		s.adjust(peak)
		var manual=await frame(name+"-手动")
		verify(manual.contains("手动复测"),name+" 独立标识手测")
		press("do_peak")
		for j in range(roundi(100*peak),roundi(100*dark),7):s.adjust(j/100.)
		s.adjust(dark)
		var marked=await frame(name+"-已标峰")
		verify(marked.contains("亮峰已标记在 θ %.3f°"%peak),name+" 标峰后提示寻找暗点")
		press("do_dark")
		var measured=await frame(name+"-复测完成")
		verify(measured.contains("< 0.001°" if name=="n" else "+0.010°") and measured.contains("第一暗点在 θ %.3f°"%dark),name+" 标峰暗点与对照峰位偏差")
		verify(not measured.contains("-0.000°") and q.manual_runs.back().peak.theta==peak,name+" 极小角差保留手测位置")
		press("do_auto")
	task("scan")
	await frame("采样-空白")
	verify(signal_pixels(Rect2i(105,173,674,293))==0,"空图不得残留上一个实验曲线")
	press("do_run")
	q.tick(s,2.)
	press("do_stop")
	var stopped=await frame("采样-停止")
	verify(signal_pixels(Rect2i(353,177,425,290))==0 and stopped.contains("已停止"),"采样中止后不补点")
	for i in 4:
		press("do_step_"+str(i))
		press("do_run")
		q.tick(s,9.1)
		if not q.theoretical:press("do_theory")
		var sampled=await frame("采样-步长"+str(i))
		verify(sampled.contains(["88.393%","98.878%","99.977%","99.992%"][i]),"离散采样最高值 "+str(i))
		verify(signal_pixels(Rect2i(103,172,679,299))>380,"离散采样彩点未显示 "+str(i))
	if q.overlay:press("do_overlay")
	press("do_run")
	q.tick(s,1.)
	press("do_pause")
	var first=await frame("采样-同组重扫")
	verify(first.contains("已暂停") and signal_pixels(Rect2i(219,173,559,295))==0,"重扫同一条件时不得残留上轮点阵")
	press("do_stop")
	task("count")
	q.seed_source.seed=5892
	for j in [0,2]:
		if q.position_locked:press("do_unlock")
		press("do_place_"+str(j))
		press("do_lock")
		verify(q.position_locked,"锁定角度")
		await frame("计数-锁定"+str(j))
		verify(canvas.text_rects.filter(func(item):return item.caption=="0 次").size()==3,"新位置不得显示旧计数")
		press("do_time_2")
		press("do_repeat")
		q.tick(s,9.)
		await frame("计数-进行中"+str(j))
		verify(canvas.text_rects.filter(func(item):return item.caption=="0 次").size()==3,"计时未完成不得写入分布")
		press("do_stop")
		for i in 3:
			press("do_time_"+str(i))
			press("do_repeat")
			q.tick(s,55.)
		var counted=await frame("计数-分布"+str(j))
		verify(counted.count("5 次")>=3,"显示同角度三组完整计数")
		for row in 3:verify(signal_pixels(Rect2i(163,176+row*100,607,89))>230,"计数散点缺组 "+str(row))
		for i in 3:
			press("do_time_"+str(i))
			for k in 4:
				press("do_repeat")
				q.tick(s,55.)
		var dense=await frame("计数-频率"+str(j))
		verify(dense.contains("频率") and dense.count("25 次")>=3,"密集分布显示频率与各组样本数")
		for row in 3:verify(signal_pixels(Rect2i(163,176+row*100,607,89))>220,"频率分布缺组 "+str(row))
	task("darks")
	for i in range(2200,2568):
		s.adjust(i/100.)
		if i==2300:await frame("暗点-主峰")
		if i==2415:press("do_mark_0")
	press("do_mark_1")
	var dark_text=await frame("暗点-相差")
	verify(dark_text.contains("179.5°") and dark_text.contains("0.5°"),"两次暗点保留相位残差")
	verify(signal_pixels(Rect2i(337,193,154,202))>350,"暗区放大后保留两谷之间实测小峰")
	task("unknown")
	verify(s.safety.prepare_example(0),"未知样品送样与联锁")
	s.guide.poll(s)
	verify(q.loaded==0 and s.safety.powered,"未知样品已开机")
	for i in range(1800,2153):s.adjust(i/100.)
	await frame("鉴定-寻峰")
	press("do_peak")
	await frame("鉴定-标峰")
	for step in ["half","solve","check"]:
		press("do_"+step)
		await frame("鉴定-"+step)
	verify(q.calc=="answer","已核对")
	press("do_retry")
	s.adjust(21.42)
	var retried=await frame("鉴定-重测")
	verify(not retried.contains("真值") and not retried.contains("0.209909"),"重新测量后隐藏上次结果")
	verify(s.study.primary==primary and s.powder.record()==powder,"七项任务未修改两个实验的记录")
	await finish()
