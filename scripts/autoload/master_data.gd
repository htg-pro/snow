extends Node
## MasterData — loads the recovered live master data (embedded copy of the
## 1.0.5 production master) and exposes it as typed catalogs.
## Source: snow_reversed/10_master_data/1.0.5_and_game.json.json
## The Cloud autoload can refresh this from the still-live CloudFront endpoint.

signal master_loaded

var tables: Dictionary = {}
var loaded_from_cloud := false


func _ready() -> void:
	var text := ""
	var f := FileAccess.open("res://data/master.json", FileAccess.READ)
	if f:
		text = f.get_as_text()
		f.close()
	if text.is_empty():
		push_error("MasterData: embedded master.json missing")
		return
	load_json(text)


func load_json(text: String) -> bool:
	var parsed = JSON.parse_string(text)
	if parsed == null or not parsed.has("gameMaster"):
		push_error("MasterData: bad master json")
		return false
	tables = parsed["gameMaster"]
	loaded_from_cloud = true
	master_loaded.emit()
	return true


func rows(table: String) -> Array:
	if not tables.has(table):
		return []
	# each table: [columns, sqlite_types, rows...]
	return tables[table].slice(2)


func dict_rows(table: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not tables.has(table):
		return out
	var t = tables[table]
	var cols: Array = t[0]
	for row in t.slice(2):
		var d := {}
		for i in cols.size():
			d[cols[i]] = row[i]
		out.append(d)
	return out


func param(keyword: String, default_val: float = 0.0) -> float:
	for d in dict_rows("parameter"):
		if d["keyword"] == keyword:
			return float(d["number"])
	return default_val


func word(keyword: String, default_val: String = "") -> String:
	for d in dict_rows("word"):
		if d["keyword"] == keyword:
			return str(d["text"])
	return default_val


# ---------- level catalog ----------

class LevelField:
	extends RefCounted
	var field_id := 1        # shape 1..9
	var gimmick_id := 0      # 0 = none, else 1..18
	var after_gimmick_id := 0  # 0 none / 1 Gondora / 2 SkiJump / 3 Trolley
	var show_speedup := false
	var show_shortcut := false
	var show_needle := false


class Level:
	extends RefCounted
	var id := 1
	var bg_id := 1
	var npc_ids: Array[int] = []   # up to 4 rivals; 0 = empty slot
	var coin := 100
	var fields: Array[LevelField] = []


func field_name(field_id: int) -> String:
	for d in dict_rows("field"):
		if d["id"] == field_id:
			return str(d["name"])
	return "Rectangle_20x24"


func gimmick_name(gimmick_id: int) -> String:
	for d in dict_rows("gimmick"):
		if d["id"] == gimmick_id:
			return str(d["name"])
	return ""


func after_gimmick_name(id: int) -> String:
	for d in dict_rows("after_gimmick"):
		if d["id"] == id:
			return str(d["name"])
	return ""


func stage_count() -> int:
	return rows("stage_order").size()


## Builds the ordered level list exactly like StageManager.CreateStage:
## stage_order -> stage -> stage_content rows for that stage.
func build_levels() -> Array[Level]:
	var levels: Array[Level] = []
	var stages := {}
	for d in dict_rows("stage"):
		stages[int(d["id"])] = d
	var contents := {}
	for d in dict_rows("stage_content"):
		var sid: int = d["stage_id"]
		if not contents.has(sid):
			contents[sid] = []
		contents[sid].append(d)
	for order in dict_rows("stage_order"):
		var lvl := Level.new()
		lvl.id = order["id"]
		lvl.coin = order["coin"]
		var st: Dictionary = stages.get(int(order["stage_id"]), {})
		lvl.bg_id = st.get("bg_id", 1)
		for part in str(st.get("npc_id_list", "")).split(","):
			lvl.npc_ids.append(int(part))
		for sc in contents.get(int(order["stage_id"]), []):
			var lf := LevelField.new()
			lf.field_id = sc["field_id"]
			lf.gimmick_id = sc["gimmick_id"]
			lf.after_gimmick_id = sc["after_gimmick_id"]
			lf.show_speedup = sc["is_show_speedup"] == 1
			lf.show_shortcut = sc["is_show_shortcut"] == 1
			lf.show_needle = sc["is_show_needle"] == 1
			lvl.fields.append(lf)
		levels.append(lvl)
	return levels


# ---------- npc / skins ----------

func npc_profile(npc_id: int) -> Dictionary:
	if npc_id <= 0:
		return {}
	for d in dict_rows("npc"):
		if d["id"] == npc_id:
			return d
	return {}


func npc_display_name() -> String:
	var names := dict_rows("npc_name")
	if names.is_empty():
		return "Rival"
	return str(names[randi() % names.size()]["npc_name"])


func skins() -> Array[Dictionary]:
	return dict_rows("skin")


func box_coins() -> Array[int]:
	var out: Array[int] = []
	for d in dict_rows("box_coin"):
		out.append(int(d["coin"]))
	return out
