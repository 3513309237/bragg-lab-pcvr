@tool
extends "res://ui/MeasurementPanel.gd"
## 固定操作区。真实交互和电脑预演共享命中矩形。完整数据只在展开时显示。
const Router=preload("res://interaction/InteractionRouter.gd")
const JOURNEYS=["d","wavelength","n","darks","unknown","scan","count"]
const NAMES=["晶面间距","X 射线波长","晶面层数","两个暗点","未知样品","采样步长","计数时间"]
const PROMPTS=["拉开晶面，峰移到哪里？","换长波，峰角怎样变？","晶面越多，峰越宽吗？","一圈和两圈如何相消？","亲手装样，测出间距","多大的步长会漏峰？","延长计时能减少波动吗？"]
const PALE=Color("eef6f5")
const NAVY=Color("0b253c")
const SNOW=Color("edf8ff")
const MINT=Color("76efce")
const AMBER=Color("ffd284")
var time_value=0.
var rig_zoom=1.
var review_index=0
var board_hidden=false
var hover_target=""
var flight_fraction=0.
var selected_card=0

func _draw():
	if not s or Engine.is_editor_hint() or not s.guide.active:
		super._draw()
		return
	actions.clear()
	text_rects.clear()
	arrows.clear()
	pending=false
	last=s.revision
	get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	night=s.microscopic or s.stage=="flight"
	box(0,0,720,1000,Color.WHITE,24,Color("31506a") if night else EDGE)
	if menu in ["orientation","reorient","hands"]:
		preload("res://ui/CalibrationPanel.gd").draw(self)
		return
	if diagnostic:
		heading("设备与输入")
		for i in info.size():txt(info[i],32,147+50*i,24,INK,480,0,650)
		key("align","重新定向",32,877,316,85)
		key("diag","返回实验",365,877,323,85,1)
		return
	if menu:
		auxiliary()
		return
	var guide=s.guide
	match guide.step:
		"safety":safety_page()
		"select":choices()
		"flight":flight_page()
		"task":
			TaskPanel.draw(self)
			toolbar()
		_:
			step_panel()

func heading(label_text:String):
	box(32,34,9,42,TEAL,4)
	txt(label_text,60,55,37,INK,680,0,424)
	key("closeMenu","返回实验",507,19,181,74,3)
	line(32,112,688,112)

func toolbar():
	if s.stage=="bragg_task":
		key("do_bench","返回实验台",32,888,274,81,3)
		key("study","换任务",321,888,164,81,3)
		key("tools","辅助菜单",501,888,187,81,3)
		return
	line(32,859,688,859,EDGE)
	var entries=[["locations","观察位"] if s.microscopic else ["readings","看数据"],
		["study","换任务"] if not s.safety.unknown else ["review","回看"],
		["tools","辅助"],["settings","设置"]]
	for i in 4:
		var a=entries[i]
		key(a[0],a[1],32+167*i,890,155,79,3)

func safety_page():
	box(32,33,656,119,NAVY,18)
	txt("实验安全须知",63,91,43,SNOW,680)
	txt("01   /   06",652,91,25,MINT,580,1)
	var rows=[["确认防护联锁","装好样品，关紧柜门后才可开启射线。"],["留意红黄警示灯","出束时禁止拉门，不能强行打开联锁。"],["先关机，再卸样","先按绿色 Power Off，确认灯灭再开门。"],["归还样品，关好空柜","每次实验都要完整归还样品。"]]
	for i in 4:
		var y=212+i*134
		txt("%02d"%(i+1),43,y,29,TEAL,680)
		txt(rows[i][0],112,y,32,INK,680)
		txt(rows[i][1],112,y+53,26,SUB,480,0,557)
		if i<3:line(109,y+97,660,y+97)
	txt("本教学设备以有色光束示意不可见的 X 射线。",360,756,24,ORANGE,580,.5,649)
	txt("真实仪器请严格遵守所在实验室的操作规程。",360,798,24,SUB,480,.5,650)
	key("acceptSafety","我已了解，开始实验",32,856,656,104,1)

