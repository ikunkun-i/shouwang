extends Node2D
## 仅Level4显示层：正交斜俯视。逻辑仍是30×30格，投影与逆投影成对。
const BASIN = preload("res://scenes/battle/track/art/level4/basin.png")
const BUNKER = preload("res://scenes/battle/track/art/level4/bunker.png")
const ROAD = preload("res://scenes/battle/track/art/service_road.png")
const METAL = preload("res://scenes/battle/track/art/level4/platform.png")
const ORIGIN := Vector2(165,230)
const X_SCALE := 1.12
const Y_SCALE := 0.76
const SHEAR := 0.16
var battle: Node2D
var font: Font
func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	font = load("res://assets/font/NotoSansSC-Regular.otf")
func project(p: Vector2, height: float = 0.0) -> Vector2:
	return ORIGIN+Vector2(p.x*X_SCALE+p.y*SHEAR,p.y*Y_SCALE-height)
func unproject(p: Vector2) -> Vector2:
	var local := p-ORIGIN
	var y := local.y/Y_SCALE
	return Vector2((local.x-y*SHEAR)/X_SCALE,y)
func quad(point: Vector2, half: float, height: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for offset in [Vector2(-half,-half),Vector2(half,-half),Vector2(half,half),Vector2(-half,half)]:
		points.append(project(point+offset,height))
	return points
func slab(point: Vector2, half: float, height: float, tint: Color, texture: Texture2D = null, bottom_height: float = 0.0) -> void:
	var top := quad(point,half,height)
	var foot := quad(point,half,bottom_height)
	draw_colored_polygon(PackedVector2Array([top[1],foot[1],foot[2],top[2]]),tint.darkened(0.55))
	draw_colored_polygon(PackedVector2Array([top[2],foot[2],foot[3],top[3]]),tint.darkened(0.38))
	if texture!=null:
		draw_polygon(top,PackedColorArray([tint]),PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)]),texture)
	else: draw_colored_polygon(top,tint)
	draw_polyline(PackedVector2Array([top[0],top[1],top[2],top[3],top[0]]),tint.lightened(0.15),1.0,true)
func _draw() -> void:
	if not is_instance_valid(battle): return
	draw_texture_rect(BASIN,Rect2(0,0,1280,720),false)
	draw_rect(Rect2(0,0,1280,720),Color(0.01,0.02,0.04,0.13))
	var road: Array[Vector2] = battle.track.road_cells()
	road.sort_custom(func(a: Vector2,b: Vector2)->bool: return a.y<b.y)
	for p in road:
		# 地面道路在同一平面，前缘显露厚度；路线方向依旧来自真实折线。
		var corners := quad(p,15,0)
		var uv := PackedVector2Array()
		for offset in [Vector2(-15,-15),Vector2(15,-15),Vector2(15,15),Vector2(-15,15)]: uv.append((p+offset)/180.0)
		draw_polygon(corners,PackedColorArray([Color("a9adb3")]),uv,ROAD)
		# 仅道路外缘画边线，避免满屏亮格线破坏整体材质。
		for edge in range(4):
			var dirs := [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]
			if not road.has(p+dirs[edge]*30): draw_line(corners[edge],corners[(edge+1)%4],Color("6c7076"),1.4,true)
	var items: Array[Dictionary] = []
	for p: Vector2 in battle.track.slots:
		items.append({"y":p.y,"kind":"slot","p":p})
	items.append({"y":battle.base.position.y+24,"kind":"base","p":battle.base.position})
	for tower: BattleTower in battle.build.live_towers():
		items.append({"y":tower.position.y+1,"kind":"tower","node":tower,"p":tower.position})
	for enemy: BattleEnemy in battle.director.live_enemies():
		items.append({"y":enemy.position.y+2,"kind":"enemy","node":enemy,"p":enemy.position})
	items.sort_custom(func(a: Dictionary,b: Dictionary)->bool: return a.y<b.y)
	for item in items:
		var p: Vector2 = item.p
		match item.kind:
			"slot":
				var sealed: bool = battle.track.blocked_cells.has(p)
				var foot := project(p)
				draw_texture_rect(METAL,Rect2(foot-Vector2(18,26),Vector2(36,40)),false,Color("947569") if sealed else Color.WHITE)
				var center := project(p,10)
				if sealed:
					draw_line(center-Vector2(8,5),center+Vector2(8,5),Color("ff6f4f"),2,true)
					draw_line(center+Vector2(8,-5),center+Vector2(-8,5),Color("ff6f4f"),2,true)
				else:
					draw_line(project(p+Vector2(-9,14),5),project(p+Vector2(9,14),5),Color("7cb9c5"),2,true)
			"base":
				var foot := project(p)
				draw_texture_rect(BUNKER,Rect2(foot-Vector2(70,113),Vector2(140,123)),false,Color.WHITE if battle.base.health>0 else Color("555555"))
				draw_string(font,foot+Vector2(-52,30),"撤离点  %d / %d" % [battle.base.health,battle.base.max_health],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("c0efff"))
			"tower": draw_tower(item.node)
			"enemy": draw_enemy(item.node)
	var spawn := project(battle.track.routes[0][0])
	draw_line(spawn,spawn-Vector2(0,55),Color("d5ac82"),3,true)
	draw_colored_polygon(PackedVector2Array([spawn-Vector2(0,55),spawn+Vector2(23,-47),spawn+Vector2(0,-35)]),Color("d38255"))
	if battle.effect_left>0 and is_instance_valid(battle.director.boss):
		var origin := project(battle.director.boss.position,30)
		for p: Vector2 in battle.skill_points:
			var end := project(p,24)
			if battle.skill_name in ["机枪","登场扫射"]: draw_line(origin,end,Color(1,0.65,0.3,0.7),1.3,true)
			draw_arc(end,18,0,TAU,24,Color("f4bc66"),2,true)
	if not battle.clean_view: draw_diagnostics()

