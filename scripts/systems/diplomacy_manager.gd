extends Node

# ============================================================
# DIPLOMACY MANAGER — Singleton/Autoload
# Gestiona las relaciones entre reinos (-100 a +100)
# ============================================================

# Umbrales de relación entre reinos
const RELATION_ALLIANCE   :=  75
const RELATION_FRIENDLY   :=  25
const RELATION_NEUTRAL    :=  -24
const RELATION_TENSE      :=  -75
const RELATION_WAR        := -100

# Multiplicadores de precio según estado diplomático
const PRICE_MOD := {
	"alliance":  0.8,   # -20% precio
	"friendly":  0.9,   # -10%
	"neutral":   1.0,
	"tense":     1.5,   # +50%
	"war":       0.0    # Sin comercio (embargo)
}

# Relaciones entre reinos: { "reino_a:reino_b": valor }
var _relations: Dictionary = {}

# Estados activos de guerra (par de reinos)
var _active_wars: Array = []

signal relation_changed(kingdom_a: String, kingdom_b: String, new_value: int)
signal war_declared(kingdom_a: String, kingdom_b: String)
signal peace_declared(kingdom_a: String, kingdom_b: String)
signal alliance_formed(kingdom_a: String, kingdom_b: String)

func _ready() -> void:
	_load_initial_relations()
	TimeManager.weekly_tick.connect(_on_weekly_tick)
	print("[DiplomacyManager] Inicializado.")

func _load_initial_relations() -> void:
	var file := FileAccess.open("res://data/kingdoms.json", FileAccess.READ)
	if not file:
		push_error("[DiplomacyManager] No se pudo cargar kingdoms.json")
		return

	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()
	if error != OK:
		push_error("[DiplomacyManager] Error parseando kingdoms.json")
		return

	var data: Dictionary = json.get_data()
	var kingdoms: Array = data.get("kingdoms", [])

	for kingdom in kingdoms:
		var kingdom_id: String = kingdom["id"]
		var relations: Dictionary = kingdom.get("initial_relations", {})
		for other_id in relations:
			var key := _make_key(kingdom_id, other_id)
			if not _relations.has(key):
				_relations[key] = relations[other_id]

	print("[DiplomacyManager] Relaciones iniciales cargadas para %d pares." % _relations.size())

# ============================================================
# GETTERS
# ============================================================

func get_relation(kingdom_a: String, kingdom_b: String) -> int:
	var key := _make_key(kingdom_a, kingdom_b)
	return _relations.get(key, 0)

func get_relation_status(kingdom_a: String, kingdom_b: String) -> String:
	var val := get_relation(kingdom_a, kingdom_b)
	if val >= RELATION_ALLIANCE:
		return "alliance"
	elif val >= RELATION_FRIENDLY:
		return "friendly"
	elif val > RELATION_NEUTRAL:
		return "neutral"
	elif val > RELATION_TENSE:
		return "tense"
	else:
		return "war"

func get_trade_price_modifier(kingdom_a: String, kingdom_b: String) -> float:
	var status := get_relation_status(kingdom_a, kingdom_b)
	return PRICE_MOD.get(status, 1.0)

func can_trade(kingdom_a: String, kingdom_b: String) -> bool:
	return get_relation_status(kingdom_a, kingdom_b) != "war"

func is_at_war(kingdom_a: String, kingdom_b: String) -> bool:
	return get_relation_status(kingdom_a, kingdom_b) == "war"

func get_all_relations() -> Dictionary:
	return _relations.duplicate()

# ============================================================
# MODIFICAR RELACIONES
# ============================================================

func modify_relation(kingdom_a: String, kingdom_b: String, amount: int) -> void:
	var key := _make_key(kingdom_a, kingdom_b)
	var old_value: int = _relations.get(key, 0)
	var new_value: int = clamp(old_value + amount, -100, 100)
	_relations[key] = new_value

	relation_changed.emit(kingdom_a, kingdom_b, new_value)

	# Verificar cambios de estado
	var old_status := _get_status_from_value(old_value)
	var new_status := _get_status_from_value(new_value)

	if old_status != "war" and new_status == "war":
		_declare_war(kingdom_a, kingdom_b)
	elif old_status == "war" and new_status != "war":
		_make_peace(kingdom_a, kingdom_b)
	elif new_status == "alliance" and old_status != "alliance":
		alliance_formed.emit(kingdom_a, kingdom_b)
		print("[DiplomacyManager] ALIANZA formada entre %s y %s" % [kingdom_a, kingdom_b])

func set_relation(kingdom_a: String, kingdom_b: String, value: int) -> void:
	var delta := value - get_relation(kingdom_a, kingdom_b)
	modify_relation(kingdom_a, kingdom_b, delta)

# ============================================================
# GUERRA Y PAZ
# ============================================================

func _declare_war(kingdom_a: String, kingdom_b: String) -> void:
	var war_key := _make_key(kingdom_a, kingdom_b)
	if not war_key in _active_wars:
		_active_wars.append(war_key)
		war_declared.emit(kingdom_a, kingdom_b)
		print("[DiplomacyManager] ⚔️ GUERRA declarada entre %s y %s" % [kingdom_a, kingdom_b])

func _make_peace(kingdom_a: String, kingdom_b: String) -> void:
	var war_key := _make_key(kingdom_a, kingdom_b)
	_active_wars.erase(war_key)
	peace_declared.emit(kingdom_a, kingdom_b)
	print("[DiplomacyManager] 🕊️ PAZ entre %s y %s" % [kingdom_a, kingdom_b])

# ============================================================
# TICK SEMANAL
# ============================================================

func _on_weekly_tick() -> void:
	# Pequeña degradación natural de relaciones tensas hacia neutral
	for key in _relations:
		var val: int = _relations[key]
		if val > 5:
			_relations[key] = val - 1  # Relaciones buenas se degradan lentamente sin mantenimiento
		elif val < -5:
			_relations[key] = val + 1  # Relaciones malas mejoran muy lentamente

# ============================================================
# UTILIDADES
# ============================================================

func _make_key(a: String, b: String) -> String:
	# Orden alfabético para que a:b == b:a
	var kingdoms := [a, b]
	kingdoms.sort()
	return kingdoms[0] + ":" + kingdoms[1]

func _get_status_from_value(val: int) -> String:
	if val >= RELATION_ALLIANCE: return "alliance"
	elif val >= RELATION_FRIENDLY: return "friendly"
	elif val > RELATION_NEUTRAL: return "neutral"
	elif val > RELATION_TENSE: return "tense"
	else: return "war"

func get_save_data() -> Dictionary:
	return {"relations": _relations.duplicate(), "active_wars": _active_wars.duplicate()}

func load_save_data(data: Dictionary) -> void:
	_relations = data.get("relations", {})
	_active_wars = data.get("active_wars", [])
