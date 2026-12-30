extends SceneTree
## 在真实 GuidedPanel 的 720×1000 纹理中复现任务，检查文字边界和射线命中。
const Preview=preload("res://experiment/Preview.gd")
const ResearchPanel=preload("res://ui/GuidedPanel.gd")
var s=Preview.session()
var q=s.tasks
var panel=ResearchPanel.new()
var port=SubViewport.new()
var out=""
var bad=[]
var count=0
var tags=[]
var smallest=100
var graphics=false

func _init():
	call_deferred("run")

func test(ok,why):
	count+=1
	if not ok:
		if bad.size()<20:printerr("FAIL ",why)
		bad.append(why)

func view(tag,expected:Array,forbidden:Array=[],save:=true):
	panel.queue_redraw()
	port.render_target_update_mode=SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var ids=[]
	for i in panel.actions.size():
		var item=panel.actions[i]
		var r=item.rect
		ids.append(item.id)
		test(Rect2(0,0,720,1000).encloses(r),tag+" 越界 "+item.id)
		test(r.end.y<=846 or r.position.y>=855,tag+" 工具栏冲突 "+item.id)
		test(r.size.x>=128 and r.size.y>=62,tag+" 目标过小 "+item.id)
		for uv in [Vector2(.5,.5),Vector2(.12,.12),Vector2(.88,.88)]:
			test(panel.hit(r.position+r.size*uv)==item.id,tag+" 命中 "+item.id)
		for j in i:test(not r.intersects(panel.actions[j].rect),tag+" 按钮重叠 "+item.id)
		if item.id!="timeline":test(s.guide.allowed(s,item.id),tag+" 不可执行 "+item.id)
	for id in expected:test(id in ids,tag+" 缺少 "+id)
	for id in forbidden:test(not id in ids,tag+" 多余 "+id)
	test(panel.text_rects.size()>=7,tag+" 未画内容")
	for i in panel.text_rects.size():
		var t=panel.text_rects[i]
		smallest=mini(smallest,t.px)
		test(t.px>=21,tag+" 字太小 "+t.caption+" "+str(t.px))
		test(Rect2(0,0,720,1000).encloses(t.rect),tag+" 字越界 "+t.caption)
		for j in i:
			var prev=panel.text_rects[j]
			test(not prev.rect.grow(-2.).intersects(t.rect.grow(-2.)),tag+" 文字重叠 "+prev.caption+" 与 "+t.caption)
	if save:
		var image=port.get_texture().get_image()
		test(image.save_png(out.path_join(tag+".png"))==OK,tag+" 未写入")
	tags.append(tag)

func press(id):
	var found=false
	for b in panel.actions:
		if b.id==id and panel.hit(b.rect.get_center())==id:
			found=true
			break
	test(found,"界面缺少 "+id)
	test(q.act(s,id),"操作无效 "+id)

func enter(kind):
	s.guide.to_menu(s)
	test(s.guide.task_start(s,kind),"目录入口 "+kind)

func model_pages(key:String,index:int):
	var saved=q.comparison.current().duplicate(true)
	press("do_model")
	panel.vr=true
	var tag="03-"+key+"-"
	var preset="do_model_preset_"+str(index)
	var nav=["do_bench","study","tools"]
	var locked=["do_model_scan","do_model_align","do_manual","do_stop","plus","minus","timeline"]
	await view(tag+"进入模型",nav+[preset],locked)
	test(panel.text_rects.any(func(row):return row.caption.contains("右手扳机")),"头显显示右手拖动方式")
	test(q.model_value(s,.228 if key=="d" else .164),"连续预览 "+key)
	await view(tag+"拖动",nav,locked+[preset])
	test(q.model_release(s,true),"松手选刻度 "+key)
	await view(tag+"失配",nav+["do_model_scan","do_model_align"],["plus","minus"])
	press("do_model_align")
	q.tick(s,.85)
	await view(tag+"调整角度",nav,locked+[preset])
	q.tick(s,2.)
	await view(tag+"重新对齐",nav+["do_model_scan"],["do_model_align"])
	press("do_bench")
	panel.vr=false
	test(s.stage=="task" and q.comparison.current()==saved,"返回未覆盖原始读数 "+key)
	await view(tag+"回到实验台",["do_model","do_manual"],["do_model_scan"],false)

