extends Node
## 流程推进器（autoload 名：Flow）。
##
## 职责只有一条：决定「此刻该显示哪个界面」，并在界面之间切换。
## 不读费用/代币的具体数值，也不判断胜负——胜负由 P1 发
## SignalBus.station_cleared / station_failed 通知，本脚本收到后换界面。
## 这样胜负规则永远只有一处（P1），界面不会自己算出另一个结果。

## 界面枚举。加一个界面 = 这里加一行 + SCENES 里加一行，两处必须同步。
##
## BRIEF（战前情报）不是玩家主动走到的界面，而是「进战斗」这条路上的一个必经停靠点：
## 每次 goto(BATTLE) 都会先落到它，玩家看完点「知道了」才真的加载战斗场景。
## 单独列一个 Screen 而不是塞进 BATTLE 里的理由：这样「现在显示的是哪一屏」
## 仍然只有一个答案，探针与调试面板读 Flow.current 就能分辨。
enum Screen { MAIN_MENU, DECK_SELECT, BRIEF, BATTLE, RESULT, SHOP, CREDITS }

## 界面 → 场景路径。全项目所有跨目录路径集中在这张表里：
## 别人的场景改了文件名，只改这里一行，不用满仓库找。
## 注意：SHOP 指向 P2 的场景，路径待他确认。
## BATTLE 指向 scenes/battle/battle_formal.tscn —— 这是 P3 建的正式战斗场景，
## 不是 P1 的 scenes/battle/battle.tscn。两个场景的塔/敌/航路/波次完全相同，
## 区别只有根节点脚本：P1 那个挂 scenes/battle/tests/local_runner.gd（独立验收，
## 不接 SignalBus/GameState），正式那个挂 scripts/battle_runner.gd（接进来了）。
## 保留两个而不是改 P1 那个，是因为 P1 的 README 明确写了 local_runner 是他自己的
## 验收装配器、可作为替换点，两边各自能跑才不互相拖。
const SCENES := {
	Screen.MAIN_MENU: "res://scenes/boot/main_menu.tscn",
	Screen.DECK_SELECT: "res://scenes/boot/deck_select.tscn",
	Screen.BRIEF: "res://scenes/ui/panels/pre_battle_screen.tscn",
	Screen.BATTLE: "res://scenes/battle/battle_formal.tscn",
	Screen.RESULT: "res://scenes/ui/panels/result_panel.tscn",
	Screen.SHOP: "res://scenes/shop/shop.tscn",
	Screen.CREDITS: "res://scenes/ui/credits.tscn",
}

## 暂停面板场景。挂在 Flow 自己身上而不是挂进 battle.tscn：
## battle.tscn 是 P1 的文件，P3 不能改；而这个面板需要「切场景后依然存在」，
## 挂在 autoload 下天然满足，P1 也不用为它做任何事。代价是它不属于任何一关，
## 所以用 set_enabled() 控制「哪几个界面里按 ESC 才有反应」。
const PAUSE_PANEL_SCENE := "res://scenes/ui/panels/pause_panel.tscn"

## 建造反馈层（塔位高亮 / 非法位置 / 费用不足）。和暂停面板同一个理由挂在 Flow 下：
## battle.tscn 归 P1，P3 不能往里加节点；而这层要跨「战斗 → 结算」存活到被清掉为止。
## 挂在这里的另一个后果是：它只在 P1 的 build_system 调它时才有画面，没有额外开销。
const BUILD_FEEDBACK_SCENE := "res://scenes/ui/build_feedback.tscn"

## 事件 → 音效接线层。它没有 .tscn，是一个纯脚本节点，所以这里存的是脚本路径。
## 挂 Flow 下的理由和上面两层一样：它是全程都在的一层，
## 而 battle.tscn 归 P1、P3 不能往里加节点；同时也不新增 autoload（项目约定）。
const AUDIO_FEEDBACK_SCRIPT := "res://scripts/ui/audio_feedback.gd"

