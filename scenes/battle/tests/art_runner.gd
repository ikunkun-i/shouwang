extends "res://scenes/battle/tests/local_runner.gd"
## 独立美术预览入口，只覆盖绘制；沿用原装配、输入、费用边界与波次。
@export var art_title := "第一关 · 带美术资源版 · 月面前哨"
const GROUND_TEXTURES := preload("res://scenes/battle/track/art/ground_textures.gd")

## 预览场景按 level_label（"I-1-N（带美术资源版）"）取关号，转成 0 起 station_index。
func _station_index() -> int:
	var regex := RegEx.create_from_string("I-1-(\\d)")
	if regex == null:
		return 0
	var result: RegExMatch = regex.search(level_label)
	if result == null:
		return 0
	var number := int(result.get_string(1))
	return clampi(number - 1, 0, 3)

func _draw() -> void:
	var ground := GROUND_TEXTURES.texture_for(_station_index())
	draw_texture_rect(ground, Rect2(0, 0, 1280, 720), false)
	if font == null: return
	# 预览信息只占屏幕上下边缘，给地图留出完整空间；不是 P3 正式 HUD。
	draw_rect(Rect2(0,0,1280,98),Color(0.025,0.04,0.05,0.86))
	draw_line(Vector2(40,97),Vector2(1240,97),Color(0.5,0.75,0.8,0.4))
	draw_string(font,Vector2(40,44),"守望  /  " + level_label,HORIZONTAL_ALIGNMENT_LEFT,-1,28,Color("e3ecee"))
	draw_string(font,Vector2(42,76),art_title,HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("91aab4"))
	draw_string(font,Vector2(790,43),status,HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("e3ecee"))
	draw_string(font,Vector2(790,74),"%s  /  %.0f×  /  放置测试：%s" % [mode,Engine.time_scale,"开" if placement_mode else "关"],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("91aab4"))
	draw_rect(Rect2(0,622,1280,98),Color(0.025,0.04,0.05,0.88))
	draw_line(Vector2(40,622),Vector2(1240,622),Color(0.5,0.75,0.8,0.4))
	draw_string(font,Vector2(40,656),"空格 开始    T 加速    R 重置    F 无防御    G 放置测试",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("e3ecee"))
	draw_string(font,Vector2(40,688),"地图贴图预览 · 塔与敌人保留白模 · 放置测试不接费用",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("91aab4"))
	draw_string(font,Vector2(930,656),"击杀 %d  /  漏怪 %d" % [director.killed,director.leaked],HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("e3ecee"))
	if is_instance_valid(selected) and not selected.dead:
		# 射程显示使用战场的同一变换；不修改实际攻击范围或目标筛选。
		draw_set_transform_matrix(battlefield.transform)
		if selected.data.kind == "A":
			draw_line(selected.position,selected.position+selected.facing*700,Color(0.6,0.85,1,0.13),selected.data.ray_width)
		else:
			var size := selected.data.box_size if selected.data.kind == "C" else Vector2.ONE*BattleTrack.CELL
			draw_rect(Rect2(selected.position-size*0.5,size),Color(0.6,0.85,1,0.15))
		draw_set_transform_matrix(Transform2D.IDENTITY)