func progress_header(page:int):
	if s.stage=="powder":
		txt("实验二 · "+s.guide.POWDER_CHAPTERS[page],44,64,34,TEAL,680,0,445)
		txt("第 %d / 5 步"%(page+1),676,64,30,SUB,580,1)
		for j in 5:box(44+j*128,123,119,10,TEAL if j<=page else EDGE,5)
		return
	if page>=6:
		txt("个人报告" if page==6 else "编号样品",44,68,37,TEAL,680)
		txt("两项实验已完成" if page==6 else "自由探索",676,68,29,SUB,580,1)
		line(44,130,676,130)
		return
	txt(("试戴示例 · " if s.crest_only else "实验一 · ")+s.guide.CHAPTERS[page],44,64,34,TEAL,680,0,445)
	txt("第 %d / 6 步"%(page+1),676,64,30,SUB,580,1)
	for j in 6:
		box(44+j*107,123,97,10,TEAL if j<=page else EDGE,5)

func status(text:String,warning:bool=false):
	var bg=Color("51391b") if warning and night else Color("fff2db") if warning else PALE
	var color=ORANGE if warning else TEAL
	box(36,815,648,143,bg,22)
	dot(75,886,10,color)
	txt(text,106,886,32,color,680,0,543)

func lines(rows:Array,top:float,pitch:float=62.,px:int=35,color:Color=INK):
	for j in rows.size():txt(rows[j],44,top+j*pitch,px,color,580,0,635)

func step_panel():
	var q=s.guide
	var step=q.step
	var a=q.current(s)
	progress_header(a[0])
	if step=="interlude":
		txt("实验一小结     %d / 2"%(q.summary_page+1),44,211,30,TEAL,680)
		txt(a[1],44,298,48,INK,680,0,632)
		if q.summary_page==0:
			lines(["你转动晶体，在 %.3f°"%s.peak.theta,"找到了最亮的光斑。"],392,54.,34)
			lines(["此时相邻晶面的光程差接近一个波长。","16 层散射波几乎同相，","叠加后的光强接近最大值。"],522,50.,32,SUB)
			status("亮峰光强    "+s.pct(s.peak.intensity))
		else:
			lines(["你又把晶体转动了 %.3f°。"%s.delta,"相邻层的小相位差逐层累积，","16 层散射波几乎相互抵消。"],385,52.,34)
			lines(["反向转动手轮后，波峰重新对齐，","光斑再次变亮。"],562,51.,32,SUB)
			status("复亮光强    "+s.pct(s.restored.intensity))
		key(a[4],a[5],44,698,632,87,1)
		return
	if step=="powder":
		powder_page(a)
		return
	if step in ["path","sweep","cancelled"]:
		tour_page()
		return
	var why=step in ["peak_reason","pair","restored"]
	txt("实验原理" if why else "安全收尾完毕" if step=="report" else "当前操作" if step!="sweep" else "角度慢放",45,207,28,TEAL,680)
	txt(a[1],42,296,50,INK,680,0,639)
	var detail=""
	if step in q.PHYSICAL:
		detail=physical_panel(step,a)
	elif step in ["peak","dark","restore"]:
		detail=measurement_panel(step,a)
	elif step=="peak_reason":
		lines(["各层散射波的波峰几乎对齐，","叠加后振幅最大，光强也最大。"],420)
		detail="亮峰已记录    "+s.pct(s.peak.intensity)
	elif step=="pair":
		var final_value="不足 0.01%" if s.dark.intensity<.01 else s.pct(s.dark.intensity)
		lines(["θ 从 %.3f° 增大到 %.3f°。"%[s.peak.theta,s.dark.theta],
			"光强从 %s 降到 %s。"%[s.pct(s.peak.intensity),final_value]],387,57.,34)
		lines(["角度改变了各层散射波的光程差，","这些波叠加后几乎相互抵消。"],531,53.,32,SUB)
		if s.preview_mode:
			key("demoPeak","看亮峰",44,621,303,66,3)
			key("demoDark","看暗点",366,621,310,66,3)
		detail="已记录第一暗点    θ 增大 %.3f°"%s.delta
	elif step=="restored":
		lines(["相邻晶面的光程差重新接近","一个波长，各层散射波再次","同相增强。"],397)
		detail="光强已恢复至    "+s.pct(s.restored.intensity)
	elif step=="report":
		lines(["完整结果已显示在左侧。"],397)
		if s.preview_mode:key("previewMenu","返回预览目录",44,502,632,89,3)
		else:key("saveReport","导出个人报告",44,502,632,89,1)
		key("study","自由探索",44,639,305,93,3)
		key("end","结束实验",367,639,309,93,3)
		detail="射线已关闭，样品已归还"
	if step=="restored" and s.crest_only:
		key("restartCrest","再体验一次",44,698,386,87,1)
		key("end","结束试戴",446,698,230,87,3)
	elif why:key(a[4],a[5],44,698,632,87,1)
	status(q.notice if q.notice else detail,not q.notice.is_empty())

