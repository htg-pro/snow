extends Node
## Cloud — the remake's online layer, mirroring the original's infrastructure:
##  - master data refresh from the STILL-LIVE original CloudFront endpoint
##    (same URL scheme, same xor-0x31 + zip container the Unity client used)
##  - offline-first cloud save sync
##  - leaderboard (best clear streak), online-ready
##
## Everything degrades gracefully to offline: the embedded master in
## res://data/master.json is the source of truth when the network is absent.

signal master_refreshed(ok: bool)
signal save_synced(ok: bool)

const CLOUD_FRONT_ROOT := "https://d2q4k4xylv1v4f.cloudfront.net/snow/"
const MASTER_ENV := "prd"
const APP_VERSION := "1.0.5"
const SERVER_TIME_URL := "https://st.goodroid.co.jp/api/fst"

## Point this at your own backend (Firebase function / Supabase edge function /
## anything returning {"ok":true}) to enable save sync + leaderboard.
## Empty = fully offline (no data leaves the device).
var backend_url := ""
var device_id := ""
var server_time_offset := 0.0

var _master_http: HTTPRequest
var _time_http: HTTPRequest
var _sync_http: HTTPRequest


func _ready() -> void:
	randomize()
	device_id = _load_or_create_device_id()
	_master_http = _make_http(_on_master_fetched)
	_time_http = _make_http(_on_time_done)
	_sync_http = _make_http(_on_save_synced)


func _make_http(cb: Callable) -> HTTPRequest:
	var h := HTTPRequest.new()
	h.timeout = 8.0
	add_child(h)
	h.request_completed.connect(cb)
	return h


func _load_or_create_device_id() -> String:
	var path := "user://device_id.txt"
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var id := f.get_as_text().strip_edges()
		f.close()
		if not id.is_empty():
			return id
	var id := "%s-%s" % [
		OS.get_model_name().sha256_text().substr(0, 8),
		str(randi()).sha256_text().substr(0, 8),
	]
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(id)
	f.close()
	return id


# ---------------- master data refresh (original pipeline) ----------------

func refresh_master() -> void:
	# Same URL the Unity game built in DBModel.GetMasterDownloadUrl:
	# master/prd/{appVersion}_and_game.json.encrypted.zip
	var url := "%smaster/%s/%s_and_game.json.encrypted.zip" % [
		CLOUD_FRONT_ROOT, MASTER_ENV, APP_VERSION,
	]
	if _master_http.request(url) != OK:
		master_refreshed.emit(false)


func _on_master_fetched(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		master_refreshed.emit(false)
		return
	var json_text := decrypt_master_zip(body)
	if json_text.is_empty():
		master_refreshed.emit(false)
		return
	var ok := MasterData.load_json(json_text)
	master_refreshed.emit(ok)


## Reproduces MasterAPIClient.GetUnzipData: unzip container entry, then
## XOR every byte with 0x31, yielding UTF-8 JSON. Like the original, the
## container is written to a temp file first (temporaryCachePath/data.zip).
func decrypt_master_zip(data: PackedByteArray) -> String:
	var tmp_path := _temp_dir() + "/tmp_master.zip"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(data)
	f.close()
	var reader := ZIPReader.new()
	var err: int = reader.open(tmp_path)
	if err != OK:
		return ""
	var files := reader.get_files()
	if files.is_empty():
		return ""
	var inner: PackedByteArray = reader.read_file(files[0])
	reader.close()
	DirAccess.remove_absolute(tmp_path)
	var out := PackedByteArray()
	out.resize(inner.size())
	for i in inner.size():
		out[i] = inner[i] ^ 0x31
	return out.get_string_from_utf8()


static func _temp_dir() -> String:
	var t := OS.get_environment("TMPDIR")
	if t.is_empty():
		t = OS.get_environment("TEMP")
	if t.is_empty():
		t = "/tmp"
	return t


# ---------------- server time (anti-cheat anchor like the original) ----------------

func fetch_server_time() -> void:
	if _time_http.request(SERVER_TIME_URL) != OK:
		pass


func _on_time_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var d = JSON.parse_string(body.get_string_from_utf8())
	if d != null and d.has("st"):
		# "st" is AES-encrypted by the original; we only use it as a liveness
		# probe and anchor offsets on the unencrypted local clock.
		server_time_offset = 0.0


# ---------------- cloud save sync ----------------

func sync_save() -> void:
	if backend_url.is_empty():
		save_synced.emit(false)
		return
	var payload := JSON.stringify({
		"device_id": device_id,
		"coins": SaveData.coins,
		"current_stage": SaveData.current_stage,
		"best_clear_stage": SaveData.best_clear_stage,
		"clear_count": SaveData.clear_count,
		"unlocked_skins": SaveData.unlocked_skins,
		"selected_skin": SaveData.selected_skin,
		"ts": int(Time.get_unix_time_from_system()) + int(server_time_offset),
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	if _sync_http.request(backend_url + "/save", headers, HTTPClient.METHOD_POST, payload) != OK:
		save_synced.emit(false)


func _on_save_synced(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	save_synced.emit(result == HTTPRequest.RESULT_SUCCESS and code == 200)


# ---------------- leaderboard ----------------

func best_score() -> int:
	return SaveData.best_clear_stage


func submit_score() -> void:
	if backend_url.is_empty():
		return
	var payload := JSON.stringify({"device_id": device_id, "score": best_score()})
	var headers := PackedStringArray(["Content-Type: application/json"])
	_sync_http.request(backend_url + "/leaderboard", headers, HTTPClient.METHOD_POST, payload)
