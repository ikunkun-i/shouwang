extends Node2D
## Detached death animation: combat entity is removed and rewarded immediately.
var kind := "A"
var is_tower := false
var left := false
var age := 0.0
func _ready() -> void:
	add_to_group("combat_remains")
func _process(delta: float) -> void:
	age += delta
	queue_redraw()
	if age>=1.2: queue_free()
func paint(canvas: CanvasItem, foot: Vector2, unit: float) -> void:
	var fade := clampf((1.2-age)/0.5,0,1)
	if not is_tower:
		CombatArt.enemy_draw(canvas,kind,foot,unit,10 if age<0.28 else 11,left,Color(0.8,0.85,0.9,fade))
	else:
		var tex := CombatArt.tower_texture(kind)
		var dims: Vector2 = {"A":Vector2(36,43),"B":Vector2(31,40),"C":Vector2(30,54),"D":Vector2(34,28)}[kind]*unit
		for i in range(3):
			var size := Vector2(dims.x,dims.y/3)
			var offset := Vector2((i-1)*age*8,age*age*15)*unit
			canvas.draw_texture_rect_region(tex,Rect2(foot-Vector2(dims.x/2,dims.y*0.9)+Vector2(0,i*size.y)+offset,size),Rect2(0,tex.get_height()*i/3.0,tex.get_width(),tex.get_height()/3.0),Color(0.6,0.65,0.7,fade))
		for i in range(9):
			var d := Vector2.from_angle(i*TAU/9)
			canvas.draw_circle(foot+d*age*22*unit-Vector2(0,10)*unit,unit*(1.5-age),Color(1,0.55,0.15,fade))
func _draw() -> void:
	paint(self,Vector2.ZERO,1.0)
