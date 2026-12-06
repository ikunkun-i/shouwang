extends Control
## 主菜单。只把「点了哪个按钮」转交给 Flow，自己不做任何流程判断。
## 为什么菜单不判断「能不能开局」：能不能开局取决于牌组与解锁状态（P2），
## 菜单判断一次、Flow 再判断一次，两边迟早不一致；所以这里只转交。
##
## 版面按美术草图（2026-11-28 给的 1280×720 稿）改：
## 标题「星　　垒」压在画面中上部的一道光上，底部一条深色操作栏，
## 左「教程 / 设置」、中「开始游戏」、右「退出」。

## 教程层是复用的战斗引导层，不另做一份主菜单版控件——
## 但要另给一套文案：引导层的 DEFAULT_STEPS 讲的是「屏幕上方是费用、
## 左下角是塔牌栏」，那些东西在主菜单上一个都不在，照搬会让玩家去找不存在的东西。
## 这里讲的是整局的循环，控件完全复用，只有文字不同。
const TUTORIAL_SCENE := "res://scenes/ui/guide/tutorial_overlay.tscn"

const MENU_STEPS: Array[Dictionary] = [
	{
		"text": "《星垒》是塔防加牌组构筑。你是星际游侠，要在帝国海盗打过来之前，把民众一段段撤到撤离点。",
	},
	{
		"text": "点「开始游戏」后先选起始牌组：塔组偏建造、技能组偏支援、混合组各一半。也可以跳过，只用最基础的塔开局。",
	},
	{
		"text": "进入关卡后沿敌人的航路摆放防御塔。战斗里花的叫「费用」，会随时间恢复，每击杀一个敌人也会涨。",
	},
	{
		"text": "挡住全部波次就守住这一关，按基地剩余点数结算成「代币」。代币只在关卡之间的商店里花，和费用不能互换。",
	},
	{
		"text": "在商店用代币买塔牌、技能牌或升级，然后进下一关。一次失败就结束本轮挑战，从头再来。",
	},
]

## 引导层的实例。
## 故意不标静态类型：引导层根节点是 CanvasLayer，而 start() / finished 是它自己
## 脚本上的成员——标成 CanvasLayer 的话，Godot 4 的静态检查会认为
## 「CanvasLayer 没有 start()」，整段脚本编译不过。
var _tutorial = null


func _ready() -> void:
	%StartButton.pressed.connect(_on_start_pressed)
	%TutorialButton.pressed.connect(_on_tutorial_pressed)
	%SettingsButton.pressed.connect(_on_settings_pressed)
	%QuitButton.pressed.connect(_on_quit_pressed)
	# 给键盘/手柄用户一个默认焦点，否则这套界面只能拿鼠标点。
	# 焦点给「开始游戏」而不是「教程」：多数人进来是要开打的。
	%StartButton.grab_focus()

	# 通用按钮点击音（清单 SFX-UI-01）。遍历接线，新加按钮不会漏。
	# 必须在下面给「开始游戏」打标记之前调，否则它会被通用点击音盖一层。
	_wire_ui_audio()


## 给这几个按钮配 UI 音。清单 2.5 节把「非信号类事件」单列出来，
## 因为它们没有对应信号，只能界面自己喊——也正因如此容易漏，
## 集中写在这里而不是散在四个回调里。
func _wire_ui_audio() -> void:
	var fb = Flow.get_audio_feedback()
	if fb == null:
		# 音效层缺失时界面功能照常，只是没声音。不为它拦住主菜单。
		return
	# 「开始游戏」用更重的一条（清单 SFX-UI-03），并跳过通用点击音。
	%StartButton.set_meta(&"_audio_skip_click", true)
	%StartButton.pressed.connect(func() -> void: fb.play(&"SFX-UI-03"))
	fb.wire_buttons(self)


func _on_start_pressed() -> void:
	# 具体去哪个场景由 Flow 决定，菜单不认识任何路径。
	Flow.start_new_run()


func _on_tutorial_pressed() -> void:
	# 同一时刻只留一层引导：连点两次不要把两层叠在一起。
	if is_instance_valid(_tutorial):
		return

	var scene: PackedScene = load(TUTORIAL_SCENE)
	if scene == null:
		# 缺场景是资产问题，不该静默吞掉——玩家会以为按钮坏了。
		push_error("MainMenu: 引导层缺失 %s" % TUTORIAL_SCENE)
		return

	_tutorial = scene.instantiate()
	add_child(_tutorial)
	# 主菜单里看的教程不带焦点框：MENU_STEPS 本来就没给 focus，
	# 真给了也指不到战斗界面上的控件，画出来反而是错的。
	_tutorial.start(MENU_STEPS)
	# 面板上抬 160px：主菜单底部有 120px 的操作栏，按战斗场景的默认位置
	# 面板会压在「开始游戏」上；抬 160 正好落在标题与操作栏之间的空白带。
	# 抬多了会撞上标题（试过 300，面板盖住「星　　垒」）。
	_tutorial.lift_panel(160.0)
	_tutorial.finished.connect(_on_tutorial_finished)


func _on_tutorial_finished(_skipped: bool) -> void:
	# 引导自己 hide() 了，这里只把实例扔掉，免得下次再点叠出第二层。
	if is_instance_valid(_tutorial):
		_tutorial.queue_free()
		_tutorial = null


func _on_settings_pressed() -> void:
	# 设置面板是 Flow 下的一份常驻实例，这里只负责「打开」。
	# 为什么不学教程层那样自己 instantiate：教程层是一次性的、关了就没，
	# 设置面板有两个入口（还有暂停面板），两份实例会让「ESC 该关哪一层」
	# 没法在一处判断。单实例 + 传来源按钮，焦点也能准确还回来。
	Flow.open_settings(%SettingsButton)


func _on_quit_pressed() -> void:
	# 直接退出。当前阶段没有需要落盘的进度，GameState 随进程结束丢弃是预期行为。
	get_tree().quit()
