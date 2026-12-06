extends CharacterBody2D
class_name ZombieEnemy

const GRAVITY := 1500.0

# normal, jogger, shield, goldbox
# Stage 2: cop, skater, brute
# Stage 3: lava_thrower, magma, bat, obsidian
# Stage 4: astro, alien_minion, zerog
var zombie_type: String = "normal"
var max_hp := 2
var hp := 2
var move_speed := 75.0
var is_dead := false
var patrol_dir := -1
var has_shield := false
var shield_blocks_left := 3
var is_flying := false
var can_shoot := false
var shoot_timer := 1.8
var shoot_interval := 2.4
var shoot_color := Color(1.0, 0.45, 0.15)
var base_scale := 0.24
var base_tint := Color(1, 1, 1)
var base_y := 0.0

var main_ref: Node
var player_ref: PoppyPlayer

var sprite: Sprite2D
var hp_bar_bg: ColorRect
var hp_bar_fill: ColorRect
var bob_time := 0.0

func setup(z_type: String, main_node: Node, player_node: PoppyPlayer) -> void:
	zombie_type = z_type
	main_ref = main_node
	player_ref = player_node

func _ready() -> void:
	collision_layer = 4
	collision_mask = 0 if is_flying else 1
	base_y = global_position.y

	var tex_path := "res://assets/sprites/zombie_normal.png"
	match zombie_type:
		"normal":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 2; move_speed = 76.0
		"jogger":
			tex_path = "res://assets/sprites/zombie_jogger.png"
			max_hp = 2; move_speed = 175.0
		"shield":
			tex_path = "res://assets/sprites/zombie_shield.png"
			max_hp = 4; move_speed = 64.0
			has_shield = true; shield_blocks_left = 3
		"goldbox":
			tex_path = "res://assets/sprites/zombie_goldbox.png"
			max_hp = 3; move_speed = 128.0
		"cop":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 3; move_speed = 118.0
			base_tint = Color(0.65, 0.82, 1.0)
		"skater":
			tex_path = "res://assets/sprites/zombie_jogger.png"
			max_hp = 2; move_speed = 235.0
			base_tint = Color(0.55, 1.0, 0.85)
		"brute":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 6; move_speed = 58.0
			base_scale = 0.34; base_tint = Color(0.88, 0.72, 0.95)
			can_shoot = true; shoot_interval = 2.6; shoot_color = Color(0.95, 0.6, 0.25)
		"lava_thrower":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 4; move_speed = 74.0
			base_tint = Color(1.0, 0.52, 0.32)
			can_shoot = true; shoot_interval = 2.1; shoot_color = Color(1.0, 0.35, 0.1)
		"magma":
			tex_path = "res://assets/sprites/zombie_jogger.png"
			max_hp = 4; move_speed = 135.0
			base_tint = Color(1.0, 0.38, 0.22)
		"bat":
			tex_path = "res://assets/sprites/zombie_jogger.png"
			max_hp = 2; move_speed = 165.0
			is_flying = true; collision_mask = 0
			base_scale = 0.19; base_tint = Color(0.75, 0.42, 0.95)
		"obsidian":
			tex_path = "res://assets/sprites/zombie_shield.png"
			max_hp = 6; move_speed = 70.0
			has_shield = true; shield_blocks_left = 3
			base_scale = 0.27; base_tint = Color(0.62, 0.52, 0.78)
		"astro":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 4; move_speed = 105.0
			base_tint = Color(0.82, 0.92, 1.0)
		"alien_minion":
			tex_path = "res://assets/sprites/zombie_jogger.png"
			max_hp = 4; move_speed = 92.0
			base_tint = Color(0.45, 1.0, 0.58)
			can_shoot = true; shoot_interval = 1.9; shoot_color = Color(0.25, 0.95, 1.0)
		"zerog":
			tex_path = "res://assets/sprites/zombie_normal.png"
			max_hp = 3; move_speed = 125.0
			is_flying = true; collision_mask = 0
			base_tint = Color(0.68, 0.85, 1.0)
	hp = max_hp

	sprite = Sprite2D.new()
	sprite.texture = load(tex_path)
	sprite.scale = Vector2(base_scale, base_scale)
	sprite.position = Vector2(0, -39.0 * (base_scale / 0.24))
	sprite.modulate = base_tint
	add_child(sprite)

	# 스테이지별 악세서리(스케이트보드 등)
	if zombie_type == "skater":
		var board := ColorRect.new()
		board.size = Vector2(50, 8)
		board.position = Vector2(-25, -8)
		board.color = Color(1.0, 0.35, 0.55)
		add_child(board)

	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(44 * (base_scale / 0.24), 68 * (base_scale / 0.24))
	col.shape = shape
	col.position = Vector2(0, -shape.size.y * 0.5)
	add_child(col)

	hp_bar_bg = ColorRect.new()
	hp_bar_bg.size = Vector2(46, 7)
	hp_bar_bg.position = Vector2(-23, -shape.size.y - 18)
	hp_bar_bg.color = Color(0.08, 0.08, 0.12, 0.9)
	add_child(hp_bar_bg)

	hp_bar_fill = ColorRect.new()
	hp_bar_fill.size = Vector2(42, 3)
	hp_bar_fill.position = Vector2(-21, -shape.size.y - 16)
	hp_bar_fill.color = Color(1.0, 0.84, 0.15) if zombie_type == "goldbox" else Color(0.98, 0.28, 0.32)
	add_child(hp_bar_fill)

