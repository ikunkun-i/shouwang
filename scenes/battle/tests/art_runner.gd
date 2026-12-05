extends "res://scenes/battle/tests/local_runner.gd"
## 最新美术独立入口；仅替换显示与屏幕坐标转换，不接经济和正式流程。
@export var art_title := "最新美术风格"
var selected_kind := "A"
var view: Node2D
var clean_view := false
var skills: BattleSkills
var selected_skill: StringName = &""
func _station_index() -> int:
	return int(level_label.substr(4,1))-1
func _ready() -> void:
	super._ready()
	battlefield.hide()
	view = load("res://scenes/battle/track/latest_map_view.gd").new()
	view.battle = self
	view.station = _station_index()
	add_child(view)
	view.prepare()
	skills = BattleSkills.new()
	skills.build = build
	skills.enemy_source = director.live_enemies
	add_child(skills)
func _process(_delta: float) -> void:
	if skills != null and director.finished: skills.enabled = false
	if is_instance_valid(view): view.queue_redraw()
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1,KEY_2,KEY_3,KEY_4]:
			selected_kind = ["A","B","C","D"][event.keycode-KEY_1]
			selected_skill = &""
			placement_mode = true
		elif event.keycode in [KEY_Q,KEY_W,KEY_E,KEY_Y,KEY_U]:
			selected_skill = {KEY_Q:&"skill_heat",KEY_W:&"skill_corrosion",KEY_E:&"skill_solidify",KEY_Y:&"skill_expand",KEY_U:&"skill_purify"}[event.keycode]
		elif event.keycode == KEY_TAB: clean_view = not clean_view
		else: super._unhandled_key_input(event)
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var point: Vector2 = view.pick_point(event.position)
		if director.finished: return
		if selected_skill != &"":
			print("[P1 SKILL] ", selected_skill, " ", skills.cast(selected_skill,point))
			return
		selected = null
		if placement_mode:
			# 这里只放测试单位，正式扣费仍由P2接口负责。
			build.place_fixture(point,TowerData.make(selected_kind))
			return
		for tower in build.live_towers():
			if tower.position.distance_to(point)<=BattleTrack.SNAP_TOLERANCE:
				selected = tower
				break
func _draw() -> void:
	pass # 显示完全交给统一View，避免旧底图和旧透视重叠。
