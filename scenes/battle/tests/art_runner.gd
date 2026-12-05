extends "res://scenes/battle/tests/local_runner.gd"
## 最新美术独立入口；仅替换显示与屏幕坐标转换，不接经济和正式流程。
@export var art_title := "最新美术风格"
var view: Node2D
var clean_view := false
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
func _process(_delta: float) -> void:
	if is_instance_valid(view): view.queue_redraw()
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_TAB:
		clean_view = not clean_view
	else: super._unhandled_key_input(event)
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var point: Vector2 = view.pick_point(event.position)
		selected = null
		if placement_mode and not director.running:
			# 这里只放测试单位，正式扣费仍由P2接口负责。
			build.place_fixture(point,TowerData.make("B"))
			return
		for tower in build.live_towers():
			if tower.position.distance_to(point)<=BattleTrack.SNAP_TOLERANCE:
				selected = tower
				break
func _draw() -> void:
	pass # 显示完全交给统一View，避免旧底图和旧透视重叠。
