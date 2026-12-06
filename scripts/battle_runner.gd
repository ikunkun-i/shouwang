extends Node2D
## 正式战斗装配器（P3）。
##
## 为什么有这个文件：
##   P1 的 scenes/battle/tests/local_runner.gd 是「独立验收装配器」，
##   它在文件头与 scenes/battle/tests/README.txt 里都写明：
##     「仅P1独立验收装配器，不是P3正式HUD/流程」「P3可替换local_runner.gd装配器」。
##   所以正式战斗由本文件接管装配，P1 的塔/敌/航路/波次脚本一行都不改。
##   local_runner.gd 保留原样，battle_level_2.tscn 与 F6 测试仍走它。
##
## 本文件只做「接线」，不实现任何战斗规则：
##   塔怎么打、敌人怎么走、波次怎么放，全部在 P1 的脚本里；
##   扣费退款全部在 P2 的 Fee / BuildEconomyBridge 里；
##   战斗事实 → SignalBus 的翻译在 P2 的 CombatFactsBridge 里（本文件只挂它）。
##
## 三条硬约束（违反哪条都会让别的域出现难查的 bug）：
##   1. 不改 GameState 的任何字段——只有 P2 能写。这里只读。
##   2. 不新增、不改 SignalBus 的信号签名，只 emit 已有的。
##   3. 不订阅自己的信号做判断，只在事实到达时翻译一次。
##
## 为什么事实转发用 P2 的 CombatFactsBridge 而不是本文件自己写（2026-12-04 改）：
##   我原先在这里手写了一套 facts → SignalBus 的翻译，逻辑与 P2 后来补的
##   scripts/economy/combat_facts_bridge.gd 完全重复。两边都挂会**把每条事实发两遍**，
##   后果是击杀奖励翻倍、HUD 数字跳两次——这种重复不会报错，只会让经济悄悄崩掉。
##   现在只挂 P2 那一个，本文件只补 P2 桥接管不到的东西（死亡音要按敌型分、
##   见 _on_combat_events_changed）。

## 不再自己写死「P1 做好了几关」。
## 原先这里是 `const READY_STATIONS_HINT := 3`，P1 补一张图就得记着改两个文件；
## 现在问 `scripts/battle_level_table.gd` 的 `ready_count()`（它按场景文件在不在现场探测）。
## 装配器与转接层各存一份关数，迟早会出现「表说 4 关、装配器说 3 关」。
const LEVEL_TABLE_FOR_COUNT := "res://scripts/battle_level_table.gd"

const HUD_SCENE := "res://scenes/ui/hud/hud.tscn"
const BUILD_BRIDGE := "res://scripts/economy/build_economy_bridge.gd"
## P2 的「战斗事实 → 信号总线」适配器。P1 的 CombatEvents 只有一个 forward_fact 槽，
## 谁占住它就是谁转发，所以本文件不能自己也挂一条。
const FACTS_BRIDGE := "res://scripts/economy/combat_facts_bridge.gd"
const GUIDE_SCENE := "res://scenes/ui/guide/tutorial_overlay.tscn"
const GUIDE_SCRIPT := "res://scripts/ui/guide/tutorial_overlay.gd"
## 关卡内容表（P3 自己的文件）。第 N 站用哪张航路、哪组波次、基地摆在哪、战场怎么缩放，
## 全部写在那张表里，本文件只照着装。表在 scripts/battle_level_table.gd。
const LEVEL_TABLE := "res://scripts/battle_level_table.gd"
## 三关地面底图槽位映射；美术后续替换同名 PNG 即可，无需改本装配器。
const GROUND_TEXTURES := preload("res://scenes/battle/track/art/ground_textures.gd")

## 没有关卡表、或表里那一站没写波次时的兜底波次。
## 保留 @export 是因为将来可能有独立场景想自己指定波次（P1 的测试场景就是这么做的），
## 有表的时候以表为准，这里只是最后一层保险。
@export var wave_resources: Array[WaveData] = [
	preload("res://scripts/data/test_wave_01.tres"),
	preload("res://scripts/data/test_wave_02.tres"),
	preload("res://scripts/data/test_wave_03.tres")]

## 是否用 P1 的美术版航路（`battle_level_N_art.tscn` / `level_i_1_N_art.tscn`）。
## P1 为三关各准备了一份美术版，白模与美术版在玩法上等价（他们的 art_equivalence_test 验过）。
## 做成 @export 而不是读配置：这是「这一版发给谁看」的取舍，不是数据。
@export var with_art := true

## 投影表现层里「塔位高台」相对地面的抬升量。
## 数值来自 P1 的 `scenes/battle/track/latest_map_view.gd:14` 的 `const HEIGHT := 12.0`。
## 常量不能被 get() 读到，所以这里抄一份——**只有高亮框的位置依赖它**，
## 塔位、判定、点击全都不依赖。P1 改了这个数，高亮会上下偏 12×缩放 像素（约 13 像素）。
const MAP_VIEW_SLOT_LIFT := 12.0

@onready var battlefield: Node2D = $Battlefield
## 航路不再用 @onready 绑定：第 2 站以后要走不同的航路场景，
## 装配的第一步就是把它换掉，换完再赋给这个变量（见 _install_level）。
## @onready 在 _ready() 之前就赋值，那时拿到的是场景里写死的 level_i_1_1。
var track: BattleTrack = null
@onready var build: BuildSystem = $BuildSystem
## 谁在推进这一关，也是运行期决定的：普通关用场景里那个 WaveDirector，
## Boss 关换成 P1 的 BossDirector（见 _install_director）。
## 只有 @onready 的话，Boss 关换完节点这个变量还指着被释放的旧对象，
## 症状是「按空格没反应」或「踩已释放对象」，而错误行号落在 P1 的文件里。
var director: WaveDirector = null

## 本关内容（_install_level 的返回）。留一份给 HUD 与提示文案用：
## 「这一关是不是 Boss 战」要问它，而不是回头再查一次表。
var _level: Dictionary = {}

## 投影表现层（P1 的 `latest_map_view.gd` / `level4_view.gd`）的实例。
## 为空 = 场景里那套俯视表现，鼠标直接用 Battlefield 的局部坐标；
## 非空 = 整张地图被一个仿射投影斜过来画，**鼠标必须先逆投影**再去找塔位。
## 为什么必须成对改：P1 那层自己写着「地面、平台、占位单位共用投影；点击先逆投影」，
## 意思是「画出来的位置」和「逻辑坐标」不再相等。只挂层不改点击，
## 玩家看着格子点下去会落到隔壁；只改点击不挂层，又会在正常视角下算错。
var _map_view: Node2D = null

## P1 表现层里的调试信息（关卡名、按键说明、底部提示条）开关。
## 那一层用 `battle.get("clean_view") != true` 判断要不要画，而正式界面有自己的 HUD，
## 两套提示叠在一起会互相盖住，所以接上表现层时置 true。
var clean_view := false

## 战斗事实的中转站。P1 的 CombatEvents 支持外挂一个 Callable（forward_fact），
## 这个槽由 P2 的 CombatFactsBridge 占住（见 _attach_facts_bridge），
## 本文件只是把同一份 CombatEvents 交给 P1 与 P2，不再自己转发。
var events := CombatEvents.new()

## CombatFactsBridge 的实例同样必须一直有人引用（理由同 _economy）：
## RefCounted 被回收后 forward_fact 的 Callable 会失效，
## 症状是「战斗照常打，但击杀不给钱、胜负没反应」，没有任何报错。
var _facts_bridge: RefCounted = null

## BuildEconomyBridge 的实例必须一直有人引用：RefCounted 一旦没人持有，
## Callable 会失效，建塔就变成「不扣费」——这种失败是静默的，非常难查。
var _economy: RefCounted = null

var _hud: CanvasLayer = null
var _card_bar: Control = null
var _feedback = null
var _guide: CanvasLayer = null

## 布置阶段最多等这么久，玩家一直不按空格就自动开战。
## 为什么要有它：布置阶段没有任何倒计时时，玩家会一直点塔、以为游戏卡住了；
## 从进入战斗界面起计 30 秒；引导不额外延长布置阶段。
## 改成别处只需动这一行：_auto_start_left 与 HUD 文案都从这里取。
const AUTO_START_SECONDS := 30.0
## 距离自动开战还剩多少秒。只在 _auto_start_armed 为真时递减。
var _auto_start_left := AUTO_START_SECONDS
## 是否还在等玩家按空格。按下空格、开战、战斗结束三种情况都会关掉它。
var _auto_start_armed := false
## 上一次推给 HUD 的整秒数。只有它变了才刷新文字，
## 否则每帧都写一遍 Label 会触发重排，白耗。
var _auto_start_shown := -1

