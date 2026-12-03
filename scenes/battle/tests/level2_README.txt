I-1-2 / P1 第二关独立战斗测试

入口：scenes/battle/battle_level_2.tscn，Godot 中打开后按 F6。
空格：开始四波；T：1倍/4倍；R：本关预放塔重开；F：本关无防御重开，再按空格验证失败。
点击塔显示基础攻击范围。F5 仍使用团队原主场景。

地图按提供照片中的 I-1-2 归整为30单位格：下方左右旗帜为两个出生点；上方左右和中央菱形为三个基地。
用户已确认中央基地上下均能进入。中央目标航路保留左下、右下、左上绕行、右上绕行四种路径，依次用于四波。
外侧两条航路分别通向左右基地。敌人保存路径分支，移动、转角、剩余路程索敌均使用实际分支。

测试配置：4波27名敌人（6/6/9/6），基地100生命，漏怪25；任一基地失守即失败。
上述是独立验收参数，不代表正式关卡策划或P2经济规则。塔和敌人的战斗数值沿用已有资源。
照片点阵归整保留；为验证阻挡与朝向，额外添加12个路面测试塔位并预放塔。
这些额外塔位仅用于独立战斗验收，不是正式可建造区域设计。未加入购买、费用、退款或关卡自动推进。
本地事实沿用 CombatEvents；正式 SignalBus 仍待团队按冻结接口接入，不新增信号或改动单例。

验收：预放塔模式完成四波显示胜利；无防御模式显示失败；R/F 后标题仍为 I-1-2。
自动检查：--headless --path <项目目录> --script res://scenes/battle/tests/level2_test.gd
预期 P1_LEVEL2_RESULT checks=37 failures=0。
同时运行 combat_test.gd、scenario_test.gd、input_test.gd 回归第一关。
visual_check.gd 加 -- --level2 可保存实际渲染截图到 /tmp/shouwang-level2-ready.png 与 -combat.png。

团队现有 EconomyConfig 会提示 data/waves/wave_02.json、wave_03.json 缺失。
本关使用 scripts/data/level2_wave_*.tres 独立测试资源；未为消除提示而修改P2/P3文件。
