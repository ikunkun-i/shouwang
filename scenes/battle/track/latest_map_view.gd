extends Node2D
## 最新美术显示层：统一正交斜俯视，逻辑坐标保持30单位格网。
## 地面、平台、占位单位共用投影；点击先逆投影，不改射程与移动速度。
const GROUNDS = [preload("res://scenes/battle/track/art/latest/level1.png"),preload("res://scenes/battle/track/art/latest/level2.png"),preload("res://scenes/battle/track/art/latest/level3.jpg"),preload("res://scenes/battle/track/art/level4/ground_v2.png")]
const TOP = preload("res://scenes/battle/track/art/level4/platform_top_v2.png")
const BASE_ART = preload("res://scenes/battle/track/art/evacuation_bunker.png")
const BOSS_BASE_ART = preload("res://scenes/battle/track/art/level4/bunker.png")
var battle: Node2D
var station := 3
var projection := Transform2D.IDENTITY
var font: Font
var road: Array[Vector2] = []
var prepared := false
const HEIGHT := 12.0
func _ready() -> void:
	font = load("res://assets/font/NotoSansSC-Regular.otf")
func prepare() -> void:
	if prepared or not is_instance_valid(battle): return
	# 四关只改变适配比例，共用相机轴与俯角，不能各贴图各自透视。
	var basis := Transform2D(Vector2(1,0),Vector2(0.14,0.72),Vector2.ZERO)
	var points: Array[Vector2] = battle.track.slots.duplicate()
	for route in battle.track.all_route_points():
		for i in range(1,route.size()):
			var direction: Vector2 = (route[i]-route[i-1]).normalized()
			for step in range(int(route[i-1].distance_to(route[i])/30)+1):
				var p: Vector2 = route[i-1]+direction*step*30
				if not road.has(p): road.append(p)
	points.append_array(road)
	var bounds := Rect2(basis*points[0],Vector2.ZERO)
	for p in points: bounds = bounds.expand(basis*p)
	bounds = bounds.grow(45)
	var scale_value := minf(930/bounds.size.x,430/bounds.size.y)
	projection = Transform2D(basis.x*scale_value,basis.y*scale_value,Vector2(640,365)-bounds.get_center()*scale_value)
	prepared = true
func project(p: Vector2,height: float=0) -> Vector2:
	prepare()
	return projection*p-Vector2(0,height*projection.x.length())
func unproject(p: Vector2) -> Vector2:
	prepare()
	return projection.affine_inverse()*p
func pick_point(screen: Vector2) -> Vector2:
	# 高台可见顶面与逻辑地面有高度差，命中顶面后返回原格心。
	var ground_point := unproject(screen)
	for p: Vector2 in battle.track.slots:
		if p.distance_to(ground_point)<0.01: return p
	for p: Vector2 in battle.track.slots:
		if not road.has(p) and Geometry2D.is_point_in_polygon(screen,quad(p,14.5,HEIGHT)): return p
	return ground_point
func quad(p: Vector2,half: float,height: float=0) -> PackedVector2Array:
	var result := PackedVector2Array()
	for offset in [Vector2(-half,-half),Vector2(half,-half),Vector2(half,half),Vector2(-half,half)]: result.append(project(p+offset,height))
	return result
func bases() -> Array:
	return battle.director.bases