## 当前玩家在塔牌栏选中的塔型；空 StringName 表示没选。
var _pending_tower: StringName = &""
## 这一次建造该消耗哪张塔牌；空 = 走普通建造、扣费用。
## 由塔牌栏的 build_mode_changed 决定（有牌且开关打开才非空），
## 装配器自己不判断——「哪张牌付」是界面的事，「这张牌能不能付」是 P2 的事。
var _pending_card: StringName = &""
var _finished := false
var skills: BattleSkills
var _skill_bar: CanvasLayer

## 上一次采样时每座塔的 muzzle 闪光值、每个敌人的受击闪光值，键是实例 id。
## 只用来判断「这一帧是不是刚好开火 / 刚好挨打」，见 _pulse_combat_sounds。
var _tower_flash_seen: Dictionary = {}
var _enemy_flash_seen: Dictionary = {}

## 已经发生但还没在采样里对应上的拆塔次数。
## tower_sold 先发、塔随后 queue_free，而采样要到下一帧才发现它不见了。
## 记个数就能把「自己拆掉」和「被敌人打爆」分开——两者是不同的音：
## 拆塔已经有 tower_sold → SFX-BUILD-06，采样这边不能再补一条 SFX-CBT-04。
var _sold_pending: int = 0

## 每个敌人上一次采样时「有没有被塔挡住」，键是实例 id。
## 只用来抓「没被挡 → 被挡」这一下上升沿，也就是敌人撞上阻挡塔的瞬间。
var _enemy_blocked_seen: Dictionary = {}

## 「本波已经清空、还没开始下一波」这件事是持续几秒的状态，
## 而音效只能在那几秒里响一次，所以用一个锁存把「一直成立」变成「刚成立」。
var _wave_clear_latch := false

## 已经见过的隐身敌实例 id。隐身是出生即定的静态属性，没有上升沿，
## 只能靠「以前没见过这个实例」来判第一次上场。
var _stealth_seen: Dictionary = {}

## 这一波的「最后一波预警」是否已经响过。换波时随 _wave_clear_latch 一起复位。
var _last_wave_warned := false


func _ready() -> void:
	# 0. 先按当前关号把这一关的内容装进来：换航路、挪基地、定波次。
	#    必须在 P1 的依赖注入之前做——build.track 与 director.track
	#    都要拿到**换完之后**的那一份，否则会把旧的 level_i_1_1 塞进去。
	var level := _install_level()
	_level = level

	# 0.5 决定这一关由谁推进：普通关是 WaveDirector，Boss 关是 P1 的 BossDirector。
	#     必须排在依赖注入之前——下面 build/director 的槽都要赋给**换完之后**的那个对象。
	_install_director(level)

	# 1. P1 的依赖注入槽（顺序与 P1 自己的 local_runner 保持一致，便于对照排查）
	build.track = track
	build.tower_parent = battlefield
	build.enemy_source = director.live_enemies
	build.events = events

	director.track = track
	director.enemy_parent = battlefield
	director.tower_source = build.live_towers
	director.events = events
	director.on_finished = _on_battle_finished

	# Boss 关只启用第 1 座基地。P1 的 BossDirector.start() 里有
	# `assert(bases.size() == 1)`，多塞一个会在按空格的瞬间断言失败、整局停住；
	# 而 Boss 关的地图本来也只有左上一个基地，其余两个留在场上只会显示成
	# 「打不掉的空基地」，玩家会以为自己漏了什么。
	var boss_encounter := _is_boss_encounter()
	var base_limit := 1 if boss_encounter else 3
	for id in range(1, 4):
		var node := battlefield.get_node_or_null("基地%d" % id)
		if node == null:
			push_error("BattleRunner: 场景缺少 基地%d 节点，基地失守判定会失效" % id)
			continue
		var base := node as BattleBase
		if id > base_limit:
			# 不 append 进 director.bases、也不接 on_lost：它既不会被扣点，
			# 也不会参与「所有基地失守才失败」的判定。
			base.visible = false
			base.set_process(false)
			continue
		base.visible = true
		base.events = events
		base.on_lost = director.base_destroyed
		# 点数口径交给 P2 的配置（P1 交接文档写明「按 P2 配置 configure_points」）。
		# 不启用点数模式的话，基地仍是 P1 测试期的 100 血 / 漏怪 25 ——
		# 也就是漏 4 个敌人才算失守一次，比策划口径松 4 倍，而且 HUD 上的
		# 「基地 X / Y」会一直停在一个很大的数上，看起来像坏了。
		_configure_base_points(base, id)
		director.bases.append(base)

	director.waves = _waves_of(level)

	# 2. 经济适配器：接上之后 try_build 才会真的扣费、try_sell 才会真的退款。
	#    不接的后果不是报错，而是「建塔免费」——所以失败必须喊出来。
	_attach_economy()

	# 3. 战斗事实 → 冻结信号。用 P2 的 CombatFactsBridge，不再自己翻译（理由见文件头）。
	_attach_facts_bridge()

	# 3.5 拆塔与打爆要分开：P1 的 try_sell 和 take_damage 都会把塔从 live_towers 里
	#     立刻摘掉，采样那边单看「塔没了」分辨不出是哪种。tower_sold 是已有的冻结信号
	#     （P2 的桥转发），订阅它只是为了记账，不 emit、不改签名。
	SignalBus.tower_sold.connect(_on_tower_sold_for_sound)

	# 4. 建造判定结果 → 塔位高亮
	build.placement_result.changed.connect(_on_placement_result)

	# 5. 界面
	_spawn_hud()
	_bind_card_bar()
	skills = BattleSkills.new()
	skills.build = build
	skills.enemy_source = director.live_enemies
	add_child(skills)
	_skill_bar = load("res://scripts/ui/hud/skill_hand_bar.gd").new()
	_skill_bar.battle = self
	add_child(_skill_bar)

	# 6. 提示怎么开始。Boss 关不是「第 1 波」，说了玩家会以为还有更多波。
	var hint := "按 空格 开战：Boss 会从地图右侧进入，守住左上基地" if _is_boss_encounter() else "按 空格 开始第 1 波"
	_poke_feedback(hint, Color(0.98, 0.86, 0.55, 1.0))
	set_process_unhandled_input(true)

	# 6.1 60 秒不开就自动开战。
	# 为什么放在装配器而不是 P1 的 wave_director：开波的**触发时机**是我的流程问题
	# （玩家在布置阶段待多久），波次内部的出场顺序、间隔、放怪才是 P1 的。P1 的
	# director.start() 本来就允许随时调用，我不需要他改任何东西。
	_arm_auto_start()

	# 6.5 战斗内的「开火 / 受击 / 塔被打掉」三音。
	# P1 的 scripts/tower.gd 与 scripts/enemy.gd 只设了一个闪光计时（tower.flash、
	# enemy.hit_flash），既没有信号也不发 CombatEvents 事实，而这两个文件归 P1、我不能改。
	# 所以只能在装配器里各帧读一次这两个**只读**的公开变量，靠「值变大了」判断
	# 「这一帧刚开火 / 刚挨打」。读变量不动 P1 的任何逻辑，也不需要 P1 改代码。
	# 若将来 P1 愿意加 tower_fired / enemy_hit 事实，把这一段删掉换成订阅即可。
	set_process(true)

	# 7. 首关引导：只在玩家第一次开战时弹一次。
	# 放在最后，因为引导里的高亮框要按 HUD 与塔牌栏的真实位置画，
	# 那两个节点必须先存在、且已经完成一次布局。
	await get_tree().process_frame
	# 等这一帧的期间本场景可能已经被换掉了（例如探针在同一帧里连跳两个界面）。
	# 那时 add_child() 挂上去的引导层不在树里，@onready 一律为 null，
	# 下一步 _refresh() 就会拿 null 的 Label 赋值而报错。
	# 所以先确认自己还在树上、也没有排队等待释放。
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_spawn_guide()


func _exit_tree() -> void:
	# 离开战斗时把高亮清掉：这一层挂在 Flow 上，不属于本场景，不会自己消失。
	if _feedback != null and is_instance_valid(_feedback):
		_feedback.clear_highlight()


# ============================================================
# 装配：关卡内容（航路 / 基地位置 / 战场缩放 / 波次）
# ============================================================