## 用户设置数据节点（音量等）。纯脚本，挂在 Flow 下，不新增 autoload（项目约定）。
## 单独一个节点的理由：音量是「跨局、跨进程」的用户偏好，而 GameState 是对局状态、
## 每局 reset_run() 会清零。混在一起会出现「重开一局音量被重置」。
const SETTINGS_SCRIPT := "res://scripts/ui/settings.gd"

## 设置面板。同样是全项目一份、挂在 Flow 下：
## 它有两个入口（主菜单按钮、暂停面板按钮），两份实例时「ESC 该关哪一层」
## 就没法在一个地方判——暂停面板无从知道主菜单那份开着没。
const SETTINGS_PANEL_SCENE := "res://scenes/ui/panels/settings_panel.tscn"

## 关卡表脚本。用路径 load 而不是写 BattleLevelTable 这个类名：
## 类名要靠 .godot 里的全局类缓存，缓存没重建就会变成「找不到标识符」，
## 而整个 flow.gd 一起编译失败——只是为了问一句「这关是不是 Boss」，
## 不值得拿整个流程层去赌。
const LEVEL_TABLE_PATH := "res://scripts/battle_level_table.gd"

## Boss 关的战斗曲（BGM-04，133 秒，2026-12-06 22:40 由《Boss BGM1.m4a》转出）：
## 最终 Boss 专用的那首，只在第 4 站响。
##
## 判据是「这一关是不是 Boss 遭遇」，不是「是不是最后一关」。关数会变：
## 2026-12-06 之前 total_stations 是 3 的时候，「最后一关」= 第 3 站，
## 曲子就落在了第 3 站上。按 encounter_type 判之后，加多少关都不会滑。
const BOSS_STATION_BGM := &"BGM-04"

## 通关滚动字幕的曲子（BGM-05，148 秒）：原来那首最终 Boss 曲挪到这里。
## Boss 战有了自己的新曲之后，这首就只在片尾出现——玩家在字幕里
## 第一次听完整，收尾比在战斗里被切掉更完整。
const CREDITS_BGM := &"BGM-05"

## 界面 → 背景音乐 ID（ID 见 docs/音效需求清单.md，文件是 assets/audio/bgm/bgm_0X.ogg）。
##
## 为什么把换曲放在 goto() 里：换曲子这件事和「切到哪一屏」是一回事，
## 散在五个界面自己的 _ready 里，将来加一屏就会忘一处。放在流程层，
## 加界面时只在 SCENES 和这张表各加一行。
##
## 选牌组、结算、商店三屏共用 BGM-02：2026-12-06 音效负责人只交了《Shop BGM》，
## 并明确说选牌组也用这一首。原本这几屏各有一首专用曲（BGM-02 / BGM-04），
## BGM-04 当时始终没到，三屏并成一首——反正它们本来就是同一段
## 「还没开打、在算账」的节奏，中间换曲只会让玩家觉得又开了一局。
## （BGM-04 这个编号 22:40 起改给了 Boss 战，见上面的 BOSS_STATION_BGM。）
const SCREEN_BGM := {
	Screen.MAIN_MENU: &"BGM-01",
	Screen.DECK_SELECT: &"BGM-02",
	# 战前情报与战斗共用 BGM-03：情报是「马上要打了」的准备段，
	# 这里换一首再换回来，等于把同一场战斗切成两段，反而打断情绪。
	# 前三站都放这一首；第 4 站由 _switch_bgm_for 换成 BOSS_STATION_BGM。
	Screen.BRIEF: &"BGM-03",
	Screen.BATTLE: &"BGM-03",
	Screen.RESULT: &"BGM-02",
	Screen.SHOP: &"BGM-02",
	Screen.CREDITS: CREDITS_BGM,
}

## 各界面的环境底噪（AMB 循环床）。情报屏与战斗用战场床，主菜单用菜单床；
## 选牌组 / 商店 / 结算不留环境床。ID 见 docs/音效需求清单.md。
const SCREEN_AMB := {
	Screen.MAIN_MENU: &"SFX-AMB-03",
	Screen.BRIEF: &"SFX-AMB-01",
	Screen.BATTLE: &"SFX-AMB-01",
}

