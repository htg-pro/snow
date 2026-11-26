extends Node
## GameState — global flow state mirroring the original InGameManager's
## ReactiveProperty<InGameState>: Ready -> Playing -> Win/Lose/GoalGimmick.

enum State { BOOT, HOME, READY, PLAYING, WIN, LOSE, GOAL_GIMMICK, RESULT }

signal state_changed(from: State, to: State)

var state: State = State.BOOT
var levels: Array = []          # Array[MasterData.Level]
var current_level_index := 0
var run_coin := 0               # coins gathered this run
var run_snow_peak := 0
var run_goal_snow := 0          # snow transferred into the goal ball
var speedup_timer := 0.0


func goto(next: State) -> void:
	if next == state:
		return
	var prev := state
	state = next
	state_changed.emit(prev, next)


func _ready() -> void:
	levels = MasterData.build_levels()
	sync_level_from_save()


func current_level() -> MasterData.Level:
	if levels.is_empty():
		levels = MasterData.build_levels()
	return levels[current_level_index % levels.size()]


func sync_level_from_save() -> void:
	if levels.is_empty():
		levels = MasterData.build_levels()
	current_level_index = clampi(SaveData.current_stage - 1, 0, maxi(levels.size() - 1, 0))


func advance_level() -> void:
	# SaveData records the clear and advances its 1-based stage exactly once.
	SaveData.on_stage_clear()
	sync_level_from_save()


func move_speed() -> float:
	var base := Params.MOVE_SPEED
	if speedup_timer > 0.0:
		return base * Params.MOVE_SPEEDUP_RATE
	return base


func is_speedup() -> bool:
	return speedup_timer > 0.0


func tick_speedup(delta: float) -> void:
	if speedup_timer > 0.0:
		speedup_timer = maxf(0.0, speedup_timer - delta)


## Clear payout, exactly as recovered from CarrySnowBall/RateCube logic:
## the goal ball rolls through 10 RateCubes; cube i multiplies by
## 1 + normal_goal_rate_interval * i, and the reached index is
## clamp(snow / normal_goal_consume_count, 0, 10). Coins =
## StageOrder.Coin * multiplier, plus the bonus roll: if
## Random(1..100)/100 <= clear_bonus_rate -> * clear_get_bonus_coin_mult.
func clear_payout(snow: int = 20) -> int:
	var lvl: MasterData.Level = current_level()
	var reached: int = clampi(snow / int(Params.NORMAL_GOAL_CONSUME_COUNT), 0, 10)
	var multiplier := 1 + int(Params.NORMAL_GOAL_RATE_INTERVAL) * reached
	var coins := int(lvl.coin) * multiplier
	if float(randi_range(1, 100)) / 100.0 <= Params.CLEAR_BONUS_RATE:
		coins *= int(Params.CLEAR_GET_BONUS_COIN_MULT)
	return coins


## Game over keeps a partial payout (gameover mult 2 + bonus 0.8*5 roll).
func gameover_payout(snow: int = 0) -> int:
	var lvl: MasterData.Level = current_level()
	var normal := int(lvl.coin) * Params.GAMEOVER_GET_NORMAL_COIN_MULT
	if float(randi_range(1, 100)) / 100.0 <= Params.GAMEOVER_BONUS_RATE:
		normal *= int(Params.GAMEOVER_GET_BONUS_COIN_MULT)
	return normal
