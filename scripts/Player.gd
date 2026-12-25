extends CharacterBody2D
class_name PoppyPlayer

signal hp_changed(hp: int, max_hp: int)
signal hud_updated
signal toast_requested(text: String, color: Color)
signal player_died

const GRAVITY := 1550.0
const MOVE_SPEED := 330.0
const JUMP_VELOCITY := -610.0
const DOUBLE_JUMP_VELOCITY := -540.0
const ROLL_SPEED := 600.0
const ROLL_DURATION := 0.26
const ROLL_COOLDOWN := 0.65

var max_hp := 3
var hp := 3
var facing := 1
var jumps_left := 2
var gravity_scale := 1.0
var controls_enabled := true

var is_rolling := false
var roll_timer := 0.0
var roll_cd := 0.0
var invuln_timer := 0.0

# 0 = BB탄총, 1 = 근접무기, 2 = 폭탄
var active_slot := 0
var attack_cd := 0.0

# 재장전 상태
var ammo_map: Dictionary = {}
var is_reloading := false
var reload_timer := 0.0
var reload_duration := 1.0
var active_reload_attempted := false

# 스프라이트 & 애니메이션
var sprite: Sprite2D
var tex_idle: Texture2D
var tex_run1: Texture2D
var tex_run2: Texture2D
var tex_jump: Texture2D
var anim_time := 0.0

var main_ref: Node

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1

	tex_idle = load("res://assets/sprites/poppy_idle.png")
	tex_run1 = load("res://assets/sprites/poppy_run1.png")
	tex_run2 = load("res://assets/sprites/poppy_run2.png")
	tex_jump = load("res://assets/sprites/poppy_jump.png")

	sprite = Sprite2D.new()
	sprite.texture = tex_idle
	sprite.scale = Vector2(0.27, 0.27)
	sprite.position = Vector2(0, -34)
	add_child(sprite)

	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(54, 54)
	col.shape = shape
	col.position = Vector2(0, -27)
	add_child(col)

	for g_id in GameData.GUNS:
		ammo_map[g_id] = GameData.GUNS[g_id]["mag_size"]

	emit_signal("hp_changed", hp, max_hp)
	emit_signal("hud_updated")