## 当前界面。
var current: Screen = Screen.MAIN_MENU
## 上一关是赢是输。结算面板读它决定按钮是「进入商店」还是「重试」。
var last_result_clear: bool = false
## 刚打完的这一关是不是最后一关（打完＝本轮通关）。
##
## 为什么单独记一个标记，而不是让结算面板自己调 _is_final_station()：
## 面板 _ready 时读到的 station_index 有可能已经被推进过，那时 _is_final_station()
## 的答案就变成「不是最后一关」了。在收到 station_cleared 的那一刻把它定下来，
## 之后不管关号怎么变，这一次结算都能正确显示「通关」。
var last_result_final: bool = false
## 本局选中的起始牌组 id，只暂存，不解析内容。
## 真正装配牌组的是 Settlement.start_run(deck_id)（见下面 start_run），
## 这里留一份是给「重开本局时想知道玩家上次选了哪套」用的，目前还没有调用方。
var pending_deck_id: StringName = &""

## 关号 → 是不是 Boss 关。只在最后一关上问一次关卡表，问过就记住。
var _boss_station_cache: Dictionary = {}

## 暂停面板实例。故意不标 CanvasLayer 类型：set_enabled() 是它挂的脚本提供的，
## 标了静态类型会被 Godot 判成「CanvasLayer 上没有这个方法」，整段编译不过。
var _pause_panel = null

## 建造反馈层实例。同样不标静态类型，理由同上：它的 show_highlight() 等是挂的脚本提供的。
var _build_feedback = null

## 音效接线层实例。同样不标静态类型。
var _audio_feedback = null

## 用户设置数据节点实例。同样不标静态类型。
var _settings = null

## 设置面板实例。同样不标静态类型（open()/close()/is_open() 都是它脚本上的）。
var _settings_panel = null


func _ready() -> void:
	get_tree().auto_accept_quit = false
	# 只订阅「流程该拐弯了」的三个信号；其余信号归各自的 UI 自己听，
	# 流程层多听一个信号就多一处和界面抢着刷新的机会。
	SignalBus.station_cleared.connect(_on_station_cleared)
	SignalBus.station_failed.connect(_on_station_failed)
	# shop_closed 必须延迟一帧再处理，原因见 _on_shop_closed() 的注释：
	# Settlement 也在听这条信号，而它做的正是「关号 +1」，
	# 同步处理会让 goto(BATTLE) 拿着还没 +1 的关号去开下一关。
	SignalBus.shop_closed.connect(_on_shop_closed, CONNECT_DEFERRED)
	_create_pause_panel()
	_create_build_feedback()
	_create_audio_feedback()
	# 设置必须在音效层之后建：它 _ready() 里要往 SFX/BGM 总线上写音量，
	# 而两条总线是 Audio（第 3 个 autoload，早于 Flow）在 _ready 里补建的。
	# 顺序反了会 set_bus_volume_db 报「总线上没有 SFX」。
	_create_settings()
	_create_settings_panel()
	# 开局时游戏停在主菜单（run/main_scene），但那是引擎直接加载的，
	# 没经过 goto()，所以这里补一次：否则启动后的主菜单是安静的。
	_switch_bgm_for(current)
	_switch_ambient_for(current)


## 把建造反馈层挂到 autoload 下。
##
## 为什么挂这里而不是让 P1 在 battle.tscn 里加节点：battle.tscn 是 P1 的文件，
## P3 不能往里加东西。挂在这里 P1 什么都不用做，调 Flow.get_build_feedback() 就能拿到。
##
## 为什么不是「P1 自己 new 一个」：那样 P1 得知道界面长什么样（颜色、动画时长），
## 而那些正是 P3 该管的。这里只把「怎么显示」封装好，P1 只说「哪一格、什么状态」。
func _create_build_feedback() -> void:
	if not ResourceLoader.exists(BUILD_FEEDBACK_SCENE):
		# 缺层不阻断启动：战斗照样能打，只是没有高亮和提示。
		# 报错但不崩，原因同暂停面板：一个 UI 文件丢了不该让整个游戏起不来。
		push_error("Flow: 建造反馈层缺失 %s，战斗中不会有塔位高亮与提示" % BUILD_FEEDBACK_SCENE)
		return
	var scene := load(BUILD_FEEDBACK_SCENE) as PackedScene
	if scene == null:
		push_error("Flow: 建造反馈层加载失败 %s" % BUILD_FEEDBACK_SCENE)
		return
	_build_feedback = scene.instantiate()
	add_child(_build_feedback)