func powder_page(a:Array):
	var p=s.powder
	var info=s.guide.powder_card(s)
	var detail="石英   →   方解石   →   样品 X"
	var tag="实验任务"
	match p.phase:
		"scanning":
			tag="自动扫描    ·    "+p.sample_name()
			detail="2θ   %.2f°      进度   %d%%"%[p.arm,floori(p.progress*100.)]
			box(44,692,632,15,EDGE,7)
			box(44,692,maxf(2.,p.progress*632.),15,TEAL,7)
		"compare":
			tag="读谱方法"
			detail="三份样品已归还，图谱已保存"
		"answer":
			tag="独立判断"
			detail="已选择 %d 种晶相"%(int(p.quartz_selected)+int(p.calcite_selected))
			for i in 2:
				var chosen=[p.quartz_selected,p.calcite_selected][i]
				key(["powderQuartz","powderCalcite"][i],("☑   " if chosen else "□   ")+["石英","方解石"][i],44,499+i*91,632,78,1 if chosen else 3)
		"evidence":
			tag="实验二小结    1 / 2"
			detail="四处峰位支持你的判断"
		"identified":
			tag="实验二小结    2 / 2"
			detail="鉴别晶相时，要对照多处峰位"
	txt(tag,44,207,29,TEAL,680)
	txt(a[1],44,294,48,INK,680,0,633)
	lines(info[1],380,55.,34)
	if a[4]:key(a[4],a[5],44,698,632,87,1,not s.guide.allowed(s,a[4]))
	var note=p.note if p.note else s.guide.notice
	status(note if note else detail,not note.is_empty())

func tour_page():
	var t=s.tour
	var words=t.caption(s)
	txt(t.chapter(),44,205,29,TEAL,680,0,627)
	txt(words[0],44,290,48,INK,680,0,632)
	var reading=t.cue in ["space_hold","lambda_hold"]
	lines(words.slice(1),376,53.,34)
	var footer="16 层相对光强    "+s.pct(s.signal_value)
	if t.cue in t.PAIR:footer="光程差    %.4f nm"%s.Diffraction.path_difference(s.theta,s.d)
	if t.cue=="intro":
		lines(["右手指向光路，摇杆前推放大、后拉缩小。","按住左手扳机，拖动整个模型。"] if vr else ["在光路上滚动鼠标滚轮可缩放。","按住左键拖动模型，Home 恢复视图。"],557,47.,27,SUB)
		footer="起点    第一暗点    θ  %.3f°"%s.dark.theta
	elif t.cue=="bragg":
		txt("一级条件    2d sin θ = λ",44,535,40,TEAL,680,0,632)
		txt("一般形式    2d sin θ = nλ",44,610,32,SUB)
	elif reading:
		var spacing=t.cue=="space_hold"
		var d=s.Diffraction.SPACING
		var w=s.Diffraction.LAMBDA
		var base=s.Diffraction.peak_angle(d,w)
		var adjusted=s.Diffraction.peak_angle(t.D_WIDE if spacing else d,w if spacing else t.LONG_WAVE)
		var conditions=[d,t.D_WIDE] if spacing else [w,t.LONG_WAVE]
		box(42,478,637,171,PALE,17)
		for j in 2:
			txt(("d" if spacing else "λ")+"  %.3f nm"%conditions[j],67,521+80*j,32,INK,580)
			txt("峰角  %.2f°"%[base,adjusted][j],640,521+80*j,35,TEAL,680,1)
		footer=("固定波长    λ  %.3f nm"%w if spacing else "固定间距    d  %.3f nm"%d)
	elif t.cue=="return_lab":footer="16 层相对光强    "+s.pct(s.dark.intensity)
	elif t.is_overhead():
		# 保留暗点的微小余量。低于显示精度时也不把非零读数写成 0。
		var value=s.signal_value
		var reading_pct=("%.5f%%" if value<.1 else "%.3f%%")%value
		if value>0. and value<.00001:reading_pct="<0.00001%"
		footer="16 层相对光强    "+reading_pct
		txt("θ    %.3f°"%s.theta,44,612,34,TEAL,680)
		txt("转过  %.3f°"%absf(s.theta-s.peak.theta),674,612,31,SUB,580,1)
	elif t.cue in ["angle","angle_ready","angle_hold"]:
		footer="入射角 θ    %.2f°"%s.theta
	elif t.cue in ["space_ready","space","space_peak","space_back"]:
		footer="晶面间距 d    %.3f nm"%s.d
	elif t.cue in ["lambda_ready","lambda"]:
		footer="入射波长 λ    %.3f nm"%s.wavelength
	elif t.cue in ["launch","ride","aligned"]:
		footer="●  同时出发     ◆  后一波峰     ◎  你"
	elif t.cue=="look" and t.elapsed>=t.Journey.LOCATE:
		footer="为方便观察，显示间距已缩短。"
	elif t.cue=="opposed":
		var offset=absf(wrapf(rad_to_deg(8.*s.Diffraction.phase(s.theta,s.d,s.wavelength)),-180.,180.))
		txt("两层相位差    %.1f°"%offset,44,582,34,TEAL,680)
	if t.timed():
		box(44,652,632,8,EDGE,4)
		box(44,652,maxf(2.,632*t.progress()),8,TEAL,4)
	var action=t.action_id()
	var pause_id="pausePair" if s.guide.step=="path" else "pauseSweep"
	if t.timed():
		var w=171 if action else 302
		key(pause_id,"继续播放" if s.frozen else "暂停",44,690,w,89,3)
		key("replaySweep","重播",230 if action else 373,690,155 if action else 303,89,3)
		if action:key(action,t.action_label(),400,690,276,89,1)
	elif t.RESTART.has(t.cue):
		key("replaySweep","重播",44,690,207,89,3)
		key(action,t.action_label(),270,690,406,89,1)
	elif action:
		key(action,t.action_label(),44,690,632,89,1)
	status(footer)

