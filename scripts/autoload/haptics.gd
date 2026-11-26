extends Node
## Haptics — original used MoreMountains NiceVibrations; default_vibe_enable = 1.

const VIBE_SHORT := 12    # milliseconds
const VIBE_MEDIUM := 25
const VIBE_LONG := 45


func light() -> void:
	_trigger(VIBE_SHORT)


func medium() -> void:
	_trigger(VIBE_MEDIUM)


func heavy() -> void:
	_trigger(VIBE_LONG)


func _trigger(ms: int) -> void:
	if not SaveData.vibe_enable:
		return
	Input.vibrate_handheld(ms)