## 按当前关号把这一关的内容装进来，返回表里那一站的字典（拿不到时返回空字典）。
##
## 为什么在 _ready() 里换、而不是做 5 个战斗场景：
##   5 个场景意味着 5 份装配副本，改一处装配逻辑要改 5 遍；
##   而且 Flow 得按关号挑场景，关号与场景的对应关系又多一张表。
##   一个场景 + 一张内容表，改内容只动表，装配逻辑只有这一份。
##
## 换航路的做法是「先删旧节点、再挂新的」：
##   P1 的 BattleTrack 是 Node2D，在 _ready() 里把 routes / slots 一次算好，
##   运行期改它的 routes 数组会留下一堆过期的 Marker2D 塔位节点，
##   而塔位序号（Marker2D 的「塔位N」）是 P1 那边按标识检索的依据。
##   删掉整棵子树再实例化新的，两边都干净。
func _install_level() -> Dictionary:
	var level := _lookup_level()
	if level.is_empty():
		# 取不到内容（P1 没有这一关 / 内容源缺失）：保持场景里写死的那一份，让战斗还能打。
		# 这不是「静默降级」——_lookup_level() 已经 push_error 过具体原因；
		# 这里再补一句给玩家看得懂的话，否则第 4 站会看起来和第 3 站一模一样。
		track = battlefield.get_node_or_null("航路") as BattleTrack
		if track == null:
			push_error("BattleRunner: 场景里没有 航路 节点，本关无法建塔")
		if GameState.station_index >= _ready_station_count():
			push_warning("BattleRunner: 第 %d 站没有专属关卡，暂时复用场景里这张图。玩家会觉得「这关我打过」。" % (GameState.station_index + 1))
		return {}

	if not _replace_track(level.get("track_scene")):
		# 新航路挂不上时，退回场景原来那张图继续打，至少不卡死。
		track = battlefield.get_node_or_null("航路") as BattleTrack
		if track == null:
			push_error("BattleRunner: 航路替换失败且场景里也没有 航路 节点，本关无法建塔")
		return {}

	_apply_field_transform(level)
	_place_bases(level)
	# 表现层排在最后挂：它要读 track.slots 算投影，航路必须已经是换完的那一份。
	_mount_map_view(level)

	print("[BattleRunner] 本关内容：第 %d 站 · %s" % [
			int(level.get("index", 0)) + 1,
			String(level.get("label", "?"))])
	return level


## P1 目前做好的关卡数。问转接层，不在装配器里另存一份。
## 拿不到转接层时返回 0：那样「第 N 站没有专属关卡」这句话会照常报出来，
## 比默认一个 3 更诚实——默认 3 会让第 4 站静默地当作「有内容」。
func _ready_station_count() -> int:
	var script := load(LEVEL_TABLE_FOR_COUNT) as GDScript
	if script == null:
		return 0
	return int(script.call("ready_count"))


# ============================================================
# 装配：谁在推进这一关（普通波次 / Boss）
# ============================================================

## 这一关是不是 Boss 战。判定只看关卡内容里的 `encounter_type`，
## 不看关号——关号是 P2 的配置，将来 Boss 挪到第 5 站也不用改这里。
func _is_boss_encounter() -> bool:
	return String(_level.get("encounter_type", "")) == "boss"


## 按 encounter_type 决定用哪个 director，必要时把场景里的 WaveDirector 换掉。
##
## 为什么不在 battle_formal.tscn 里直接放一个 BossDirector：
##   一个场景要同时服务普通关与 Boss 关。放两个节点、按关隐藏，
##   等于让「哪个节点在跑」变成需要同步的第二份状态；而换节点是**一次性**的，
##   换完之后 director 变量就只指着一个活着的对象，不存在「两个都在跑」。
##
## 为什么 BossDirector 用 P1 给的 `director_script` 现场 new 而不是 preload：
##   P1 在 boss_level() 里已经把脚本作为资源给出来了，
##   它换实现时我这边不用改；写死路径就等于把 P1 的文件名抄进了 P3 的代码。
func _install_director(level: Dictionary) -> void:
	director = get_node_or_null("WaveDirector") as WaveDirector
	if director == null:
		# 场景里没有 WaveDirector 时仍然要有一个能跑的，否则下面每一行注入都会崩。
		director = WaveDirector.new()
		director.name = "WaveDirector"
		add_child(director)
	if not _is_boss_encounter():
		return

	var boss_script := level.get("director_script") as GDScript
	if boss_script == null:
		push_error("BattleRunner: 本关是 Boss 战，但关卡内容里没有 director_script，退回普通波次推进（Boss 不会出场）")
		return
	var boss: WaveDirector = boss_script.new() as WaveDirector
	if boss == null:
		push_error("BattleRunner: %s 不是 WaveDirector 的子类，Boss 战退回普通波次推进" % boss_script.resource_path)
		return

	# BossDirector 的数值来自 P1 的 boss_config（`scripts/data/level4_boss.tres`）。
	# 拿不到就用它自己的默认 BossData：能打但数值是占位值，比直接不刷 Boss 好。
	var tuning = level.get("boss_config")
	if tuning != null and boss.get("tuning") != null:
		boss.set("tuning", tuning)

	boss.name = "BossDirector"
	add_child(boss)
	# 旧的那个从树上摘掉并释放：留着它 $WaveDirector 仍能被取到，
	# 将来有人按名字找 director 会拿到那个不跑的。
	var old := get_node_or_null("WaveDirector")
	if old != null:
		remove_child(old)
		old.queue_free()
	director = boss
	print("[BattleRunner] 本关是 Boss 战，推进器换成 %s" % boss_script.resource_path)


## 给一个基地启用点数模式，点数取 P2 的配置。
##
## 为什么在这里读而不是在 base.gd 里读：base.gd 归 P1，它的注释明写
## 「不读取或写入 GameState.base_points」「点数必须来自 P2 配置，不在 P1 另设经济值」。
## 装配器是唯一同时见得到 P1 节点与 P2 配置的地方，所以这一句必须落在这里。
##
## 读不到配置时**不启用**点数模式（保持 P1 的 100 血测试口径）并报出来：
## 与其猜一个点数，不如让控制台明确说「经济配置没读到，基地血量是测试值」。
func _configure_base_points(base: BattleBase, id: int) -> void:
	var level_script := load("res://scripts/data/level_content.gd") as GDScript
	if level_script == null:
		push_error("BattleRunner: 读不到 LevelContent，基地%d 保持测试血量 100（应按点数）" % id)
		return
	var points: int = int(level_script.configured_base_points())
	if points <= 0:
		push_error("BattleRunner: P2 的 data/economy.json 没有有效的 base_points_per_base，基地%d 保持测试血量 100" % id)
		return
	base.configure_points(points)

##
## 关号来源是 GameState.station_index（P3 只读，P2 推进）——
## 不自己维护一份「打到第几关」，那会和结算推进的关号各走各的。
func _lookup_level() -> Dictionary:
	if not ResourceLoader.exists(LEVEL_TABLE):
		push_error("BattleRunner: 找不到关卡内容转接层 %s，本关沿用场景里写死的那张图" % LEVEL_TABLE)
		return {}
	var script := load(LEVEL_TABLE) as GDScript
	if script == null:
		push_error("BattleRunner: %s 不是 GDScript，本关沿用场景里写死的那张图" % LEVEL_TABLE)
		return {}
	var entry: Dictionary = script.entry_for(GameState.station_index, with_art)
	if entry.is_empty():
		# entry_for 自己已经把「P1 只做了几关、P2 配了几站」报清楚了，这里不重复报。
		return {}
	return entry


## 把战场下的旧「航路」换成关卡内容指定的那一份，成功返回 true。
##
## 直接 instantiate 传进来的 PackedScene，而不是按路径再 load 一次：
## 路径只在 resource_path 为空时用来报错，多一次 load 反而会掩盖「资源已加载但路径被改」。
##
## 命名保持「航路」不变：一是与 P1 各关卡场景一致，二是将来若有别人按
## `$Battlefield/航路` 取节点（P1 的 local_runner 就是这么取的），换个名字就断了。
## 名字撞车不存在——旧的先 remove_child + queue_free，新的才 add_child。
func _replace_track(packed: Variant) -> bool:
	var scene := packed as PackedScene
	if scene == null:
		push_error("BattleRunner: 关卡内容里没有可实例化的航路场景（P1 可能改了字段名）")
		return false
	var fresh := scene.instantiate()
	if not fresh is BattleTrack:
		push_error("BattleRunner: 航路场景 %s 的根节点不是 BattleTrack，换不了航路" % scene.resource_path)
		fresh.queue_free()
		return false

	var old := battlefield.get_node_or_null("航路")
	if old != null:
		battlefield.remove_child(old)
		old.queue_free()
	fresh.name = "航路"
	battlefield.add_child(fresh)
	# 用 add_child 之后立刻取的这一份，而不是 get_node()：
	# 同一帧里旧节点还没真正释放，按名字取有可能拿到正在等待释放的那个。
	track = fresh as BattleTrack
	return true


## 战场的位移与缩放。P1 每张图的原点、尺寸都不同，全在 LevelContent 里，
## 这里照抄 Transform2D，不自己算——缩放会改变「一格多少像素」，
## 进而影响悬停吸附半径与高亮框的屏幕尺寸（见 _snap_slot 与 _show_slot）。
func _apply_field_transform(level: Dictionary) -> void:
	var transform: Transform2D = level.get("transform", battlefield.transform)
	battlefield.transform = transform


