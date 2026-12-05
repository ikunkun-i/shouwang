P1 I-1-1 独立战斗测试

入口
用Godot 4.7.2导入仓库的project.godot。
打开res://scenes/battle/battle.tscn，按F6运行当前场景。
仓库的F5入口仍是P3主菜单，此提交不修改主菜单、project.godot或流程。

验收
空格开始三波，T切换1倍/4倍测试速度。
默认预放10座塔，三波共24名敌人，结束显示“测试通过”。
F切换无防御模式，再按空格；漏怪缩短基地生命条，任一基地归零显示“基地失守”。
R重置预放塔与1倍速度；左键点塔查看基础范围，点空地取消选择。
默认模式的固定步长测试结果：21击杀、3漏怪、三波胜利。
无防御模式：0击杀、9漏怪时触发失败。以上是测试配置结果，不是平衡承诺。

改动范围
只新增scenes/battle/、scripts/data/和P1的六个战斗脚本。
测试 HUD 自绘沿用工程内置更纱黑体 SarasaGothicSC-Regular.ttf，不另加字体或美术。
TowerData和EnemyData只读P2的data/towers/towers.json与data/enemies/enemies.json。
测试波次位于scripts/data/test_wave_01.tres至test_wave_03.tres，未覆盖P2正式波次表。
地图按用户草图I-1-1规范为30单位格网：右侧旗帜出怪、左侧三个菱形基地、中央宽通道、上下两排塔位；中央通道的三条路径分别到对应基地。
另有两个入口阻挡测试塔位；格网坐标及预放表在scenes/battle/track/level_i_1_1.gd。

边界和待集成项
这是用户选定的独立战斗测试版，默认不连接全队SignalBus、不改GameState，不结算费用和代币。
CombatEvents使用Resource自带changed信号记录本地战斗事实，未定义或修改冻结信号签名。
这样在含有Fee/Settlement/Flow的团队项目中直接F6测试，也不会误加费用或跳到尚缺的结算场景。
P1的try_build/try_sell保留依赖注入；没有经济适配器时拒绝交易。测试预放不冒充真实购买。
已核对仓库冻结接口：Fee.try_spend(cost, &"build")、Fee.refund_tower(type)、SignalBus.enemy_killed(enemy_id:int,reward:int)等。
正式接入时应以现有真实接口为准；本提交不将本地字典参数伪装成正式信号。
正式基地生命与P2基地点数口径尚不同：本地测试为每基地100生命/漏怪25；Settlement当前只在base_lost时扣1点。不能把两者直接接起来声称完成联调。
正式建造交互、冻结总线适配、卡牌、技能、HUD、商店和关间推进不在本次独立测试提交中。
P3可替换local_runner.gd装配器；攻击和承伤逻辑均在tower.gd/enemy.gd。

临时测试规则（经用户允许，不代表策划正式拍板）
任一基地归零即失败；塔C不额外结算面板1点普通伤害。
敌人多塔择敌使用前方优先、距离最近、塔编号排序；可攻击时停步，隐身仍遵循同一攻击行为。
塔朝向等长时按右、下、左、上固定顺序；失去有效目标后重置冷却。
全部正式敌人护甲为0；仅保留旧P1接口的护甲测试字段，不向P2配置增加护甲。
按用户锁定口径，所有存活塔都可在共边25单位时阻挡；P2塔表中A/C的can_block=false与此不一致，当前未修改P2数据，正式联调需协调。
两个可选后续口径：塔C只结算350特殊伤害，或额外给主目标1点普通伤害；当前选择前者。退款比例始终由P2处理，不在本地编写。

自动检查（先用编辑器导入一次，让Godot生成类缓存和字体导入缓存）
godot --headless --path . --script res://scenes/battle/tests/combat_test.gd
  45项核心检查，包含射程边界、目标筛选、隐身范围受击、阻挡、多帧率位移、塔位复用及交易依赖回调。
godot --headless --path . --script res://scenes/battle/tests/scenario_test.gd
  实际battle.tscn的预放胜利和无防御失败两条完整流程。
godot --headless --path . --script res://scenes/battle/tests/input_test.gd
  6项空格、倍速、重置入口检查。
godot --path . --script res://scenes/battle/tests/visual_check.gd
  真实图形窗口截图检查；图片写入操作系统临时目录，不作为游戏素材提交。

给团队的衔接说明
P2：请确认基地生命/漏怪与base_points的关系，以及A/C的阻挡配置与锁定口径；当前只读你方配置，没有修改接口。
P3：请直接F6运行battle.tscn验收；本版保留独立测试装配，正式主菜单/HUD和结算接入由后续联调完成。
