extends CharacterBody2D
class_name BossAlien

signal boss_hp_changed(hp: int, max_hp: int, enraged: bool, time_left: float)
signal boss_enraged
signal boss_defeated(pos: Vector2)

var max_hp := 55
var hp := 55
var is_active := false
var is_enraged := false
var is_dead := false

var fight_time := 0.0
const ENRAGE_TIME := 60.0 # 기획서: 싸운지 1분이 지나면 화난 외계인으로 변신!

var attack_timer := 2.0
var move_phase := 0.0
var home_pos: Vector2

var sprite: Sprite2D
var tex_blue: Texture2D
var tex_red: Texture2D
var main_ref: Node
var player_ref: PoppyPlayer

func setup(main_node: Node, player_node: PoppyPlayer) -> void:
	main_ref = main_node
	player_ref = player_node

func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	home_pos = global_position

	tex_blue = load("res://assets/sprites/boss_alien_blue.png")
	tex_red = load("res://assets/sprites/boss_alien_red.png")

	sprite = Sprite2D.new()
	sprite.texture = tex_blue
	sprite.scale = Vector2(0.40, 0.40)
	sprite.position = Vector2(0, -135)
	add_child(sprite)

	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(150, 230)
	col.shape = shape
	col.position = Vector2(0, -120)
	add_child(col)

func activate() -> void:
	if is_active or is_dead:
		return
	is_active = true
	emit_signal("boss_hp_changed", hp, max_hp, is_enraged, ENRAGE_TIME)

func _physics_process(delta: float) -> void:
	if not is_active or is_dead:
		return

	fight_time += delta
	if not is_enraged and fight_time >= ENRAGE_TIME:
		_enter_enraged_mode()

	var time_left := maxf(0.0, ENRAGE_TIME - fight_time)
	emit_signal("boss_hp_changed", hp, max_hp, is_enraged, time_left)

	# 둥실둥실 / 위협적인 이동
	move_phase += delta * (3.2 if is_enraged else 1.7)
	global_position.x = home_pos.x + sin(move_phase) * (120.0 if is_enraged else 75.0)
	sprite.position.y = -135.0 + cos(move_phase * 2.0) * 10.0

	# 접촉 데미지
	if is_instance_valid(player_ref) and global_position.distance_to(player_ref.global_position) < 95.0:
		player_ref.take_damage(1)

	attack_timer -= delta
	if attack_timer <= 0.0:
		_do_attack()
		attack_timer = 1.55 if is_enraged else 2.55

func _enter_enraged_mode() -> void:
	is_enraged = true
	sprite.texture = tex_red
	sprite.scale = Vector2(0.44, 0.44)
	emit_signal("boss_enraged")
	if main_ref:
		main_ref.spawn_dust(global_position + Vector2(0, -120), Color(1.0, 0.25, 0.2))

func _do_attack() -> void:
	if not main_ref or not is_instance_valid(player_ref):
		return
	var origin := global_position + Vector2(-50, -170)
	var r := randi() % 3
	if r == 0:
		# 뿔 레이저 (분노 모드에서는 3방향!)
		var base_dir := (player_ref.global_position + Vector2(0, -30) - origin).normalized()
		if is_enraged:
			for ang in [-0.24, 0.0, 0.24]:
				main_ref.spawn_enemy_projectile(origin, base_dir.rotated(ang) * 470.0, Color(1.0, 0.2, 0.2))
		else:
			main_ref.spawn_enemy_projectile(origin, base_dir * 380.0, Color(0.25, 0.85, 1.0))
	elif r == 1:
		# 바이러스 폭탄 투하
		var count := 4 if is_enraged else 2
		for i in count:
			var drop_x := player_ref.global_position.x + randf_range(-200.0, 200.0)
			main_ref.spawn_enemy_projectile(Vector2(drop_x, 80.0), Vector2(0, 320.0 if is_enraged else 240.0), Color(0.65, 1.0, 0.2))
	else:
		# 바닥 충격파 (점프로 회피!)
		main_ref.spawn_enemy_projectile(Vector2(global_position.x - 70, 565.0), Vector2(-460.0 if is_enraged else -330.0, 0.0), Color(1.0, 0.65, 0.15))

func take_damage(amount: int) -> void:
	if not is_active or is_dead:
		return
	hp = max(0, hp - amount)
	var tw := create_tween()
	sprite.modulate = Color(1.0, 0.4, 0.4)
	tw.tween_property(sprite, "modulate", Color(1, 1, 1), 0.1)
	emit_signal("boss_hp_changed", hp, max_hp, is_enraged, maxf(0.0, ENRAGE_TIME - fight_time))
	if hp <= 0:
		is_dead = true
		collision_layer = 0
		var dtw := create_tween()
		dtw.tween_property(sprite, "modulate:a", 0.0, 0.6)
		dtw.tween_callback(func():
			emit_signal("boss_defeated", global_position)
			queue_free()
		)