## 把场景里那三个「基地N」挪到关卡内容给的位置上。
##
## 基地是场景里的固定节点（不是每关新建），因为 base.gd 的 health / on_lost
## 都由装配器在 _ready() 里注入，新建一个反而要重复注入一遍。
## 数量对不上时按少的来并警告：宁可基地少一个能打，也不要因为内容里多写一个而崩。
func _place_bases(level: Dictionary) -> void:
	var spots: Array = level.get("bases", [])
	# Boss 关只启用第一座基地（见 _ready 里的 base_limit），
	# 场景里另外两个是有意关掉的，不该被当成「数量对不上」报出来。
	var boss_level := String(level.get("encounter_type", "")) == "boss"
	var in_scene := 1 if boss_level else 0
	if not boss_level:
		for id in range(1, 4):
			if battlefield.get_node_or_null("基地%d" % id) != null:
				in_scene += 1
	if spots.size() != in_scene:
		push_warning("BattleRunner: 关卡内容写了 %d 个基地，场景里有 %d 个，按少的来" % [spots.size(), in_scene])
	for index in range(mini(spots.size(), in_scene)):
		var node := battlefield.get_node_or_null("基地%d" % (index + 1)) as BattleBase
		if node == null:
			continue
		node.position = spots[index]


# ============================================================
# 装配：投影表现层（画一套斜视地图，点击要逆投影）
# ============================================================

## 挂上 P1 的投影表现层。
##
## 只在 `with_art` 打开、且关卡内容给了 `presentation_script` 时挂；
## 其余情况什么都不做，`_map_view` 保持 null，后面的鼠标换算走原来那条路。
##
## 挂上之后必须把 `battlefield` 整个藏起来：那一层自己画地面、路面、塔位、
## 基地、塔、敌人（见 latest_map_view.gd 的 _draw），而 P1 的原生节点也在画自己。
## 不藏就会同一座塔画两遍——一次在塔位坐标上，一次在投影后的位置，
## 看起来像「每座塔都有个影子分身在别处」。
func _mount_map_view(level: Dictionary) -> void:
	if _map_view != null and is_instance_valid(_map_view):
		_map_view.queue_free()
		_map_view = null
	if not with_art:
		return
	var script: Variant = level.get("presentation_script")
	if script == null:
		# 这一关 P1 没给表现层（比如只有白模）。不是错误：退回俯视表现即可。
		return

	var view := script.new() as Node2D
	if view == null:
		push_error("BattleRunner: presentation_script 不是能实例化的 Node2D，本关退回俯视表现")
		return
	# 那一层的契约：battle 指向装配器自己（它按 battle.track / battle.build /
	# battle.director 取数据画），station 决定用哪张地面图、哪套塔位配色。
	view.set("battle", self)
	view.set("station", int(level.get("index", GameState.station_index)))
	add_child(view)
	battlefield.hide()
	# prepare() 会按 track.slots 与全部航路点算投影；早算晚算结果一样，
	# 但先算一次能让第一帧就画对，不必等第一次 project() 才懒初始化。
	view.call("prepare")
	_map_view = view
	# 正式界面有自己的 HUD；表现层那套调试文字（关卡名、按键条）必须关掉。
	clean_view = true


## 把一次鼠标事件换算成「逻辑坐标」，也就是 track.slots 所在的坐标系。
##
## 这是全局唯一一处做这个换算的地方：悬停预览和真正点击都调它，
## 两边的换算一旦写成两份，就会出现「预览亮在这一格、点下去建在隔壁」。
func _mouse_logic_point(event: InputEvent) -> Vector2:
	if _map_view != null and is_instance_valid(_map_view):
		# 投影视角：event.position 是屏幕像素，pick_point() 先逆投影回逻辑坐标，
		# 再单独处理「高台顶面」——高台画出来比地面高 12 单位，
		# 点在顶面上时逆投影得到的是地面上的另一个点，需要按可见顶面重新命中。
		return _map_view.call(&"pick_point", event.position)
	# 俯视视角：把事件里的视口坐标换回 Battlefield 的局部坐标（它自己有缩放和位移）。
	# 这里用 event.position 而不是 get_local_mouse_position()：真实鼠标下两者等价，
	# 但事件坐标是「玩家真正点下去的那一点」，不受光标与事件之间的时序影响，
	# 合成事件（自动检查、录像回放）也能走同一条路——P1 自己的 art_runner 同样用 event.position。
	return battlefield.to_local(event.position)


## 关卡内容里的波次，直接交 WaveDirector。
##
## 不再按路径 load：LevelContent 返回的就是 Array[WaveData]（它从模板场景的
## wave_resources 里读出来的），再绕一遍路径只会多一次可能失败的加载。
## 空数组时退回 @export 的兜底波次——否则 director 会「一开打就胜利」。
func _waves_of(level: Dictionary) -> Array[WaveData]:
	# Boss 关的波次表**本来就是空的**（P1 的 boss_level() 里 `"waves": []`），
	# 因为 BossDirector 重写了 start()，不靠波次表放怪。
	# 这里若照普通关那条「空就退回兜底波次」的路走，
	# 会把 test_wave_01~03 塞给 BossDirector，虽然它不看，
	# 但 HUD 会显示「第 1 波 / 共 3 波」——玩家会以为这是个三波关，
	# 打完却直接跳结算，看成「波次没播完就结束了」。
	# 所以 Boss 关在这里就要停：返回空，让 HUD 显示成 Boss 战。
	if String(level.get("encounter_type", "")) == "boss":
		return []
	var result: Array[WaveData] = []
	var given: Array = level.get("waves", [])
	for item in given:
		var wave := item as WaveData
		if wave == null:
			push_warning("BattleRunner: 关卡内容里有一个波次不是 WaveData，已跳过")
			continue
		result.append(wave)
	if result.is_empty():
		push_error("BattleRunner: 本关没有可用波次，退回场景默认波次（否则会一开打就胜利）")
		return wave_resources.duplicate()
	return result


# ============================================================
# 战斗内的动作音（开火 / 受击 / 塔被摧毁）
# ============================================================
#
# 为什么用每帧采样、而不是订阅事实：
#   P1 的 BattleTower 与 BattleEnemy 各自只维护一个闪光倒计时
#     scripts/tower.gd:14        var flash := 0.0     （attack_target 里置 0.14）
#     scripts/enemy.gd:17        var hit_flash := 0.0 （take_damage 里置 0.1）
#   除此之外没有任何信号、也不往 CombatEvents 发「开火」「受击」事实。
#   这三个脚本都归 P1，我不能改。而这两个变量都是公开的、只读的——
#   每帧读一次不会影响 P1 的任何判定，是最小侵入的接法。
#
# 为什么靠「值变大」判断：
#   闪光值是每帧递减的，只有在被重新赋值的那一刻才变大。
#   所以「这一帧的值 > 上一帧记下的值」等价于「这一帧刚开火 / 刚挨打」。
#   反过来若判「值 > 0」，一次开火会连响 8 帧（0.14 秒 / 每帧 0.016）。
#
# 为什么每座塔、每个敌人各记一份：
#   同一个值放全局，两座塔同时开火时第二次不算「变大」，会漏掉一座。
#   键用实例 id，塔或敌人被释放后顺手从字典里删掉，不会越存越多。

func _process(delta: float) -> void:
	if is_instance_valid(_map_view): _map_view.queue_redraw()
	if _finished:
		return
	_tick_auto_start(delta)
	_pulse_combat_sounds()