## 取建造反馈层，给 P1 的 build_system / track 用。
## 返回 null 表示这一层没起来（见上面 _create_build_feedback 的报错）。
## 调用方必须先判 null 再调方法，否则会报「null 实例上没有该方法」。
##
## 用法（P1 侧）：
##   var fb := Flow.get_build_feedback()
##   if fb != null:
##       fb.show_highlight(screen_rect, "legal")   # 或 "illegal" / "occupied"
##       fb.clear_highlight()
##       fb.flash("这里不能建")
func get_build_feedback():
	return _build_feedback


## 把音效接线层挂到 autoload 下。
##
## 它是纯脚本节点（没有 .tscn），所以用 load(脚本).new() 而不是 instantiate()。
## 用运行期 load 而不是 preload：preload 是编译期解析，脚本一旦被
## 别的分支删掉或改名，整个 flow.gd 会连编译都过不去，游戏直接起不来。
## 这一层的缺失是可以接受的降级（只是没声音），所以值得用「运行期才检查」换这份稳健。
func _create_audio_feedback() -> void:
	if not ResourceLoader.exists(AUDIO_FEEDBACK_SCRIPT):
		# 没音效不阻断启动：游戏玩得通，只是安静。
		push_error("Flow: 音效接线层缺失 %s，本局将没有音效" % AUDIO_FEEDBACK_SCRIPT)
		return
	var script := load(AUDIO_FEEDBACK_SCRIPT)
	if script == null:
		push_error("Flow: 音效接线层加载失败 %s" % AUDIO_FEEDBACK_SCRIPT)
		return
	_audio_feedback = script.new()
	if _audio_feedback == null:
		push_error("Flow: 音效接线层实例化失败 %s" % AUDIO_FEEDBACK_SCRIPT)
		return
	_audio_feedback.name = "AudioFeedback"
	add_child(_audio_feedback)


## 取音效接线层。目前没有外部调用方（它自己订信号就够了），
## 留这个入口是给两件事：①探针验证；②将来设置界面调 set_enabled() / missing_keys()。
func get_audio_feedback():
	return _audio_feedback


## 把暂停面板挂到 autoload 下，让它跨场景存在。
## 挂在这里而不是挂进 battle.tscn，是因为 battle.tscn 归 P1，P3 不能改；
## 而「ESC 暂停」必须在战斗里能用，所以只能由流程层自带。
## 面板初始禁用，等 goto(BATTLE) 时才 enable。
func _create_pause_panel() -> void:
	if not ResourceLoader.exists(PAUSE_PANEL_SCENE):
		# 缺面板不阻断启动：主菜单、选牌组都还能用，只是战斗里按 ESC 没反应。
		# 这种情况要报错但不要崩，否则一个 UI 文件丢了整个游戏起不来。
		push_error("Flow: 暂停面板缺失 %s，战斗中将无法暂停" % PAUSE_PANEL_SCENE)
		return
	var scene := load(PAUSE_PANEL_SCENE) as PackedScene
	if scene == null:
		push_error("Flow: 暂停面板加载失败 %s" % PAUSE_PANEL_SCENE)
		return
	_pause_panel = scene.instantiate()
	add_child(_pause_panel)
	# 只有战斗里按 ESC 该暂停。主菜单/选牌组/结算/商店里按 ESC 不该弹「已暂停」，
	# 那几个界面的 ESC 各有各的含义（商店要退出、结算要确认），抢了就乱。
	_set_pause_enabled(false)


