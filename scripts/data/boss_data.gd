class_name BossData
extends Resource
## Level4 临时战斗参数，用户授权先行测试；不含费用、奖励或代币规则。
## P2 定稿时替换本资源参数，不改技能行为代码。
@export var max_health := 10000.0
@export var speed := 12.0
@export var phase_threshold := 0.4
@export var percent_damage := 0.25
@export var summon_interval := 24.0
@export var summon_behind := 60.0
@export var gun_interval := 12.0
@export var gun_duration := 5.0
@export var gun_tick := 0.5
@export var gun_damage := 30.0
@export var gun_radius := 210.0
@export var heal_fraction := 0.2
@export var overclock_duration := 8.0
@export var speed_multiplier := 1.5
@export var crush_interval := 10.0
@export var discard_fraction := 0.05
@export var seal_radius := 150.0
@export var destroy_interval := 14.0
@export var destroy_radius := 90.0
@export var destroy_damage := 1800.0