func measurement_panel(step:String,a:Array)->String:
	var dark=step=="dark"
	var restore=step=="restore"
	var ready=s.signal_value>=99. if not dark else (absf(s.theta-s.DARK)<=.04 and s.signal_value<=.1)
	if ready and not s.hold and not restore:
		lines(["确认读数后，点击下方按钮。","还想调得更准，可以继续微调。"],398,58.,32)
	elif s.hold and ready:lines(["慢慢松开手轮。"],398)
	elif dark and s.theta<=s.DARK+.04:lines(["先转大轮增大角度 θ。","接近第一个谷底时，用小轮微调。"],398)
	elif step=="peak" and not (s.best and s.best.intensity>85. and s.theta>s.best.theta):
		lines(["指向大轮边缘，扣住扳机转动。" if vr else "按住大轮边缘，沿圆周拖动。","接近最亮时，用小轮微调。"],398)
	elif restore and not ready:lines(["反转大轮，减小角度 θ。","接近最亮时，用小轮微调。"] if s.theta>=s.peak.theta else ["已越过亮峰，稍微增大角度。"],398)
	else:lines([a[2]],398)
	txt("θ   %.3f°"%s.theta,44,578,45,TEAL,680)
	txt("第一个谷底" if dark else "目标 ≥ 99%",676,578,30,SUB,580,1)
	if not restore:key(a[4],a[5],44,688,632,91,1,not ready or not s.hold.is_empty())
	else:
		box(44,712,632,16,EDGE,8)
		box(44,712,maxf(2.,6.32*s.signal_value),16,TEAL,8)
	return "当前相对光强    "+s.pct(s.signal_value)

