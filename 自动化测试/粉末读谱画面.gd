extends SceneTree
## 验证教学图谱图像、对齐、标注和交互阶段。
## Godot --xr-mode off --path 工程 --script <本文件绝对路径> -- <输出目录>
const Powder=preload("res://experiment/Powder.gd")
const Plot=preload("res://ui/PowderPlot.gd")
const Preview=preload("res://experiment/Preview.gd")
const GuideBoard=preload("res://ui/GuidedPanel.gd")
class Canvas:
	extends "res://ui/DisplayBoard.gd"
	var duration_us=0
	func _draw():
		if not s:return
		var t0=Time.get_ticks_usec()
		actions.clear()
		text_rects.clear()
		night=false
		box(0,0,1200,size.y,PAPER,24,Color("38647a"))
		Plot.draw(self)
		duration_us=Time.get_ticks_usec()-t0

var p=Powder.new()
var board=Canvas.new()
var port=SubViewport.new()
var failures=[]
var files=[]
var panel_files=[]
var out=""
var checks=0
var lowest=100
var draw_us={}
var words=[]

func _init():
	call_deferred("run")

func verify(ok:bool,desc:String):
	checks+=1
	if not ok and failures.size()<80:
		failures.append(desc)
		printerr(desc)

func take(tag:String):
	board.queue_redraw()
	port.render_target_update_mode=SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var labels=board.text_rects
	draw_us[tag]=board.duration_us
	words=[]
	for j in labels.size():
		var it=labels[j]
		lowest=mini(lowest,it.px)
		words.append(it.caption)
		verify(it.px>=24,tag+" 字号过小 "+it.caption)
		verify(Rect2(5,5,1190,670).encloses(it.rect),tag+" 越界 "+it.caption+" "+str(it.rect))
		for k in j:
			verify(not labels[k].rect.grow(-2.).intersects(it.rect.grow(-2.)),tag+" 重叠 "+it.caption+" "+labels[k].caption)
	var image=port.get_texture().get_image()
	verify(image.get_size()==Vector2i(1200,680),tag+" 尺寸")
	verify(labels.size()>=3,tag+" 缺标题")
	if image:
		verify(image.save_png(out.path_join(tag+".png"))==OK,tag+" 截图")
		files.append(tag)
	if p.phase in ["compare","answer"]:
		verify("对照三份图谱" in words and not "四处峰位吻合" in words,"独立判断前不揭示结论")
	if p.phase=="evidence":
		verify("四处峰位吻合" in words,"提交正确后解释证据")

func take_panel(panel,viewport,tag:String,action:=""):
	panel.queue_redraw()
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var labels=panel.text_rects
	verify(labels.size()>3,tag+" 右板显示任务和当前动作")
	for i in labels.size():
		var it=labels[i]
		verify(it.px>=24 and Rect2(3,3,714,994).encloses(it.rect),tag+" 右板字号与边界 "+it.caption)
		for j in i:
			verify(not labels[j].rect.grow(-2.).intersects(it.rect.grow(-2.)),tag+" 右板重叠 "+it.caption+" "+labels[j].caption)
	if action:verify(panel.actions.any(func(a):return a.id==action),tag+" 可执行 "+action)
	var capture=viewport.get_texture().get_image()
	verify(capture.save_png(out.path_join("右板-"+tag+".png"))==OK,tag+" 右板截图")
	panel_files.append(tag)

func panels():
	var s=Preview.session()
	if not Preview.prepare(s,"powder"):
		verify(false,"粉末预览进入失败")
		return
	var viewport=SubViewport.new()
	viewport.size=Vector2i(720,1000)
	root.add_child(viewport)
	var panel=GuideBoard.new()
	panel.capture_layout=true
	panel.vr=true
	panel.s=s
	viewport.add_child(panel)
	var g=s.guide
	await take_panel(panel,viewport,"01-任务","powderStart")
	g.powder_action(s,"powderStart")
	for i in 3:
		var name=s.sample
		verify(s.safety.prepare_example(s.powder.rack_id()),"装入"+name)
		g.poll(s)
		s.advance_powder(5.)
		await take_panel(panel,viewport,"%02d-%s扫描"%[i*2+2,name])
		s.advance_powder(10.)
		await take_panel(panel,viewport,"%02d-%s收尾"%[i*2+3,name])
		verify(Preview._close_example(s),"归还"+name)
	await take_panel(panel,viewport,"08-比较峰位","powderContinue")
	g.powder_action(s,"powderContinue")
	await take_panel(panel,viewport,"09-作答","powderSubmit")
	g.powder_action(s,"powderQuartz")
	g.powder_action(s,"powderSubmit")
	await take_panel(panel,viewport,"10-重试","powderSubmit")
	g.powder_action(s,"powderCalcite")
	g.powder_action(s,"powderSubmit")
	await take_panel(panel,viewport,"11-证据","powderContinue")
	g.powder_action(s,"powderContinue")
	s.advance_powder(1.1)
	await take_panel(panel,viewport,"12-重叠","powderReport")

func run():
	var args=OS.get_cmdline_user_args()
	out=args[0] if args.size()>0 else "user://powder-screen-test"
	DirAccess.make_dir_recursive_absolute(out)
	root.add_child(port)
	port.size=Vector2i(1200,680)
	port.transparent_bg=true
	board.s={"powder":p}
	board.capture_layout=true
	board.vr=true
	port.add_child(board)
	p.reset()
	p.act("powderStart")
	for i in 3:
		var prefix=["石英","方解石","样品X"][i]
		await take("%02d-%s待机"%[4*i+1,prefix])
		p.power_on()
		var center=Powder.two_theta(Powder.QUARTZ[0][0] if i==0 else Powder.CALCITE[0][0])
		p.advance((center-Powder.LO)*Powder.SCAN_SECONDS/(Powder.HI-Powder.LO))
		await take("%02d-%s采集峰"%[4*i+2,prefix])
		p.power_off()
		p.power_on()
		await take("%02d-%s恢复"%[4*i+3,prefix])
		p.advance(15.)
		verify(p.peaks.size()==[5,7,11][i],"峰数 "+prefix)
		await take("%02d-%s完成"%[4*i+4,prefix])
		p.power_off()
		p.returned()
	await take("13-同轴对照")
	p.act("powderContinue")
	await take("14-独立判断")
	p.act("powderQuartz")
	p.act("powderSubmit")
	await take("15-判断重试")
	p.act("powderCalcite")
	p.act("powderSubmit")
	await take("16-四处证据")
	p.act("powderContinue")
	p.advance(.52)
	await take("17-放大中")
	p.advance(.7)
	await take("18-重叠")
	await panels()
	var info={"panels":panel_files,"ok":failures.is_empty(),"checks":checks,"failures":failures,"images":files,"min_px":lowest,"adapter":RenderingServer.get_video_adapter_name(),"draw_us":draw_us}
	var f=FileAccess.open(out.path_join("图形验收.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(info,"  "))
	f.close()
	print(JSON.stringify(info))
	quit(0 if failures.is_empty() else 1)