## 按当前界面开关暂停面板。面板被禁用时不处理任何输入，
## 也就是「按 ESC 没反应」，而不是「按了但没弹窗」。
func _set_pause_enabled(on: bool) -> void:
	if _pause_panel == null:
		return
	if _pause_panel.has_method("set_enabled"):
		_pause_panel.set_enabled(on)
	elif on:
		push_error("Flow: 暂停面板没有 set_enabled()，无法启用暂停")


## 切到指定界面。所有跳转都必须走这里，不要在外面直接 change_scene。
func goto(screen: Screen) -> void:
	var path: String = SCENES[screen]
	# 队友的场景还没提交时不要硬切：change_scene 会留一个空树，
	# 看起来像「流程写错了」，实际只是文件没到。先探一下，缺文件就停在原地并说清缺哪个。
	if not ResourceLoader.exists(path):
		push_error("Flow: 场景缺失 %s（目标 %s），流程停在 %s" % [
			path, Screen.keys()[screen], Screen.keys()[current],
		])
		return
	current = screen
	# 只有战斗里 ESC 才是「暂停」。其余界面的 ESC 各有含义，别抢。
	# 战前情报也不给暂停：它是一个「读完就走」的静态屏，没什么可暂停的，
	# 而且它唯一的出口是「知道了」，多一个 ESC 出口会让人怀疑按了会怎样。
	_set_pause_enabled(screen == Screen.BATTLE)
	_switch_bgm_for(screen)
	_switch_ambient_for(screen)
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Flow: 切换到 %s 失败，错误码 %d" % [path, err])


## 进入一关的完整动作：先把本关状态就位，再让玩家看战前情报。
##
## 为什么进战斗不能直接 goto(BATTLE)：图纸（plan v2.0）要求「首关默认显示敌方信息，
## 战前侦查看地图布局、基地、已有防御塔、敌方阵营」。少了这一屏，玩家在不知道
## 这关有几座基地、有没有隐身怪的情况下就开打了——那不是难度，是信息缺失。
##
## 顺序不能反：begin_current_station() 必须在情报屏之前跑，
## 否则面板读到的 base_total_points 还是上一关的值（甚至是 0）。
func _enter_station() -> void:
	_prepare_station_if_battle()
	goto(Screen.BRIEF)


## 战前情报屏上玩家点了「知道了」。由 pre_battle_screen.gd 调用。
##
## 这是唯一真正加载战斗场景的入口。写成公开方法而不是让情报屏自己
## change_scene：切场景这件事全项目只有 Flow 做（见 goto 的注释）。
func confirm_briefing() -> void:
	# 只有停在情报屏时才继续。重复调用（连点两下按钮、面板发两次信号）
	# 不该把已经进了战斗的玩家又送回去。
	if current != Screen.BRIEF:
		return
	goto(Screen.BATTLE)


## 进战斗前调 Settlement.begin_current_station()，让本关状态就位。
##
## 为什么由流程层来调，而不是等 P1 在 battle.tscn 的 _ready 里调：
##   ① settlement.gd:48 的注释说「由战斗场景的 _ready 调用」，
##      但 battle.tscn 目前还不存在（P1 零推送），这一步就没人做 →
##      基地点数是 0、station_started 从来没发过、Fee 的产费从没启动。
##   ② 由流程层调，P1 无论什么时候交场景都自动是对的，不用记这条约定。
##
## 重复调是安全的：begin_current_station() 只是把 base_points 重置成满值、
## 把 _settled_index 清成 -1，同一关调两次结果一样（都在场景加载前）。
## 所以 P1 就算在自己的 _ready 里也调一次，也不会出错——只是没必要了。
func _prepare_station_if_battle() -> void:
	if Settlement == null or not Settlement.has_method("begin_current_station"):
		# P2 未就位时不假装本关已开始：基地点数会一直是 0，界面上会看到「基地 0」。
		# 宁可报错说清楚，也不要让玩家以为这一关的基地只有 0 点血。
		push_error("Flow: Settlement.begin_current_station 不可用，本关状态未就位（基地点数会是 0）")
		return
	Settlement.begin_current_station()


