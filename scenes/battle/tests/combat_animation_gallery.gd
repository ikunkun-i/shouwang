extends SceneTree
class Gallery extends Node2D:
	var time := 0.0
	var font: Font = load("res://assets/font/NotoSansSC-Regular.otf")
	func _process(delta: float) -> void:
		time += delta
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(0,0,1280,720),Color("18222c"))
		draw_string(font,Vector2(40,50),"守望 / 星际海盗 · 动作预览",HORIZONTAL_ALIGNMENT_LEFT,-1,28,Color.WHITE)
		var phase := int(time)%6
		var labels := ["待机","行走","攻击准备","攻击","受击","死亡"]
		draw_string(font,Vector2(40,90),labels[phase],HORIZONTAL_ALIGNMENT_LEFT,-1,22,Color("9bd8e8"))
		for row in range(2):
			draw_string(font,Vector2(30,145+row*285),"右向 →" if row==0 else "← 左向镜像",HORIZONTAL_ALIGNMENT_LEFT,-1,18,Color("9bd8e8"))
			for i in range(5):
				var kind: String = ["A","B","C","N","Boss"][i]
				var frame: int = [int(time*2)%2,2+int(time*7)%4,6,7+int(time*4)%2,9,10+int(fmod(time,1.0)>0.3)][phase]
				CombatArt.enemy_draw(self,kind,Vector2(140+i*245,330+row*285),2.8 if i<4 else 2.4,frame,row==1)
				draw_string(font,Vector2(65+i*245,365+row*285),["裂甲掠夺者","脉冲枪手","幽影潜袭者","星际忍者","海盗头领"][i],HORIZONTAL_ALIGNMENT_LEFT,-1,20,Color.WHITE)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var gallery := Gallery.new()
	root.add_child(gallery)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-animation-gallery.png")
	if "--capture" not in OS.get_cmdline_user_args(): return
	await create_timer(6.0).timeout
	quit()
