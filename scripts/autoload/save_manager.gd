extends Node
## SaveData — mirrors the original Shared.Database.Player PlayerModel:
## coins, stage progress, unlocked/selected skin, settings.
## Persisted to user://save.json (original used Easy Save + sqlcipher).

const SAVE_PATH := "user://save.json"

var coins := 0
var current_stage := 1            # 1-based position in stage_order
var best_clear_stage := 0
var clear_count := 0
var gameover_count := 0
var unlocked_skins: Array[int] = [1]  # default skin id 1 = HyperCasual
var release_pool: Array[int] = []     # gacha release order (skin ids 2..9)
var selected_skin := 1
var sound_enable := true
var vibe_enable := true
var last_played_unix := 0


func _ready() -> void:
	sound_enable = Params.DEFAULT_SOUND_ENABLE == 1
	vibe_enable = Params.DEFAULT_VIBE_ENABLE == 1
	_load()


func add_coins(amount: int) -> void:
	coins = maxi(0, coins + amount)
	save()


func can_afford(price: int) -> bool:
	return coins >= price


func unlock_skin(skin_id: int) -> void:
	if skin_id not in unlocked_skins:
		unlocked_skins.append(skin_id)
	save()


func buy_skin(skin_id: int, price: int) -> bool:
	if not can_afford(price) or skin_id in unlocked_skins:
		return false
	coins -= price
	unlocked_skins.append(skin_id)
	selected_skin = skin_id
	save()
	return true


## Gacha release: the original rolls a random locked skin in release order
## (is_random_release_skin_gacha = 1) when the gift meter fills.
func roll_gacha_skin() -> int:
	var locked: Array[int] = []
	for d in MasterData.skins():
		var sid: int = d["id"]
		if sid != 1 and sid not in unlocked_skins:
			locked.append(sid)
	if locked.is_empty():
		return 0
	var pick: int = locked[randi() % locked.size()]
	unlocked_skins.append(pick)
	save()
	return pick


func on_stage_clear() -> void:
	clear_count += 1
	best_clear_stage = maxi(best_clear_stage, current_stage)
	current_stage = wrapi(current_stage + 1, 1, MasterData.stage_count() + 1)
	last_played_unix = int(Time.get_unix_time_from_system())
	save()


func on_gameover() -> void:
	gameover_count += 1
	last_played_unix = int(Time.get_unix_time_from_system())
	save()


func reset_progress() -> void:
	coins = 0
	current_stage = 1
	best_clear_stage = 0
	clear_count = 0
	gameover_count = 0
	unlocked_skins = [1]
	selected_skin = 1
	save()


func save() -> void:
	var d := {
		"coins": coins,
		"current_stage": current_stage,
		"best_clear_stage": best_clear_stage,
		"clear_count": clear_count,
		"gameover_count": gameover_count,
		"unlocked_skins": unlocked_skins,
		"selected_skin": selected_skin,
		"sound_enable": sound_enable,
		"vibe_enable": vibe_enable,
		"last_played_unix": last_played_unix,
		"version": 1,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))
		f.close()


func _load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if d == null or not d.has("version"):
		return
	coins = int(d.get("coins", 0))
	current_stage = int(d.get("current_stage", 1))
	best_clear_stage = int(d.get("best_clear_stage", 0))
	clear_count = int(d.get("clear_count", 0))
	gameover_count = int(d.get("gameover_count", 0))
	unlocked_skins = []
	for v in d.get("unlocked_skins", [1]):
		unlocked_skins.append(int(v))
	selected_skin = int(d.get("selected_skin", 1))
	sound_enable = d.get("sound_enable", true)
	vibe_enable = d.get("vibe_enable", true)
	last_played_unix = int(d.get("last_played_unix", 0))
