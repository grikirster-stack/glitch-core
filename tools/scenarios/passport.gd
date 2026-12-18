extends ScenarioBase
## Паспорт котика (docs/adr/0009-living-universe.md, § 9 и К6; #1346): штампы миров созвездия.
##  * новый паспорт пуст; штамп ставится один раз и помнит время первого прилёта; второй прилёт
##    его не меняет; пустой id и битая запись в профиле — без штампа;
##  * прилёт (Passport.arrive) штампует только мир из списка «Наших миров»: свой мир, мир друга и
##    мастерская — мимо; слова говорят, сколько штампов из скольких, последний — «паспорт полон»;
##  * паспорт — в профиле рядом с рыбками и ателье, ничего не стирает;
##  * одиночная игра штампа не ставит: «вошёл в мир сервера» — только у клиента;
##  * строка над карточками «Наших миров» и дата на штемпеле;
##  * карточка мира: у мира со штампом штемпель у правого края — внутри карточки, правее
##    открытки, надписи до него не доходят; без штампа штемпеля нет.

const TMP: String = "user://passport_scn.cfg"
const DAY: int = 1765886400   # 16.12.2025, полдень по UTC — дата на штемпеле «16.12»

var _path: String = ""


func run() -> void:
	_path = TestEnv.file(TMP)
	DirAccess.remove_absolute(_path)
	_profile()
	_arrive()
	_single()
	_words()
	await _card()
	DirAccess.remove_absolute(_path)
	finish()


func _worlds() -> Array:
	return WorldList.builtin()["worlds"]


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	ok("новый паспорт пуст", Passport.stamps(_path).is_empty() and not Passport.has("kosmosklon", _path)
			and Passport.count_in(_worlds(), _path) == 0)
	var first: bool = Passport.stamp("kosmosklon", DAY, _path)
	var again: bool = Passport.stamp("kosmosklon", DAY + 86400, _path)
	ok("штамп ставится один раз и помнит первый прилёт", first and not again and Passport.has("kosmosklon", _path)
			and Passport.stamp_of("kosmosklon", _path) == DAY and Passport.count_in(_worlds(), _path) == 1)
	ok("пустой id и нулевое время — без штампа", not Passport.stamp("", DAY, _path) and not Passport.stamp("murgrad", 0, _path)
			and Passport.stamps(_path).size() == 1)
	Profile.add_fish(7, _path)
	Atelier.write(Atelier.guide_cells(0), _path)
	Passport.stamp("murgrad", DAY + 60, _path)
	ok("паспорт — в профиле рядом с рыбками и рисунком: ничего не стирает", Profile.read_fish(_path) == 7
			and Atelier.read(_path) == Atelier.guide_cells(0) and Passport.stamps(_path).size() == 2)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path)
	cfg.set_value(Passport.SECTION, Passport.KEY, "не словарь")
	Profile.store(cfg, _path)
	ok("битая запись паспорта — пустой паспорт, а не ошибка", Passport.stamps(_path).is_empty())
	cfg.set_value(Passport.SECTION, Passport.KEY, {"kosmosklon": DAY, 5: DAY, "rubber_forest": "вчера", "": DAY})
	Profile.store(cfg, _path)
	ok("из битой записи берутся только целые штампы", Passport.stamps(_path) == {"kosmosklon": DAY})
	cfg.set_value(Passport.SECTION, Passport.KEY, {})
	Profile.store(cfg, _path)


# ------------------------------------------------------------------ ПРИЛЁТ

func _arrive() -> void:
	var worlds: Array = _worlds()
	ok("в списке «Наших миров» четыре мира", worlds.size() == 4, str(worlds.size()))
	var own: String = Passport.arrive("my_map", worlds, DAY, _path)
	var friend: String = Passport.arrive("", worlds, DAY, _path)
	ok("свой мир, мир друга и мастерская — мимо паспорта", own == "" and friend == "" and Passport.stamps(_path).is_empty())
	var note: String = Passport.arrive("kosmosklon", worlds, DAY, _path)
	ok("прилетел в «Космосклон» — штамп и слова: сколько из скольких",
			note == "Штамп мира «Космосклон» — в паспорте! Штампов: 1 из 4. Облети все миры!" and Passport.has("kosmosklon", _path), note)
	ok("второй прилёт — без слов и без второго штампа", Passport.arrive("kosmosklon", worlds, DAY + 600, _path) == ""
			and Passport.stamp_of("kosmosklon", _path) == DAY)
	Passport.arrive("murgrad", worlds, DAY + 1, _path)
	Passport.arrive("rubber_forest", worlds, DAY + 2, _path)
	var last: String = Passport.arrive("clockwork_yard", worlds, DAY + 3, _path)
	ok("последний мир — «паспорт полон»",
			last == "Штамп мира «Заводной двор» — в паспорте! Паспорт полон: ты побывал во всех мирах — 4 из 4."
			and Passport.count_in(worlds, _path) == 4, last)
	# Сосед, которого назвал мир из списка (WorldList.learn), — тоже мир созвездия.
	var more: Array = worlds.duplicate()
	more.append({"id": "star_garden", "title": "Звёздный сад", "biome": "meadow"})
	var garden: String = Passport.arrive("star_garden", more, DAY + 4, _path)
	ok("сосед по созвездию из списка меню — тоже штамп: 5 из 5", garden.contains("«Звёздный сад»")
			and garden.contains("5 из 5") and Passport.count_in(more, _path) == 5, garden)


# ------------------------------------------------------------------ ОДИНОЧНАЯ ИГРА

func _single() -> void:
	var before: int = Game.passport_stamps
	var had: Dictionary = Passport.stamps()
	Game._on_net_joined()
	ok("одиночная игра штампа не ставит: «вошёл в мир сервера» — только у клиента",
			not Net.is_client() and Game.passport_stamps == before and Passport.stamps() == had)


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	ok("строка «Наших миров»: пусто — как получить штамп; дальше — счёт; все — «полон»",
			Passport.line(0, 4) == "Паспорт пуст: прилетай в мир — и в паспорте появится его штамп."
			and Passport.line(2, 4) == "Паспорт: штампов 2 из 4. Облети все миры!"
			and Passport.line(4, 4) == "Паспорт полон: штампы всех миров — 4 из 4!", Passport.line(2, 4))
	ok("дата на штемпеле — день и месяц", Passport.date_text(DAY) == "16.12", Passport.date_text(DAY))


# ------------------------------------------------------------------ КАРТОЧКА

func _card() -> void:
	var card: WorldCard = WorldCard.new()
	card.size = Vector2(640.0, WorldCard.H)
	card.custom_minimum_size = card.size
	card.setup(WorldList.builtin_world("kosmosklon"))
	UI.add_child(card)
	card.position = Vector2(-4000.0, -4000.0)
	await wait(0.1)
	var bare: bool = card.stamped_at == 0
	card.stamped_at = DAY
	await wait(0.1)
	var r: Rect2 = card.stamp_rect()
	var inside: bool = Rect2(Vector2.ZERO, card.size).encloses(r)
	ok("штемпель — у правого края карточки, правее открытки, целиком на карточке", bare and inside
			and r.position.x > card.art_rect().end.x + 200.0, "штемпель %s, открытка %s" % [str(r), str(card.art_rect())])
	card.queue_free()