func draw_tower(tower: BattleTower) -> void:
	var p := tower.position
	var center := project(p,37)
	# 塔仍是白模，仅用立体几何表现高度；不改变其碰撞或射程。
	slab(p,10,33,Color("aab6bf"),null,10)
	match tower.data.kind:
		"A":
			draw_circle(center,7,Color("53616c"))
			draw_line(center,center+Vector2(tower.facing.x*17,tower.facing.y*10),Color("e7edf0"),6,true)
		"B":
			for x in [-6,0,6]: draw_line(center+Vector2(x,-5),center+Vector2(x,5),Color("5a6672"),2,true)
		"C": draw_arc(center,8,0,TAU,20,Color("5e8693"),3,true)
	draw_rect(Rect2(center+Vector2(-12,-17),Vector2(24*tower.health/tower.data.max_health,2)),Color("b5e3dc"))

func draw_enemy(enemy: BattleEnemy) -> void:
	var p := project(enemy.position,4)
	if enemy is PirateBoss:
		# Boss白模采用高立柱与肩甲轮廓；红圈是脚底，方便判断真正位置。
		draw_arc(p,22,0,TAU,32,Color("bd7650"),2,true)
		slab(enemy.position,16,39,Color("6c7786"))
		draw_rect(Rect2(p+Vector2(-11,-56),Vector2(22,20)),Color("9ba4ad"))
		draw_line(p+Vector2(-7,-47),p+Vector2(7,-47),Color("ff9f56"),3)
		draw_line(p+Vector2(-25,-33),p+Vector2(25,-33),Color("53606d"),12,true)
		if enemy.overclock_left>0: draw_arc(p-Vector2(0,30),31,0,TAU,32,Color("ffd485"),2,true)
	else:
		var shade := Color("aeb3ba")
		if enemy.data.invisible: shade.a = 0.45
		draw_circle(p+Vector2(0,-19),7,shade)
		draw_line(p+Vector2(0,-12),p,shade,9,true)
		draw_line(p+Vector2(-6,2),p+Vector2(6,2),shade,3,true)
		draw_rect(Rect2(p+Vector2(-10,-31),Vector2(20*enemy.health/enemy.data.max_health,2)),Color("db9b74"))

func draw_diagnostics() -> void:
	draw_rect(Rect2(24,20,1232,80),Color(0.025,0.04,0.06,0.88))
	draw_string(font,Vector2(44,53),"守望 / LEVEL 04   最后撤离点",HORIZONTAL_ALIGNMENT_LEFT,-1,25,Color("e9e5dc"))
	draw_string(font,Vector2(44,81),battle.status,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("adc5cf"))
	var boss: PirateBoss = battle.director.boss
	if is_instance_valid(boss) and not boss.dead:
		draw_string(font,Vector2(760,50),"海盗头领 · 阶段 %d   %.0f / %.0f" % [boss.phase,boss.health,boss.data.max_health],HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("f3c393"))
		draw_rect(Rect2(760,65,450,8),Color("31353e"))
		draw_rect(Rect2(760,65,450*boss.health/boss.data.max_health,8),Color("d69b69"))
		if battle.effect_left>0: draw_string(font,Vector2(760,93),battle.skill_name,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("ffdeaf"))
	draw_rect(Rect2(24,634,1232,64),Color(0.025,0.04,0.06,0.9))
	draw_string(font,Vector2(44,660),"空格 开战   1/2/3 选塔 · 左键补放/右键移除   R 重置   F 无防御   T 加速   Tab 纯地图",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("d5dce0"))
	draw_string(font,Vector2(44,684),"P1独立验收 / 测试数值待P2定稿 / 补放不扣费 / 当前 %s 型 / %.0f×" % [battle.selected_kind,Engine.time_scale],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("8fa6b1"))
	if not battle.director.finished:
		var point := unproject(get_global_mouse_position())
		var slot: int = battle.track.nearest_slot(point)
		if slot>=0:
			var valid: bool = battle.build.placement_reason(point,TowerData.make(battle.selected_kind))==&""
			var box := quad(battle.track.slots[slot],14,11)
			box.append(box[0])
			draw_polyline(box,Color("8de8bd") if valid else Color("e59576"),2,true)
