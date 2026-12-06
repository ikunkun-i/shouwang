class_name CombatArt
extends RefCounted
## Rendering only: never changes damage, collision, rewards or lifetime of combat units.
static var frames: Dictionary = {}
static var towers: Dictionary = {}
static func enemy_frame(kind: String, index: int) -> Texture2D:
	var key := kind+str(index)
	if not frames.has(key):
		var texture: Texture2D = load("res://scenes/battle/enemy/art/enemy_%s.png" % kind.to_lower())
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		var cell := Vector2(texture.get_width()/4.0,texture.get_height()/3.0)
		atlas.region = Rect2(Vector2(index%4,index/4)*cell,cell)
		frames[key] = atlas
	return frames[key]
static func tower_texture(kind: String) -> Texture2D:
	if not towers.has(kind):
		var raw: Texture2D = load("res://scenes/battle/tower/art/tower_%s.png" % kind.to_lower())
		var atlas := AtlasTexture.new()
		atlas.atlas = raw
		atlas.region = raw.get_image().get_used_rect()
		towers[kind] = atlas
	return towers[kind]
static func frame_for(enemy: BattleEnemy) -> int:
	if enemy.hit_flash>0: return 9
	if enemy.art_attack>0: return 7 if enemy.art_attack>0.16 else 8
	if is_instance_valid(enemy.target) and enemy.cooldown<0.18: return 6
	if enemy.art_moving: return 2+int(enemy.art_distance/7.0)%4
	return int(enemy.art_time*1.5)%2
static func enemy_draw(canvas: CanvasItem, kind: String, foot: Vector2, unit: float, frame: int, left: bool, tint: Color=Color.WHITE) -> void:
	var size := Vector2(42,54)*unit*(1.5 if kind=="Boss" else 1.0)
	canvas.draw_set_transform(foot)
	canvas.draw_set_transform(foot,0,Vector2(1,0.32))
	canvas.draw_circle(Vector2.ZERO,9*unit,Color(0.02,0.03,0.04,0.28*tint.a))
	canvas.draw_set_transform(Vector2.ZERO)
	# Mirror around the feet, not the Rect2 origin: keeps hitbox/shadow aligned.
	canvas.draw_set_transform(foot,0,Vector2(-1 if left else 1,1))
	var rect := Rect2(-Vector2(size.x/2,size.y*0.85),size)
	canvas.draw_texture_rect(enemy_frame(kind,frame),rect,false,tint)
	canvas.draw_set_transform(Vector2.ZERO)
static func death(unit: Node2D, is_tower: bool) -> void:
	if not is_instance_valid(unit.get_parent()): return
	var ghost: Node2D = load("res://scripts/combat_remains.gd").new()
	ghost.kind = unit.data.kind
	ghost.is_tower = is_tower
	ghost.position = unit.position
	ghost.left = unit.facing.x<0 if is_tower else unit.art_left
	unit.get_parent().add_child(ghost)
