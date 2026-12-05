extends Node2D
## P1独立验收装配器：不替代P3菜单/流程，不接P2经济，也不模拟扣费。
@export var use_defenses := true
@export var tuning: BossData = preload("res://scripts/data/level4_boss.tres")
@onready var track: BattleTrack = $Battlefield/航路
@onready var battlefield: Node2D = $Battlefield
@onready var base: BattleBase = $Battlefield/基地1
@onready var build: BuildSystem = $BuildSystem
@onready var director: BossDirector = $BossDirector
@onready var view: Node2D = $View
var events := CombatEvents.new()
var selected_kind := "A"
var status := "准备 / 空格迎战海盗头领"
var outcome := ""
var skill_points: Array[Vector2] = []
var skill_name := ""
var effect_left := 0.0
var clean_view := false
var skills: BattleSkills
var selected_skill: StringName = &""

func _ready() -> void:
	base.configure_points(LevelContent.configured_base_points())
	base.events = events
	base.on_lost = director.base_destroyed
	build.track = track
	build.tower_parent = battlefield
	build.enemy_source = director.live_enemies
	build.events = events
	director.track = track
	director.enemy_parent = battlefield
	director.bases = [base]
	director.tower_source = build.live_towers
	director.events = events
	director.tuning = tuning
	director.on_finished = finish
	events.changed.connect(fact_changed)
	if use_defenses:
		for spec in track.fixture_specs():
			assert(build.place_fixture(spec.point,TowerData.make(spec.kind))!=null)
	view.battle = self
	view.prepare()
	skills = BattleSkills.new()
	skills.build = build
	skills.enemy_source = director.live_enemies
	add_child(skills)
	DisplayServer.window_set_title("守望 / Level4 / 最后撤离点 · P1验收")

func start() -> void:
	if director.running or director.finished: return
	director.start()
	director.boss.skill_used.connect(on_skill)

func on_skill(kind: String, points: Array[Vector2]) -> void:
	skill_name = kind
	skill_points = points.duplicate()
	effect_left = 0.28 if kind=="机枪" else 1.2

func fact_changed() -> void:
	var fact: Dictionary = events.history[-1]
	print("[LEVEL4 FACT] ",fact)
	match String(fact.event):
		"wave_started": status = "海盗头领来袭"
		"station_cleared": status = "胜利 / 最后撤离点守住了"
		"station_failed": status = "失败 / 撤离点失守"

func finish(won: bool) -> void:
	outcome = "胜利" if won else "失败"
	if skills != null: skills.enabled = false
	for tower in build.live_towers(): tower.set_physics_process(false)
	for enemy in director.live_enemies(): enemy.set_physics_process(false)

func _process(delta: float) -> void:
	effect_left = maxf(0.0,effect_left-delta)
	view.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: start()
			KEY_1,KEY_2,KEY_3,KEY_4:
				selected_kind = ["A","B","C","D"][event.keycode-KEY_1]
				selected_skill = &""
			KEY_Q,KEY_W,KEY_E,KEY_Y,KEY_U:
				selected_skill = {KEY_Q:&"skill_heat",KEY_W:&"skill_corrosion",KEY_E:&"skill_solidify",KEY_Y:&"skill_expand",KEY_U:&"skill_purify"}[event.keycode]
			KEY_T: Engine.time_scale = 4.0 if Engine.time_scale<2 else 1.0
			KEY_TAB: clean_view = not clean_view
			KEY_R,KEY_F:
				Engine.time_scale = 1.0
				var replacement := (load(scene_file_path) as PackedScene).instantiate()
				replacement.use_defenses = event.keycode==KEY_R
				get_tree().root.add_child(replacement)
				get_tree().current_scene = replacement
				queue_free()
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT and not director.finished:
		var point: Vector2 = view.pick_point(event.position)
		for tower in build.live_towers():
			if tower.position.distance_to(point)<=BattleTrack.SNAP_TOLERANCE:
				# 移除测试预放单位，不冒充正式拆售、不退款、不发tower_sold。
				tower.take_damage(tower.health)
				status = "已移除测试塔（无退款）"
				break
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and not director.finished:
		# 显示投影先求逆，再用原12单位容差；不把屏幕距离当战斗距离。
		var point: Vector2 = view.pick_point(event.position)
		if selected_skill != &"":
			var result := skills.cast(selected_skill,point)
			status = "技能：%s / %s" % [BattleSkills.PROFILES[selected_skill].name, "成功" if result == &"" else result]
			return
		var reason := build.placement_reason(point,TowerData.make(selected_kind))
		if reason==&"":
			build.place_fixture(point,TowerData.make(selected_kind))
			status = "测试补放 %s（无经济结算）" % selected_kind
		else: status = "无法放置：%s" % reason