func _physics_process(delta: float) -> void:
	if is_dead:
		return

	if not is_flying and not is_on_floor():
		velocity.y += GRAVITY * delta

	if is_instance_valid(player_ref) and player_ref.controls_enabled:
		var dist := player_ref.global_position.x - global_position.x
		if abs(dist) < 620.0:
			patrol_dir = 1 if dist > 0.0 else -1
			velocity.x = patrol_dir * move_speed

			if is_flying:
				bob_time += delta * 4.5
				var target_y := base_y + sin(bob_time) * 55.0
				velocity.y = (target_y - global_position.y) * 4.0

			if zombie_type == "astro" and is_on_floor() and randf() < 0.02:
				velocity.y = -460.0

			if can_shoot and abs(dist) < 520.0:
				shoot_timer -= delta
				if shoot_timer <= 0.0:
					shoot_timer = shoot_interval
					if main_ref:
						var origin := global_position + Vector2(patrol_dir * 22.0, -45.0)
						var aim := (player_ref.global_position + Vector2(0, -32.0) - origin).normalized()
						main_ref.spawn_enemy_projectile(origin, aim * 340.0, shoot_color)
		else:
			velocity.x = 0.0
			if is_flying:
				velocity.y = 0.0

		if global_position.distance_to(player_ref.global_position) < 46.0 * (base_scale / 0.24):
			player_ref.take_damage(1)
	else:
		velocity.x = 0.0

	move_and_slide()

	if not is_flying:
		bob_time += delta * (9.5 if move_speed > 130.0 else 5.0)
		sprite.position.y = -39.0 * (base_scale / 0.24) + sin(bob_time) * 3.0
	sprite.flip_h = (patrol_dir > 0)

	if zombie_type == "goldbox":
		var glow := 0.85 + 0.15 * sin(bob_time * 2.5)
		sprite.modulate = Color(1.0, glow, 0.65)

func take_damage(amount: int, from_left: bool, bypass_shield: bool = false, is_bb: bool = true) -> void:
	if is_dead:
		return

	# 방패/흑요석 좀비는 정면 일반 BB탄을 3번 막으면 방패를 떨어뜨림!
	if has_shield and not bypass_shield:
		var facing_attacker := (patrol_dir < 0 and from_left) or (patrol_dir > 0 and not from_left)
		if facing_attacker:
			shield_blocks_left -= 1
			if shield_blocks_left > 0:
				SoundManager.play_sfx("sfx_shield_clang")
				if main_ref:
					main_ref.spawn_floating_text(global_position + Vector2(0, -88), "🛡️ 팅! (%d/3)" % (3 - shield_blocks_left), Color(0.75, 0.92, 1.0))
			else:
				has_shield = false
				sprite.texture = load("res://assets/sprites/zombie_normal.png")
				SoundManager.play_sfx("sfx_shield_break")
				if main_ref:
					main_ref.spawn_floating_text(global_position + Vector2(0, -96), "💥 방패 떨어짐!", Color(1.0, 0.84, 0.2))
					main_ref.spawn_dropped_shield(global_position + Vector2(patrol_dir * 20.0, -40.0), patrol_dir)
			return

	hp -= amount
	hp_bar_fill.size.x = 42.0 * clampf(float(hp) / float(max_hp), 0.0, 1.0)

	var tw := create_tween()
	sprite.modulate = Color(1.0, 0.35, 0.35)
	tw.tween_property(sprite, "modulate", base_tint, 0.12)

	if hp <= 0:
		die(is_bb)

func die(sink_into_ground: bool = true) -> void:
	if is_dead:
		return
	is_dead = true
	collision_layer = 0
	collision_mask = 0
	hp_bar_bg.visible = false
	hp_bar_fill.visible = false
	GameData.kills += 1

	if zombie_type == "goldbox" and main_ref:
		main_ref.spawn_weapon_box(global_position + Vector2(0, -30))
	elif randf() < 0.22 and main_ref:
		main_ref.spawn_bomb_pickup(global_position + Vector2(0, -24))

	if main_ref:
		main_ref.spawn_dust(global_position, Color(0.9, 0.9, 0.9))
		main_ref.on_zombie_killed()
	SoundManager.play_sfx("sfx_zombie_sink")

	var tw := create_tween()
	if sink_into_ground and not is_flying:
		tw.set_parallel(true)
		tw.tween_property(sprite, "position:y", sprite.position.y + 72.0, 0.42).set_ease(Tween.EASE_IN)
		tw.tween_property(sprite, "scale:y", 0.02, 0.42)
		tw.tween_property(sprite, "modulate:a", 0.0, 0.42)
	else:
		tw.tween_property(sprite, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(queue_free)
