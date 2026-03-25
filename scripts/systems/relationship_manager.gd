extends Node

# ============================================================
# RELATIONSHIP MANAGER — Singleton/Autoload
# Gestiona relaciones jugador-NPC (0 a 100)
# Controla la escalada social y desbloqueos
# ============================================================

# Umbrales de relación individual
const TIER_STRANGER    := 0
const TIER_ACQUAINTED  := 10
const TIER_FRIENDLY    := 25
const TIER_CLOSE       := 50
const TIER_CONFIDANT   := 75
const TIER_INTIMATE    := 90

const TIER_NAMES := {
	0:  "Desconocido",
	10: "Conocido",
	25: "Amigable",
	50: "Cercano",
	75: "Confidente",
	90: "Íntimo"
}

# Relaciones: { npc_id: valor (0-100) }
var _relations: Dictionary = {}

# NPCs desbloqueados (con quienes el jugador puede hablar)
var _unlocked_npcs: Array = []

# NPCs en estado de romance activo
var _romance_active: Array = []

# Datos de NPCs cargados
var _npc_data: Dictionary = {}

signal relation_changed(npc_id: String, new_value: int, old_value: int)
signal tier_reached(npc_id: String, tier: int, tier_name: String)
signal npc_unlocked(npc_id: String)
signal romance_started(npc_id: String)

func _ready() -> void:
	_load_npc_data()
	_initialize_default_relations()
	print("[RelationManager] Inicializado con %d NPCs." % _npc_data.size())

func _load_npc_data() -> void:
	var file := FileAccess.open("res://data/npcs.json", FileAccess.READ)
	if not file:
		push_error("[RelationManager] No se pudo cargar npcs.json")
		return
	var json := JSON.new()
	json.parse(file.get_as_text())
	file.close()
	for npc in json.get_data().get("npcs", []):
		_npc_data[npc["id"]] = npc

func _initialize_default_relations() -> void:
	for npc_id in _npc_data:
		var npc: Dictionary = _npc_data[npc_id]
		_relations[npc_id] = npc.get("initial_relation", 0)
		# Desbloquear NPCs de tier 1 automáticamente
		if npc.get("social_tier", 1) == 1:
			_unlocked_npcs.append(npc_id)

# ============================================================
# GETTERS
# ============================================================

func get_relation(npc_id: String) -> int:
	return _relations.get(npc_id, 0)

func get_relation_tier(npc_id: String) -> int:
	var val := get_relation(npc_id)
	if val >= TIER_INTIMATE:    return 5
	elif val >= TIER_CONFIDANT: return 4
	elif val >= TIER_CLOSE:     return 3
	elif val >= TIER_FRIENDLY:  return 2
	elif val >= TIER_ACQUAINTED:return 1
	else:                        return 0

func get_relation_name(npc_id: String) -> String:
	var val := get_relation(npc_id)
	var best_threshold := 0
	for threshold in TIER_NAMES:
		if val >= threshold and threshold > best_threshold:
			best_threshold = threshold
	return TIER_NAMES.get(best_threshold, "Desconocido")

func is_unlocked(npc_id: String) -> bool:
	return npc_id in _unlocked_npcs

func is_romanceable(npc_id: String) -> bool:
	if not npc_id in _npc_data:
		return false
	return _npc_data[npc_id].get("romanceable", false)

func is_in_romance(npc_id: String) -> bool:
	return npc_id in _romance_active

# ============================================================
# MODIFICAR RELACIONES
# ============================================================

func modify_relation(npc_id: String, amount: int) -> void:
	if not npc_id in _relations:
		_relations[npc_id] = 0

	var old_value := _relations[npc_id]

	# Carisma del jugador acelera ganancias positivas
	var car_bonus := 1.0
	if amount > 0:
		car_bonus = 1.0 + (GameManager.get_stat("CAR") - 5) * 0.05

	var new_value := clamp(old_value + int(amount * car_bonus), 0, 100)
	_relations[npc_id] = new_value

	relation_changed.emit(npc_id, new_value, old_value)

	# Verificar si se alcanzó un nuevo tier
	for threshold in TIER_NAMES:
		if old_value < threshold and new_value >= threshold:
			tier_reached.emit(npc_id, threshold, TIER_NAMES[threshold])
			print("[RelationManager] %s alcanzó tier '%s' con el jugador" % [npc_id, TIER_NAMES[threshold]])

	# Verificar desbloqueos
	_check_unlocks(npc_id)

