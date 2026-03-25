extends Node

# ============================================================
# ECONOMY MANAGER — Singleton/Autoload
# Gestiona precios dinámicos, producción y comercio entre reinos
# Formula: PRECIO = BASE × MOD_OFERTA × MOD_DEMANDA × MOD_RELACION × MOD_EVENTO
# ============================================================

# Datos de reinos cargados
var _kingdoms: Dictionary = {}        # { kingdom_id: kingdom_data }
var _resource_bases: Dictionary = {}  # { resource_id: base_price }
var _supply: Dictionary = {}          # { "kingdom_id:resource_id": cantidad }
var _demand: Dictionary = {}          # { "kingdom_id:resource_id": cantidad }
var _active_price_modifiers: Dictionary = {}  # { "kingdom_id:resource_id": [modifiers] }

signal prices_updated(kingdom_id: String)
signal resource_shortage(kingdom_id: String, resource_id: String)
signal resource_abundance(kingdom_id: String, resource_id: String)

func _ready() -> void:
	_load_kingdoms()
	_load_resources()
	_initialize_supply_demand()
	TimeManager.weekly_tick.connect(_on_weekly_tick)
	print("[EconomyManager] Inicializado con %d reinos y %d recursos." % [_kingdoms.size(), _resource_bases.size()])

# ============================================================
# CARGA DE DATOS
# ============================================================

func _load_kingdoms() -> void:
	var file := FileAccess.open("res://data/kingdoms.json", FileAccess.READ)
	if not file:
		push_error("[EconomyManager] No se pudo cargar kingdoms.json")
		return
	var json := JSON.new()
	json.parse(file.get_as_text())
	file.close()
	for kingdom in json.get_data().get("kingdoms", []):
		_kingdoms[kingdom["id"]] = kingdom

func _load_resources() -> void:
	var file := FileAccess.open("res://data/resources.json", FileAccess.READ)
	if not file:
		push_error("[EconomyManager] No se pudo cargar resources.json")
		return
	var json := JSON.new()
	json.parse(file.get_as_text())
	file.close()
	for resource in json.get_data().get("resources", []):
		_resource_bases[resource["id"]] = resource["base_price"]

func _initialize_supply_demand() -> void:
	for kingdom_id in _kingdoms:
		var kingdom: Dictionary = _kingdoms[kingdom_id]
		var production: Dictionary = kingdom.get("economy", {}).get("base_production", {})
		var consumption: Dictionary = kingdom.get("economy", {}).get("base_consumption", {})

		for resource_id in production:
			var key := "%s:%s" % [kingdom_id, resource_id]
			_supply[key] = production[resource_id]

		for resource_id in consumption:
			var key := "%s:%s" % [kingdom_id, resource_id]
			_demand[key] = consumption[resource_id]

# ============================================================
# CÁLCULO DE PRECIOS
# ============================================================

func get_price(resource_id: String, selling_kingdom: String, buying_kingdom: String) -> int:
	var base_price: float = _resource_bases.get(resource_id, 10.0)
	var mod_supply := _get_supply_modifier(resource_id, selling_kingdom)
	var mod_demand := _get_demand_modifier(resource_id, buying_kingdom)
	var mod_relation := DiplomacyManager.get_trade_price_modifier(selling_kingdom, buying_kingdom)
	var mod_event := _get_event_modifier(resource_id, selling_kingdom)

	var final_price := int(base_price * mod_supply * mod_demand * mod_relation * mod_event)
	return max(1, final_price)

func get_local_price(resource_id: String, kingdom_id: String) -> int:
	return get_price(resource_id, kingdom_id, kingdom_id)

func can_trade_between(kingdom_a: String, kingdom_b: String) -> bool:
	return DiplomacyManager.can_trade(kingdom_a, kingdom_b)

func _get_supply_modifier(resource_id: String, kingdom_id: String) -> float:
	var key := "%s:%s" % [kingdom_id, resource_id]
	var supply: int = _supply.get(key, 50)
	# Normalizado: 100 es normal. Más supply = más barato
	return clamp(100.0 / max(supply, 1), 0.5, 2.0)

func _get_demand_modifier(resource_id: String, kingdom_id: String) -> float:
	var key := "%s:%s" % [kingdom_id, resource_id]
	var demand: int = _demand.get(key, 50)
	# Más demanda = más caro
	return clamp(demand / 50.0, 0.7, 1.8)

func _get_event_modifier(resource_id: String, kingdom_id: String) -> float:
	var key := "%s:%s" % [kingdom_id, resource_id]
	var mods: Array = _active_price_modifiers.get(key, [])
	var combined: float = 1.0
	for mod in mods:
		combined *= mod
	return clamp(combined, 0.1, 5.0)

