extends CharacterBody2D

# ============================================================
# PLAYER — Script principal del jugador
# Movimiento 8 direcciones, stats, interacciones
# ============================================================

# Velocidad base y modificadores
const BASE_SPEED := 80.0
const SPRINT_MULTIPLIER := 1.6
const DODGE_SPEED := 200.0
const DODGE_DURATION := 0.25

# Estado del jugador
var current_hp: int = 100
var max_hp: int = 100
var current_stamina: float = 100.0
var max_stamina: float = 100.0
var stamina_regen_rate: float = 15.0  # por segundo
var stamina_sprint_cost: float = 20.0  # por segundo
var stamina_dodge_cost: float = 25.0

# Estado de movimiento
var is_sprinting: bool = false
var is_dodging: bool = false
var dodge_direction: Vector2 = Vector2.ZERO
var dodge_timer: float = 0.0
var is_invincible: bool = false  # Durante esquiva

# Estado de combate
var is_attacking: bool = false
var attack_cooldown: float = 0.0
var equipped_weapon_id: String = "wooden_sword"

# Dirección del sprite (para animaciones)
var facing_direction: Vector2 = Vector2.DOWN

# NPC/objeto más cercano para interactuar
var nearby_interactable: Node = null

# Señales
signal hp_changed(current: int, max_val: int)
signal stamina_changed(current: float, max_val: float)
signal died()
signal interactable_nearby(node: Node)
signal interactable_left()

# Referencias a nodos (se asignan en _ready)
@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _interaction_area: Area2D = $InteractionArea
@onready var _hitbox: Area2D = $Hitbox

func _ready() -> void:
	_sync_stats_from_game_manager()
	GameManager.player_stats_changed.connect(_on_stats_changed)
	print("[Player] Listo. HP: %d/%d" % [current_hp, max_hp])

func _physics_process(delta: float) -> void:
	if is_dodging:
		_process_dodge(delta)
	else:
		_process_movement(delta)
		_process_stamina_regen(delta)

	if attack_cooldown > 0.0:
		attack_cooldown -= delta

	move_and_slide()

# ============================================================
# MOVIMIENTO
# ============================================================

func _process_movement(delta: float) -> void:
	var direction := Vector2.ZERO
	direction.x = Input.get_axis("move_left", "move_right")
	direction.y = Input.get_axis("move_up", "move_down")

	if direction != Vector2.ZERO:
		direction = direction.normalized()
		facing_direction = direction
		_update_animation(direction)

		is_sprinting = Input.is_action_pressed("sprint") and current_stamina > 0
		var speed := BASE_SPEED * (SPRINT_MULTIPLIER if is_sprinting else 1.0)
		velocity = direction * speed

		if is_sprinting:
			current_stamina = max(0.0, current_stamina - stamina_sprint_cost * delta)
			stamina_changed.emit(current_stamina, max_stamina)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, BASE_SPEED * 8 * delta)
		is_sprinting = false
		_play_idle_animation()

func _process_stamina_regen(delta: float) -> void:
	if not is_sprinting and current_stamina < max_stamina:
		current_stamina = min(max_stamina, current_stamina + stamina_regen_rate * delta)
		stamina_changed.emit(current_stamina, max_stamina)

func _process_dodge(delta: float) -> void:
	dodge_timer -= delta
	velocity = dodge_direction * DODGE_SPEED
	if dodge_timer <= 0.0:
		is_dodging = false
		is_invincible = false
		velocity = Vector2.ZERO

# ============================================================
# INPUT
# ============================================================

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("attack") and not is_attacking and attack_cooldown <= 0.0:
		_perform_attack()
	elif event.is_action_pressed("dodge") and not is_dodging and current_stamina >= stamina_dodge_cost:
		_perform_dodge()
	elif event.is_action_pressed("interact"):
		_try_interact()
	elif event.is_action_pressed("inventory"):
		# TODO: Abrir UI de inventario
		print("[Player] Abriendo inventario...")
	elif event.is_action_pressed("map"):
		# TODO: Abrir mapa del mundo
		print("[Player] Abriendo mapa...")

