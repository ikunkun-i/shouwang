extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error(message)
func settle() -> void:
 for i in range(5): await process_frame
func run() -> void:
 var level := LevelContent.get_level(0)
 var count := 0
 var side_stealth := 0
 for wave in level.waves:
  for spawn in wave.schedule():
   count += 1
   check(not (spawn.kind == "C" and spawn.route == 1),"第一关中路无隐身敌人")
   if spawn.kind == "C": side_stealth += 1
 check(count == 23 and side_stealth == 2,"只删除中路一只隐身，不删除两侧")
 var flow = root.get_node("Flow")
 var state = root.get_node("GameState")
 for station in range(4):
  flow.start_run(&"mixed")
  await settle()
  state.station_index = station # 测试定位，正式游戏仍由 Settlement 推进
  flow.confirm_briefing()
  await settle()
  var battle = current_scene
  battle.process_mode = Node.PROCESS_MODE_DISABLED
  battle._arm_auto_start()
  battle._tick_auto_start(29.9)
  check(not battle.director.running,"30 秒前不自动开始")
  battle._tick_auto_start(0.11)
  check(battle.director.running and not battle._auto_start_armed,"四关到 30 秒自动开始")
  check(not battle._guide_is_open(),"超时关闭引导，进入战斗")
  var wave_index: int = battle.director.wave_index
  battle._tick_auto_start(30.0)
  check(battle.director.wave_index == wave_index,"自动开战只触发一次")
  flow.go_to_main_menu()
  await settle()
 flow.start_run(&"mixed")
 await settle()
 flow.confirm_briefing()
 await settle()
 var battle = current_scene
 battle.process_mode = Node.PROCESS_MODE_DISABLED
 battle._arm_auto_start()
 var key := InputEventKey.new()
 key.keycode = KEY_SPACE
 key.pressed = true
 battle._unhandled_key_input(key)
 check(battle.director.running and not battle._auto_start_armed,"空格提前开始并取消倒计时")
 var wave_index: int = battle.director.wave_index
 battle._tick_auto_start(31.0)
 check(battle.director.wave_index == wave_index,"空格后不重复自动开始")
 root.get_node("Audio").shutdown()
 await create_timer(0.2).timeout
 print("LEVEL_ADJUSTMENT checks=",checks," failures=",failures)
 quit(1 if failures else 0)