## 按界面换背景音乐。
##
## 「同一首」由 audio_feedback 自己挡（它记着当前在播哪一首），所以这里
## 每帧调都不会重头播——不用在这里再存一份「当前是哪首」，两处状态迟早对不上。
func _switch_bgm_for(screen: Screen) -> void:
	if _audio_feedback == null:
		return
	if not _audio_feedback.has_method("play_bgm"):
		return
	var track: StringName = SCREEN_BGM.get(screen, &"")
	if track == &"":
		return
	# Boss 关换曲：战斗与战前情报都算（两者共用 BGM-03），
	# 否则 Boss 关会「情报屏放普通曲 → 一进战斗立刻换成 Boss 曲」，
	# 中间那一下切换正好落在玩家最紧张的时候。
	if (screen == Screen.BATTLE or screen == Screen.BRIEF) and _is_boss_station():
		track = BOSS_STATION_BGM
	# 目标曲没有素材时把上一首停掉。
	# play_bgm 找不到 stream 只返回 false、什么都不做，于是「从战斗回主菜单、
	# 但主菜单曲还没交」会出现战斗曲继续在主菜单上放着——玩家听到的是错的曲子，
	# 比安静更糟。宁可不响，也不要放错。
	if not _audio_feedback.play_bgm(track):
		_audio_feedback.stop_bgm()


## 按界面切换环境底噪。没有对应环境床的界面把上一路停掉。
func _switch_ambient_for(screen: Screen) -> void:
	if _audio_feedback == null:
		return
	if not _audio_feedback.has_method("play_ambient"):
		return
	var amb: StringName = SCREEN_AMB.get(screen, &"")
	if amb == &"":
		_audio_feedback.stop_ambient()
	else:
		_audio_feedback.play_ambient(amb)


## 当前是不是最后一关。用 >= 而不是 ==：关号万一被推到范围外（改配置、重开出错），
## == 会判成「不是最后一关」，然后在最后一关之后继续往下打。
func _is_final_station() -> bool:
	return GameState.station_index >= maxi(GameState.total_stations - 1, 0)


## 当前这一关是不是 Boss 遭遇。问关卡表，不自己推「第几关之后是 Boss」——
## 那是关卡表的事，改表就该自动跟上。
##
## 2026-12-06 22:40 起 BGM 又用它了：Boss 战有了专属的 BGM-04。
## 先判「是不是最后一关」再问表：entry_for() 会真的 load 整关场景去读基地坐标，
## 非最后一关白跑一趟，还会因为美术资源缺失刷一屏错误。
func _is_boss_station() -> bool:
	if not _is_final_station():
		return false
	var index := GameState.station_index
	if _boss_station_cache.has(index):
		return bool(_boss_station_cache[index])
	var is_boss := false
	var script := load(LEVEL_TABLE_PATH)
	if script != null and script.has_method("entry_for"):
		var entry: Dictionary = script.entry_for(index, false)
		is_boss = String(entry.get("encounter_type", "")) == "boss"
	_boss_station_cache[index] = is_boss
	return is_boss


## 主菜单「开始游戏」：先去选牌组，不直接进战斗。
func start_new_run() -> void:
	goto(Screen.DECK_SELECT)


## 选牌组界面确认后调用：记下选择，清本局，进战斗。
##
## 清局 + 装配牌组都交给 Settlement.start_run()，这里不再自己 reset_run()。
## 为什么改掉原来那行：settlement.gd:42 里已经有一句 reset_run()，两处各调一次
## 虽然效果相同，但「谁负责清零」就说不清了，将来谁改了一处忘了另一处就会出鬼。
## 现在这里是纯粹的转发：流程层负责「什么时候开始」，P2 负责「开始的时候做什么」。
func start_run(deck_id: StringName) -> void:
	pending_deck_id = deck_id
	if Settlement != null and Settlement.has_method("start_run"):
		Settlement.start_run(deck_id)
	else:
		# P2 的 Settlement 没就位时不要假装开了局：状态没清、牌组没装配，
		# 进战斗会拿到上一局的残留。停下来并把缺什么写清楚。
		push_error("Flow: Settlement.start_run 不可用，无法开局（牌组未装配）")
		return
	# 不要 goto(Screen.BATTLE)：开局也得先看战前情报。
	# 走 _enter_station() 才会先 begin_current_station() 再落到情报屏。
	_enter_station()