func run():
	if DisplayServer.get_name()=="headless" or OS.get_cmdline_user_args().is_empty():
		printerr("请以图形模式运行并指定截图输出目录")
		quit(2)
		return
	out=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.add_child(port)
	port.size=Vector2i(720,1000)
	panel.s=s
	panel.capture_layout=true
	port.add_child(panel)
	test(Preview.prepare(s,"report") and s.guide.finished and s.study.unlocked(),"从双实验报告进入")
	var primary=s.study.primary.duplicate(true)
	var powder=s.powder.record().duplicate(true)
	enter("d")
	await view("01-基准扫描",["do_pause","do_stop","study"],["minus","do_value_1","do_manual"])
	press("do_pause")
	await view("02-暂停",["do_pause","do_stop"],["do_run"])
	press("do_pause")
	q.tick(s,7.)
	await view("03-选择间距",["do_value_1","do_manual","do_model"],["plus","do_pause"])
	await model_pages("d",1)
	press("do_value_1")
	q.tick(s,7.)
	await view("04-观察峰移",["do_conclude","do_manual"])
	press("do_conclude")
	await view("05-峰移结论",["do_manual"],["do_conclude"])
	press("do_manual")
	var auto_theta=q.comparison.current().best.theta
	var hand_theta=auto_theta-.000000581
	s.adjust(hand_theta)
	await view("06-手动标峰",["minus","plus","do_peak","do_auto"],["do_value_1","do_dark"])
	press("do_peak")
	s.adjust(19.93)
	await view("07-手动寻暗",["do_dark","do_auto"],["do_peak"])
	s.adjust(s.Diffraction.dark_angle(s.d,s.wavelength,s.n))
	press("do_dark")
	await view("07b-小于显示精度",["do_auto"],["do_peak","do_dark"])
	test(panel.text_rects.any(func(a):return a.caption.contains("绝对差 < 0.0001°")),"细微差值使用显示精度说明")
	test(q.manual_runs.back().peak.theta==hand_theta and q.comparison.current().best.theta==auto_theta,"显示不舍入原始停点")
	var plot=preload("res://ui/TaskPlot.gd")
	for row in [[0.,"0.000°","0.0000°"],[-.00000058,"< 0.001°","< 0.0001°"],[.000049,"< 0.001°","< 0.0001°"],[-.000051,"< 0.001°","-0.0001°"],[.000501,"+0.001°","+0.0005°"],[-.01,"-0.010°","-0.0100°"]]:
		test(plot.angle_difference(row[0])==row[1] and plot.angle_difference(row[0],true)==row[2],"角差正负与精度 "+str(row))
	press("do_auto")
	enter("wavelength")
	q.tick(s,7.)
	await view("08-波长",["do_value_0","do_value_2","do_model"])
	await model_pages("wavelength",2)
	press("do_value_0")
	q.tick(s,2.)
	await view("09-对照采集",["do_pause","do_stop"])
	press("do_stop")
	await view("10-对照中止",["do_run"],["do_conclude","do_manual"])
	enter("n")
	q.tick(s,7.)
	await view("11-改变层数",["do_value_0","do_value_2"],["do_model"])
	press("do_value_2")
	q.tick(s,7.)
	await view("12-半高全宽",["do_conclude"])
	enter("darks")
	s.adjust(24.15)
	await view("13-第一暗点",["do_mark_0","minus","plus"],["do_mark_1","do_look_0"])
	press("do_mark_0")
	s.adjust(25.67)
	await view("14-第二暗点",["do_mark_1"],["do_look_0"])
	press("do_mark_1")
	await view("15-两个暗点",["do_look_0"])
	press("do_look_0")
	await view("16-两层叠波",["timeline","freeze","slow","do_grow","do_look_1"],["minus","plus"])
	press("do_grow")
	q.tick(s,1.3)
	await view("17-逐层展开",["do_full"],["timeline","do_conclude"])
	q.tick(s,5.)
	await view("18-一圈",["do_look_1","do_pair","do_eight","do_bench"],["timeline"])
	press("do_look_1")
	await view("19-第二暗点叠波",["do_grow","do_look_0"])
	press("do_grow")
	q.tick(s,5.)
	await view("20-两圈",["do_split","do_conclude"])
	press("do_split")
	await view("21-两组并排",["do_full","do_conclude"])
	press("do_conclude")
	await view("22-相消结论",["do_bench"],["do_conclude"])
	s.point=3
	await view("23-切换观察位",["screenSite"],["timeline","freeze"])
	s.point=2
	q.return_bench(s)
	enter("scan")
	await view("24-选择步长",["do_step_0","do_step_3","do_run"],["do_theory","minus"])
	press("do_run")
	q.tick(s,3.3)
	await view("25-离散采样",["do_pause","do_stop"],["do_step_1","do_theory"])
	press("do_pause")
	await view("26-采样暂停",["do_pause","do_stop"],["do_run"])
	press("do_stop")
	await view("27-只保留实采点",["do_run","do_step_3"],["do_theory"])
	press("do_step_3")
	press("do_run")
	q.tick(s,10.)
	await view("28-采样完成",["do_theory","do_overlay"],["do_pause"])
	press("do_theory")
	await view("29-理论对照",["do_conclude","do_run","do_overlay"])
	press("do_conclude")
	await view("30-采样结论",["do_run"],["do_conclude"])
	enter("count")
	await view("31-测量位置",["do_place_0","do_lock","minus","plus"],["do_time_1","do_repeat"])
	press("do_lock")
	await view("32-设置时长",["do_time_0","do_once","do_repeat","do_unlock"],["minus","do_place_0"])
	press("do_repeat")
	q.tick(s,.23)
	await view("33-计数中",["do_stop"],["do_time_0","do_unlock","do_once"])
	q.tick(s,.5)
	await view("34-首轮计数",["do_time_1","do_repeat"],["do_conclude"])
	press("do_time_1")
	press("do_repeat")
	q.tick(s,5.)
	await view("35-比较计时",["do_conclude","do_once","do_unlock"])
	press("do_conclude")
	await view("36-计数结论",["do_unlock"],["do_conclude"])
	enter("unknown")
	test(s.safety.prepare_example(2),"使用 U-03")
	s.guide.poll(s)
	s.adjust(19.56)
	await view("37-未知样品",["do_peak","minus","plus"],["do_door","study","do_check"])
	press("do_peak")
	await view("38-探测臂角",["do_half","do_retry"],["do_check","do_solve","plus"])
	press("do_half")
	await view("39-晶面角",["do_solve","do_retry"],["do_check","finishUnknown"])
	press("do_solve")
	await view("40-反算间距",["do_check"],["finishUnknown"])
	press("do_check")
	await view("41-核对真值",["finishUnknown","do_retry"],["do_check","do_door","study"])
	test(s.study.primary==primary and s.powder.record()==powder,"七项任务保留实验一和实验二")
	var result={"checks":count,"failed":bad,"min_font":smallest,"views":tags}
	var f=FileAccess.open(out.path_join("操作区.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(result,"  "))
	f.close()
	print(JSON.stringify(result))
	port.queue_free()
	await process_frame
	quit(int(not bad.is_empty()))