func _physics_process(delta: float) -> void:
	if hp <= 0 or not controls_enabled:
		return

	if invuln_timer > 0.0:
		invuln_timer -= delta
		sprite.modulate.a = 0.45 if int(invuln_timer * 18.0) % 2 == 0 else 1.0
	else:
		sprite.modulate.a = 1.0

	if attack_cd > 0.0:
		attack_cd -= delta
	if roll_cd > 0.0:
		roll_cd -= delta

	_handle_weapon_switches()
	_handle_reload(delta)

	# 중력 (우주 스테이지에서는 살짝 가벼운 점프감!)
	if not is_on_floor():
		velocity.y += GRAVITY * gravity_scale * delta
	else:
		jumps_left = 2

	# 구르기 (회피)
	if is_rolling:
		roll_timer -= delta
		velocity.x = facing * ROLL_SPEED
		sprite.rotation += facing * 18.0 * delta
		if roll_timer <= 0.0:
			is_rolling = false
			sprite.rotation = 0.0
	else:
		var dir := Input.get_axis("move_left", "move_right")
		if dir != 0.0:
			facing = 1 if dir > 0.0 else -1
			velocity.x = dir * MOVE_SPEED
		else:
			velocity.x = move_toward(velocity.x, 0.0, MOVE_SPEED * 12.0 * delta)

		if Input.is_action_just_pressed("jump") and jumps_left > 0:
			if jumps_left == 2:
				velocity.y = JUMP_VELOCITY
				SoundManager.play_sfx("sfx_jump")
			else:
				velocity.y = DOUBLE_JUMP_VELOCITY
				SoundManager.play_sfx("sfx_double_jump")
				if main_ref:
					main_ref.spawn_dust(global_position, Color(1.0, 1.0, 0.85))
			jumps_left -= 1

		if Input.is_action_just_pressed("roll") and roll_cd <= 0.0:
			is_rolling = true
			roll_timer = ROLL_DURATION
			roll_cd = ROLL_COOLDOWN
			invuln_timer = max(invuln_timer, ROLL_DURATION + 0.08)
			SoundManager.play_sfx("sfx_roll")
			if main_ref:
				main_ref.spawn_dust(global_position, Color(0.95, 0.9, 0.75))

	# 공격 (Z / J / 마우스 왼쪽 클릭)
	var wants_attack := Input.is_action_pressed("attack") or (not GameData.touch_mode and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	var just_attack := Input.is_action_just_pressed("attack")
	if not is_rolling and attack_cd <= 0.0:
		if active_slot == 0 and wants_attack:
			_fire_gun()
		elif active_slot == 1 and wants_attack:
			_use_melee()
		elif active_slot == 2 and just_attack:
			_throw_bomb()

	move_and_slide()
	_update_animation(delta)

	# 구덩이 낙사 체크
	if global_position.y > 820.0:
		take_damage(1)
		if hp > 0:
			global_position = Vector2(max(120.0, global_position.x - 140.0), 420.0)
			velocity = Vector2.ZERO

func _handle_weapon_switches() -> void:
	if Input.is_action_just_pressed("slot_1"):
		active_slot = 0
		emit_signal("hud_updated")
	elif Input.is_action_just_pressed("slot_2"):
		active_slot = 1
		emit_signal("hud_updated")
	elif Input.is_action_just_pressed("slot_3"):
		active_slot = 2
		emit_signal("hud_updated")
	elif Input.is_action_just_pressed("cycle_subweapon"):
		if active_slot == 0 and GameData.unlocked_guns.size() > 1:
			var idx := GameData.unlocked_guns.find(GameData.current_gun)
			GameData.current_gun = GameData.unlocked_guns[(idx + 1) % GameData.unlocked_guns.size()]
			is_reloading = false
		elif active_slot == 1 and GameData.unlocked_melees.size() > 1:
			var idx := GameData.unlocked_melees.find(GameData.current_melee)
			GameData.current_melee = GameData.unlocked_melees[(idx + 1) % GameData.unlocked_melees.size()]
		elif active_slot == 2 and GameData.unlocked_bombs.size() > 1:
			var idx := GameData.unlocked_bombs.find(GameData.current_bomb)
			GameData.current_bomb = GameData.unlocked_bombs[(idx + 1) % GameData.unlocked_bombs.size()]
		emit_signal("hud_updated")

func _handle_reload(delta: float) -> void:
	var gun: Dictionary = GameData.GUNS[GameData.current_gun]
	if Input.is_action_just_pressed("reload") and not gun["infinite"]:
		if is_reloading and gun["reload_type"] == "active_timing" and not active_reload_attempted:
			# 돌격소총 액티브 타이밍 리로드 (진행도 45% ~ 72% 구간!)
			var prog: float = 1.0 - (reload_timer / maxf(0.01, reload_duration))
			active_reload_attempted = true
			if prog >= 0.45 and prog <= 0.72:
				_finish_reload()
				emit_signal("toast_requested", "⚡ 퍼펙트 초고속 재장전!", Color(0.35, 0.95, 1.0))
			else:
				reload_timer += 0.35
				emit_signal("toast_requested", "타이밍 실패!", Color(1.0, 0.45, 0.45))
		elif not is_reloading and ammo_map[GameData.current_gun] < gun["mag_size"]:
			_start_reload()

	if is_reloading:
		reload_timer -= delta
		if gun["reload_type"] == "spin":
			sprite.skew = sin(reload_timer * 18.0) * 0.12
		if reload_timer <= 0.0:
			_finish_reload()
		emit_signal("hud_updated")

func _start_reload() -> void:
	var gun: Dictionary = GameData.GUNS[GameData.current_gun]
	if gun["infinite"]:
		return
	is_reloading = true
	reload_duration = gun["reload_time"]
	reload_timer = reload_duration
	active_reload_attempted = false
	var msg := "재장전 중..."
	match gun["reload_type"]:
		"quick": msg = "권총 탄창 교체!"
		"spin": msg = "쌍권총 빙글빙글 재장전!"
		"active_timing": msg = "돌격소총 재장전! (초록 구간에 %s!)" % ("재장전" if GameData.touch_mode else "R")
		"heavy_single": msg = "로켓 미사일 장전 중..."
	emit_signal("toast_requested", msg, Color(0.95, 0.95, 0.65))
	emit_signal("hud_updated")

func _finish_reload() -> void:
	is_reloading = false
	sprite.skew = 0.0
	ammo_map[GameData.current_gun] = GameData.GUNS[GameData.current_gun]["mag_size"]
	SoundManager.play_sfx("sfx_reload")
	emit_signal("hud_updated")

func _fire_gun() -> void:
	var g_id := GameData.current_gun
	var gun: Dictionary = GameData.GUNS[g_id]
	if is_reloading:
		return
	if not gun["infinite"]:
		if ammo_map[g_id] <= 0:
			_start_reload()
			return
		ammo_map[g_id] -= 1

	attack_cd = gun["fire_rate"]
	var muzzle := global_position + Vector2(facing * 32.0, -34.0)

	if g_id == "energy_rifle":
		# 신화: 번개로 한 번에 좀비 3마리 처치!
		SoundManager.play_sfx("sfx_lightning")
		if main_ref:
			main_ref.fire_energy_lightning(muzzle, facing)
	elif g_id == "rocket_launcher":
		SoundManager.play_sfx("sfx_shoot", 0.05, -2.0)
		if main_ref:
			main_ref.spawn_bullet(muzzle, facing, 560.0, gun["damage"], gun["color"], true, false)
	elif g_id == "minigun":
		# 전설: 무한 총알 + 초고속 연사 + 비밀 벽 파괴 가능!
		SoundManager.play_sfx("sfx_minigun", 0.12, -8.0)
		if main_ref:
			var spread := randf_range(-40.0, 40.0)
			main_ref.spawn_bullet(muzzle + Vector2(0, randf_range(-6, 6)), facing, 820.0, gun["damage"], gun["color"], false, true, spread)
	elif g_id == "dual_pistol":
		SoundManager.play_sfx("sfx_shoot", 0.1, -5.0)
		if main_ref:
			main_ref.spawn_bullet(muzzle + Vector2(0, -6), facing, 720.0, gun["damage"], gun["color"], false, false)
			main_ref.spawn_bullet(muzzle + Vector2(0, 6), facing, 720.0, gun["damage"], gun["color"], false, false)
	else:
		SoundManager.play_sfx("sfx_shoot", 0.08, -5.0)
		if main_ref:
			main_ref.spawn_bullet(muzzle, facing, 700.0, gun["damage"], gun["color"], false, false)

	if not gun["infinite"] and ammo_map[g_id] <= 0:
		_start_reload()
	emit_signal("hud_updated")

func _use_melee() -> void:
	var m_id := GameData.current_melee
	var melee: Dictionary = GameData.MELEES[m_id]
	attack_cd = melee["cooldown"]
	if main_ref:
		main_ref.perform_melee(global_position + Vector2(facing * 36.0, -32.0), facing, m_id, melee)

func _throw_bomb() -> void:
	if GameData.bomb_count <= 0:
		emit_signal("toast_requested", "폭탄이 없어요! 보급품을 찾으세요!", Color(1.0, 0.5, 0.4))
		return
	var b_id := GameData.current_bomb
	GameData.bomb_count -= 1
	attack_cd = 0.55
	if main_ref:
		main_ref.throw_bomb(global_position + Vector2(facing * 24.0, -40.0), facing, b_id)
	emit_signal("hud_updated")

func take_damage(amount: int) -> void:
	if invuln_timer > 0.0 or hp <= 0:
		return
	hp = max(0, hp - amount)
	invuln_timer = 1.25
	velocity.y = -280.0
	velocity.x = -facing * 220.0
	SoundManager.play_sfx("sfx_hurt")
	emit_signal("hp_changed", hp, max_hp)
	if hp <= 0:
		emit_signal("player_died")

func heal(amount: int) -> void:
	hp = min(max_hp, hp + amount)
	SoundManager.play_sfx("sfx_heal")
	emit_signal("hp_changed", hp, max_hp)
	emit_signal("toast_requested", "🦴 맛있는 간식! 하트 회복!", Color(0.4, 1.0, 0.5))

func _update_animation(delta: float) -> void:
	sprite.flip_h = (facing < 0)
	if not is_on_floor():
		sprite.texture = tex_jump
	elif abs(velocity.x) > 20.0:
		anim_time += delta * 10.0
		sprite.texture = tex_run1 if int(anim_time) % 2 == 0 else tex_run2
	else:
		sprite.texture = tex_idle
