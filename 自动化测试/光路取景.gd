extends SceneTree
## 从主场景直接取景。第二幕固定相机，分别检查亮峰、转动、半程定格和暗点。
var game
var s
var folder
var failed:=false
func _init():call_deferred("run")
func snap(label,cue,t:=0.,yaw:=0.,pitch:=0.):
	s.tour.set_cue(s,cue)
	if t>0.:s.advance_sweep(t)
	game.sync()
	game.crest_side_view=abs(yaw)+abs(pitch)>0.
	game.crest_yaw=yaw
	game.crest_pitch=pitch
	game.aim_camera()
	game.panel.invalidate()
	game.ray_fade_until=-1
	game.fade_start=-2000
	for i in 4:
		game.instrument.console_tick=Time.get_ticks_msec()-100
		game._process(0.)
		await process_frame
		await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	if img.is_empty() or img.save_jpg(folder.path_join(label+".jpg"),.97)!=OK:
		printerr("关键帧保存失败 ",label)
		failed=true
	print("FRAME ",label," ",s.tour.cue," ",s.theta)

func run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty() or args[0].begins_with("--") or DisplayServer.get_name()=="headless":
		printerr("请在图形模式下指定 -- 输出目录 --crest --simulate")
		quit(2)
		return
	folder=ProjectSettings.globalize_path(args[0])
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		printerr("无法准备关键帧目录 ",folder)
		quit(2)
		return
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_process_input(false)
	game.muted=true
	game.apply_preferences()
	for i in 4:await process_frame
	game.focused=true
	game.action("confirmFront")
	game.sync()
	game.refresh()
	s=game.lab
	if s.tour.cue!="launch":
		printerr(s.tour.cue)
		quit(2)
		return
	await snap("01-launch","launch")
	await snap("02-move","ride",2.8)
	await snap("02-scatter","ride",4.25)
	await snap("03-right","ride",3.8,-69.,-56.)
	await snap("04-bend","ride",5.4)
	await snap("05-exit","ride",6.3)
	await snap("06-move","ride",8.25)
	await snap("06-side","ride",9.58)
	await snap("07-arrival","aligned")
	await snap("08-marks","aligned",0.,-69.,-56.)
	await snap("09-top","aligned",0.,-72.,-64.)
	await snap("09b-turn-ready","turn_ready")
	await snap("09c-turn-first","turn",2.25)
	await snap("10-turn","turn",5.5)
	await snap("10b-turn-second","turn",8.75)
	await snap("11-dark","turn_hold")
	await snap("12-pre","look_ready")
	await snap("13-far","look",1.76,69.,-21.)
	await snap("14-near","look",3.1,69.,-21.)
	await snap("14-view","look",5.8)
	await snap("15-pair","opposed",0.,81.,-56.)
	await snap("16-opposed","opposed")
	await snap("17-pairs","pairs",2.66)
	await snap("18-sum","sum")
	if not s.begin_restore():
		quit(3)
		return
	await snap("19-restore","restore")
	s.drive("grab","R",[0.,.15,0.])
	s.adjust(22.64,"step")
	s.drive("release","R")
	s.guide.poll(s)
	await snap("20-restored","restored")
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
