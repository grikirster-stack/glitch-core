extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_passport: паспорт котика по сети (docs/adr/0009-living-universe.md, К6; #1346). Хост
## поднимает мир с файлом «Космосклона» (worlds/kosmosklon.json: id kosmosklon — мир из списка
## «Наших миров») и пускает клиента. Протокол тот же: мир клиент узнаёт из файла в приветствии,
## паспорт — его профиль.
##  * клиент получил снимок — в его паспорте штамп «Космосклона»;
##  * вход в мир (NetWorld.joined) ставит штамп и говорит о нём строкой в ленте; повторный вход
##    второго штампа не ставит и молчит. Профиль процесса мог остаться от прежнего прогона с тем
##    же номером процесса — поэтому клиент стирает паспорт и входит ещё раз;
##  * у хоста штампа нет: это его мир, он в него не прилетал;
##  * звёздочка за помощь соседу (§ 23): хост записывает в хронику мира, что клиент положил соседу
##    блоки (то же, что делает сосед, KeeperPost.note_put), — хроника уходит клиенту, и на штампе
##    «Космосклона» в его паспорте звёздочка, в ленте — строка; вторая помощь второй звёздочки не
##    ставит. Помощь, записанная до входа, — не его: ник мог быть чужим.
## В конце хост возвращает обычный мир.

const FILE: String = "res://worlds/kosmosklon.json"
const ID: String = "kosmosklon"


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("хост: файл мира «Космосклон» применён", WorldPack.apply_text(src) == ""
			and String(WorldPack.data.get("id", "")) == ID)
	var seed0: int = World.world_seed
	_make(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	var had: int = Passport.stamp_of(ID)
	var stamped0: int = Game.passport_stamps
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 40.0))
	await barrier("in", 1, 40.0)
	await barrier("stamped", 1, 40.0)
	ok("хост: в своём мире штампа не ставит — паспорт хоста прежний", Passport.stamp_of(ID) == had
			and Game.passport_stamps == stamped0)
	# Помощь соседу: в хронику — как это делает сосед, когда герой кладёт в его сундук нужные блоки.
	var c0: Player = hero_of(0)
	var nick: String = Chronicle.nick_of(c0) if c0 != null else ""
	var added: int = Chronicle.gift(nick, 6)
	ok("хост: помощь клиента соседу записана в хронику мира", nick != "" and added == 6, "«%s», +%d" % [nick, added])
	await barrier("helped", 1, 40.0)
	Chronicle.gift(nick, 3)
	await barrier("helped2", 1, 40.0)
	await barrier("done", 1, 40.0)
	await wait_exit([0], 20.0)
	Net.session["pack"] = ""
	WorldPack.clear()
	_make(seed0)
	ok("хост: обычный мир вернулся", not WorldPack.active())
	finish()


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(s)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	ok("c%d: мир хоста — «Космосклон», из файла в приветствии" % i, String(WorldPack.data.get("id", "")) == ID)
	ok("c%d: вошёл — в паспорте штамп «Космосклона»" % i, Passport.has(ID), str(Passport.stamps()))
	await barrier("in")
	# Паспорт с чистого листа — и вход ещё раз: штамп, строка в ленте.
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	cfg.set_value(Passport.SECTION, Passport.KEY, {})
	cfg.set_value(Passport.SECTION, Passport.KEY_HELP, {})
	Profile.store(cfg, Profile.default_path())
	UI.hud.clear_notes()
	var n0: int = Game.passport_stamps
	nw.joined.emit()
	var t0: int = Passport.stamp_of(ID)
	ok("c%d: вход в мир — штамп и строка: «Штамп мира «Космосклон» — в паспорте!»" % i, t0 > 0 and Game.passport_stamps == n0 + 1
			and note_has("Штамп мира «Космосклон» — в паспорте!"), "штампов за игру %d" % Game.passport_stamps)
	UI.hud.clear_notes()
	nw.joined.emit()
	ok("c%d: вошёл снова — второго штампа нет, время прежнее, в ленте тихо" % i, Game.passport_stamps == n0 + 1
			and Passport.stamp_of(ID) == t0 and not note_has("в паспорте"))
	var helped0: int = Game.passport_helped
	ok("c%d: до помощи звёздочки нет" % i, not Passport.has_helped(ID))
	UI.hud.clear_notes()
	await barrier("stamped")
	var star: bool = await wait_until(func() -> bool: return Passport.has_helped(ID), 8.0)
	ok("c%d: хост записал помощь соседу — хроника пришла, на штампе «Космосклона» звёздочка, в ленте строка" % i,
			star and Game.passport_helped == helped0 + 1 and note_has("Звёздочка в паспорт: ты помог соседу мира «Космосклон»"),
			"звёздочек за игру %d" % Game.passport_helped)
	UI.hud.clear_notes()
	var rx0: int = nw.chronicle_rx
	await barrier("helped")
	await wait_until(func() -> bool: return nw.chronicle_rx > rx0, 8.0)
	ok("c%d: помог ещё — хроника пришла, второй звёздочки нет, в ленте тихо" % i, nw.chronicle_rx > rx0
			and Game.passport_helped == helped0 + 1 and not note_has("Звёздочка"))
	await barrier("helped2")
	await barrier("done")
	finish()