func physical_panel(step:String,a:Array)->String:
	var state=s.safety
	var detail={
		"open":"射线已关闭","pick":"防护门已打开","load":"样品已拿起","close":"样品已到位",
		"power":"防护门已关闭","power_off":"正在出束","unlock":"射线已关闭",
		"remove":"样品已送出","return":"样品已取出","empty":"样品已归还"
	}[step]
	var moving=state.door_moving()
	if moving:detail=state.status()
	elif state.door_owner:detail="已抓住把手"
	elif step=="close" and not state.seated:detail="托架正在送样"
	elif step=="remove" and state.carrier_position>0.:detail="托架正在退样"
	var prompt=a[2]
	if not vr:
		prompt=prompt.replace("抓住","按住鼠标左键拖动").replace("松手","松开鼠标")
		if step=="pick":prompt="按住左键，拖动左侧的一块编号样品。" if state.unknown else "按住发光的"+s.powder.sample_name()+"，拖向中央槽。" if s.stage=="powder" else "按住左键，将样品拖向中央槽。"
	if step in ["open","unlock","close","empty"] and not moving and not state.door_owner and (step!="close" or state.seated):
		var direction="右" if step in ["open","unlock"] else "左"
		lines(["指向把手，扣住扳机向"+direction+"拉。" if vr else "按住把手，向"+direction+"拖动鼠标。","拉过约三分之一，松手滑到位。"],385,56.,34)
	elif step=="power" and s.stage=="powder":
		lines([prompt,"看左板，光斑越亮，衍射峰越高。"],383,57.,34)
	else:lines([prompt],405,60.,34)
	var right=state.assist_direction()>0. if moving else step in ["open","unlock","load"]
	var is_power=step in ["power","power_off"]
	if is_power:
		dot(360,618,87,EDGE)
		dot(360,618,71,Color("d94336") if step=="power" else Color("068461"))
		draw_arc(Vector2(360,618),32,-PI*.29,PI*1.29,48,Color.WHITE,6,true)
		line(360,573,360,610,Color.WHITE,7)
	elif step in ["open","close","empty","unlock"] and (step!="close" or state.seated):
		box(150,537,420,180,PALE,14,EDGE)
		box(168+roundi(192.*state.door),550,192,154,Color.WHITE,10,TEAL)
		box(188+roundi(192.*state.door),590,18,73,GOLD,8)
		var sign_x=1 if right else -1
		var ex=360+sign_x*67
		line(360-sign_x*50,625,ex,625,TEAL,8)
		line(ex,625,ex-sign_x*26,598,TEAL,8)
		line(ex,625,ex-sign_x*26,652,TEAL,8)
	else:
		box(213,651,294,38,PALE,9,TEAL)
		box(263,579,194,61,NAVY,12)
		box(278,565,164,21,GOLD,7)
		txt("U-%02d"%(state.sample_id+1) if state.unknown and step!="pick" else "U" if state.unknown else s.powder.sample_name() if s.stage=="powder" else "A",360,610,33,SNOW,680,.5)
	if s.stage=="powder":
		var p=s.powder
		if step=="power_off":detail="自动标出 %d 个峰，射线仍开启"%p.peaks.size()
		elif step=="power" and p.progress>0.:detail="已扫到 %.2f°，本轮进度已保留"%p.arm
		elif step=="empty" and not moving and not state.door_owner:
			detail="关门后对照三份图谱"
		elif step=="pick" and p.round_index>0:detail="上份样品已归架，直接拿下一份"
	return detail


func draw_timeline():
	var track=Router.TRACK
	box(36,410,648,158,PALE,20,GOLD if hot=="timeline" or s.scrubbing else EDGE)
	var x=lerpf(68.,652.,time_value)
	box(68,469,584,13,EDGE,6)
	if x>68.:box(68,469,x-68.,13,TEAL,6)
	for j in 5:
		var px=68.+146*j
		line(px,449,px,464,SUB,2)
		txt(["0","¼","½","¾","1"][j],px,531,27,INK,580,.5)
	dot(x,475,23,GOLD if s.scrubbing else TEAL)
	dot(x,475,9,Color.WHITE)
	actions.append({"id":"timeline","rect":track,"title":"拖动时间"})

func zoom_controls():
	box(36,331,648,298,PALE,20)
	txt("局部放大    %.2f ×"%rig_zoom,360,382,32,TEAL,680,.5)
	txt("射线指向局部，推拉同手摇杆" if vr else "指向局部，滚动鼠标滚轮",360,444,26,SUB,480,.5)
	key("zoomMinus","缩小",59,509,174,82,3)
	key("zoomPlus","放大",249,509,174,82,3)
	key("zoomReset","恢复全景",439,509,221,82,3)

