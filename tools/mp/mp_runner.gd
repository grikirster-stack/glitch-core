class_name MpRunner
extends ScenarioRunner
## Харнесс сетевых сценариев (ADR-002, § 4.10, уровень 2): настоящая игра, хост и
## клиенты — отдельные headless-процессы на 127.0.0.1.
##
##   godot --headless --path . -- --mp-scenario=<имя|all> --seed=31337 [--mp-clients=N]
##
## Хост-процесс поднимает сервер на 127.0.0.1:(24700 + pid % 200) (занят — следующий
## порт) и запускает клиентов OS.execute_with_pipe с флагами
##   --headless --path <проект> -- --mp-join=127.0.0.1:<порт> --mp-role=<i>
##   --mp-scenario=<имя> --seed=<сид> --mp-uid=<1000+i> [аргументы сценария]
## Вывод клиентов хост перепечатывает с префиксом [cN] (ошибки — [cN!]) и складывает
## их строки «ИТОГ: проверок N, провалов M» в общий итог. Клиент, который не уложился
## в время сценария, убивается (OS.kill) — это провал. Висящих процессов не остаётся:
## у клиента свой сторож времени, хост при выходе добивает всех живых.
##
## Сценарий — наследник MpScenarioBase (tools/mp/mp_scenario_base.gd): run_host() и
## run_client(i), точки синхронизации — await barrier("имя").
## Каждый сетевой PR добавляет свои сценарии строкой в MP_REGISTRY.

const MP_DIR: String = "res://tools/mp/scenarios/"
## Время на сценарий целиком (хост и все клиенты), мс; ключ "timeout_ms" — свой предел.
const MP_TIMEOUT_MS: int = 90000
const PORT_BASE: int = 24700
const PORT_SPREAD: int = 200
const PORT_TRIES: int = 10
## Только петля: на Windows привязка к внешнему интерфейсу вызывает окно брандмауэра.
const LOOPBACK: String = "127.0.0.1"
## Клиент сам выходит, если сценарий завис дольше предела на столько, мс.
const CLIENT_GRACE_MS: int = 5000