func _pulse_combat_sounds() -> void:
	var audio = _audio_node()
	if audio == null:
		# 音效层没起来时直接返回，不要每帧都去 get_node 一遍。
		return

	# ---- 塔：开火 / 被摧毁 ----
	var alive: Array[BattleTower] = build.live_towers()
	for tower in alive:
		var key := tower.get_instance_id()
		var seen := float(_tower_flash_seen.get(key, 0.0))
		var now := tower.flash
		if now > seen:
			# 三种塔的开火音不同（清单 CBT-01 直线 / CBT-02 范围爆发 / 阻挡塔不开火）。
			if String(tower.data.kind) == "A":
				audio.call("play", &"SFX-CBT-01")
			elif String(tower.data.kind) == "C":
				audio.call("play", &"SFX-CBT-02")
		_tower_flash_seen[key] = now

	# 上一帧还在、这一帧不见了的塔：可能是自己拆的，也可能是被敌人打爆的。
	# 先用 _sold_pending 抵掉自己拆的那几次（那几次已经播过 SFX-BUILD-06），
	# 剩下的一律按「被打爆」播 SFX-CBT-04。
	var gone := 0
	var still_alive: Dictionary = {}
	for tower in alive:
		still_alive[tower.get_instance_id()] = true
	for key in _tower_flash_seen.keys():
		if not still_alive.has(key):
			_tower_flash_seen.erase(key)
			gone += 1
	var exploded := gone - mini(_sold_pending, gone)
	_sold_pending = maxi(0, _sold_pending - gone)
	for i in range(exploded):
		audio.call("play", &"SFX-CBT-04")

	# ---- 敌人：受击 ----
	var enemies: Array[BattleEnemy] = director.live_enemies()
	for enemy in enemies:
		var key2 := enemy.get_instance_id()
		var seen2 := float(_enemy_flash_seen.get(key2, 0.0))
		if enemy.hit_flash > seen2:
			audio.call("play", &"SFX-CBT-05")
		_enemy_flash_seen[key2] = enemy.hit_flash

	var live_ids: Dictionary = {}
	for enemy in enemies:
		live_ids[enemy.get_instance_id()] = true
	for key2 in _enemy_flash_seen.keys():
		if not live_ids.has(key2):
			_enemy_flash_seen.erase(key2)

	# ---- 敌人：撞上阻挡塔 + 隐身敌首次出现 ----
	# 这两件事 P1 都不发事实，只有在节点上能读到的状态量：
	#   blocked     —— enemy.gd 每帧先置 false，真被挡住才置 true，所以「上升沿」就是撞上那一下
	#   data.invisible —— 隐身敌的静态属性，不需要每帧判，只需要「第一次见到它」
	var blocked_now: Dictionary = {}
	for enemy in enemies:
		var key3 := enemy.get_instance_id()
		blocked_now[key3] = true
		if enemy.blocked and not bool(_enemy_blocked_seen.get(key3, false)):
			audio.call("play", &"SFX-CBT-03")
		_enemy_blocked_seen[key3] = enemy.blocked
		# 隐身敌上场提示。用块里的 key 判「第一次见到」，
		# 因为 data.invisible 从出生到结束都不变，没有上升沿可抓。
		if enemy.data.invisible and not _stealth_seen.has(key3):
			_stealth_seen[key3] = true
			audio.call("play", &"SFX-CBT-10")
	for key3 in _enemy_blocked_seen.keys():
		if not blocked_now.has(key3):
			_enemy_blocked_seen.erase(key3)
			_stealth_seen.erase(key3)

	# ---- 波次：本波清空 / 最后一波前 3 秒 ----
	_pulse_wave_sounds(audio)


## 本波清空与最后一波预警。
##
## 为什么在这里算而不是等信号：P1 的 WaveDirector 只在**三波全打完**时
## publish station_cleared，中间每一波清空什么都不发。而「本波清空」和
## 「最后一波还有 3 秒」这两件事在 WaveDirector 的公开字段里都能读出来：
##   cursor == pending.size() and live_enemies().is_empty()  → 本波打完了
##   waiting 还在涨、涨到 delay_after_wave 才开下一波        → 中间这几秒就是喘息
## 所以判断放装配器这边，P1 那边一行都不用改。
func _pulse_wave_sounds(audio) -> void:
	if director == null or director.waves.is_empty():
		return

	# wave_index < 0 是「一波都还没开始」。这一条不能省：
	# 开战前 cursor 是 0、pending 是空数组，`cursor == pending.size()` 恒成立，
	# 加上场上本来就没敌人，「本波清空」在还没开打时就已经为真 ——
	# 结果是进战斗第一帧就播一次清空音，还把锁存置位、让第一波真清空时反而不响。
	var cleared: bool = director.wave_index >= 0 \
			and director.cursor == director.pending.size() \
			and director.live_enemies().is_empty()
	if not cleared:
		# 下一波已经开了（或还有敌人没死），锁存复位，下次清空才会再响。
		_wave_clear_latch = false
		_last_wave_warned = false
		return

	# 已经是最后一波：清空就等于过关，过场音由 station_cleared 发，这里不重复。
	if director.wave_index >= director.waves.size() - 1:
		return

	if not _wave_clear_latch:
		_wave_clear_latch = true
		audio.call("play", &"SFX-WAVE-03")

	# 下一波就是最后一波时，在它开始前 3 秒补一声警报。
	# 用「距离下一波还有多久」算，而不是「已经等了多久」——
	# 后者在 delay_after_wave 恰好小于 3 秒时会变成负数，永远不会触发。
	var is_penultimate := director.wave_index == director.waves.size() - 2
	if not is_penultimate or _last_wave_warned:
		return
	var delay := float(director.waves[director.wave_index].delay_after_wave)
	if delay < 3.0:
		# 喘息比预警还短，等不到 3 秒就开打了；按一半处响，总比不响好。
		if director.waiting >= delay * 0.5:
			_last_wave_warned = true
			audio.call("play", &"SFX-WAVE-06")
		return
	if delay - director.waiting <= 3.0:
		_last_wave_warned = true
		audio.call("play", &"SFX-WAVE-06")


## 音效层。和 _feedback_node 一样从 Flow 上取，拿不到返回 null 而不是报错。
func _audio_node():
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return null
	return flow.get_audio_feedback()


# ============================================================
# 装配：经济适配器
# ============================================================

func _attach_economy() -> void:
	var script := load(BUILD_BRIDGE)
	if script == null:
		push_error("BattleRunner: 找不到 %s，本关建塔不会扣费" % BUILD_BRIDGE)
		return
	# attach 是 static，用 GDScript 的对象形式调用，避免 preload 常量把编译期绑死。
	_economy = script.attach(build)
	if _economy == null:
		push_error("BattleRunner: 经济适配器挂载失败，本关建塔不会扣费")
	else:
		print("[BattleRunner] 经济适配器已挂载：建塔扣费、拆塔退款生效")


## 把 P2 的 CombatFactsBridge 挂到同一份 CombatEvents 上。
##
## 顺序很重要：必须在 P1 的脚本拿到 events 之后、开打之前挂。
## 挂失败的症状是「战斗照常打，但击杀不给费用、过关没反应」，
## 因为 P1 只发事实、不直接碰 SignalBus。
func _attach_facts_bridge() -> void:
	if not ResourceLoader.exists(FACTS_BRIDGE):
		push_error("BattleRunner: 找不到 %s，本关的战斗事实到不了结算与界面" % FACTS_BRIDGE)
		return
	var script := load(FACTS_BRIDGE)
	if script == null:
		push_error("BattleRunner: %s 加载失败，本关的战斗事实不会转发" % FACTS_BRIDGE)
		return
	# attach 是 static，返回的 RefCounted 必须留着（见 _facts_bridge 的注释）。
	_facts_bridge = script.attach(events)
	if _facts_bridge == null:
		push_error("BattleRunner: CombatFactsBridge 挂载失败，本关的战斗事实不会转发")
		return
	# P2 的桥占住 forward_fact 之后，本文件额外订阅同一个 Callable 做不到
	# （槽只有一个），所以死亡音这种「桥不发信号」的补充只能走
	# events 自己的 changed 信号——见 _on_combat_events_changed。
	events.changed.connect(_on_combat_events_changed)
	print("[BattleRunner] 战斗事实桥已挂载：击杀/建造/拆除/基地/波次/胜负都会转发")


## 每一次事实发布后 CombatEvents 都会 emit_changed，这里拿最新一条做「桥不发信号」的补充。
## 目前只有一件事：敌人 A/B/C 三种死亡音（SignalBus.enemy_killed 不带敌型）。
## 刻意只读 history 的最后一条，不去重放整个历史——重放会在进场时把之前的事实再响一遍。
func _on_combat_events_changed() -> void:
	if events.history.is_empty():
		return
	var latest: Dictionary = events.history[events.history.size() - 1]
	if StringName(String(latest.get("event", ""))) != &"enemy_killed":
		return
	var facts: Dictionary = latest.get("facts", {})
	var kind := StringName(String(facts.get("kind", "")))
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var audio = flow.get_audio_feedback()
	if audio != null and audio.has_method("play_enemy_death"):
		audio.play_enemy_death(kind)


## 记一笔「这是玩家自己拆的」，采样那边据此不播打爆音。
## 只记账，不播声音：拆塔音（SFX-BUILD-06）由 audio_feedback 自己订这条信号播。
func _on_tower_sold_for_sound(_tower_id: int, _refund: int) -> void:
	_sold_pending += 1


# ============================================================
# 装配：界面
# ============================================================