# ============================================================
# TICK SEMANAL — Actualización económica
# ============================================================

func _on_weekly_tick() -> void:
	for kingdom_id in _kingdoms:
		_process_production(kingdom_id)
		_process_consumption(kingdom_id)
		_process_inter_kingdom_trade(kingdom_id)
		_check_shortages_and_abundance(kingdom_id)
		prices_updated.emit(kingdom_id)

func _process_production(kingdom_id: String) -> void:
	var kingdom: Dictionary = _kingdoms[kingdom_id]
	var production: Dictionary = kingdom.get("economy", {}).get("base_production", {})
	for resource_id in production:
		var key := "%s:%s" % [kingdom_id, resource_id]
		_supply[key] = _supply.get(key, 0) + production[resource_id]

func _process_consumption(kingdom_id: String) -> void:
	var kingdom: Dictionary = _kingdoms[kingdom_id]
	var consumption: Dictionary = kingdom.get("economy", {}).get("base_consumption", {})
	for resource_id in consumption:
		var key := "%s:%s" % [kingdom_id, resource_id]
		var current: int = _supply.get(key, 0)
		_supply[key] = max(0, current - consumption[resource_id])
		# Si no tienen suficiente, aumenta la demanda
		if current < consumption[resource_id]:
			_demand[key] = _demand.get(key, 50) + 10

func _process_inter_kingdom_trade(kingdom_id: String) -> void:
	# Los reinos intentan comprar lo que les falta de otros reinos
	var kingdom: Dictionary = _kingdoms[kingdom_id]
	var consumption: Dictionary = kingdom.get("economy", {}).get("base_consumption", {})

	for resource_id in consumption:
		var supply_key := "%s:%s" % [kingdom_id, resource_id]
		if _supply.get(supply_key, 0) < consumption[resource_id] * 2:
			# Buscar reino con exceso
			for other_id in _kingdoms:
				if other_id == kingdom_id:
					continue
				if not DiplomacyManager.can_trade(kingdom_id, other_id):
					continue
				var other_key := "%s:%s" % [other_id, resource_id]
				var other_supply: int = _supply.get(other_key, 0)
				if other_supply > 100:
					var transfer: int = min(30, other_supply - 100)
					_supply[supply_key] = _supply.get(supply_key, 0) + transfer
					_supply[other_key] = other_supply - transfer
					break

func _check_shortages_and_abundance(kingdom_id: String) -> void:
	for resource_id in _resource_bases:
		var key := "%s:%s" % [kingdom_id, resource_id]
		var supply: int = _supply.get(key, 0)
		if supply <= 5:
			resource_shortage.emit(kingdom_id, resource_id)
		elif supply >= 500:
			resource_abundance.emit(kingdom_id, resource_id)

# ============================================================
# MODIFICADORES DE EVENTOS
# ============================================================

func add_price_modifier(resource_id: String, kingdom_id: String, modifier: float, duration_weeks: int) -> void:
	var key := "%s:%s" % [kingdom_id, resource_id]
	if not _active_price_modifiers.has(key):
		_active_price_modifiers[key] = []
	_active_price_modifiers[key].append(modifier)
	# TODO: remover después de duration_weeks (usar un timer o contador de semanas)

func remove_price_modifier(resource_id: String, kingdom_id: String, modifier: float) -> void:
	var key := "%s:%s" % [kingdom_id, resource_id]
	if _active_price_modifiers.has(key):
		_active_price_modifiers[key].erase(modifier)

# ============================================================
# SUPPLY MANUAL (para jugador)
# ============================================================

func add_supply(resource_id: String, kingdom_id: String, amount: int) -> void:
	var key := "%s:%s" % [kingdom_id, resource_id]
	_supply[key] = _supply.get(key, 0) + amount

func consume_supply(resource_id: String, kingdom_id: String, amount: int) -> bool:
	var key := "%s:%s" % [kingdom_id, resource_id]
	if _supply.get(key, 0) >= amount:
		_supply[key] -= amount
		return true
	return false

func get_supply(resource_id: String, kingdom_id: String) -> int:
	return _supply.get("%s:%s" % [kingdom_id, resource_id], 0)

# ============================================================
# GUARDADO
# ============================================================

func get_save_data() -> Dictionary:
	return {
		"supply": _supply.duplicate(),
		"demand": _demand.duplicate(),
		"modifiers": _active_price_modifiers.duplicate()
	}

func load_save_data(data: Dictionary) -> void:
	_supply = data.get("supply", {})
	_demand = data.get("demand", {})
	_active_price_modifiers = data.get("modifiers", {})
