extends RefCounted
static func draw(p):
	if p.menu=="hands":
		var c=p.calibration
		p.txt("手柄外观校准",32,64,38,p.INK,680)
		p.key("closeMenu","完成",532,28,152,72,1)
		p.txt("仅改变外观。射线与实际抓取位置保持不变。",32,137,26,p.SUB)
		for i in 2:
			var side=["L","R"][i]
			p.key("hand_"+side,["左手    X / Y","右手    A / B"][i],32+i*335,182,320,74,1 if c.selected==side else 0)
		for i in 6:
			var y=286+i*94
			p.txt(c.LABEL[i],40,y+32,28,p.INK)
			p.key("hand_sub"+str(i),"−",254,y,99,66,3)
			p.txt("%+.0f"%c.values[c.selected][i]+("°" if i<3 else " mm"),452,y+32,29,p.TEAL,680,.5,154)
			p.key("hand_add"+str(i),"+",553,y,120,66,3)
		p.txt("校准文件未写入" if c.error else "仅预览，本次调整不保存" if not c.persist else "每次调整自动保存。左右手分别记录。",360,873,23,p.SUB,480,.5)
		p.key("hand_reset","恢复当前手柄默认外观",32,908,656,67)
		return
	var first=p.menu=="orientation"
	p.box(36,42,648,912,Color("eef6f5"),26)
	p.txt("晶面之间    /    空间定位",360,125,28,p.TEAL,680,.5)
	p.txt(("第四步试戴 · 示例数据" if p.s.crest_only else "欢迎进入材料分析实验室") if first else "确认新的正前方",360,226,44,p.INK,680,.5,598)
	p.draw_arc(Vector2(360,401),82,0,TAU,80,p.tone(p.TEAL),3,true)
	for i in [-1,1]:
		p.line(360+i*12,401,360+i*106,401,p.TEAL,4)
		p.line(360,401+i*12,360,401+i*106,p.TEAL,4)
	p.dot(360,401,5,p.TEAL)
	p.txt("请自然站立，面向舒适的正前方" if p.vr else "以当前仪器正面作为正前方",360,583,33,p.INK,580,.5,604)
	p.txt("右手指向按钮，扣下食指扳机" if p.vr else "点击下方按钮开始实验",360,650,27,p.SUB,480,.5)
	p.key("confirmFront","确认正前方",78,726,564,105,1)
	if not first:p.key("cancelFront","保留原方向",78,851,564,71,3)
	else:p.txt("左手 Y 打开辅助菜单，右手 B 返回或复位视图" if p.vr else "F1 打开辅助菜单，Home 复位视图",360,892,24,p.SUB,480,.5)
