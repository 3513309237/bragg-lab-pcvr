@tool
extends RefCounted
## 一组散点只提交一次绘制。每个样本仍有自己的坐标，不降采样、不连线。
## 两块屏有独立的投影和实例缓存。换轮次后只复用几何，绝不复用旧的可见点数。
var buffers={}
var disc:ImageTexture
var square:QuadMesh

func make_disc():
	var pixels=Image.create(32,32,false,Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var distance=Vector2(x-15.5,y-15.5).length()
			pixels.set_pixel(x,y,Color(1,1,1,clampf((16.-distance)/3.,0.,1.)))
	disc=ImageTexture.create_from_image(pixels)
	square=QuadMesh.new()
	square.size=Vector2(2.,2.)

func draw(canvas:CanvasItem,run:Dictionary,origin:Vector2,scale_xy:Vector2,radius:float,color:Color):
	if not disc:make_disc()
	var slot=run.step
	var cached=buffers.get(slot,{})
	if not cached or cached.mesh.instance_count!=run.size or cached.color!=color:
		var mesh=MultiMesh.new()
		mesh.transform_format=MultiMesh.TRANSFORM_2D
		mesh.use_colors=true
		mesh.mesh=square
		mesh.instance_count=run.size
		mesh.visible_instance_count=0
		for i in run.size:mesh.set_instance_color(i,color)
		cached={"mesh":mesh,"color":color,"points":null}
		buffers[slot]=cached
	var batch:MultiMesh=cached.mesh
	if not is_same(cached.points,run.points):
		cached.points=run.points
		batch.visible_instance_count=0
	var count=run.points.size()
	for i in range(batch.visible_instance_count,count):
		var sample=run.points[i]
		var pos=origin+Vector2(sample.arm-36.,sample.intensity)*scale_xy
		batch.set_instance_transform_2d(i,Transform2D(0.,Vector2.ONE*radius,0.,pos))
	batch.visible_instance_count=count
	if count:canvas.draw_multimesh(batch,disc)
