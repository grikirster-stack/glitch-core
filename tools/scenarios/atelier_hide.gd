extends ScenarioBase
## «Скрыть рисунок этого котика» (docs/adr/0010-atelier.md, § 3 и § 7е; #1388): рисунок одного
## игрока, а не всех разом, — только на этом экране.
##  * профиль: метка игрока (PlayerTag) → ник в [access] hidden; скрыть и вернуть — запись и
##    стирание; новый ник с той же меткой — всё ещё скрыт; другой игрок — виден;
##  * игрок без метки — по нику, пока игра запущена: в профиль не пишется;
##  * кривая метка — ничего не скрыто и не записано; мусор в профиле — мимо; ник не длиннее
##    HIDDEN_NICK; меток не больше HIDDEN_MAX — забываются самые давние;
##  * есть ли что скрывать: рисунок, шапка или наряд работникам;
##  * в одиночной игре пауза «Котики в игре» не показывает: котиков товарищей нет.

const TAG_A: String = "0123456789ab"
const TAG_B: String = "fedcba987654"


func run() -> void:
	_profile()
	_tagless()
	_garbage()
	_art()
	_pause()
	finish()


func _path() -> String:
	var path: String = TestEnv.file("user://atelier_hide_scn.cfg")
	DirAccess.remove_absolute(path)
	return path


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	var path: String = _path()
	var tags: Dictionary = Atelier.read_hidden(path)
	var anya: Dictionary = {"tag": TAG_A, "nick": "Аня"}
	var boris: Dictionary = {"tag": TAG_B, "nick": "Борис"}
	ok("новое устройство: скрытых рисунков нет", tags.is_empty() and not Atelier.hides(tags, anya))
	var now: bool = Atelier.toggle_hidden(tags, anya, path)
	ok("скрыть рисунок Ани: в профиле её метка и ник, Борис виден", now and Atelier.hides(tags, anya)
			and not Atelier.hides(tags, boris) and Atelier.read_hidden(path) == {TAG_A: "Аня"},
			str(Atelier.read_hidden(path)))
	var renamed: Dictionary = {"tag": TAG_A, "nick": "Анечка"}
	ok("Аня сменила ник — метка та же, рисунок всё ещё скрыт", Atelier.hides(Atelier.read_hidden(path), renamed))
	var other_nick: Dictionary = {"tag": TAG_B, "nick": "Аня"}
	ok("чужой игрок под ником «Аня» — с другой меткой, его рисунок виден", not Atelier.hides(tags, other_nick))
	var back: bool = Atelier.toggle_hidden(tags, anya, path)
	ok("показать рисунок Ани снова: в профиле пусто", not back and not Atelier.hides(tags, anya)
			and Atelier.read_hidden(path).is_empty())


func _tagless() -> void:
	var path: String = _path()
	var tags: Dictionary = {}
	var guest: Dictionary = {"tag": "", "nick": "Гость"}
	Atelier.hidden_nicks.clear()
	var now: bool = Atelier.toggle_hidden(tags, guest, path)
	ok("игрок без метки: рисунок скрыт по нику до выхода из игры, в профиль не пишется", now
			and Atelier.hides(tags, guest) and Atelier.hidden_nicks.has("Гость") and Atelier.read_hidden(path).is_empty()
			and not Atelier.hides(tags, {"tag": "", "nick": "Гость 2"}))
	ok("игрок с меткой под тем же ником — виден: метка важнее ника", not Atelier.hides(tags, {"tag": TAG_A, "nick": "Гость"}))
	Atelier.toggle_hidden(tags, guest, path)
	ok("показать снова — ника в списке нет", not Atelier.hides(tags, guest) and Atelier.hidden_nicks.is_empty())


func _garbage() -> void:
	var path: String = _path()
	var tags: Dictionary = {}
	ok("кривая метка (чужой хост) — ничего не скрыто и не записано", not Atelier.toggle_hidden(tags, {"tag": "ZZZ", "nick": "Х"}, path)
			and tags.is_empty() and Atelier.read_hidden(path).is_empty())
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("access", "hidden", {"bad": "Х", TAG_A: 5, TAG_B: "очень-очень-длинный-ник-котика-из-соседнего-мира"})
	Profile.store(cfg, path)
	var read: Dictionary = Atelier.read_hidden(path)
	ok("мусор в профиле — мимо, ник обрезан до %d знаков" % Atelier.HIDDEN_NICK, read.size() == 1 and read.has(TAG_B)
			and String(read[TAG_B]).length() == Atelier.HIDDEN_NICK, str(read))
	var many: Dictionary = {}
	for k in Atelier.HIDDEN_MAX + 5:
		many["%012d" % (k + 1)] = "котик %d" % k
	Atelier.write_hidden(many, path)
	read = Atelier.read_hidden(path)
	ok("меток не больше %d — забываются самые давние" % Atelier.HIDDEN_MAX, read.size() == Atelier.HIDDEN_MAX
			and not read.has("%012d" % 1) and read.has("%012d" % (Atelier.HIDDEN_MAX + 5)))
	DirAccess.remove_absolute(path)


func _art() -> void:
	var heart: String = Atelier.encode(Atelier.guide_cells(0))
	var crown: String = Atelier.encode_hat(Atelier.hat_guide_cells(0))
	ok("что скрывать: рисунок, шапка или наряд работникам — да; ничего — нет",
			Atelier.has_art({"chest": heart}) and Atelier.has_art({"hat": crown}) and Atelier.has_art({"crew": heart})
			and not Atelier.has_art({"chest": "", "hat": "", "crew": ""}) and not Atelier.has_art({}))


# ------------------------------------------------------------------ ПАУЗА

func _pause() -> void:
	var pm: PauseMenu = UI.pause
	if pm == null:
		ok("пауза на месте", false)
		return
	pm.open()
	var shown: bool = pm.cats_button.visible
	var opened: bool = pm.show_cats()
	pm.close()
	ok("одиночная игра: «Котиков в игре» в паузе нет — товарищей нет", not shown and not opened)