func _spawn_hud() -> void:
	if not ResourceLoader.exists(HUD_SCENE):
		push_error("BattleRunner: 找不到 %s，本关没有 HUD" % HUD_SCENE)
		return
	var packed := load(HUD_SCENE) as PackedScene
	if packed == null:
		push_error("BattleRunner: %s 不是 PackedScene" % HUD_SCENE)
		return
	_hud = packed.instantiate() as CanvasLayer
	add_child(_hud)

	# 告诉 HUD 本关真正有几波。
	#
	# 为什么必须由这里给、不能让 HUD 自己读：P1 的波次表是
	# `scripts/data/test_wave_0X.tres`（第二关是 `level2_wave_0X.tres`），
	# HUD 没有可靠路径知道本关加载的是哪一组；它原来读的
	# `data/waves/index.json` 是单关索引（`level: 1`，total_waves = 3），
	# 一旦进到 4 波那关就会显示「第 4 波 / 共 3 波」。
	# director.waves 是装配器刚刚注入的本关真表，是这里唯一的可信来源。
	if _is_boss_encounter():
		# Boss 关没有波次，set_total_waves(0) 会被 HUD 拒绝（总数必须大于 0），
		# 之后它会退回读 data/waves/index.json 显示「共 3 波」——玩家会以为还有三波。
		# 所以 Boss 关改走一句固定文案，不喂波次数。
		if _hud.has_method("set_wave_text"):
			_hud.call("set_wave_text", "Boss 战")
		else:
			push_warning("BattleRunner: Boss 关但 HUD 没有 set_wave_text()，波次栏会显示成普通关")
	elif _hud.has_method("set_total_waves"):
		_hud.call("set_total_waves", director.waves.size())
	else:
		push_warning("BattleRunner: HUD 没有 set_total_waves()，波次总数会退回读 data/waves/index.json")


func _bind_card_bar() -> void:
	if _hud == null:
		return
	_card_bar = _hud.get_node_or_null("TowerCardBar") as Control
	if _card_bar == null:
		push_error("BattleRunner: HUD 里没有 TowerCardBar，本关无法选塔建造")
		return
	# 塔牌栏的两个信号是 P3 自己的界面内部信号（冻结总线上没有「玩家选了哪种塔」）。
	if _card_bar.has_signal(&"tower_card_selected"):
		_card_bar.connect(&"tower_card_selected", _on_tower_card_selected)
	if _card_bar.has_signal(&"tower_card_cleared"):
		_card_bar.connect(&"tower_card_cleared", _on_tower_card_cleared)
	# 「这次建造用塔牌还是花费用」也是界面内部信号。装配器只收结论，
	# 不自己去数手牌——数牌要读 GameState.deck 再映射塔型，那是界面一遍就够的事。
	if _card_bar.has_signal(&"build_mode_changed"):
		_card_bar.connect(&"build_mode_changed", _on_build_mode_changed)
	_resync_pending_card()


## 向塔牌栏重新问一次「当前塔型该用哪张牌付」。
##
## 单点真相在界面里（它读 GameState.deck 判有没有牌、开关开没开），
## 装配器只是把结论记下来传给 P1。下面三处会主动重问：
## 绑定时、换塔型时、以及一次建造成功/被拒之后——牌可能刚被消耗掉。
func _resync_pending_card() -> void:
	if _card_bar == null or not _card_bar.has_method(&"card_id_for"):
		_pending_card = &""
		return
	var use_card: bool = bool(_card_bar.get(&"use_card_when_available"))
	if not use_card:
		_pending_card = &""
		return
	_pending_card = StringName(_card_bar.call(&"card_id_for", _pending_tower))


## 界面切换了「用塔牌 / 花费用」。信号里带的是界面当下的完整状态，
## 直接采用，不再自己交叉判断——两处各判一次就会出现界面说免费、装配器扣费。
func _on_build_mode_changed(use_card: bool, card_id: StringName) -> void:
	_pending_card = card_id if use_card else &""
	_refresh_build_hint()


func _on_tower_card_selected(tower_id: StringName) -> void:
	_pending_tower = tower_id
	# 换塔型之后要重新问界面「这一型有没有牌」，不能沿用上一次的牌。
	_resync_pending_card()
	_refresh_build_hint()
	# 清单 SFX-BUILD-01「进入建造模式」：定位提示，不是确认音。
	# 挂在「选中塔牌」这一下，因为这就是玩家进入建造模式的动作。
	var audio = _audio_node()
	if audio != null:
		audio.call("play", &"SFX-BUILD-01")


## 状态行（建造提示）要跟着「这次花不花费用」变：
## 有免费券却还写着「造价 30」，玩家会以为扣费没生效。
func _refresh_build_hint() -> void:
	if _pending_tower == &"":
		return
	_poke_feedback(_build_hint_text(_pending_tower), Color(0.75, 0.83, 0.92, 1.0))


func _build_hint_text(tower_id: StringName) -> String:
	var name_text := _tower_name(tower_id)
	if _pending_card != &"":
		return "已选 %s 型塔 · 消耗塔牌 %s，不扣费用 · 点地面放置" % [
			name_text, String(_pending_card),
		]
	return "已选 %s 型塔 · 造价 %d · 点地面放置" % [name_text, _tower_cost(tower_id)]


func _on_tower_card_cleared() -> void:
	_pending_tower = &""
	_pending_card = &""
	_clear_feedback_highlight()


# ============================================================
# 装配：首关引导
# ============================================================

## 首关引导。只在玩家第一次开战时弹一次（TutorialOverlay 用 static 记「看过了」）。
##
## 为什么由战斗装配器挂、不挂进 battle_formal.tscn 当固定节点：
## 引导的每一步都要指「屏幕上方那一条」「左下角那三张牌」，
## 这些位置要按 HUD 与塔牌栏**实际排完版之后的矩形**算。
## 装配器刚好是唯一同时持有这两个节点的地方；写成场景里的静态节点
## 就得在 tscn 里手抄坐标，改一次 HUD 布局就全错。
func _spawn_guide() -> void:
	# 只看这一次：本进程里看过就跳过。判断交给 TutorialOverlay 自己，
	# 装配器不另存一份状态——两处各记一次迟早会不一致。
	var guide_script := load(GUIDE_SCRIPT) as GDScript
	if guide_script == null:
		push_warning("BattleRunner: 找不到 %s，首关引导不显示" % GUIDE_SCRIPT)
		return
	if not bool(guide_script.should_show()):
		return

	if not ResourceLoader.exists(GUIDE_SCENE):
		push_warning("BattleRunner: 找不到 %s，首关引导不显示" % GUIDE_SCENE)
		return
	var packed := load(GUIDE_SCENE) as PackedScene
	if packed == null:
		push_warning("BattleRunner: %s 不是 PackedScene，首关引导不显示" % GUIDE_SCENE)
		return

	_guide = packed.instantiate() as CanvasLayer
	if _guide == null:
		push_warning("BattleRunner: 引导层根节点不是 CanvasLayer，首关引导不显示")
		return
	add_child(_guide)
	# add_child 之后必须真的进了场景树：不进树时 @onready 全为 null，
	# 随后的 start() 会在 _refresh() 里炸在空 Label 上。
	# 与其等它炸，不如在这里认一次并收拾干净。
	if not _guide.is_inside_tree():
		push_warning("BattleRunner: 引导层没进场景树（本场景可能正在退出），首关引导不显示")
		_guide.queue_free()
		_guide = null
		return
	if _guide.has_signal(&"finished"):
		_guide.connect(&"finished", _on_guide_finished)
	_guide.call("start", _build_guide_steps())
	# 战斗画面没有底部操作栏，面板保持默认位置即可，不抬。
	# 引到这一步时玩家还没开波，场上没有敌人，暂停也不会发生。


func _on_guide_finished(_skipped: bool) -> void:
	if _guide != null and is_instance_valid(_guide):
		_guide.call("queue_free")
	_guide = null


## 按当前界面的真实矩形生成引导步骤。
##
## 为什么要动态算、不写死坐标：
## HUD 是 CanvasLayer + 顶部 PanelContainer，塔牌栏挂在左下，
## 两块的尺寸都由容器和字体决定，改文案、改字号、改分辨率都会变。
## 写死一个 Rect2 的结果是「引导框指着空白处」，比不画框更糟。
##
## 拿不到某个节点时**不给 focus**（只留文字），不要编一个矩形。
func _build_guide_steps() -> Array:
	# 战斗界面的底部（y≈592 往下）是塔牌栏与「按空格开始」提示，
	# 引导面板的默认位置正好落在那一带，会把要讲的东西整块盖住（截图确认过）。
	# 所以战斗里的每一步都统一上抬，而不是只抬讲塔牌那一步——
	# 抬一步降一步会让面板在翻页时上下跳，比一直抬着更晃眼。
	const BATTLE_LIFT := 300.0
	var steps: Array = []

	steps.append({
		"text": "欢迎来到《星垒》。你要守住撤离点，让民众一批批撤出去。",
		"lift": BATTLE_LIFT,
	})

	var hud_rect := _hud_row_rect()
	if hud_rect != Rect2():
		steps.append({
			"text": "屏幕上方这一条是费用、代币、波次和基地。费用只在战斗里用，代币只在关卡之间的商店里用，两者不能互换。",
			"focus": hud_rect,
			"lift": BATTLE_LIFT,
		})
	else:
		steps.append({
			"text": "屏幕上方一条是费用、代币、波次和基地。费用只在战斗里用，代币只在关卡之间的商店里用，两者不能互换。",
			"lift": BATTLE_LIFT,
		})

	var cards_rect := _card_bar_rect()
	if cards_rect != Rect2():
		steps.append({
			"text": "左下角这几张是塔牌。点一张选中它，鼠标在地图上滑动时，能建的格子会亮绿框、已经有塔的亮蓝框、不合适的亮红框。点绿框就能建造。",
			"focus": cards_rect,
			"lift": BATTLE_LIFT,
		})
	else:
		steps.append({
			"text": "左下角是塔牌栏。点一张选中它，鼠标在地图上滑动时，能建的格子会亮绿框、已经有塔的亮蓝框、不合适的亮红框。点绿框就能建造。",
			"lift": BATTLE_LIFT,
		})

	steps.append({
		"text": "费用会随时间自动恢复，每击杀一个敌人也会涨。选中的塔牌再点一次就取消选择，鼠标右键也能取消。",
		"lift": BATTLE_LIFT,
	})

	steps.append({
		"text": "按 空格 开战：Boss 会从地图右侧进入，一路走到左上基地。撑过去就算守住这一关，按 ESC 随时可以暂停。" if _is_boss_encounter()
				else "准备好之后按 空格 开始第 1 波。撑过全部波次就算守住这一关，按 ESC 随时可以暂停。",
		"lift": BATTLE_LIFT,
	})

	return steps