## 失败后「重新开始」：按 plan v2.0「一次失败会结束本轮挑战」，
## 不是重开本关，而是整局从头 → 回选牌组重新选一套。
##
## 这里不再 reset_run()：真正的清零发生在玩家选完牌组、调 start_run() 的时候。
## 提前清零没有任何好处，反而会让「回主菜单看一眼再回来」也变成一次清档。
func restart_run() -> void:
	goto(Screen.DECK_SELECT)


## 回到主菜单。注意这里不 reset：玩家可能只是回主菜单看一眼，
## 真正开新局时才在 start_run() 里 reset。
func go_to_main_menu() -> void:
	goto(Screen.MAIN_MENU)


func _on_station_cleared(_station_index: int) -> void:
	# 结算数值由 P2 在发信号前算好，这里一个数都不碰；
	# 结算面板自己去读 GameState。
	last_result_clear = true
	# 在这一刻把「是不是最后一关」定死（理由见 last_result_final 的声明注释）。
	last_result_final = _is_final_station()
	goto(Screen.RESULT)


func _on_station_failed(_station_index: int) -> void:
	last_result_clear = false
	# 失败不可能是通关，显式清掉：否则上一轮通关留下的 true 会让失败面板
	# 显示成「通关」，玩家会以为输了也算过。
	last_result_final = false
	goto(Screen.RESULT)


## 商店关门 = 玩家买完了，进下一关。
##
## station_index 的 +1 不在这里做——settlement.gd:101 的 _on_shop_closed()
## 已经调了 advance_to_next_station()，这里再加一次就会双推、直接跳关。
##
## 但正因为 +1 在别处做，"谁先执行"就有讲究：这条信号有 Settlement 与 Flow
## 两个接收者，autoload 顺序里 Flow 在 Settlement 前面，同步处理会是
## 「先 goto(BATTLE)（关号还是旧的）→ 再 +1」——进战斗时读到的关号是上一关。
## 所以 _ready() 里用 CONNECT_DEFERRED 接这条信号：
## 等 Settlement 同步handler跑完、关号已经 +1 之后，这里才切场景。
func _on_shop_closed() -> void:
	# 已经没有「下一关」了 —— 这是最后一关的商店。
	#
	# 为什么必须先判一次再 goto(BATTLE)：
	# advance_to_next_station() 在最后一关返回 false 且**不推进关号**，
	# 但这里原来无条件 goto(BATTLE)，于是玩家打通最后一关、买完东西出来，
	# 又被送回同一关，反复打最后一关，永远看不到通关。
	# 用 last_result_final 而不是重算 _is_final_station()：如果前面已经推进到
	# 范围外，重算会得到相反答案（理由见 last_result_final 的声明注释）。
	if last_result_final:
		# 通关不是「失败」也不是「赢了接着打」：本轮到此结束，进滚动字幕。
		# 字幕自己给出口（重新开始 / 退出），不再直接甩回主菜单——
		# 直接回主菜单等于把「你通关了」这句话吞掉，玩家还没缓过来就到菜单了。
		last_result_clear = true
		last_result_final = false
		goto(Screen.CREDITS)
		return
	# 走 _enter_station() 而不是 goto(BATTLE)：下一关也要先看战前情报。
	# 这时候 Settlement 已经把关号 +1 了（deferred 的意义就在这里），
	# begin_current_station() 会拿新关号去取新一关的基地点数。
	_enter_station()


