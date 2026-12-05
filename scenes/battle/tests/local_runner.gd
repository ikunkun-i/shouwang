extends Node2D
## 仅P1独立验收装配器，不是P3正式HUD/流程，也不持有战斗攻击规则。
## 正式集成可替换此脚本；塔与敌人的逻辑留在各自脚本。
@export var level_label := "I-1-1"
@export var wave_resources: Array[WaveData] = [
	preload("res://scripts/data/test_wave_01.tres"),
	preload("res://scripts/data/test_wave_02.tres"),
	preload("res://scripts/data/test_wave_03.tres")]
@onready var battlefield: Node2D = $Battlefield
@onready var track: BattleTrack = $Battlefield/航路
@onready var build: BuildSystem = $BuildSystem
@onready var director: WaveDirector = $WaveDirector
var events := CombatEvents.new()
var status := "准备完毕"
var mode := "预放防御"
var font: Font
var result := ""
var selected: BattleTower
var use_defenses := true
var placement_mode := false
var event_lines: Array[String] = []

func _ready() -> void:
	# 无窗口测试不初始化操作系统字体，避免 headless 字体后端报错。
	if DisplayServer.get_name() != "headless":
		# 复用工程内置更纱黑体（正文/小字 HUD），不依赖本机系统字体。
		font = load("res://assets/font/SarasaGothicSC-Regular.ttf") as Font
	events.changed.connect(refresh_diagnostics)
	build.placement_result.changed.connect(func():
		print("[P1 PLACEMENT] ", build.placement_result.point, " reason=", build.placement_result.reason)
	)
	build.track = track
	build.tower_parent = battlefield
	build.enemy_source = director.live_enemies
	build.events = events
	director.track = track
	director.enemy_parent = battlefield
	director.tower_source = build.live_towers
	director.events = events
	director.on_finished = finish_test
	for id in range(1,4):
		var base := battlefield.get_node("基地%d" % id) as BattleBase
		base.events = events
		base.on_lost = director.base_destroyed
		director.bases.append(base)
	director.waves = wave_resources.duplicate()
	status = "准备完毕 · 按空格开始 %d 波测试" % director.waves.size()
	if use_defenses:
		for spec: Dictionary in track.fixture_specs():
			var tower := build.place_fixture(spec.point, TowerData.make(spec.kind))
			assert(tower != null, "测试预放塔位必须合法：%s" % spec)
	else:
		mode = "无防御 · 漏怪失败测试"
	DisplayServer.window_set_title("守望 / %s / P1 独立战斗测试" % level_label)
	queue_redraw()

func refresh_diagnostics() -> void:
	# 仅响应本地事实流，自带 Resource.changed；不轮询跨域单例。
	var event: Dictionary = events.history[-1]
	var kind := String(event.event)
	match kind:
		"wave_started":
			status = "战斗中 · 第 %d / %d 波" % [event.facts.wave, event.facts.total]
		"station_cleared":
			status = "测试通过 · %d 波结束，基地仍存活" % director.waves.size()
		"station_failed":
			status = "基地失守 · 失败路径已触发"
	event_lines.append(kind)
	if event_lines.size() > 4:
		event_lines.pop_front()
	print("[P1 FACT] ", kind, " ", event.facts)
	queue_redraw()

func finish_test(won: bool) -> void:
	result = "胜利" if won else "失败"
	# 终局停止本关单位，避免失败后继续攻击/漏怪。
	for tower in build.live_towers():
		tower.set_physics_process(false)
	for enemy in director.live_enemies():
		enemy.set_physics_process(false)
	queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE:
			director.start()
		KEY_R:
			restart(true)
		KEY_F:
			restart(false)
		KEY_G:
			placement_mode = not placement_mode
			queue_redraw()
		KEY_T:
			Engine.time_scale = 4.0 if Engine.time_scale < 2.0 else 1.0
			queue_redraw()

func restart(with_defenses: bool) -> void:
	Engine.time_scale = 1.0
	var scene := load(scene_file_path) as PackedScene
	var replacement := scene.instantiate()
	replacement.use_defenses = with_defenses
	get_tree().root.add_child(replacement)
	get_tree().current_scene = replacement
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected = null
		var point := battlefield.get_local_mouse_position()
		if placement_mode and not director.running:
			# 独立点击验收只放 B 型白模，不走购买、不模拟费用、不添加攻击表现。
			build.place_fixture(point, TowerData.make("B"))
			queue_redraw()
			return
		for tower in build.live_towers():
			if tower.position.distance_to(point) <= 18.0:
				selected = tower
				break
		queue_redraw()

func _draw() -> void:
	if font == null:
		return
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280,720)), Color("131619"))
	var pale := Color("e4e7e9")
	var muted := Color("949fa8")
	draw_string(font, Vector2(48,49), "守望  /  " + level_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, pale)
	draw_string(font, Vector2(48,79), "P1 独立战斗验收 · 几何白模 · 30 单位 / 格", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, muted)
	draw_string(font, Vector2(780,47), status, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, pale)
	draw_string(font, Vector2(780,75), "%s / %.0f× / 点击放置:%s" % [mode, Engine.time_scale, "开" if placement_mode else "关"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, muted)
	draw_line(Vector2(48,101), Vector2(1232,101), Color("343d45"))
	draw_string(font, Vector2(48,137), "撤离点 / 基地", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	draw_string(font, Vector2(1000,137), "敌方入口 / 旗帜", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	for i in range(3):
		var p := battlefield.to_global(director.bases[i].position)
		var label_offset := Vector2(42,5) if level_label == "I-1-2" else Vector2(-32,76)
		if level_label == "I-1-3": label_offset = Vector2(-100,5)
		draw_string(font, p+label_offset, "基地 %d" % (i+1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, pale)
	draw_line(Vector2(48,609), Vector2(1232,609), Color("343d45"))
	draw_string(font, Vector2(48,642), "空格  开始波次     R  重置预放塔     F  无防御测试     T  切换 1× / 4×", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, pale)
	draw_string(font, Vector2(48,672), "G 切换点击放置测试（仅准备阶段）；不接费用。非法原因输出日志，红色提示归 P3。", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	draw_string(font, Vector2(850,642), "最近事实 / %s" % (event_lines[-1] if not event_lines.is_empty() else "等待开始"), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	draw_string(font, Vector2(850,672), "击杀 %d  /  漏怪 %d" % [director.killed,director.leaked], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, muted)
	if is_instance_valid(selected) and not selected.dead:
		var center := battlefield.to_global(selected.position)
		var scale_factor := battlefield.scale.x
		if selected.data.kind == "C":
			draw_rect(Rect2(center-selected.data.box_size*0.5*scale_factor, selected.data.box_size*scale_factor), Color(1,1,1,0.12))
		elif selected.data.kind == "A":
			var end := center + selected.facing * 700
			draw_line(center,end,Color(1,1,1,0.08),selected.data.ray_width*scale_factor)
		else:
			draw_rect(Rect2(center-Vector2.ONE*15*scale_factor,Vector2.ONE*BattleTrack.CELL*scale_factor),Color(1,1,1,0.12))
		draw_string(font, Vector2(48,700), "选中 %s · %s 型 · 攻击间隔 %.1f 秒" % [selected.name,selected.data.kind,selected.data.attack_interval], HORIZONTAL_ALIGNMENT_LEFT,-1,13,muted)
