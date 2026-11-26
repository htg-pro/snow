extends Node
## Sfx — the 7 original sound effects recovered from the APK
## (hit, hyu, walk, slash, skate, explosion, cheer). The original has no BGM.

var _players: Array[AudioStreamPlayer] = []
var _walk_timer := 0.0
var _walk_player: AudioStreamPlayer

const SFX_NAMES := ["hit", "hyu", "slash", "explosion", "skate"]


func _ready() -> void:
	for n in SFX_NAMES:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://assets/audio/sfx/%s.wav" % n)
		add_child(p)
		_players.append(p)
	var cheer := AudioStreamPlayer.new()
	cheer.stream = load("res://assets/audio/jingle/cheer.wav")
	add_child(cheer)
	_players.append(cheer)
	_walk_player = AudioStreamPlayer.new()
	_walk_player.stream = load("res://assets/audio/sfx/walk.wav")
	add_child(_walk_player)


func play(n: String) -> void:
	if not SaveData.sound_enable:
		return
	var idx := SFX_NAMES.find(n)
	if idx < 0:
		return
	_players[idx].play()


## step sfx while rolling the snowball (original CharacterSnowBallRubParticle loop)
func walk_tick(delta: float, moving: bool) -> void:
	if not SaveData.sound_enable or not moving:
		return
	_walk_timer -= delta
	if _walk_timer <= 0.0:
		_walk_player.play()
		_walk_timer = 0.28


## Stops every voice and releases the streams. Teardown only; playing afterwards
## is a no-op by design.
##
## NOTE: this does NOT silence the "4 ObjectDB instances were leaked at exit"
## warning from the headless runs. Those are AudioStreamWAV/AudioStreamPlaybackWAV
## objects reclaimed by the audio server after ObjectDB cleanup has already run,
## so they are not reachable from GDScript. The warning is a shutdown-ordering
## artifact with no runtime effect; don't chase it from here.
func stop_all() -> void:
	for p in _players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	if _walk_player and is_instance_valid(_walk_player):
		_walk_player.stop()
		_walk_player.stream = null
	_walk_timer = 0.0
