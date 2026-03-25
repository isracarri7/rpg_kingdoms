extends Node2D

# ============================================================
# WORLD MAP — Script del mapa principal
# Gestiona zonas, biomas y transiciones
# ============================================================

var current_biome: String = "mixed"
var current_kingdom: String = "tierras_libres"

signal biome_entered(biome_name: String)
signal kingdom_entered(kingdom_id: String)

func _ready() -> void:
	print("[WorldMap] Mapa principal cargado.")
	print("[WorldMap] Reino actual: %s | Bioma: %s" % [current_kingdom, current_biome])

func enter_kingdom(kingdom_id: String) -> void:
	if kingdom_id == current_kingdom:
		return
	current_kingdom = kingdom_id
	GameManager.player_current_kingdom = kingdom_id
	kingdom_entered.emit(kingdom_id)
	# TODO: Cambiar música según reino
	print("[WorldMap] Entrando al reino: ", kingdom_id)

func enter_biome(biome_name: String) -> void:
	if biome_name == current_biome:
		return
	current_biome = biome_name
	biome_entered.emit(biome_name)
	print("[WorldMap] Entrando al bioma: ", biome_name)