# ============================================================
# COMBATE
# ============================================================

func _perform_attack() -> void:
	is_attacking = true
	# Calcular cooldown según arma equipada y DES
	var base_cooldown := 0.5
	var des_bonus := GameManager.get_stat("DES") * 0.01
	attack_cooldown = max(0.2, base_cooldown - des_bonus)

	_play_attack_animation()
	# TODO: Aplicar daño a enemigos en rango cuando haya sistema de combate
	print("[Player] Ataque con: ", equipped_weapon_id)

	await get_tree().create_timer(0.3).timeout
	is_attacking = false

func _perform_dodge() -> void:
	if velocity != Vector2.ZERO:
		dodge_direction = velocity.normalized()
	else:
		dodge_direction = facing_direction

	is_dodging = true
	is_invincible = true
	dodge_timer = DODGE_DURATION
	current_stamina -= stamina_dodge_cost
	stamina_changed.emit(current_stamina, max_stamina)

func take_damage(amount: int) -> void:
	if is_invincible:
		return

	var defense := 0  # TODO: Calcular según armadura equipada
	var actual_damage := max(1, amount - defense)
	current_hp = max(0, current_hp - actual_damage)
	hp_changed.emit(current_hp, max_hp)

	if current_hp <= 0:
		_die()

func heal(amount: int) -> void:
	current_hp = min(max_hp, current_hp + amount)
	hp_changed.emit(current_hp, max_hp)

func _die() -> void:
	print("[Player] Ha muerto.")
	died.emit()
	# TODO: Pantalla de muerte

# ============================================================
# INTERACCIÓN
# ============================================================

func _try_interact() -> void:
	if nearby_interactable and nearby_interactable.has_method("interact"):
		nearby_interactable.interact(self)

func _on_interaction_area_body_entered(body: Node) -> void:
	if body.has_method("interact"):
		nearby_interactable = body
		interactable_nearby.emit(body)

func _on_interaction_area_body_exited(body: Node) -> void:
	if body == nearby_interactable:
		nearby_interactable = null
		interactable_left.emit()

# ============================================================
# ANIMACIONES (Placeholder hasta tener sprites reales)
# ============================================================

func _update_animation(direction: Vector2) -> void:
	if not _sprite:
		return
	var anim := "walk_"
	if abs(direction.x) > abs(direction.y):
		anim += "right" if direction.x > 0 else "left"
	else:
		anim += "down" if direction.y > 0 else "up"
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(anim):
		_sprite.play(anim)

func _play_idle_animation() -> void:
	if not _sprite:
		return
	var anim := "idle_"
	if abs(facing_direction.x) > abs(facing_direction.y):
		anim += "right" if facing_direction.x > 0 else "left"
	else:
		anim += "down" if facing_direction.y > 0 else "up"
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(anim):
		_sprite.play(anim)

func _play_attack_animation() -> void:
	if not _sprite:
		return
	# TODO: Animación de ataque

# ============================================================
# SYNC CON GAME MANAGER
# ============================================================

func _sync_stats_from_game_manager() -> void:
	max_hp = GameManager.get_max_hp()
	current_hp = max_hp
	max_stamina = 100.0 + GameManager.get_stat("FUE") * 5.0
	current_stamina = max_stamina

func _on_stats_changed(stat_name: String, _new_value: int) -> void:
	if stat_name == "VIT":
		var old_max := max_hp
		max_hp = GameManager.get_max_hp()
		current_hp = min(current_hp + (max_hp - old_max), max_hp)
		hp_changed.emit(current_hp, max_hp)
	elif stat_name == "FUE":
		max_stamina = 100.0 + GameManager.get_stat("FUE") * 5.0