const MP_REGISTRY: Dictionary = {
	# --- Основа сети (MP-A, #86) ---
	"mp_smoke": {"file": "mp_smoke.gd", "title": "сеть: дым", "clients": 5,
		"desc": "хост + 3 клиента входят: ник («Аня 2»), вид, uid, сид; 5-й — «мест нет»; чужой proto — отказ"},
	# --- Мир по сети (MP-C, #88) ---
	"mp_join_snapshot": {"file": "mp_join_snapshot.gd", "title": "сеть: вход снимком", "clients": 1,
		"desc": "хост копает, строит, льёт воду; клиент входит позже — хэши тайлов, воды, построек равны; у клиента вода, питание, цель, угроза не считаются"},
	"mp_world_deltas": {"file": "mp_world_deltas.gd", "title": "сеть: мир дельтами", "clients": 1,
		"desc": "бот хоста копает и рушит «озеро с полки» (§ 9.1) — у клиента те же тайлы и вода; замер Б/с"},
	# --- Игроки по сети (MP-D, #89) ---
	"mp_move": {"file": "mp_move.gd", "title": "сеть: движение и марионетки", "clients": 2,
		"desc": "клиент ходит и прыгает: хост p95 ≤ 2 px, марионетка у второго ≤ 1 клетки; поправка; «без связи»"},
	"mp_dedicated": {"file": "mp_dedicated.gd", "title": "сеть: выделенный сервер", "clients": 2,
		"dedicated": true,
		"desc": "хост --server без своего героя: у клиентов нет его марионетки и строки в лобби, он не цель фантомам и не занимает места; директор теней считает от игрока, а не от него: эхо выходит у клиента и идёт к клиенту, путь к клетке над миром не ищется, награду за налёт получает игрок; оба клиента видят друг друга; котолёт летает только над своей планетой: один в кабине видит звёзды и получает рыбок, второй остаётся на земле, мир и площадка те же"},
	"mp_rocket": {"file": "mp_rocket.gd", "title": "сеть: котолёт и перелёт", "clients": 1, "timeout_ms": 150000,
		"desc": "хост строит котолёт и садится; у клиента котолёт и «на борту 1 из 2»; клиент садится, кнопка — отсчёт, полёт; TRAVEL — у клиента мир «Снега» по тому же сиду, котолёт, рюкзак на месте, дельты мира идут"},
	"mp_universe": {"file": "mp_universe.gd", "title": "сеть: вселенная — процесс на биом", "clients": 1,
		"dedicated": true, "timeout_ms": 180000,
		"desc": "выделенный сервер во вселенной: клиент садится, кнопка — сервер пишет героя в общую папку, поднимает процесс «Снега» и шлёт TRAVEL с портом; клиент переподключается, рюкзак тот же, котолёт у лагеря"},
	"mp_world_pack": {"file": "mp_world_pack.gd", "title": "сеть: свой мир сервера", "clients": 1, "timeout_ms": 120000,
		"desc": "хост со своим миром (worlds/star_garden.json): клиент получает файл в приветствии, тот же мир по сверке, свои блоки, жители, главы и правила; потом обычный мир"},
	"mp_village": {"file": "mp_village.gd", "title": "сеть: задания Мурграда", "clients": 2,
		"desc": "жители у клиентов; клиент сдаёт задание Рыжику — руда списана у прокси, награда в его INV, реплика лично, состояние деревни у всех"},
	"mp_drop": {"file": "mp_drop.gd", "title": "сеть: выброшенное не возвращается", "clients": 2, "timeout_ms": 150000,
		"desc": "клиент бросает камень в стенку — тот падает у ног: хост помнит бросившего, вещь лежит и в рюкзак не возвращается, у клиента она с экрана не пропадает и ему сказано, как взять обратно; товарищ подошёл — взял сразу; клиент бросил ещё, отошёл дальше десяти клеток и вернулся — подобрал"},
	"mp_house": {"file": "mp_house.gd", "title": "сеть: в гостях — в домике герой не цель и не «ходит по улице»", "clients": 2,
		"timeout_ms": 120000,
		"desc": "снаружи звёздочка ниндзя ранит героя клиента; клиент вошёл в домик — хост узнаёт по биту ввода: прокси не цель, с улицы не виден, та же звёздочка урона не наносит; у второго клиента на улице марионетка товарища спрятана; второй вошёл в тот же домик — товарищи видят друг друга поверх карты домика; первый вышел — снова цель и виден, звёздочка ранит"},
	"mp_birds": {"file": "mp_birds.gd", "title": "сеть: элитры и ночные птицы", "clients": 2, "timeout_ms": 120000,
		"desc": "птицы у клиентов там же, где у хоста; клиент планирует — прокси и марионетка с крыльями; клиент сбивает птицу — элитры в рюкзак; птицу в полёте — по марионетке; днём стая улетает у всех"},
	"mp_logic": {"file": "mp_logic.gd", "title": "сеть: логика на лучах", "clients": 1, "timeout_ms": 90000,
		"desc": "клиент жмёт E у рычага — у хоста рычаг включён, дверь на луче открылась створкой; у клиента рычаг, тонкий луч за ним и открытая дверь; ещё E — обратно"},
	"mp_clockwork": {"file": "mp_clockwork.gd", "title": "сеть: заводной котик", "clients": 1, "timeout_ms": 90000,
		"desc": "клиент набирает ленту в окне пульта и жмёт «пуск» — исполняет хост; клиент видит ленту, котика, выполняемую клетку и «готово»; вторая лента ведёт в стену — отказ с причиной и клеткой ленты у клиента; «на место» — котик у пульта у обоих; этап 4: клиент включает рычаг — луч в пульт, котика пускает хост, клиент видит ход и плитку, нажатую заводным котиком"},
	"mp_dig_under": {"file": "mp_dig_under.gd", "title": "сеть: клиент копает под собой (#421)", "clients": 1, "timeout_ms": 60000,
		"desc": "клиент держит ЛКМ по клетке под лапами 3,5 с — у хоста клетка воздух, прокси опустился; у клиента дельта и свой кот ниже"},
	"mp_cableway": {"file": "mp_cableway.gd", "title": "сеть: канатка", "clients": 1, "timeout_ms": 90000,
		"desc": "клиент садится в гондолу сам (IF_RIDE) — хост видит седока и отправляет её; у клиента гондола едет, герой в ней, позиции не отброшены; на опоре — выход; E с тросом у опоры — канат натягивает прокси, связь приходит клиенту"},
	"mp_cable_cargo": {"file": "mp_cable_cargo.gd", "title": "сеть: грузовая гондола", "clients": 1, "timeout_ms": 150000,
		"desc": "клиент зовёт гондолу E по опоре — хост грузит в неё заказанное из сундука клиента и отправляет; клиент видит груз в кабинке (вместо uid хозяина — метка) и подсказку опоры с грузом; у дальней опоры груз ложится в ящик заказа, клиент видит счёт по записи сети; клиент едет в гондоле туда и обратно — остаток заказа она довозит сама"},
	"mp_rental": {"file": "mp_rental.gd", "title": "сеть: прокат курорта — срок, хозяин, выручка", "clients": 1, "timeout_ms": 120000,
		"desc": "хост ставит прокат и владеет им; клиент берёт санки за свои рыбки — прокатная копия (INV) и срок (Ev.RENT) приходят, рыбки получает хозяин; срок выходит у хоста — санки у клиента пропадают; хозяин гибнет — прокат ничей, клиент занимает его и берёт бесплатно"},
	"mp_ski": {"file": "mp_ski.gd", "title": "сеть: горнолыжный курорт", "clients": 1, "timeout_ms": 90000,
		"desc": "хост строит снежную гору, кладёт санки и шейпер; клиент сам съезжает на санках (горки у себя), хост не отбрасывает позиции на горках; шейпер клиента лепит горку у хоста, дельта приходит клиенту"},
	"mp_rubber": {"file": "mp_rubber.gd", "title": "сеть: резина — отскок у клиента, урон у хоста", "clients": 1, "timeout_ms": 120000,
		"desc": "хост строит батуты в один и в три слоя; клиент падает с тридцати клеток и отскакивает у себя, хост по пакетам ввода засчитывает падение по правилам резины — урон смягчён, а не снят; дальше батут не ушибает; клиент раскачивается до потолка трёх слоёв — хост позиции не отбрасывает и здоровье не трогает"},
	"mp_star_pie": {"file": "mp_star_pie.gd", "title": "сеть: звёздочка ниндзя в лапах и пирог своими лапами", "clients": 1, "timeout_ms": 150000,
		"desc": "звёздочка ниндзя втыкается в стенку у хоста — клиент видит её воткнутой, ему говорят, что её можно забрать; подошёл — она в его рюкзаке; ПКМ клиента бросает её у хоста по пакету ввода, она втыкается в другую стенку; хост ставит печку и даёт припасы — E клиента закладывает их, клиент видит, что пирог печётся, и получает пирог; список растений (колоски, гнёзда пыхтунов) у клиента тот же, что у хоста, E клиента срезает колосья"},
	"mp_worm": {"file": "mp_worm.gd", "title": "сеть: Большой червь", "clients": 1, "timeout_ms": 120000,
		"desc": "червь у героя клиента глубоко под землёй: марионетка там же, голова к герою; укус — здоровье падает, червь рядом; взмах клиента по колечку тела ранит, добивает — уползает у обоих, рудный клубок клиенту (#417)"},
	"mp_worm_pet": {"file": "mp_worm_pet.gd", "title": "сеть: ручной червь", "clients": 1, "timeout_ms": 150000,
		"desc": "клиент дважды угощает червя по E — у хоста тот заселяется в нору клиента, у клиента нора показывает своего червя; вишни клиента — в кормушку, рейс приносит уголь в ящик запроса; ПКМ клиента меняет образец; рост червя виден клиенту, E клиента надевает Каменный зуб и украшает нору; набег: предупреждение хозяину, дикий червь жуёт и у клиента, ящик опрокинут"},
	"mp_workers": {"file": "mp_workers.gd", "title": "сеть: хозяйство — работники", "clients": 1, "timeout_ms": 120000,
		"desc": "у тележки клиента остаётся расколдованный котик: клиент видит имя, счёт за смену и подсказку, гладит его по E; новая смена — работник ждёт рыбку, клиент по E кладёт рыбки в копилку, у хоста работник берёт одну и снова возит; чужую копилку не открыть"},
	"mp_stall": {"file": "mp_stall.gd", "title": "сеть: хозяйство — прилавок", "clients": 1, "timeout_ms": 120000,
		"desc": "прилавок клиента считает хост: клиент видит очередь, заказ и терпение, по E отдаёт уголь из своего рюкзака — покупатель доволен, сердечко хозяйству, рыбка в кошелёк клиента; второй покупатель берёт из сундука сам; клиент снимает свой прилавок [X], сердечки остаются за ним"},
	"mp_fishing": {"file": "mp_fishing.gd", "title": "сеть: хозяйство — рыбалка", "clients": 1, "timeout_ms": 120000,
		"desc": "запас рыбы в пруду считает хост: клиент видит его в подсказке удочки, закидывает по E, тянет, когда клюёт, — рыбка в его кошельке, запас меньше у всех; ранний рывок рыбу не тратит; рыбка лапками в диком озере — командой InvOp.FISH из того же запаса"},
	"mp_pond": {"file": "mp_pond.gd", "title": "сеть: хозяйство — свой пруд", "clients": 1, "timeout_ms": 120000,
		"desc": "воду считает хост: клиент ПКМ пустым ведром черпает клетку воды — ведро воды приходит ему в рюкзак, вода убывает у обоих; ПКМ полным ведром в яму — вода появляется у обоих; E у дождевой бочки набирает ведро; рыбку из ведра клиент выпускает в пруд — запас у хоста"},
	"mp_light_flower": {"file": "mp_light_flower.gd", "title": "сеть: цветок света", "clients": 1, "timeout_ms": 120000,
		"desc": "рост считает хост: клиент видит луч на своём ростке и раскрывшийся цветок из пакета сети, росток стоит на его доске хозяйства; E у цветка — три лепестка приходят клиенту в рюкзак, цветок у обоих снова бутон"},
	"mp_light_threads": {"file": "mp_light_threads.gd", "title": "сеть: нитки света", "clients": 2, "timeout_ms": 150000,
		"chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "рюкзак считает хост, нашивка — в профиле клиента: клиент с жёлтой ниткой входит уже светящимся — нитка в приветствии, в списке игроков, на прокси и марионетке; четырёх красных лепестков мало — хост говорит, сколько нужно; семь — первое нажатие спрашивает, второе вшивает: лепестки потрачены у хоста, нитка в профиле клиента, второй клиент видит свечение без перезахода, двойник в маске светится так же; та же нитка второй раз — «уже есть»; хост вшивает нитку сам — клиенты видят"},
	"mp_light_threads_off": {"file": "mp_light_threads.gd", "title": "сеть: нитки света в игре без рисунков", "clients": 1,
		"timeout_ms": 120000, "patterns": false, "chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "хозяин игры рисунки выключил: нитка всё равно вшивается и остаётся в профиле клиента, хост помнит её и второй раз не вошьёт, а в списке игроков её нет — светиться нечему"},
	"mp_mail": {"file": "mp_mail.gd", "title": "сеть: хозяйство — почтовая ракета", "clients": 1, "timeout_ms": 120000,
		"desc": "почту считает хост: клиент видит доску заказов и по E слышит, что просит край; на рассвете ракета улетает с товаром из сундука — клиент видит взлёт и «в пути»; на следующем возвращается: письмо хозяину, рыбки в ящике, E клиента забирает их в его кошелёк"},
	"mp_pail_raid": {"file": "mp_pail_raid.gd", "title": "сеть: хозяйство — тень таскает рыбки из копилки", "clients": 1, "timeout_ms": 120000,
		"desc": "кражу считает хост: ночью тень вытаскивает рыбку из копилки клиента — у него в копилке меньше, над тенью рыбка, хозяину сказано, как её прогнать, в книге рыбок графа «тени»; хост прогоняет тень — рыбка снова в копилке, клиенту сказано, запись убавилась"},
	"mp_workbench": {"file": "mp_workbench.gd", "title": "сеть: хозяйство — верстак", "clients": 1, "timeout_ms": 120000,
		"desc": "верстак считает хост: клиент показывает образец — E со стеклом в лапе, образец приходит ему по записи сети; мастеру не хватает песка — клиент видит это в подсказке и на доске хозяйства; хост кладёт песок — мастер делает стекло, клиент видит счёт за смену"},
	"mp_farm_board": {"file": "mp_farm_board.gd", "title": "сеть: хозяйство — доска и книга рыбок", "clients": 1, "timeout_ms": 120000,
		"desc": "доску клиент собирает из своих построек, книгу рыбок ему шлёт хост: клиент видит своего работника и копилку (корзины хоста нет), продажу, улов и зарплату за смену; на новой смене сегодняшнее становится вчерашним; у хоста на доске — только своё"},
	"mp_order_box": {"file": "mp_order_box.gd", "title": "сеть: хозяйство — ящик заказа", "clients": 1, "timeout_ms": 120000,
		"desc": "заказы считает хост: клиент открывает ящик заказа, кладёт стекло из лапы в ячейку ряда — у хоста заказ, стекло остаётся у клиента; кнопка «−» убавляет число; мастер делает под заказ и встаёт — клиент видит «6 из 6» над закрытым ящиком по записи сети, «заказ выполнен» у мастера и раздел «Заказы» на доске; кнопка «+» в окне ящика запроса ставит число «сколько держать»"},
	"mp_lumber": {"file": "mp_lumber.gd", "title": "сеть: хозяйство — пенёк лесоруба", "clients": 1, "timeout_ms": 120000,
		"desc": "рубит хост: лесоруб клиента срубил посаженную яблоню — брёвна и яблоки в сундуке, на месте дерева росток; клиент видит свой пенёк с работником, счёт за смену в брёвнах на доске хозяйства и яблоню ростком в том же узле списка растений — новых растений не прибавилось"},
	"mp_fatigue": {"file": "mp_fatigue.gd", "title": "сеть: усталость и сон", "clients": 2, "timeout_ms": 90000,
		"desc": "прокси валится с ног — у владельца сон и стоп, у товарища марионетка спит; встал у всех; E у лежанки — сон на ней, владелец лёг сам, прыжок будит"},
	"mp_skills": {"file": "mp_skills.gd", "title": "сеть: навыки котика", "clients": 1, "timeout_ms": 60000,
		"desc": "клиент учит навыки в паузе — у себя сразу, хосту уровни командой InvOp.SKILLS: прокси перезаряжает Q (и копает, и держит урон) с навыками"},
	# --- Созвездие миров (ADR-009, этап К2) ---
	"mp_links": {"file": "mp_links.gd", "title": "сеть: созвездие миров — рейс в мир соседней службы и обратно", "clients": 1,
		"dedicated": true, "timeout_ms": 300000,
		"desc": "два независимых сервера знают друг о друге через общую папку: клиент садится в котолёт, сервер шлёт TRAVEL с адресом соседа, клиент переподключается и строит чужой мир по файлу из приветствия — свой герой этого мира у дверцы котолёта порта, вещей из дома нет; сам жмёт кнопку и возвращается — дома прежний рюкзак, котолёт сел у лагеря с оплаченным «обратно»"},
	# --- Хранитель мира (ADR-009, этап К1) ---
	"mp_keeper": {"file": "mp_keeper.gd", "title": "сеть: хранитель мира", "clients": 1, "timeout_ms": 150000,
		"desc": "хост применяет мир с уставом; у клиента пост хранителя и сундук там же; хост выбивает бревно — у клиента хранитель идёт к поломке с бревном и той же фразой, бревно встаёт у обоих, хранитель возвращается; E клиента у поста — ответ хоста лично ему; потом обычный мир"},
	# --- Ателье по сети (ADR-010, этап А2) ---
	"mp_atelier": {"file": "mp_atelier.gd", "title": "сеть: рисунки из ателье", "clients": 2, "timeout_ms": 90000,
		"chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "хост и два клиента, у каждого свой рисунок: в списке игроков, на прокси и на марионетках он тот же, что вышил хозяин; свой рисунок — на своём герое; «Рисунки других котиков: скрыты» прячет чужие только на этом экране; двойник в маске товарища носит его рисунок"},
	"mp_atelier_off": {"file": "mp_atelier.gd", "title": "сеть: рисунки выключены хозяином игры", "clients": 1,
		"timeout_ms": 60000, "patterns": false, "chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "игра с рисунками «выключены»: клиент узнаёт это из приветствия, в списке игроков рисунков нет, прокси, марионетки и свои герои — без рисунков, клиенту сказано об этом словами"},
	# --- ДНК котика: дерево берёт её у посадившего (#950) ---
	"mp_tree_dna": {"file": "mp_tree_dna.gd", "title": "сеть: дерево берёт ДНК посадившего", "clients": 2, "timeout_ms": 120000,
		"chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "хост и два клиента, у каждого своя нашивка: клиент сажает яблоню — у хоста росток с ДНК его нашивки, клиенту сказано, какие у неё цвета, у второго клиента росток с той же ДНК; хост скрыл чужие рисунки на своём экране — дерево второго клиента всё равно растёт по его нашивке; хост сажает сам — оба клиента получили росток с ДНК хоста"},
	"mp_tree_dna_off": {"file": "mp_tree_dna.gd", "title": "сеть: рисунки выключены — у деревьев ДНК нет", "clients": 1,
		"timeout_ms": 90000, "patterns": false, "chest": "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777",
		"desc": "хозяин игры рисунки выключил: нашивок в списке игроков нет — посаженное клиентом дерево обычное, в ателье его не зовут"},
	"mp_fireworks": {"file": "mp_fireworks.gd", "title": "сеть: фейерверки", "clients": 2, "timeout_ms": 90000,
		"desc": "клиент на элитрах жмёт F — рывок у себя, ракету тратит прокси, марионетка со следом; клиент без элитр — салют у всех"},
	"mp_actions": {"file": "mp_actions.gd", "title": "сеть: действия клиента", "clients": 2,
		"desc": "клиент копает, ставит блок, E у терминала — эффект на хосте и у второго клиента, дроп в инвентарь клиента"},
	"mp_pickup": {"file": "mp_pickup.gd", "title": "сеть: забор своей машины", "clients": 1,
		"desc": "клиент жмёт X у своей горелки — хост снимает её и возвращает предмет; ЛКМ не снимает (#309); тап клиента с телефона по плашке «Забрать» и по сундуку; хотбар прокси — шесть ячеек или десять — как у владельца, а не как у хоста"},
	"mp_bag_full": {"file": "mp_bag_full.gd", "title": "сеть: полный рюкзак и добыча на земле", "clients": 1,
		"timeout_ms": 90000,
		"desc": "рюкзак клиента полон, добыча у ног: хост её не берёт и снимает с неё срок жизни, пять минут и больше она цела; клиент её видит, она не мигает; герой ушёл и вернулся с местом в рюкзаке — подобрана вся"},
	"mp_feedback": {"file": "mp_feedback.gd", "title": "сеть: обратная связь лично", "clients": 2,
		"desc": "личное уведомление — только своему герою; Q в один кадр; удар — вспышка у раненого; обёртки player.gd"},
	# --- Фантомы и угроза на N игроков (MP-F, #92) ---
	"mp_phantoms": {"file": "mp_phantoms.gd", "title": "сеть: фантомы", "clients": 2,
		"desc": "16 фантомов: цель — ближайший доступный герой; у клиента марионетки без ИИ, p95 ≤ 24 px; двойник замирает под взглядом любого"},
	"mp_threat_scale": {"file": "mp_threat_scale.gd", "title": "сеть: угроза на N игроков", "clients": 3,
		"desc": "бюджет, cap, интервал при N = 1…4 (множители ADR-002 § 4.7, T по ADR-005 § 6.2); спавн у наименее занятого; чёрный ящик товарища; шлюз — любому герою"},
	"mp_perf": {"file": "mp_perf.gd", "title": "сеть: кадр хоста", "clients": 3,
		"desc": "4 игрока, 16 фантомов, 130 машин: p95 кадра хоста ≤ 16 мс; замер Б/с фантомов на клиента"},
	# --- Поиск в локалке и лобби (MP-H, #93) ---
	"mp_lobby": {"file": "mp_lobby.gd", "title": "сеть: поиск и лобби", "clients": 0, "timeout_ms": 75000,
		"desc": "меню двух процессов тапами: хост анонсирует, клиент находит ≤ 1.5 с (чужая сборка серая), лобби, «Готов», «Старт» — оба в мире"},
	# mp_factory снят вместе с заводом (#170).
	# --- Свет по сети (ADR-005 § 7, #180) ---
	"mp_light": {"file": "mp_light.gd", "title": "сеть: луч, ядро и кот", "clients": 0,
		"desc": "клиент ставит горелку и зеркало — луч у всех один; поворот за ≤ 2 кадра сети; вход в базу из 7 блоков и ядра с 5 дугами — карта луча и дуги побайтно; кот в ±1 клетке"},
	# --- Инвентари, крафт, сундуки по сети (MP-G, #91) ---
	"mp_inventory": {"file": "mp_inventory.gd", "title": "сеть: инвентари и сундуки", "clients": 2,
		"desc": "E у прокси открывает сундук у владельца; клики панели — команды InvOps (рука — окно); два клиента тянут одну стопку — один получает, второй — отказ, сумма предметов та же; крафт, drop, select с клиента"},
	# --- Кооператив: смерть, терминал, релей, сохранение (MP-I, #94) ---
	# mp_tech снят (#169): дерево T1–T5 больше не открывается по сети.
	"mp_death": {"file": "mp_death.gd", "title": "сеть: смерть и респаун", "clients": 2,
		"desc": "погибший: мешок только владельцу (120 с — потом любому), экран с отсчётом 15 с, камера за товарищем (A/D), респаун на базе без сдвига часов"},
	"mp_team_wipe": {"file": "mp_team_wipe.gd", "title": "сеть: вайп и хардкор", "clients": 1,
		"desc": "погибли все — через RESPAWN_DELAY все на базе, часы к рассвету, автосохранение; --hardcore — погибший зритель, погибли все — конец для всех"},
	"mp_idle_hero": {"file": "mp_idle_hero.gd", "title": "сеть: герой без дел не хранится", "clients": 2,
		"desc": "вошёл и вышел, ничего не сделав, — в парковке и в файле его нет; отошёл и взял вещь — ждёт; «сервер» в файл не идёт; файл прежней версии чистится при загрузке"},
	"mp_dawn": {"file": "mp_dawn.gd", "title": "сеть: рассвет у клиента", "clients": 1,
		"desc": "два рассвета, свои часы клиента впереди и позади хоста: у клиента одна строка «Смена N» с номером хоста и один сигнал"},
	"mp_terminal_team": {"file": "mp_terminal_team.gd", "title": "сеть: терминал — команде", "clients": 1,
		"desc": "хост и клиент держат E у одного терминала — задание и чертёж один раз на команду, всем — кто прочёл"},
	"mp_relay_coop": {"file": "mp_relay_coop.gd", "title": "сеть: релей вчетвером", "clients": 2,
		"desc": "вклад деталей двумя клиентами — у всех, второй запускает отсчёт; все дальше 12 клеток — отсчёт стоит, «без присмотра»; вернулся — идёт; клиент видит кота"},
	"mp_save_rejoin": {"file": "mp_save_rejoin.gd", "title": "сеть: сохранение и вход по uid", "clients": 3,
		"desc": "F5 хоста — версия 2 с 4 игроками по uid (замер КБ и мс); у клиента F5/F9 молчат; все вышли, загрузка, вход того же uid — его вещи и место"},
	"mp_away": {"file": "mp_away.gd", "title": "сеть: пока тебя не было", "clients": 2, "timeout_ms": 180000,
		"desc": "игрок вышел — в его записи отметка ухода (сундук, копилка, час), она же в файле мира; пока его нет, тени его копилку не трогают; вернулся через час — хост шлёт карточку: сколько не было, что прибавилось в сундуке, кто заходил; карточка открывается, мир не встаёт; тому, кто не уходил, карточки нет"},
	"mp_lapse": {"file": "mp_lapse.gd", "title": "сеть: заброшенная ферма", "clients": 2, "timeout_ms": 420000,
		"dedicated": true,
		"desc": "хозяйка в мире — из её сундука берут, как раньше; вышла — сервер запомнил час, зашла на пятидесятый день — срок идёт заново; 101-й день от первого ухода: сундук заперт — взять, забрать всё и унести пустой сундук нельзя, положить можно, отказ словами; 151-й день: сундуки и копилка ничьи, в файле мира — когда кого видели и чьё хозяйство стало общим, в снимке входа этого нет; второй игрок берёт уголь, уносит сундук и копилку, у него в хронике запись; хозяйка вернулась — герой и рюкзак на месте, карточка говорит о ставшем общим хозяйстве"},
	"mp_disconnect": {"file": "mp_disconnect.gd", "title": "сеть: обрыв и парковка", "clients": 1,
		"desc": "процесс клиента убит — по таймауту ENet герой в Net.parked (хотбар не упал, жив); тот же uid вернулся — позиция, HP, инвентарь"},
	# --- Двойник среди своих, перекличка, команда на HUD (MP-J, #95) ---
	"mp_chat": {"file": "mp_chat.gd", "title": "сеть: чат — фразы и текст с фильтром", "clients": 2, "timeout_ms": 120000,
		"chat": ChatRules.Mode.TEXT,
		"desc": "режим чата в приветствии; фраза — облачко над героем и строка HUD у всех; текст с грубым словом и телефоном приходит с кошачьими звуками, замечание — лично; частота, «только фразы», «не слушать», чат выключен настройкой; окно чата забирает ввод; мусор пропущен"},
	"mp_doppel": {"file": "mp_doppel.gd", "title": "сеть: двойник среди своих", "clients": 3, "timeout_ms": 150000,
		"desc": "4 игрока: двойник в нике и виде товарища (дальше всех от жертвы), охотится на отбившегося; маячки товарищей — 20 клеток или питание, двойника на карте нет; перекличка G — у двойника огонёк красный; удар по своему — «клац», по двойнику — «глюк»"},
	# --- Требование релея от N (#139) ---
	"mp_free_mark": {"file": "mp_free_mark.gd", "title": "сеть: метка базы и поздний вход", "clients": 1,
		"desc": "E по своему сундуку переносит метку; чужой отказывает; уже вошедший видит клетку живым GLOBAL; поздний вход после второго переноса видит новую клетку"},
	"mp_workshop": {"file": "mp_workshop.gd", "title": "сеть: 20 устройств мастерской", "clients": 1,
		"timeout_ms": 120000, "desc": "реальный выпуск, p95 и максимум интервала кадра, трафик на клиента"},
	"mp_raid_late_join": {"file": "mp_raid_late_join.gd", "title": "сеть: налёт и поздний вход", "clients": 1,
		"desc": "уже вошедший видит фазу живым GLOBAL; поздний вход получает фазу и цель"},
	"mp_relay_scale": {"file": "mp_relay_scale.gd", "title": "сеть: требование релея от N", "clients": 1,
		"desc": "N = 2 → 1 → 2 → 1: требование ×(1 + 0.25·(N−1)) одно у хоста и клиента (COOP RELAY, снимок входа); при выходе не ниже сданного, вклад цел, релей запускается"},
	# --- Пауза в сети (#119) ---
	"mp_pause": {"file": "mp_pause.gd", "title": "сеть: пауза не останавливает мир", "clients": 1,
		"desc": "ESC у клиента — панель поверх, «Сохранить» серая, бит окна у прокси, мир хоста идёт; у хоста — «Сохранить и выйти в меню», мир идёт"},
	# --- Кампания по сети (ADR-004) ---
	"mp_first_flight": {"file": "mp_first_flight.gd", "title": "сеть: Первый рейс", "clients": 1,
		"desc": "Вход посреди главы: id главы в приветствии, марионетка главы, общие записи, пеленг с пульта клиента; победа хоста — у клиента, экран итога и отметка в профиле."},
	# --- Баланс кооператива (MP-K, #96): тяжёлые боты, не в «all» и не в CI ("manual");
	# таблица по N и сидам — tools/mp_balance_probe.gd ---
	"mp_balance_night": {"file": "mp_balance_night.gd", "title": "баланс сети: ночь по шахтам", "clients": 3,
		"timeout_ms": 240000, "manual": true,
		"desc": "N героев в своих тёмных точках с 3 лампами, бьют подошедших; ночь штатным директором с формулами N: смерти, встречи и урон на героя, трафик"},
	# mp_balance_siege снят: база была из ТЭЦ и буров (#170). Ручной прогон больше не зовёт файл.
	"mp_dig_shot": {"file": "mp_dig_shot.gd", "title": "сеть: кадры подкопа у клиента", "clients": 1,
		"timeout_ms": 120000, "manual": true, "windowed": true,
		"desc": "хост копает ход до входа клиента (снимок) и после (дельты); кадры хоста и клиента в .work/mp_dig_*.png — фон хода должен совпадать"},
	"mp_balance_mining": {"file": "mp_balance_mining.gd", "title": "баланс сети: добыча командой", "clients": 3,
		"timeout_ms": 180000, "manual": true,
		"desc": "N героев одновременно копают свои жилы железной руды своим швом (клиент — через прокси): с/ед от ЛКМ до руды в своём инвентаре"},
	"mp_balance_doppel": {"file": "mp_balance_doppel.gd", "title": "баланс сети: двойник до раскрытия", "clients": 3,
		"timeout_ms": 180000, "manual": true,
		"desc": "жертва отбилась, двойник в маске товарища; бот команды: перекличка по кулдауну, ответ через 1.5 с, красный огонёк в поле зрения — бьёт: время до раскрытия, ложный красный у ответивших"},
}

## −1 — хост-процесс; 0.. — номер клиента (--mp-role).
var mp_role: int = -1
var mp_name: String = ""
var port: int = 0
## Хост: процессы клиентов текущего сценария.
var children: Array = []

var _opts: Dictionary = {}
var _sc: MpScenarioBase = null
var _sc_done: bool = false
var _deadline: int = 0
var _ran_any: bool = false
var _arrived: Dictionary = {}     ## хост: барьер → {peer_id: true}
var _passed: Dictionary = {}      ## клиент: барьер → true
var _joined_ms: Dictionary = {}   ## хост: uid → мс от запуска клиента до входа
var _launch_ms: Dictionary = {}   ## хост: uid → мс запуска процесса
var _total_re: RegEx = RegEx.create_from_string("^ИТОГ: проверок (\\d+), провалов (\\d+)")


## Имена сетевых сценариев для «all» (без "manual": боты баланса MP-K запускают по имени).
static func mp_names() -> Array:
	return MP_REGISTRY.keys().filter(func(k) -> bool: return not bool(MP_REGISTRY[k].get("manual", false)))


## --mp-shard=K/N — K-я часть списка из N, через одного: сетевые сценарии примерно равны
## по времени (10–40 с), и CI ведёт части параллельными джобами. Без флага — весь список.
static func shard_names(names: Array, args: PackedStringArray) -> Array:
	for a in args:
		if not a.begins_with("--mp-shard="):
			continue
		var kn: PackedStringArray = a.substr(11).split("/")
		if kn.size() != 2 or int(kn[1]) < 2 or int(kn[0]) < 1 or int(kn[0]) > int(kn[1]):
			continue
		var part: Array = []
		for i in names.size():
			if i % int(kn[1]) == int(kn[0]) - 1:
				part.append(names[i])
		return part
	return names


## Точка входа из main.gd (_net_runner): opts — Net.parse_args().
func start_mp(main_scene: Node, opts: Dictionary) -> void:
	scene = main_scene
	_opts = opts
	mp_role = int(opts.get("role", -1)) if opts.has("join_ip") else -1
	Net.on(NetCodec.Msg.BARRIER, _on_barrier)
	Net.on(NetCodec.Msg.BARRIER_PASS, _on_barrier_pass)
	if mp_role >= 0:
		_client_flow(String(opts.get("scenario", "")))
		return
	if not opts.has("nick"):
		Net.local_profile["nick"] = "Хост"
	Net.peer_joined.connect(_on_peer_joined)
	Net.roster_changed.connect(_share_roster)
	var names: Array = []
	for part in String(opts.get("scenario", "")).split(",", false):
		var n: String = String(part).strip_edges()
		if n == "all":
			names.append_array(mp_names())
		elif n != "":
			names.append(n)
	names = shard_names(names, OS.get_cmdline_user_args())
	scenarios_total = names.size()
	_host_flow(names)


# ------------------------------------------------------------------ ХОСТ

func _host_flow(names: Array) -> void:
	for name in names:
		await _host_one(String(name))
	_summary()


func _host_one(name: String) -> void:
	if not MP_REGISTRY.has(name):
		print("== Сетевой сценарий: %s ==" % name)
		ok("сценарий есть в реестре", false)
		return
	var reg: Dictionary = MP_REGISTRY[name]
	print("== Сетевой сценарий: %s ==" % String(reg["title"]))
	# Файл сценария не разобрался (опечатка в mp_*.gd): раньше .new() обрывал прогон молча, и
	# итог был «проверок 0, провалов 0» с кодом 0 — CI такую поломку не замечал.
	var script: Script = load(MP_DIR + String(reg["file"])) as Script
	if script == null or not script.can_instantiate():
		ok("сценарий загрузился", false, String(reg["file"]))
		return
	if _ran_any:
		_reset_world()
	_ran_any = true
	mp_name = name
	_arrived.clear()
	_joined_ms.clear()
	_launch_ms.clear()
	children.clear()
	# Выделенный сервер (--server): хост — без своего героя.
	Net.dedicated = bool(reg.get("dedicated", false))
	# Режим чата игры (docs/chat.md): как у игры, которую никто не настраивал, — только
	# фразы; сценарий чата просит свой ("chat" в реестре).
	Net.chat_mode = int(reg.get("chat", ChatRules.Mode.PHRASES))
	# Рисунки из ателье (docs/adr/0010-atelier.md): игра их раздаёт, пока сценарий не
	# попросил иное ("patterns" в реестре); рисунок самого хоста — "chest" в реестре.
	Net.patterns = bool(reg.get("patterns", true))
	Net.local_profile["chest"] = String(reg.get("chest", ""))
	if not _open_server(name):
		Net.dedicated = false
		ok("сервер поднят на %s" % LOOPBACK, false, Net.last_error)
		return
	var host_hero: Player = scene.get("player") as Player
	if host_hero != null:
		host_hero.server_ghost = Net.dedicated
	var n: int = int(_opts.get("clients", reg.get("clients", 2)))
	_sc = script.new()
	_sc.setup(self, scene)
	_sc.mp_setup(-1, n, name)
	add_child(_sc)
	_sc_done = false
	_sc.done.connect(func(): _sc_done = true)
	_deadline = Time.get_ticks_msec() + int(reg.get("timeout_ms", MP_TIMEOUT_MS))
	if _sc.auto_launch:
		for i in n:
			launch(i)
	_sc.run_host()
	while not _sc_done and Time.get_ticks_msec() < _deadline:
		await get_tree().process_frame
	if not _sc_done:
		ok("сценарий уложился в отведённое время", false,
				"%.0f с" % (float(int(reg.get("timeout_ms", MP_TIMEOUT_MS))) / 1000.0))
	# Клиенты доигрывают и выходят сами; кто не успел к сроку — убиваем.
	while _running() > 0 and Time.get_ticks_msec() < _deadline:
		await get_tree().process_frame
	_reap(true)
	for c in children:
		ok("[c%d] закончил сам, есть ИТОГ, код 0" % int(c["i"]),
				bool(c["summary"]) and int(c["code"]) == 0 and not bool(c["killed"]),
				"код %d%s" % [int(c["code"]), ", убит по таймауту" if bool(c["killed"]) else ""])
	Net.leave()
	# Рисунок хоста и режим рисунков — только этого сценария: следующий начинает без них.
	Net.patterns = true
	Net.local_profile["chest"] = ""
	if host_hero != null and is_instance_valid(host_hero):
		host_hero.set_chest(PackedByteArray())
	if FileAccess.file_exists(roster_share_path(port)):
		DirAccess.remove_absolute(roster_share_path(port))
	if Net.dedicated and host_hero != null and is_instance_valid(host_hero):
		host_hero.server_ghost = false
		host_hero.visible = true
		host_hero.invuln = 0.0
		host_hero.global_position = World.spawn_point
	Net.dedicated = false
	_sc.queue_free()
	_sc = null
	await wait(0.2)


func _open_server(name: String) -> bool:
	var base: int = PORT_BASE + OS.get_process_id() % PORT_SPREAD
	for k in PORT_TRIES:
		if Net.host(base + k, LOOPBACK, int(scene.get("seed_value")), "Тест " + name) == OK:
			port = base + k
			return true
	return false


## Запустить клиента i (отдельный headless-процесс).
func launch(i: int) -> void:
	var uid: int = _sc.client_uid(i)
	# "windowed" в реестре — клиент с окном за экраном (кадры для глаз, ручные сценарии).
	var lead: Array = ["--headless"]
	if bool(MP_REGISTRY.get(mp_name, {}).get("windowed", false)):
		lead = ["--windowed", "--position", "-10000,-10000", "--resolution", "1280x720",
				"--audio-driver", "Dummy"]
	var args: PackedStringArray = PackedStringArray(lead + ["--path",
			ProjectSettings.globalize_path("res://"), "--",
			"--mp-join=%s:%d" % [LOOPBACK, port], "--mp-role=%d" % i,
			"--mp-scenario=%s" % mp_name, "--seed=%d" % int(scene.get("seed_value")),
			"--mp-uid=%d" % uid])
	args.append_array(_sc.client_args(i))
	var r: Dictionary = OS.execute_with_pipe(OS.get_executable_path(), args, false)
	if r.is_empty():
		ok("[c%d] процесс запущен" % i, false)
		return
	_launch_ms[uid] = Time.get_ticks_msec()
	children.append({"i": i, "pid": int(r["pid"]), "out": r["stdio"], "err": r["stderr"],
			"buf": PackedByteArray(), "ebuf": PackedByteArray(), "summary": false,
			"code": -1, "done": false, "killed": false, "t0": Time.get_ticks_msec(), "ms": -1})


## Сколько клиентов ещё работает.
func _running() -> int:
	var n: int = 0
	for c in children:
		if not bool(c["done"]):
			n += 1
	return n


## Клиент i вышел?
func child_done(i: int) -> bool:
	for c in children:
		if int(c["i"]) == i:
			return bool(c["done"])
	return false


## Мс от запуска процесса клиента i до его выхода (−1 — ещё работает).
func exit_ms_of(i: int) -> int:
	for c in children:
		if int(c["i"]) == i:
			return int(c["ms"])
	return -1


## Мс от запуска процесса клиента до его входа в сессию (−1 — не вошёл).
func join_ms_of_uid(uid: int) -> int:
	return int(_joined_ms.get(uid, -1))


func _on_peer_joined(_id: int, info: Dictionary) -> void:
	var uid: int = int(info.get("uid", 0))
	if _launch_ms.has(uid):
		_joined_ms[uid] = Time.get_ticks_msec() - int(_launch_ms[uid])


## Файл «uid → пир» этой сессии. Клиентам чужие uid по сети не приходят (Net.roster_for),
## а сценарий клиента ищет марионетку «клиента i» по uid (MpPlayersBase.peer_of_uid):
## карту кладёт хост сценария — процессы на одной машине, как остальные файлы обмена.
static func roster_share_path(session_port: int) -> String:
	return "user://mp_share/%d_roster.bin" % session_port


func _share_roster() -> void:
	if not Net.is_host() or port <= 0:
		return
	var map: Dictionary = {}
	for id in Net.peers:
		map[int(Net.peers[id].get("uid", 0))] = int(id)
	DirAccess.make_dir_recursive_absolute("user://mp_share/")
	var f: FileAccess = FileAccess.open(roster_share_path(port), FileAccess.WRITE)
	if f != null:
		f.store_buffer(var_to_bytes(map))
		f.close()


func _process(_delta: float) -> void:
	if mp_role >= 0:
		# Сторож клиента: сценарий завис — выходим сами, хост не должен нас ждать.
		if _deadline > 0 and Time.get_ticks_msec() > _deadline + CLIENT_GRACE_MS:
			print("  FAIL клиент завис: выход по сторожу времени")
			get_tree().quit(3)
		return
	_reap(false)


## Читать вывод клиентов; отметить вышедших; kill — добить живых.
func _reap(kill: bool) -> void:
	for c in children:
		if bool(c["done"]):
			continue
		_drain(c)
		if kill and OS.is_process_running(int(c["pid"])):
			OS.kill(int(c["pid"]))
			c["killed"] = true
			print("[c%d!] убит по таймауту сценария" % int(c["i"]))
		if not OS.is_process_running(int(c["pid"])):
			_drain(c)
			_flush(c)
			c["done"] = true
			c["code"] = OS.get_process_exit_code(int(c["pid"]))
			c["ms"] = Time.get_ticks_msec() - int(c["t0"])


func _drain(c: Dictionary) -> void:
	for pair in [["out", "buf", false], ["err", "ebuf", true]]:
		var f: FileAccess = c[pair[0]]
		if f == null:
			continue
		var buf: PackedByteArray = c[pair[1]]
		for _guard in 64:
			var chunk: PackedByteArray = f.get_buffer(4096)
			if chunk.is_empty():
				break
			buf.append_array(chunk)
			if chunk.size() < 4096:
				break
		var nl: int = buf.find(10)
		while nl >= 0:
			_child_line(c, buf.slice(0, nl).get_string_from_utf8().strip_edges(false, true), bool(pair[2]))
			buf = buf.slice(nl + 1)
			nl = buf.find(10)
		c[pair[1]] = buf


func _flush(c: Dictionary) -> void:
	for pair in [["buf", false], ["ebuf", true]]:
		var buf: PackedByteArray = c[pair[0]]
		if not buf.is_empty():
			_child_line(c, buf.get_string_from_utf8().strip_edges(false, true), bool(pair[1]))
			c[pair[0]] = PackedByteArray()


func _child_line(c: Dictionary, line: String, is_err: bool) -> void:
	if line == "":
		return
	print("[c%d%s] %s" % [int(c["i"]), "!" if is_err else "", line])
	var m: RegExMatch = _total_re.search(line)
	if m != null:
		c["summary"] = true
		checks += int(m.get_string(1))
		fails += int(m.get_string(2))
	elif line.contains("SCRIPT ERROR"):
		ok("[c%d] без ошибок скрипта" % int(c["i"]), false)


func _exit_tree() -> void:
	# Хост уходит — ни одного клиента за собой не оставляем.
	for c in children:
		if not bool(c["done"]) and OS.is_process_running(int(c["pid"])):
			OS.kill(int(c["pid"]))


# ------------------------------------------------------------------ КЛИЕНТ

func _client_flow(name: String) -> void:
	mp_name = name
	if not MP_REGISTRY.has(name):
		ok("сценарий есть в реестре", false, name)
		_client_end()
		return
	var reg: Dictionary = MP_REGISTRY[name]
	var script: Script = load(MP_DIR + String(reg["file"])) as Script
	if script == null or not script.can_instantiate():
		ok("сценарий загрузился", false, String(reg["file"]))
		_client_end()
		return
	_sc = script.new()
	_sc.setup(self, scene)
	_sc.mp_setup(mp_role, int(_opts.get("clients", reg.get("clients", 2))), name)
	add_child(_sc)
	_sc_done = false
	_sc.done.connect(func(): _sc_done = true)
	_deadline = Time.get_ticks_msec() + int(reg.get("timeout_ms", MP_TIMEOUT_MS))
	_sc.run_client(mp_role)
	while not _sc_done and Time.get_ticks_msec() < _deadline:
		await get_tree().process_frame
	if not _sc_done:
		ok("сценарий клиента уложился в отведённое время", false)
	_client_end()


func _client_end() -> void:
	print("ИТОГ: проверок %d, провалов %d" % [checks, fails])
	await wait(0.2)          # последние сообщения уходят хосту
	Net.leave()
	await wait(0.1)
	get_tree().quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ БАРЬЕРЫ

## Хост: ждать, пока до барьера дойдут count клиентов (−1 — все вошедшие), затем
## отпустить их. Клиент: сообщить хосту и ждать отпускания.
func barrier(name: String, count: int = -1, timeout: float = 30.0) -> bool:
	var t0: int = Time.get_ticks_msec()
	var limit: int = int(timeout * 1000.0)
	if mp_role >= 0:
		Net.send(NetCodec.Msg.BARRIER, NetCodec.encode_str8(name))
		while not _passed.has(name) and Net.is_client() and Time.get_ticks_msec() - t0 < limit:
			await get_tree().process_frame
		return _passed.has(name)
	var reached: bool = false
	while Time.get_ticks_msec() - t0 < limit:
		var got: Dictionary = _arrived.get(name, {})
		var need: int = count if count >= 0 else Net.peers.size() - 1
		var have: int = 0
		for id in got:
			if Net.peers.has(id):
				have += 1
		if have >= need and need >= 0:
			reached = true
			break
		await get_tree().process_frame
	for id in _arrived.get(name, {}):
		if Net.peers.has(id):
			Net.send(NetCodec.Msg.BARRIER_PASS, NetCodec.encode_str8(name), int(id))
	return reached


func _on_barrier(sender: int, payload: PackedByteArray) -> void:
	var name = NetCodec.decode_str8(payload)
	if name == null:
		return
	if not _arrived.has(name):
		_arrived[name] = {}
	_arrived[name][sender] = true


func _on_barrier_pass(_sender: int, payload: PackedByteArray) -> void:
	var name = NetCodec.decode_str8(payload)
	if name != null:
		_passed[name] = true