func _draw() -> void:
	if not is_instance_valid(battle): return
	prepare()
	var ground: Texture2D = GROUNDS[station]
	draw_texture_rect(ground,Rect2(0,0,1280,720),false)
	# 路面复用脚下背景，压实路面只改变明度；无悬空路沿。
	var tint := Color(0.86,0.9,0.94) if station==0 else Color(1.2,1.18,1.15)
	for p in road:
		var polygon := quad(p,15)
		var uv := PackedVector2Array()
		for v in polygon: uv.append(v/Vector2(1280,720))
		draw_polygon(polygon,PackedColorArray([tint]),uv,ground)
		for edge in range(4):
			var dirs := [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]
			if road.has(p+dirs[edge]*30): continue
			var a := polygon[edge]
			var b := polygon[(edge+1)%4]
			var offset := (project(p+dirs[edge])-project(p)).normalized()*3
			var fade := PackedVector2Array([a,b,b+offset,a+offset])
			uv = PackedVector2Array()
			for v in fade: uv.append(v/Vector2(1280,720))
			draw_polygon(fade,PackedColorArray([tint,tint,Color(tint,0),Color(tint,0)]),uv,ground)
	for p: Vector2 in battle.track.slots:
		if not road.has(p): draw_colored_polygon(quad(p+Vector2(3,7),15),Color(0.01,0.015,0.02,0.2))
	var items: Array[Dictionary] = []
	for p: Vector2 in battle.track.slots: items.append({"p":p,"kind":"slot","y":p.y})
	for base in bases(): items.append({"p":base.position,"kind":"base","node":base,"y":base.position.y+1})
	for tower in battle.build.live_towers(): items.append({"p":tower.position,"kind":"tower","node":tower,"y":tower.position.y+2})
	for enemy in battle.director.live_enemies(): items.append({"p":enemy.position,"kind":"enemy","node":enemy,"y":enemy.position.y+3})
	items.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return a.y<b.y)
	for item in items:
		match item.kind:
			"slot": draw_slot(item.p)
			"base": draw_base(item.node)
			"tower": draw_tower(item.node)
			"enemy": draw_enemy(item.node)
	var spawns: Array[Vector2] = []
	for route in battle.track.all_route_points():
		if spawns.has(route[0]): continue
		spawns.append(route[0])
		var p := project(route[0])
		draw_line(p,p-Vector2(0,32),Color("ddd5c4"),2,true)
		draw_colored_polygon(PackedVector2Array([p-Vector2(0,32),p+Vector2(17,-25),p-Vector2(0,18)]),Color("c98058"))
	draw_skills()
	if battle.get("clean_view")!=true:
		draw_info()
		draw_string(font,Vector2(30,714),"1 战塔  2 盾塔  3 力场高塔  4 沟壕 | Q 散热 W 锈蚀 E 凝固 Y 开辟 U 净化 → 左键（P1无经济验收）",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
func draw_base(base: BattleBase) -> void:
	# 基地恢复原撤离堡垒；敌人使用类型标记，不改变基地逻辑坐标。
	var foot := project(base.position)
	var unit := projection.x.length()
	var size := Vector2(68,70)*unit if station<3 else Vector2(124,109)*unit
	var texture: Texture2D = BASE_ART if station<3 else BOSS_BASE_ART
	var tint := Color.WHITE if base.health>0 else Color("555555")
	draw_texture_rect(texture,Rect2(foot-Vector2(size.x*0.5,size.y-10*unit),size),false,tint)
	var bar := Rect2(foot+Vector2(-22,13)*unit,Vector2(44,2)*unit)
	draw_rect(bar,Color("24323c"))
	bar.size.x *= clampf(float(base.health)/maxi(base.max_health,1),0,1)
	draw_rect(bar,Color("8ad2e0"))
func draw_block(p: Vector2,half: float,height: float,tint: Color,bottom: float=0) -> void:
	var top := quad(p,half,height)
	var foot := quad(p,half,bottom)
	draw_colored_polygon(PackedVector2Array([top[1],foot[1],foot[2],top[2]]),tint.darkened(0.5))
	draw_colored_polygon(PackedVector2Array([top[2],foot[2],foot[3],top[3]]),tint.darkened(0.28))
	draw_colored_polygon(top,tint)
func draw_slot(p: Vector2) -> void:
	if road.has(p):
		# 前三关旧测试路面塔位保留玩法，但不再绘制堵路的高台。
		return
	var top := quad(p,14.5,HEIGHT)
	var foot := quad(p,14.5)
	for edge in [1,2]:
		var wall := PackedVector2Array([top[edge],foot[edge],foot[edge+1],top[edge+1]])
		draw_polygon(wall,PackedColorArray([Color("60666a") if edge==2 else Color("3b4248")]),PackedVector2Array([Vector2(0,0),Vector2(0,0.12),Vector2(1,0.12),Vector2(1,0)]),TOP)
	var tint: Color = [Color("d6e2eb"),Color("b6c6b8"),Color("d3b6a4"),Color("c0c8d0")][station]
	if battle.track.blocked_cells.has(p): tint = Color("996657")
	draw_polygon(top,PackedColorArray([tint]),PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)]),TOP)
	draw_line(top[2],top[3],Color(0.7,0.75,0.79,0.5),1,true)
	# 灯带贴在朝向相机的立面，阴影与顶面始终使用同一透视。
	draw_line(project(p+Vector2(-7,14.5),4),project(p+Vector2(7,14.5),4),Color("8eacb5"),1,true)
	if battle.track.blocked_cells.has(p):
		draw_line(top[0],top[2],Color("dc806a"),2,true)
func draw_info() -> void:
	draw_rect(Rect2(24,20,1232,75),Color(0.02,0.03,0.04,0.86))
	var names := ["冰原撤离点","晶簇废墟","赤岩峡谷","最后撤离点 / BOSS"]
	draw_string(font,Vector2(44,51),"守望 / LEVEL %02d · 最新美术风格 · %s" % [station+1,names[station]],HORIZONTAL_ALIGNMENT_LEFT,-1,23,Color("e4e7e9"))
	draw_string(font,Vector2(44,79),battle.status,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("bac6ce"))
	draw_rect(Rect2(24,635,1232,63),Color(0.02,0.03,0.04,0.9))
	draw_string(font,Vector2(44,660),"空格 开战  /  R 重置  /  F 无防御  /  T 加速  /  Tab 纯地图",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("d9dfe3"))
	draw_string(font,Vector2(44,685),"敌人标记：A 裂甲 / B 脉冲 / C 幽影 / N 忍者 / BOSS 海盗头领 · 测试建造不扣费",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("9babb6"))