func choices():
	txt("自由探索",35,60,43,INK,680)
	txt("每次只改变一个条件",680,64,25,TEAL,580,1)
	for i in 7:
		var y=127+i*102
		var done=s.tasks.get("completed")
		var label_text=("已完成    " if done and done.get(JOURNEYS[i],false) else "%02d    "%(i+1))+NAMES[i]
		key("task_"+JOURNEYS[i],label_text,34,y,309,82)
		txt(PROMPTS[i],371,y+41,25,INK,580,0,312)
	key("mainReport","查看示例报告" if s.preview_mode else "返回个人报告",34,886,411,81,1)
	key("settings","设置",462,886,222,81,3)

func flight_page():
	txt("正在穿过入射光束",360,272,44,INK,680,.5)
	txt("留意波面和逐渐显现的晶格",360,378,31,TEAL,580,.5)
	box(60,482,600,12,EDGE,6)
	box(60,482,maxf(1.,600*flight_fraction),12,TEAL,6)
	txt("有色光束为不可见 X 射线的教学示意",360,596,26,SUB,480,.5)
	key("skip","跳过穿梭",65,768,590,100,3)

func auxiliary():
	if menu in ["settings","sound","saved"]:
		draw_menu()
		return
	if menu=="locations":
		heading("观察位置")
		for i in 5:
			var y=148+i*130
			key("site_"+str(i),"%d    %s"%[i,Travel.TITLES[i]],35,y,296,95,1 if s.point==i else 0)
			txt(Travel.NOTES[i],357,y+46,25,INK,580,0,324)
		txt("点选立即切换，测量值与看板布局分别保留。",360,820,25,SUB,480,.5,649)
		key("recall","返回当前操作位",35,875,650,82,3)
	elif menu=="tools":
		heading("辅助菜单")
		var items=[["guide","操作帮助"],["settings","设置"],["review","回看步骤"],["readings","测量记录"],["formula","衍射原理"],["bestView","恢复默认视图"]]
		if s.stage=="bragg_task" or (s.microscopic and s.guide.step in s.guide.MICRO):
			if s.guide.allowed(s,"zoomPlus"):
				var subject="前屏" if s.guide.step in ["sweep","cancelled"] and not s.tour.is_overhead() else "模型"
				items.append_array([["zoomMinus","缩小"+subject],["zoomPlus","放大"+subject]])
		else:
			items.append_array([["boardFold","展开看板" if board_hidden else "收起看板"],["boardReset","恢复看板布局"],["planes","显示晶面" if not s.show_planes else "隐藏晶面"] if s.microscopic else ["cutaway","科研仪器视图" if cutaway else "教学透视"]])
		if s.guide.allowed(s,"autoTurn"):items.append(["autoTurn","关闭自动转向" if s.auto_turn else "开启自动转向"])
		if s.can_turn:items.append(["fineRatio","切至 %d ∶ 1"%int(1500 if s.fine_ratio==1000. else 1000)])
		if s.guide.allowed(s,"saveReport"):items.append(["saveReport","导出报告与数据"])
		if s.guide.step in ["report","select"]:items.append(["requestReset","重新开始"])
		if s.preview_mode and OS.get_cmdline_user_args().has("--preview"):items.append(["previewMenu","预览目录"])
		for j in items.size():key(items[j][0],items[j][1],34+(j%2)*333,146+int(j/2)*115,318,92,3)
		txt("左手 Y 打开辅助菜单，右手 B 关闭菜单或复位视图。" if vr else "F1 打开辅助菜单，Esc 关闭菜单，Home 复位视图。",360,926,25,SUB,480,.5,649)
	elif menu=="boardBlocked":
		heading("看板位置被占用")
		txt("你站得离看板太近了",360,288,42,INK,680,.5,641)
		txt("请先返回操作位，再从辅助菜单展开看板。",360,408,28,TEAL,580,.5,642)
		txt("原来的布局和测量结果都已保留。",360,490,27,SUB,480,.5,640)
		key("recall","返回当前操作位",42,705,636,94,1)
	elif menu=="review":
		heading("回看上一步")
		var rows=s.guide.history
		if rows:
			var i=clampi(review_index,0,rows.size()-1)
			var row=rows[i]
			txt("操作记录   %d / %d"%[i+1,rows.size()],46,201,29,TEAL,680)
			txt(row.title,45,306,41,INK,680,0,631)
			txt(row.observation,45,427,28,INK,580,0,629)
			if row.theta!=null:txt("当时角度   θ %.3f°    2θ %.3f°"%[row.theta,row.theta*2],45,524,28,SUB)
			key("reviewPrev","上一步",35,708,315,88,0,i==0)
			key("reviewNext","下一步",367,708,316,88,0,i+1==rows.size())
		else:txt("暂无更早的步骤。",360,416,31,SUB,580,.5)
		txt("回看不会撤销标记，也不会改变仪器开关。",360,894,26,SUB,480,.5,640)
	elif menu=="requestReset":
		heading("重新开始")
		txt("清空本次示例，重新开始预览。" if s.preview_mode else "本次未导出的测量记录将被清空。",360,314,33,INK,680,.5,642)
		txt("示例数据不会写入个人报告。" if s.preview_mode else "已经保存到电脑的报告会保留。",360,422,27,SUB,480,.5)
		key("reset","清空本次记录，重新开始",42,694,636,96,2)
		key("closeMenu","保留当前记录",42,828,636,91,1)
	elif menu=="readings":
		heading("测量记录")
		var records=s.attempts
		if s.guide.step=="task" and s.stage=="task":
			txt(s.tasks.note,360,201,26,TEAL,580,.5,652)
		elif s.peak:
			txt("亮峰    θ %.3f°      2θ %.3f°"%[s.peak.theta,s.peak.arm],35,191,32,INK,680)
			if s.dark:txt("暗点    θ %.3f°      2θ %.3f°"%[s.dark.theta,s.dark.arm],35,269,32,INK,680)
			if s.restored:txt("复亮    θ %.3f°      2θ %.3f°"%[s.restored.theta,s.restored.arm],35,347,32,INK,680)
		else:txt("标记后可在这里查看最近的读数。",360,217,28,SUB,480,.5)
		txt("最近标记    /    探测臂角 2θ",36,433,27,TEAL,680)
		for n in mini(records.size(),5):
			var r=records[-1-n]
			txt("%s      %.3f°      %s     %s"%["峰" if r.kind=="peak" else "暗",r.arm,s.pct(r.intensity),"通过" if r.ok else "未通过"],54,499+63*n,26,INK,580,0,617)
		if s.preview_mode:txt("示例数据不会写入个人报告。",360,900,24,SUB,480,.5,650)
		elif s.guide.allowed(s,"saveReport"):key("saveReport","保存个人报告与数据",34,868,652,94,1)
		else:txt("完成两项实验后可导出个人报告。",360,900,24,SUB,480,.5)
	else:
		var theory=menu=="formula"
		heading("布拉格衍射原理" if theory else "操作帮助")
		var observe="右摇杆缩放，左手扳机拖动模型或前屏。" if vr else "滚轮缩放，左键拖动模型或前屏。"
		if s.stage=="micro" and s.guide.step in ["sweep","cancelled"]:
			if s.tour.is_overhead():
				observe="左手扳机拖动俯视模型，右摇杆缩放。" if vr else "左键拖动俯视模型，滚轮缩放。"
			else:
				observe="转头观察。左手扳机拖动前屏，右摇杆缩放。" if vr else "L 左看、R 右看、↓ 低头、空格回正。"
		var rows=[["01    两段光程差","每一段为 d sin θ，合计 Δ = 2d sin θ。"],["02    相邻层相位差","φ = 2π (Δ / λ − 1)，略去一个完整周期。"],["03    合成振幅","各层振幅等长，方向依次变化 φ。"],["04    探测相对强度","所有 N 层向量和长度为 A，I = (A/N)² × 100%。"]] if theory else [["装样与卸样","先向右拉开门，再把样品从架上放到中央槽。"],["测量角度","指向轮缘扣住右扳机，绕轮心转动。小轮可微调。" if vr else "拖动轮缘，使用小轮或左右方向键微调。"],["晶体内观察",observe],["辅助与复位","左手 Y 打开菜单，右手 B 返回或复位视图。" if vr else "F1 辅助菜单，Esc 返回，Home 复位视图。"]]
		for i in 4:
			var y=152+i*188
			box(34,y,652,157,PALE,18)
			txt(rows[i][0],57,y+46,31,TEAL,680)
			txt(rows[i][1],57,y+110,26,INK,480,0,606)
		txt("一级亮峰满足 2d sin θ = λ。" if theory else "开机后禁止开门，先按绿色 Power Off。",360,935,26,SUB,480,.5,649)
