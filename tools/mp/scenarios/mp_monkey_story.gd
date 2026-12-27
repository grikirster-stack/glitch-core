extends "res://tools/mp/scenarios/mp_monkey.gd"
## mp_monkey_story: «обезьянка» посреди сюжета и вражды по сети (ADR-039, правило 8; ADR-034). Сервер без своего
## героя и двое клиентов жмут что попало, как в mp_monkey, а хост носит их по местам истории: к колокольчику, к лапе
## с лепестками, к терминалам; меняет час, мигает лампой, шлёт сигнал, засчитывает дела двора. Клиенты поют,
## звонят, читают и командуют на ярмарке — в любом порядке и оба сразу.
##
## В конце у сервера и у каждого клиента один мир и одна история: озеро, имена за ним, стук, письма, сигналы, книга
## ярмарки. Сон Гостя у каждого свой, его не сверяем.
##
## Долгая проба руками: -- --mp-scenario=mp_monkey_story --seed=7 --fuzz-ops=1000

const Story: GDScript = preload("res://tools/scenarios/monkey_story.gd")
const Fair = preload("res://scripts/world/neighbor_fair.gd")
## Доля дел истории у хоста: остальное — обычный двор.
const STORY_SHARE: float = 0.5
## Что из книги двора на ярмарке видит и клиент.
const BOOK: Array = ["id", "phase", "target", "rounds", "wins", "losses", "result", "flags"]


func _hands() -> GDScript:
	return Story


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	Story.open_story()
	await super()
	Knock.staged = false
	RollCall.staged = false
	RollCallFx.stop()


## История начата с любого места: вечер первого дня или озеро уже светится; оба двора на ярмарке.
func _prepare(heroes: Array) -> void:
	Game.day_number = _rng.randi_range(1, 4)
	if Game.day_number > 1:
		Game.star_song.fallen = true
		Game.star_song.awake = _rng.randf() < 0.7
		Game.star_echo.share()
	for p: Player in heroes:
		Game.fair.command(p, Fair.Act.JOIN)
	print("  сюжет: день %d, лапа %s" % [Game.day_number, str(Game.star_song.awake)])


func _carry(p0: Player, hands: ScenarioBase) -> void:
	if _rng.randf() >= STORY_SHARE:
		super(p0, hands)
		return
	if not is_instance_valid(p0) or p0.dead or p0.house != null or p0.riding >= 0 or p0.sleeping:
		return
	var echo: StarEcho = Game.star_echo
	var r: float = _rng.randf()
	if r < 0.2:
		_put(p0, HomeYard.bell_pos(World.beacon_cell) + Vector2(_rng.randf_range(-6.0, 6.0), -11.0))
	elif r < 0.55 and echo.bank != StarEcho.NO_BANK:
		for i in 3:
			p0.inv.slots[i] = ItemStack.new(Herbarium.petal(_rng.randi_range(1, 7)), 2)
		p0.inv.changed.emit()
		_put(p0, World.cell_to_world(echo.bank) + Vector2(_rng.randf_range(-10.0, 4.0), -4.0))
	elif r < 0.65 and not World.terminals.is_empty():
		_put(p0, World.cell_to_world(World.terminals[_rng.randi_range(0, World.terminals.size() - 1)]) + Vector2(0.0, -8.0))
	elif r < 0.8:
		Game.time_of_day = Story.HOURS[_rng.randi_range(0, Story.HOURS.size() - 1)]
	elif r < 0.86:
		hands.send_signal(_rng)
	elif r < 0.92:
		hands.call_by_lamp(p0, _rng)
	else:
		hands.finish_work(p0, _rng)


func _put(p0: Player, at: Vector2) -> void:
	p0.global_position = at
	p0.vel = Vector2.ZERO


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	Story.open_story()
	await super(i)


# ------------------------------------------------------------------ ОБЩЕЕ

func _state(hero: Player) -> Dictionary:
	var out: Dictionary = super(hero)
	var song: Dictionary = Game.star_song.save_state()
	song.erase("dream")
	var pages: Array = Tech.read_chapters.duplicate()
	pages.sort()
	var book: Dictionary = Game.fair.view(hero)
	var said: Array = BOOK.map(func(key: String) -> String: return "%s %s" % [key, str(book.get(key))])
	out["история"] = {"озеро": str(song), "стук": Game.knock.state, "версии": Game.knock.told, "письма": str(pages),
			"сигналы": Game.signal_sends, "ярмарка": ", ".join(PackedStringArray(said))}
	return out