## HUD 顶部那一条的屏幕矩形。整条 Bar 比只框一个「费用」更好认。
func _hud_row_rect() -> Rect2:
	if _hud == null:
		return Rect2()
	var bar := _hud.get_node_or_null("Bar") as Control
	if bar == null:
		return Rect2()
	if bar.size.x <= 0.0 or bar.size.y <= 0.0:
		return Rect2()
	# Bar 的 anchors_preset = 10（贴顶横向拉满），位置尺寸就是屏幕坐标。
	return Rect2(bar.global_position, bar.size)


## 左下塔牌栏的屏幕矩形。
##
## 它在 HUD 这个 CanvasLayer 下、锚在左下角，global_position 已经是屏幕像素，
## 不需要再换算。只框整个 Panel 而不是单张卡：玩家要先知道「这里有一栏」。
func _card_bar_rect() -> Rect2:
	if _card_bar == null:
		return Rect2()
	var panel := _card_bar.get_node_or_null("Panel") as Control
	var target: Control = panel if panel != null else _card_bar
	if target.size.x <= 0.0 or target.size.y <= 0.0:
		return Rect2()
	return Rect2(target.global_position, target.size)


# ============================================================
# 布置阶段的自动开战
# ============================================================

## 开始倒计时。每关进战斗时调用一次。
func _arm_auto_start() -> void:
	_auto_start_left = AUTO_START_SECONDS
	_auto_start_armed = true
	_auto_start_shown = -1
	_push_auto_start_hint()


## 关掉倒计时。clear_hint 为真时把 HUD 上那截提示也撤掉，
## 因为开战之后那一行要显示「第 1 波 / 共 3 波」，留着提示会前后矛盾。
func _disarm_auto_start(clear_hint: bool = true) -> void:
	_auto_start_armed = false
	if clear_hint and _hud != null:
		_hud.call("set_wave_hint", "")


## 引导层是否正开着。开着时倒计时不走：
## 引导是贴着战斗画面盖上去的，在它后面偷偷开波，玩家会以为是被偷家了。
func _guide_is_open() -> bool:
	return _guide != null and is_instance_valid(_guide)


func _tick_auto_start(delta: float) -> void:
	if not _auto_start_armed or director == null:
		return
	# P1 的开波可能在别处被调过（例如将来的「跳过布置」按钮），以它自己的状态为准。
	if director.running:
		_disarm_auto_start()
		return
	_auto_start_left = maxf(_auto_start_left - delta, 0.0)
	_push_auto_start_hint()
	if _auto_start_left <= 0.0:
		_auto_start_now()


## 把剩余整秒推给 HUD。只有整秒变了才写，避免每帧重排。
func _push_auto_start_hint() -> void:
	if _hud == null:
		return
	var left := int(ceil(_auto_start_left))
	if left == _auto_start_shown:
		return
	_auto_start_shown = left
	_hud.call("set_wave_hint", "空格开战 · %d 秒后自动开战" % left)


func _auto_start_now() -> void:
	_disarm_auto_start()
	if _guide_is_open(): _on_guide_finished(true)
	if _finished or director == null:
		return
	# 先垫一句提示再开：画面突然动起来、玩家没按过任何键时，需要一句解释。
	_poke_feedback("等待超时，自动开战", Color(0.98, 0.86, 0.55, 1.0))
	director.start()


# ============================================================
# 输入：建造
# ============================================================

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_SPACE:
		# 波次入口只有这一个：P1 的 WaveDirector.start() 自己会挡重复调用。
		if not _finished:
			# 玩家自己按了，倒计时就没意义了，先把提示撤掉再开波，
			# 否则开战瞬间 HUD 上还挂着「还剩 42 秒」。
			_disarm_auto_start()
			director.start()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# 鼠标移动也要处理：选中塔牌后要实时告诉玩家「这一格能不能建」。
	# 用输入事件而不是 _process 轮询——鼠标不动时不需要算，
	# 而且 _process 里每帧调 placement_reason() 会白跑 choose_facing 的航路扫描。
	if event is InputEventMouseMotion:
		if _pending_tower != &"" and not _finished:
			_preview_hover(_mouse_logic_point(event))
		return

	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		# 右键取消选中，和塔牌栏「再点同一张」等价，给一条不依赖界面的退路。
		_pending_tower = &""
		_clear_feedback_highlight()
		get_viewport().set_input_as_handled()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _pending_tower == &"" or _finished:
		return

	var raw := _mouse_logic_point(event)
	var stats := TowerData.make(String(_pending_tower))
	if stats == null:
		push_error("BattleRunner: 塔型 %s 在 data/towers/towers.json 里没有" % _pending_tower)
		return

	# 先吸附到格心再交给 P1。理由和悬停预览同一条：
	# P1 的 track.nearest_slot() 容差只有 12 单位，而格子半对角线是 21.2 单位，
	# 直接传原始点会让「格子里靠边的位置」被判成 outside_slot。
	# 吸附之后，预览亮绿框的地方点下去一定会建在同一格，两者不会打架。
	var slot := _snap_slot(raw)
	if slot < 0:
		_poke_feedback("这里不能建塔", Color(0.94, 0.62, 0.55, 1.0))
		return
	var point: Vector2 = track.slots[slot]

	# 真正的位置合法性、扣费/扣牌、建塔全部在 P1/P2 里完成，这里只发起。
	# 第三个参数是「本次用哪张塔牌付」：非空时 P1 转给 P2 的 debit_with_card()，
	# 走 consume_tower_card() 消耗牌、不扣费用；空串则维持原来的扣费用路径。
	# 这里**不自己判断手里还有没有这张牌**：牌可能在选塔之后、点地之前被别的
	# 入口用掉（技能牌、另一座塔），只有 P2 的 consume_tower_card() 那一刻的
	# 判定是准的。P1 一旦拒绝，placement_result 会带 reason 回来，由下面显示。
	build.try_build(point, stats, _pending_card)
	get_viewport().set_input_as_handled()


# ============================================================
# 建造反馈：P1 的判定结果 → P3 的高亮与提示
# ============================================================

func _on_placement_result() -> void:
	var fb = _feedback_node()
	if fb == null:
		return
	var reason: StringName = build.placement_result.reason
	var slot: int = build.placement_result.slot_id
	var point: Vector2 = build.placement_result.point

	if reason == &"":
		# 成功：P1 已经把塔建好并发过 tower_built，这里只清高亮。
		fb.clear_highlight()
		# 用塔牌建的话，这一下牌已经没了，要立刻把「这次用什么付」重新问一次界面。
		# 不刷新的话：手里只剩一张 tower_A，建完第一座塔后 _pending_card 还指着它，
		# 玩家点第二下会拿一张已经不存在的牌去 P2 那里，得到「牌已不可用」——
		# 一次本可以走费用的建造被白白拦掉。
		_resync_pending_card()
		return

	if reason == &"payment_rejected":
		if _pending_card != &"":
			# 带牌来却被拒：不是没钱，是这张牌在这期间不能用了（被别处消耗 / 不是这一型）。
			# 说成「费用不足」会把玩家引到错的方向——他去看费用永远看不出问题。
			_play_placement_denied(reason)
			_show_slot(fb, slot, point, "illegal")
			fb.flash("这张塔牌已不可用，请重新选塔", Color(0.94, 0.62, 0.55, 1.0))
			_resync_pending_card()
			return
		# 钱不够是 P2 拒绝的（P2 已经发过 fee_insufficient），
		# 这里补一条带塔型的说明，避免「点了没反应」。
		# 声音不用补：P2 的 fee_insufficient 已经让 audio_feedback 播了 SFX-ECO-04。
		fb.flash_insufficient_fee(_tower_cost(_pending_tower), GameState.fee)
		_show_slot(fb, slot, point, "illegal")
		return

	# 其余拒绝原因（occupied / overlap / blocked / no_facing / outside_slot）没有任何信号，
	# 只有这一帧的红框和一行字。加一条「放置非法」音（清单 SFX-BUILD-02：
	# 「放置非法，要与红色高亮同时」）——不然玩家低头看塔牌栏时，
	# 抬头只看到红框闪过了、字也淡掉了，等于没反馈。
	_play_placement_denied(reason)
	_show_slot(fb, slot, point, "occupied" if reason == &"occupied" else "illegal")
	fb.flash(_reason_text(reason), Color(0.94, 0.62, 0.55, 1.0))