var tower_textures: Dictionary = {}
func draw_tower(tower: BattleTower) -> void:
	var kind := tower.data.kind
	if not tower_textures.has(kind):
		var path := "res://scenes/battle/tower/art/tower_%s.png" % kind.to_lower()
		if not ResourceLoader.exists(path): return
		var raw: Texture2D = load(path)
		var atlas := AtlasTexture.new()
		atlas.atlas = raw
		atlas.region = raw.get_image().get_used_rect()
		tower_textures[kind] = atlas
	var tex: Texture2D = tower_textures[kind]
	var scale_unit := projection.x.length()
	var h := 0.0 if battle.track.on_road(tower.position) else HEIGHT
	var foot := project(tower.position,h)
	var dims: Vector2 = {"A":Vector2(36,43),"B":Vector2(31,40),"C":Vector2(30,54),"D":Vector2(34,28)}[kind]*scale_unit
	var rect := Rect2(foot-Vector2(dims.x*0.5,dims.y*0.90),dims)
	# 不旋转整张斜视贴图：保持直立；真实射向用地面箭头与弹道明确展示。
	draw_texture_rect(tex,rect,false)
	var arrow := project(tower.position+tower.facing*18,h+1)
	draw_line(foot,arrow,Color("80dfff"),1.3,true)
	var ratio := clampf(tower.health/tower.data.max_health,0,1)
	draw_rect(Rect2(foot+Vector2(-11,5)*scale_unit,Vector2(22,2)*scale_unit),Color("152229"))
	draw_rect(Rect2(foot+Vector2(-11,5)*scale_unit,Vector2(22*ratio,2)*scale_unit),Color("79d6e6"))
	if tower.flash>0:
		if kind in ["C","D"]:
			draw_polyline(quad(tower.position,45 if kind=="C" else 28,h),Color(0.3,0.9,1,0.65),2,true)
		else:
			draw_line(project(tower.position,h+20),project(tower.position+tower.last_hit,8),Color("ffe3a3"),2,true)

func draw_skills() -> void:
	var skill_node: Variant = battle.get("skills")
	if skill_node == null: return
	for effect in skill_node.visuals + skill_node.active:
		var center: Vector2 = effect.center
		var size: Vector2 = effect.get("size",Vector2(90,90))
		var points := PackedVector2Array()
		for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
			points.append(project(center+corner*size*0.5,1))
		draw_colored_polygon(points,Color(0.3,0.85,0.8,0.2))
		if effect.get("id",&"")==&"skill_purify":
			var bounds: Rect2 = battle.track.grid_bounds
			draw_line(project(Vector2(bounds.position.x,center.y),1),project(Vector2(bounds.end.x,center.y),1),Color("e4faff"),5,true)
			draw_line(project(Vector2(center.x,bounds.position.y),1),project(Vector2(center.x,bounds.end.y),1),Color("e4faff"),5,true)

func draw_enemy(enemy: BattleEnemy) -> void:
	# 颜色、字母与血条区分敌人；仅调试占位，不冒充最终角色素材。
	var boss := enemy is PirateBoss
	var tint := Color({"A":"ed9a6c","B":"e7d778","C":"8fc8db","N":"c192ee","Boss":"e66776"}.get(enemy.data.kind,"eeeeee"))
	var height := 30.0 if boss else 16.0
	if enemy.data.invisible: tint.a = 0.55
	if enemy.frozen_left>0: tint = Color("86eeff")
	draw_block(enemy.position,14 if boss else 6,height,tint)
	var p := project(enemy.position,height)+Vector2(0,-5)
	var label := "BOSS" if boss else enemy.data.kind
	if enemy.data.kind=="N": label += "·" if not enemy.blink_used else "−"
	draw_string(font,p+Vector2(-9,0),label,HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color.WHITE)
	draw_rect(Rect2(p+Vector2(-12,-15),Vector2(24,3)),Color("17222a"))
	draw_rect(Rect2(p+Vector2(-12,-15),Vector2(24*clampf(enemy.health/enemy.data.max_health,0,1),3)),tint)
	if enemy.blink_flash>0:
		draw_dashed_line(project(enemy.blink_from,4),project(enemy.position,4),Color("dbadff"),2,4,true)