## 结算面板上玩家点了主按钮。参数由面板按胜负填好：
##   true  → 本关胜利，去商店（商店关掉后 shop_closed 会把流程带回战斗）
##   false → 本关失败，按 plan v2.0「一次失败结束本轮挑战」整局从头
##
## 为什么决策放在这里而不是面板里：面板只知道「我是赢是输」，
## 而「输了要回选牌组、赢了要去商店、通关了回主菜单」是流程规则，属于本文件。
## 面板只负责显示和发信号，规则一变只改这里。
func continue_from_result(go_to_shop: bool) -> void:
	# 最后一关赢了就先判这一条：这时候没有「下一关」，商店开了也没处花，
	# 直接进滚动字幕收尾。放在 go_to_shop 之前判，是免得面板调错参数时又绕一圈商店。
	if last_result_final:
		last_result_final = false
		goto(Screen.CREDITS)
		return
	if go_to_shop:
		goto(Screen.SHOP)
	else:
		restart_run()


# ---------------------------------------------------------------- 设置


## 把用户设置节点挂到 Flow 下。纯脚本节点，用 load(脚本).new()。
## 用运行期 load 而不是 preload：preload 是编译期解析，脚本一旦被
## 别的分支改名，整个 flow.gd 会连编译都过不去——而设置缺失只是「音量调不了」，
## 不值得用整个游戏起不来去换。
func _create_settings() -> void:
	if not ResourceLoader.exists(SETTINGS_SCRIPT):
		# 缺节点不阻断启动：游戏照常玩，只是音量回到默认且改不了。
		push_error("Flow: 设置节点缺失 %s，音量将无法调整" % SETTINGS_SCRIPT)
		return
	var script := load(SETTINGS_SCRIPT)
	if script == null:
		push_error("Flow: 设置节点加载失败 %s" % SETTINGS_SCRIPT)
		return
	_settings = script.new()
	if _settings == null:
		push_error("Flow: 设置节点实例化失败 %s" % SETTINGS_SCRIPT)
		return
	_settings.name = "Settings"
	add_child(_settings)


## 把设置面板挂到 Flow 下，让它跨场景存在、且全项目只有一份。
func _create_settings_panel() -> void:
	if not ResourceLoader.exists(SETTINGS_PANEL_SCENE):
		# 缺面板不阻断启动：只是主菜单的「设置」按钮点了没反应。
		push_error("Flow: 设置面板缺失 %s，设置界面将无法打开" % SETTINGS_PANEL_SCENE)
		return
	var scene := load(SETTINGS_PANEL_SCENE) as PackedScene
	if scene == null:
		push_error("Flow: 设置面板加载失败 %s" % SETTINGS_PANEL_SCENE)
		return
	_settings_panel = scene.instantiate()
	add_child(_settings_panel)


## 取用户设置节点（音量值 / 存盘）。拿不到返回 null，调用方先判空。
func get_settings():
	return _settings


## 取设置面板。给主菜单与暂停面板两个入口用。
func get_settings_panel():
	return _settings_panel


## 打开设置面板。return_focus 是「关掉之后焦点回哪里」：
## 从主菜单进就传那个按钮，从暂停面板进就传「设置」按钮。
##
## 两个入口都走这一个方法，而不是各自实例化一份面板：
## 面板是 ALWAYS 的、全项目一份就够，两份会让 ESC 的优先级没法在一处判断。
func open_settings(return_focus: Control = null) -> void:
	if _settings_panel == null:
		# 拿不到面板时不要说「什么都没发生」，玩家会以为按钮坏了。
		push_error("Flow: 设置面板不可用，open_settings() 被忽略")
		return
	if _settings_panel.has_method("open"):
		_settings_panel.open(return_focus)
	else:
		push_error("Flow: 设置面板没有 open()，无法打开设置")


## 设置面板是不是开着。暂停面板的 ESC 守卫要问这一句：
## 设置开着时按 ESC 该只关设置，不该顺手把游戏也恢复起来。
func is_settings_open() -> bool:
	if _settings_panel == null:
		return false
	if not _settings_panel.has_method("is_open"):
		return false
	return _settings_panel.is_open()


var _quitting := false
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST: quit_game()

func quit_game() -> void:
	if _quitting: return
	_quitting = true
	get_tree().paused = false
	Audio.shutdown()
	# Let the audio thread release its playback handles before engine teardown.
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()