## 建造被拒的音。拿不到音效层就静默——音效缺失不该把红框也一起弄没了。
##
## 分两种：「已占用」是玩家点到了有塔的格子，属于操作失误里最轻的一种，
## 用更短更软的 SFX-BUILD-07；其余（钱不够以外的 overlap/blocked/no_facing/
## outside_slot）用 SFX-BUILD-02。两者听感要分得开，清单也是分开的两条。
func _play_placement_denied(reason: StringName = &"") -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var audio = flow.get_audio_feedback()
	if audio == null or not audio.has_method("play"):
		return
	if reason == &"occupied":
		audio.call("play", &"SFX-BUILD-07")
	else:
		audio.call("play", &"SFX-BUILD-02")


## 悬停预览：鼠标停在哪一格，就把那一格该是什么颜色亮出来。
##
## 为什么这件事必须做：没有它，玩家只能「先点、再被拒绝、再换个地方点」，
## 而 30 单位的格子在一张 1280 宽的图上只占 51 像素，试错代价很高。
##
## 判定全部借 P1 的 build.placement_reason()，我不自己写一套：
## 自己写就会出现「预览说能建、点下去 P1 说不能」这种最难查的矛盾。
func _preview_hover(point: Vector2) -> void:
	var fb = _feedback_node()
	if fb == null:
		return
	var stats := TowerData.make(String(_pending_tower))
	if stats == null:
		return

	var slot := _snap_slot(point)
	if slot < 0:
		# 鼠标离所有塔位都超过一格时清掉高亮，
		# 免得把「离塔位还有 200 单位」的地方也标成可建。
		fb.clear_highlight()
		return

	# 用吸附后的塔位中心做判定，和真正点击时喂给 P1 的点完全一致，
	# 所以预览的颜色就是点下去的结果，不会有第二种答案。
	var reason: StringName = build.placement_reason(track.slots[slot], stats)
	var state := "legal"
	if reason == &"occupied":
		state = "occupied"
	elif reason != &"":
		state = "illegal"
	_show_slot(fb, slot, point, state)


## 把鼠标位置吸到最近的塔位上，返回塔位下标；超出半格多则返回 -1。
##
## 为什么不用 track.nearest_slot() 直接判：它的容差是 12 单位（SNAP_TOLERANCE），
## 而格子边长 30 单位，从格心到格角是 21.2 单位——用 12 的话，格子四边和四个角
## 都点不中，玩家在格子边缘点击会「看起来点在格子里，却什么也没发生」。
## 所以这里用 0.75 格（22.5 > 21.2）覆盖整格，再把吸附后的格心交给 P1，
## P1 的最近塔位判定必然命中同一个格子，两边的结论因此永远一致。
func _snap_slot(point: Vector2) -> int:
	if _pending_tower in [&"B", &"D"]:
		return track.ensure_trench_slot(point.snapped(Vector2.ONE * BattleTrack.CELL))
	var best := -1
	var limit := BattleTrack.CELL * 0.75
	var best_distance := limit
	for index in range(track.slots.size()):
		var current := point.distance_to(track.slots[index])
		if current <= limit and current < best_distance:
			best_distance = current
			best = index
	return best


## 把塔位换算成屏幕像素矩形喂给建造反馈层。
## 高亮层挂在 Flow 的 CanvasLayer 下，_draw 的坐标系就是屏幕像素，
## 所以这里必须用 to_global，而不是塔位自己的局部坐标。
func _show_slot(fb, slot: int, point: Vector2, state: String) -> void:
	var center := point
	if slot >= 0 and slot < track.slots.size():
		center = track.slots[slot]
	else:
		# 没落在任何塔位上时，高亮玩家点的那一格，别让高亮跳到别处。
		center = point
	# 投影视角：高亮要贴在**画出来的那块顶面**上，而不是逻辑坐标上。
	# 逻辑格子是正方形，投到屏幕上是个平行四边形（basis 的第二轴是 (0.14, 0.72)），
	# 所以取四个角投影后的包围盒；用一个固定边长会框歪，越靠地图边缘越明显。
	if _map_view != null and is_instance_valid(_map_view):
		var lift := MAP_VIEW_SLOT_LIFT
		if track.on_road(center):
			# 路面上的塔位没有高台（latest_map_view 的 draw_slot 对路面塔位直接 return），
			# 高亮也贴着地面，抬高的话会漂在路面上方。
			lift = 0.0
		var half := BattleTrack.CELL * 0.5
		var corners := [
			Vector2(-half, -half), Vector2(half, -half),
			Vector2(half, half), Vector2(-half, half),
		]
		var rect := Rect2(_map_view.call(&"project", center + corners[0], lift), Vector2.ZERO)
		for corner in corners:
			rect = rect.expand(_map_view.call(&"project", center + corner, lift))
		fb.show_highlight(rect, state)
		return
	var side := BattleTrack.CELL * battlefield.scale.x
	var flat := Rect2(battlefield.to_global(center) - Vector2(side, side) * 0.5, Vector2(side, side))
	fb.show_highlight(flat, state)


func _clear_feedback_highlight() -> void:
	var fb = _feedback_node()
	if fb != null:
		fb.clear_highlight()


func _feedback_node():
	if _feedback != null and is_instance_valid(_feedback):
		return _feedback
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_build_feedback"):
		return null
	_feedback = flow.get_build_feedback()
	return _feedback


func _poke_feedback(text: String, color: Color) -> void:
	var fb = _feedback_node()
	if fb != null:
		fb.flash(text, color)


## P1 的拒绝原因 → 玩家看得懂的中文。
## 原因常量全部来自 scripts/build_system.gd 的 placement_reason()，不是我编的。
func _reason_text(reason: StringName) -> String:
	match reason:
		&"invalid_kind":
			return "这种塔不存在"
		&"outside_slot":
			return "这里不能建塔"
		&"occupied":
			return "这个位置已经有塔了"
		&"overlap":
			return "离已有塔太近了"
		&"blocked":
			return "这个位置被挡住了"
		&"no_facing":
			return "这里朝向没有敌人经过的路线"
		&"economy_unavailable":
			return "经济系统未接上，无法建塔"
		&"payment_rejected":
			return "费用不足"
		_:
			return "无法在此建造"


# ============================================================
# 终局
# ============================================================

func _on_battle_finished(_won: bool) -> void:
	if skills != null: skills.enabled = false
	_finished = true
	_pending_tower = &""
	_clear_feedback_highlight()
	# 终局后停掉本关单位，避免结算面板弹出时还在漏怪、还在掉点。
	# 这一段照抄 P1 local_runner 的做法，理由相同。
	for tower in build.live_towers():
		tower.set_physics_process(false)
	for enemy in director.live_enemies():
		enemy.set_physics_process(false)
	# 胜负已经由 P2 的 CombatFactsBridge 转发（station_cleared / station_failed），
	# 结算与跳转由 P2 的 Settlement 与 P3 的 Flow 各自订阅完成，这里不再做任何跳转。
	if not _won:
		_poke_feedback("基地失守", Color(0.92, 0.55, 0.50, 1.0))


# ============================================================
# 杂项
# ============================================================

func _tower_cost(tower_id: StringName) -> int:
	if tower_id == &"":
		return 0
	return Fee.get_tower_cost(tower_id)


func _tower_name(tower_id: StringName) -> String:
	if tower_id == &"":
		return "?"
	var stats := TowerData.make(String(tower_id))
	if stats == null:
		return String(tower_id)
	return String(tower_id)


func _draw() -> void:
	# 只画底：文字全部交给 HUD（CanvasLayer），
	# 否则 P1 那套 draw_string 会和新 HUD 叠在一起。
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color("131619"))
	var ground := GROUND_TEXTURES.texture_for(GameState.station_index)
	draw_texture_rect(ground, Rect2(Vector2.ZERO, get_viewport_rect().size), false)