func give_gift(npc_id: String, item_id: String) -> int:
	if not npc_id in _npc_data:
		return 0

	var npc: Dictionary = _npc_data[npc_id]
	var prefs: Dictionary = npc.get("gift_preferences", {})

	var bonus := 0
	if item_id in prefs.get("loves", []):
		bonus = 10
	elif item_id in prefs.get("likes", []):
		bonus = 5
	elif item_id in prefs.get("dislikes", []):
		bonus = -5
	elif item_id in prefs.get("hates", []):
		bonus = -15

	if bonus != 0:
		modify_relation(npc_id, bonus)

	return bonus

func complete_quest_for(npc_id: String, difficulty: String = "medium") -> void:
	var bonus_map := {"easy": 5, "medium": 10, "hard": 20, "epic": 30}
	var bonus: int = bonus_map.get(difficulty, 10)
	modify_relation(npc_id, bonus)

func betray(npc_id: String) -> void:
	modify_relation(npc_id, -40)

func defend_npc_village(npc_id: String) -> void:
	# Afecta positivamente a todos los NPCs de la misma localidad
	var npc: Dictionary = _npc_data.get(npc_id, {})
	var location: String = npc.get("location", "")
	for other_id in _npc_data:
		if _npc_data[other_id].get("location", "") == location:
			modify_relation(other_id, 8)

# ============================================================
# SISTEMA DE ESCALADA SOCIAL
# ============================================================

func _check_unlocks(npc_id: String) -> void:
	# Cuando un NPC llega a Cercano (50), puede presentar a NPCs de tier superior
	if get_relation(npc_id) < TIER_CLOSE:
		return

	var npc: Dictionary = _npc_data.get(npc_id, {})
	var next_npcs: Array = npc.get("next_tier_npcs", [])

	for next_id in next_npcs:
		if not next_id in _unlocked_npcs:
			_unlock_npc(next_id)

func _unlock_npc(npc_id: String) -> void:
	if not npc_id in _unlocked_npcs:
		_unlocked_npcs.append(npc_id)
		npc_unlocked.emit(npc_id)
		var name: String = _npc_data.get(npc_id, {}).get("name", npc_id)
		print("[RelationManager] NPC desbloqueado: %s" % name)

		# Actualizar tier social del reino correspondiente
		var npc: Dictionary = _npc_data.get(npc_id, {})
		var kingdom: String = npc.get("kingdom", "")
		var tier: int = npc.get("social_tier", 1)
		if kingdom != "":
			GameManager.unlock_social_tier(kingdom, tier)

# ============================================================
# ROMANCE
# ============================================================

func start_romance(npc_id: String) -> bool:
	if not is_romanceable(npc_id):
		return false
	if is_in_romance(npc_id):
		return false

	var npc: Dictionary = _npc_data.get(npc_id, {})
	var conditions: Dictionary = npc.get("romance_conditions", {})

	# Verificar condiciones mínimas
	if get_relation(npc_id) < conditions.get("min_relation", 75):
		return false

	var tier_req: int = conditions.get("social_tier_required", 3)
	var kingdom: String = npc.get("kingdom", "")
	if GameManager.get_social_tier(kingdom) < tier_req:
		return false

	_romance_active.append(npc_id)
	romance_started.emit(npc_id)
	print("[RelationManager] Romance iniciado con: %s" % npc_id)
	return true

# ============================================================
# GUARDADO
# ============================================================

func get_save_data() -> Dictionary:
	return {
		"relations": _relations.duplicate(),
		"unlocked_npcs": _unlocked_npcs.duplicate(),
		"romance_active": _romance_active.duplicate()
	}

func load_save_data(data: Dictionary) -> void:
	_relations = data.get("relations", {})
	_unlocked_npcs = data.get("unlocked_npcs", [])
	_romance_active = data.get("romance_active", [])
