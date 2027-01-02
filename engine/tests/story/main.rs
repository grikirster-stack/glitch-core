//! История «Отзовись!» целиком: от первого стука снизу до семечка в новом мире и полёта туда. Котик делает только то,
//! о чём просит карточка «Сейчас», и ходит туда, куда она ведёт. Замолчит она раньше времени, попросит невозможного или
//! поведёт не туда — дальше ему не пройти. Сами сцены проверяют tests/knock.rs, echo.rs, letter_goal.rs, seven.rs и
//! cradle.rs. Звёзды и театр — в [`stars`].
use mur_glitch_core::{
    aerial::Voice,
    afar::ROUND,
    body::{cell_of, center},
    catalog::{
        balance::{DUSK_START, NIGHT_END},
        Item, Machine, Tile,
    },
    chat::Mode,
    cradle::toy,
    echo::song::{Promise, Shape, SCALE},
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    lore::{Page, LETTER_COUNT, PARTS},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{
        petal, save::encode, Bud, Card, Command, Crossing, GameWorld, Guest, Heading, Input,
        KnockStage, Memo, Moment, Outcome, Park, Player, Port, StoryStep, Tiding, Token, Turn,
        Work, STEP,
    },
    worldgen::{Cell, Village},
    yard,
};

mod stars;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Зерно мира, в котором ходят почти все проверки.
const HOME: i64 = 31337;
const NICK: &str = "Мура";
/// Номер её профиля.
const ME: i64 = 77;
const MORNING: f64 = 0.3;
/// Через столько секунд карточка зовёт к истории, а позвала — столько же и ведёт.
const MINUTE: f64 = 61.;
/// Молчит она столько дней подряд — звать ей больше некуда.
const SILENCE: usize = 2;
/// О чём бывают дела истории. Письма карточка отмечает конвертом.
const TITLES: [&str; 7] = [
    "Кто стучит?",
    "Кто там, в озере?",
    "Голоса за озером",
    "Луминара",
    "Кто отзовётся?",
    "Точка сбора",
    "Новый мир",
];
/// Нужное выпало из лап: карточка ведёт к нему, а страница истории говорит о самом деле.
const LOST: &str = "Подбери вещь с земли";
/// Не дальше стольких клеток от ростка карточка показывает место горелке.
const BURNER: i32 = 3;
/// Новое дело двора и цвет лепестка для каждого имени после рощи.
const NAMES: [(Shape, u8); 6] = [
    (Shape::Lake, SCALE[1]),
    (Shape::Cottage, SCALE[2]),
    (Shape::Market, SCALE[3]),
    (Shape::Mountain, SCALE[4]),
    (Shape::Bridge, SCALE[5]),
    (Shape::Gate, SCALE[6]),
];

/// Котик, который идёт за карточкой.
struct Walk {
    world: GameWorld,
    /// Края вселенной, где его сейчас нет: время там стоит.
    lands: Vec<GameWorld>,
    /// Его место: на нулевом — хозяин мира, дальше — друзья.
    who: usize,
    /// Закрывать игру после каждого дела и открывать её снова.
    reopens: bool,
    /// После каждого дела увозить игру на сервер, а оттуда — домой.
    moves: bool,
    asked: Vec<String>,
    /// Чем карточка занята, когда история молчит.
    other: Option<String>,
    said: Vec<String>,
    /// Какие шаги истории увидит «Запись прогона»: каждый новый, по порядку.
    steps: Vec<StoryStep>,
    /// Какие заглавия встали на экране: каждое один раз, по порядку.
    headings: Vec<Heading>,
    /// Какие минуты легли снимками в альбом.
    moments: Vec<Moment>,
    /// Идёт ли котик и за звёздами. Пока нет, история для него кончается первым стуком с неба.
    seeks_stars: bool,
}

impl Drop for Walk {
    /// Не прошёл — видно, до какого шага дошёл, где котик и что у него перед лапами.
    fn drop(&mut self) {
        println!("{}", self.asked.join("\n"));
        if std::thread::panicking() {
            let world = &self.world;
            let at = world.hero.position;
            println!("котик {at:?}, перед ним {:?}", world.target(cell(at)));
            println!("день {} и {:.2}", world.clock.day, world.clock.time);
            println!(
                "лагерь {:?}, радисты {:?}",
                world.land.camp, world.aerial.site
            );
            println!("доска {:?} {:?}", world.clue_board(), world.aerial.case);
            println!("ждёт письмо {:?}", world.waiting_clue());
            println!(
                "берег {:?}, в лапке {:?}",
                world.echo.shore,
                world.bag.selected_stack()
            );
            println!("берег достаёт {}", world.reaches_paw());
            println!("котолёт {:?}", world.voyage.rocket);
            println!("карточка о другом: {:?}", self.other);
            for act in world.story_page() {
                println!("страница: {} {:?}", act.title, act.todos);
            }
            println!(
                "ядро {:?}, сигнал {:?}",
                world.rainbow.cell, world.rainbow.hold
            );
            let last = self.said.iter().rev().take(6);
            last.for_each(|line| println!("сказано: {line}"));
        }
    }
}

impl Walk {
    fn new(reopens: bool) -> Self {
        Self::begin(Biome::Meadow, reopens)
    }

    fn begin(land: Biome, reopens: bool) -> Self {
        Self::settle(HOME, land, reopens)
    }

    /// Игра в мире с этим зерном.
    fn settle(seed: i64, land: Biome, reopens: bool) -> Self {
        let mut world = GameWorld::new(seed, land, PLAYER);
        world.sower.nick = NICK.into();
        world.clock.time = MORNING;
        let mut walk = Self {
            world,
            lands: Vec::new(),
            who: 0,
            reopens,
            moves: false,
            asked: Vec::new(),
            other: None,
            said: Vec::new(),
            steps: Vec::new(),
            headings: Vec::new(),
            moments: Vec::new(),
            seeks_stars: false,
        };
        walk.live(0.5);
        walk
    }

    /// То же в гостях: Пушок, хозяин мира, стоит у лагеря, а за карточкой идёт его друг.
    fn visiting(mut self) -> Self {
        let friend = Guest {
            uid: ME,
            ..self.world.guest()
        };
        self.world.sower.nick = "Пушок".into();
        self.who = self.world.join(friend);
        self.live(0.5);
        self
    }

    /// То же на сервере: хозяина у мира нет, а котолёт летает только вокруг планеты.
    fn served(mut self) -> Self {
        let mut me = self.world.guest();
        me.uid = ME;
        self.world.open_to_guests(Mode::Text);
        self.who = self.world.join(me);
        self.live(0.5);
        self
    }

    /// То же во вселенной: летает котолёт, как в своей игре, но в другой край уходит не мир, а котик.
    fn universal(self) -> Self {
        let mut walk = self.served();
        walk.world.join_universe();
        walk
    }

    fn play(&mut self, input: Input) {
        let mut inputs = [Input::default(); 2];
        inputs[self.who] = input;
        for who in 0..self.world.players() {
            self.world.pass_turn(who);
            self.world.hero.hp = self.world.traits.max_hp;
        }
        self.world.play_turn(&inputs);
        self.world.pass_turn(self.who);
        self.said.append(&mut self.world.said);
        for memo in self.world.take_memos() {
            match memo {
                // Радистов, жителей и хозяев домика он слышит, если проходит мимо, а доску улик проверяет `finish`.
                Memo::Story(StoryStep::Aerial | StoryStep::TownNews | StoryStep::LodgeMet) => {}
                Memo::Story(StoryStep::Clue | StoryStep::CaseSolved) => {}
                Memo::Story(step) if !self.steps.contains(&step) => self.steps.push(step),
                _ => {}
            }
        }
    }

    fn live(&mut self, seconds: f64) {
        self.act(Input::default(), seconds);
    }

    fn act(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(input);
        }
    }

    /// Показать на эту точку и столько секунд держать E.
    fn hold(&mut self, at: Vec2, seconds: f64) {
        let hands = Hands {
            at,
            ..Hands::default()
        };
        let input = Input {
            hands,
            touch: true,
            ..Input::default()
        };
        self.act(input, seconds);
        self.play(Input::default());
    }

    fn press(&mut self, at: Vec2) {
        self.hold(at, STEP);
    }

    /// Встать рядом с этой точкой.
    fn come(&mut self, at: Vec2) {
        self.world.hero.teleport(at.offset(-10., -3.));
        self.live(STEP);
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    fn give(&mut self, item: Item, count: u32) {
        let left = self
            .world
            .bag
            .add(&self.world.catalog, Stack::new(item, count));
        assert!(left.is_empty());
    }

    /// Достать вещь из рюкзака в лапку.
    fn take(&mut self, item: Item) {
        self.world.bag.grab(item);
        assert_eq!(self.world.bag.selected_stack().item, item);
    }

    // ------------------------------------------------------------------ КАРТОЧКА

    /// В новом краю карточка первым делом зовёт к хозяевам домика у лагеря. Познакомиться и дослушать, что расскажут.
    fn greet(&mut self) {
        let hosts = ["Подойди и поздоровайся", "Послушай, что расскажут"];
        for _ in 0..200 {
            let card = self.world.now(false);
            let Some(card) = card.filter(|card| hosts.contains(&card.text.as_str())) else {
                return;
            };
            if let Some(at) = card.at {
                self.come(at);
            }
            self.live(0.5);
        }
        panic!("хозяева домика молчат");
    }

    /// Что история просит сейчас. Карточка занята другим — котик ждёт минуту и смотрит снова.
    fn look(&mut self) -> Option<Card> {
        self.greet();
        for _ in 0..3 {
            let card = self.world.now(false);
            let is_ours = |card: &&Card| {
                let title = card.title.as_str();
                card.letter.is_some()
                    || TITLES.contains(&title)
                    || self.seeks_stars && title == stars::TITLE
            };
            let ours = card.as_ref().filter(is_ours);
            self.read_page(ours);
            let begun = self.world.story_headings().unwrap_or_default();
            let fresh = begun
                .into_iter()
                .filter(|heading| !self.headings.contains(heading));
            self.headings.extend(fresh.collect::<Vec<_>>());
            let lived = self.world.moments().into_iter();
            let fresh = lived.filter(|moment| !self.moments.contains(moment));
            self.moments.extend(fresh.collect::<Vec<_>>());
            if ours.is_some() {
                return card;
            }
            self.other = card.map(|card| format!("{} — {}", card.text, card.detail));
            self.world.clock.seconds += MINUTE;
        }
        None
    }

    /// Страница истории в журнале знает, что делать, в любой час, а зовёт карточка — просит о том же, и картинка у дела
    /// та же. Гирлянды, которой в Godot отмечено всё подряд, нет ни у одного. На сервере с одним краем звёзды не стучат, и
    /// после семечка просить там не о чем.
    fn read_page(&self, card: Option<&Card>) {
        let page = self.world.story_page();
        let mut todos = page.iter().flat_map(|act| &act.todos);
        match card {
            Some(card) => {
                let (text, token) = (card.text.as_str(), card.token().unwrap());
                let mut same = todos.filter(|todo| todo.text.starts_with(text));
                let is_same = text == LOST || same.any(|todo| todo.token == token);
                assert!(is_same, "{card:?}: {page:?}");
                assert_ne!(token, Token::Item(Item::GARLAND), "{card:?}");
            }
            None => {
                let is_told = self.world.is_alone() && self.world.echo.song.gift != 0;
                assert_eq!(todos.next().is_none(), is_told, "{page:?}");
            }
        }
    }

    /// То же, но хоть завтра: день, вечер, ночь.
    fn ask(&mut self) -> Option<Card> {
        for _ in 0..SILENCE {
            let day = self.look();
            if day.is_some() {
                return day;
            }
            if self.world.clock.time < DUSK_START {
                self.world.clock.time = DUSK_START - 0.0001;
                self.live(4.);
                let evening = self.look();
                if evening.is_some() {
                    return evening;
                }
            }
            self.sleep();
        }
        None
    }

    /// До рассвета, а там и до утра.
    fn sleep(&mut self) {
        self.world.clock.time = NIGHT_END - 0.0001;
        self.live(1.);
        self.world.clock.time = MORNING;
        self.live(0.5);
    }

    /// Делать всё, о чём просит карточка, пока ей есть что сказать.
    fn follow(&mut self) {
        while let Some(card) = self.ask() {
            let asked = format!("{}: {} — {}", card.title, card.text, card.detail);
            self.asked.push(asked);
            assert!(self.asked.len() < 900, "карточка ходит по кругу");
            self.obey(&card);
            if self.reopens {
                self.reopen(&[]);
            }
            if self.moves {
                self.move_house();
            }
        }
    }

    /// Из дома — на сервер, где котолёт возит во все края, а с сервера — домой. Остальные края едут в том же файле.
    fn move_house(&mut self) {
        let mut me = self.world.guest();
        me.uid = ME;
        let open = |data| GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        if self.world.is_served() {
            self.world.part(ME);
            let mut data = self.world.save();
            let lands = self.lands.drain(..).map(|land| Park {
                id: land.harbour().id(),
                file: encode(&land.save()),
                left: 0,
            });
            Park::stow(lands, &mut data);
            self.world = open(data);
            assert!(self.world.settle_home(ME));
            self.who = 0;
        } else {
            let mut world = open(self.world.save());
            assert!(world.await_settler(0));
            world.open_to_guests(Mode::Text);
            world.join_universe();
            for park in world.take_parks() {
                let port = park.port().unwrap();
                if port != world.harbour() {
                    let land = world.open_land(port, Some(&park.file));
                    self.lands.push(land.unwrap());
                }
            }
            self.who = world.join(me);
            world.pass_turn(self.who);
            assert!(!world.awaits_settler());
            self.world = world;
        }
        self.world.take_memos();
        self.world.sower.nick = NICK.into();
    }

    /// Закрыть игру и открыть её снова. Письма этих краёв котик за это время сложил.
    fn reopen(&mut self, letters: &[Biome]) {
        let letters = letters.iter().flat_map(|&from| {
            let land = from as u8 - 1;
            (0..PARTS).map(move |part| Page::Letter { land, part })
        });
        let pages = self.world.diary.pages().chain(letters).map(Page::number);
        let mut data = self.world.save();
        let diary = data.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages));
        self.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        self.world.take_memos();
        // Кличку игра каждый раз берёт из профиля.
        self.world.sower.nick = NICK.into();
    }

    fn obey(&mut self, card: &Card) {
        let at = card.at.unwrap_or(self.world.hero.position);
        match card.text.as_str() {
            "Ответь на стук" => self.knock_back(at),
            "Прочитай терминал" | "Найди кусочек письма" => {
                self.read(at)
            }
            "Загляни под колокольчик" | "Загляни туда, где стучали" | "Сорви лепестки" =>
            {
                self.come(at);
                self.press(at);
            }
            "Спроси, кто стучит" => {
                self.world.talk_to(0);
                let speech = self.world.villagers[0].body.speech.take();
                self.said.push(speech.unwrap().text);
            }
            "Посади росток света" => self.put(Item::LIGHT_BUD, cell(at)),
            "Накопай 4 камня" | "Накопай 2 глины" | "Накопай уголь" =>
            {
                self.give(card.icon, card.need - card.have);
            }
            "Сделай горелку" => self.craft(card.make.unwrap()),
            "Поставь горелку у ростка" => self.put(Item::BURNER, cell(at)),
            "Положи уголь в горелку" => {
                self.come(at);
                self.take(Item::COAL);
                self.press(at);
            }
            "Отнеси лепесток к озеру" => self.sing(card.icon),
            "Скажи хору одно слово" => self.tell_choir(),
            "Пошли сигнал" => self.signal(at),
            "Покажи письмо Тиму и Киру" => self.show_letters(at),
            "Освободи место в рюкзаке" => self.make_room(card.icon),
            LOST => {
                self.come(at);
                self.live(1.);
            }
            "Загляни в телескоп Звёздочки" if card.detail.starts_with("Вверх по лиане") =>
            {
                self.climb();
            }
            "Загляни в телескоп Звёздочки" | "Открой карту в котолёте" => {
                self.look_up(at, card.title == stars::TITLE)
            }
            "Возьми гостинцы с собой" if !self.world.is_star() => {
                self.unpack(at)
            }
            "Поздоровайся с семёркой" => {
                self.come(at);
                self.press(at);
            }
            "Дай имя месту" | "Дай имя рисунку котёнка" => {
                self.name_isle(cell(at))
            }
            "Построй другу дачу" => self.lay(card.paw.expect("блок"), cell(at)),
            "Попроси цветок спеть на ночь" => {
                // Солнце садится, а потом говорит котёнок: два облачка.
                self.come(at);
                self.press(at);
                self.live(40.);
            }
            "Загляни к соседу на огонёк" => {
                self.come(at);
                self.live(0.5);
            }
            "Попроси у котёнка сказку" => {
                self.come(at);
                self.press(at);
                self.hear_the_tale();
            }
            "Кто там, в темноте?" => self.chase(at),
            "Отвернись от него" => self.turn_from(at),
            "Придумай двойнику имя" => self.name_twin(at, card.have as usize),
            "Постучи котёнку" => {
                self.knock_back(at);
                self.live(12.);
            }
            text if text.starts_with("Возьми из сундука") => {
                let chest = self.world.building_at(cell(at)).unwrap();
                let chest = self.world.buildings[chest].chest.as_mut().unwrap();
                let mut slots = chest.slots.iter_mut();
                let slot = slots.find(|slot| slot.item == card.icon).unwrap();
                let count = slot.count.min(card.need - card.have);
                slot.count -= count;
                if slot.count == 0 {
                    *slot = Stack::EMPTY;
                }
                self.give(card.icon, count);
            }
            _ => self.obey_stars(card),
        }
    }

    // ------------------------------------------------------------------ ДЕЛА

    /// Влезть по лиане на островок Звёздочки.
    fn climb(&mut self) {
        let village = self.world.land.village.as_ref().expect("Мурград");
        let Cell { x, y } = village.star;
        self.world.hero.teleport(center((x + 2, y - 1)));
        self.live(STEP);
    }

    /// Подойти к линзе. Из ямы под котолёт карточка сперва зовёт наверх, а телепортом ступеньку не найти: тогда котик
    /// возвращается во двор и смотрит на неё снова.
    fn look_up(&mut self, at: Vec2, is_star: bool) {
        self.come(at);
        self.tap();
        if is_star && self.use_star_lens() || !is_star && self.use_lens() {
            return self.live(STEP);
        }
        self.go_out();
        let camp = yard::bell_center(self.world.land.camp);
        self.come(camp);
    }

    /// Выложить из рюкзака подарок терминала: истории нужны не они.
    fn make_room(&mut self, wanted: Item) {
        let is_star = self.world.is_star();
        let is_spare = |slot: &&mut Stack| {
            let needed = [Item::LIGHT_BUD, Item::BURNER, Item::COAL, wanted];
            let is_petal = SCALE.iter().any(|&color| petal(color) == slot.item);
            let is_gift = is_star && stars::GIFTS.contains(&slot.item);
            !slot.is_empty() && !needed.contains(&slot.item) && !is_petal && !is_gift
        };
        let mut slots = self.world.bag.slots.iter_mut();
        *slots.find(is_spare).expect("лишнее") = Stack::EMPTY;
        self.live(1.);
    }

    fn knock_back(&mut self, at: Vec2) {
        self.come(at);
        for _ in 0..3 {
            self.press(at);
            self.live(0.4);
        }
        self.live(7.);
    }

    /// В линзе сперва сажают семечко у семёрки, а когда оно уже растёт — выбирают курс в новый мир. Ответ — у линзы ли
    /// котик.
    fn use_lens(&mut self) -> bool {
        if self.world.echo.song.gift == 0 {
            let answer = self.world.fulfil(Command::PlantMeetingSeed(SCALE[0]));
            return answer == Outcome::Is(true);
        }
        let _ = self.world.set_course(Port::Cradle);
        assert_eq!(self.world.course(), Some(Port::Cradle));
        true
    }

    /// Забрать гостинцы из сундука у котолёта.
    fn unpack(&mut self, at: Vec2) {
        let chest = self.world.building_at(cell(at)).unwrap();
        let chest = self.world.buildings[chest].chest.as_mut().unwrap();
        let slots = chest.slots.iter_mut();
        let apples = slots.filter(|slot| slot.item == Item::APPLE);
        let count = apples.map(|slot| std::mem::replace(slot, Stack::EMPTY).count);
        let count = count.sum();
        assert_eq!(count, 7, "по яблоку каждому");
        self.give(Item::APPLE, count);
    }

    /// Сложить на камне имя из трёх кубиков, какого ещё нет, и подождать, пока место вырастет.
    fn name_isle(&mut self, stone: Cell) {
        let cradle = self.world.cradle.as_ref().unwrap();
        let names = (0..343).rev().map(|n| [n / 49, n / 7 % 7, n % 7]);
        let is_new = |seats: &[usize; 3]| cradle.namesake(&seats.map(|seat| SCALE[seat])).is_none();
        let has = |seat: &usize| self.world.bag.count_of(toy(*seat)) > 0;
        let (known, other): (Vec<_>, Vec<_>) =
            names.filter(is_new).partition(|name| name.iter().all(has));
        let seats = known.first().or(other.first()).copied();
        let seats = seats.expect("имён больше, чем мест");
        for seat in seats
            .into_iter()
            .filter(|seat| !has(seat))
            .collect::<Vec<_>>()
        {
            // Из двух кубиков имён немного: за третьим котик сходил к другому из семёрки.
            if self.world.bag.count_of(toy(seat)) == 0 {
                self.give(toy(seat), 1);
            }
        }
        for (right, seat) in (0..3).zip(seats) {
            let slot = Cell {
                x: stone.x + right,
                ..stone
            };
            let beside = center((stone.x + 4, stone.y));
            self.world.hero.teleport(beside.offset(0., -3.));
            self.live(0.1);
            self.take(toy(seat));
            let hands = Hands {
                at: center((slot.x, slot.y)),
                place: true,
                ..Hands::default()
            };
            let input = Input {
                hands,
                ..Input::default()
            };
            self.act(input, STEP);
            self.live(STEP);
        }
        self.live(8.);
    }

    /// Карточка ведёт к терминалу или к лиане по дороге к нему.
    fn read(&mut self, at: Vec2) {
        self.world.hero.teleport(at.offset(10., -3.));
        let is_there = |world: &GameWorld| {
            let mut terminals = world.land.terminals.iter();
            terminals.any(|terminal| terminal.cell == cell(at))
        };
        if is_there(&self.world) {
            self.hold(at, 2.3);
            assert!(!is_there(&self.world), "терминал прочитан");
            let camp = yard::bell_center(self.world.land.camp);
            self.come(camp);
        }
    }

    /// Кир вешает снимок из каждого письма, а котик слушает до конца. Карточка ведёт к нему или к лиане по дороге.
    fn show_letters(&mut self, kir: Vec2) {
        // Карту он мог открыть в кабине котолёта.
        self.go_out();
        self.come(kir);
        let site = self.world.aerial.site.expect("радисты у дерева");
        if site.seat(Voice::Kir) != kir {
            return;
        }
        // Постройка рядом с Киром отберёт клавишу, и листать реплики будет некому: тогда ждут, пока договорят.
        for _ in 0..600 {
            self.live(0.5);
            let is_silent = self.world.aerial.line().is_none();
            if is_silent && self.world.waiting_clue().is_none() {
                return self.live(2.);
            }
            self.press(kir);
        }
        panic!("Кир не взял письмо");
    }

    /// Поставить из лапы.
    fn put(&mut self, item: Item, cell: Cell) {
        self.take(item);
        self.world.build_held(cell).unwrap();
        self.live(0.5);
    }

    fn craft(&mut self, item: Item) {
        let book = self.world.book().listed(&self.world.catalog, None);
        let mut lines = book.into_iter();
        let line = lines.find(|line| line.output(&self.world.catalog).0 == item);
        self.world.craft(line.expect("рецепт открыт")).unwrap();
        assert_eq!(self.world.bag.count_of(item), 1);
    }

    /// Встать на берегу рядом с лапой. Ответ — поверхность воды под ней.
    fn come_to_paw(&mut self) -> Vec2 {
        let shore = self.world.echo.shore.unwrap();
        let side = if shore.is_right() { 32. } else { -32. };
        let ground = f64::from(shore.palm.y * 16) - 11.;
        let stand = Vec2::new(shore.at().x() + side, ground);
        self.world.hero.teleport(stand);
        shore.at()
    }

    /// Поймать три голоса и спеть слово на все миры. Ночью бывает налёт: лапа спрячется, и начинают сначала.
    fn tell_choir(&mut self) {
        let paw = self.come_to_paw();
        for _ in 0..240 {
            self.live(0.5);
            if !self.world.choir_waits() {
                continue;
            }
            self.press(paw.offset(0., -30.));
            self.live(1.);
            let is_short = |world: &GameWorld| world.circle().is_some_and(|it| it.word().is_none());
            while is_short(&self.world) {
                self.press(paw.offset(0., -30.));
                self.live(0.5);
            }
            self.live(2.5);
            self.press(paw.offset(0., -88.));
            while self.world.lumin().is_some() {
                self.live(1.);
            }
            if self.world.echo.song.said.word.is_some() {
                return;
            }
        }
        panic!("хор так и не запел");
    }

    /// Показать лепесток лапе и спеть. Для рощи хватает двух нажатий, место за озером сперва выбирают.
    fn sing(&mut self, petal: Item) {
        let paw = self.come_to_paw();
        self.take(petal);
        self.live(STEP);
        let names = self.names();
        // Ночью бывает налёт, и лапа прячется, пока он не кончится.
        for _ in 0..240 {
            if !self.world.reaches_paw() {
                self.live(0.5);
            }
        }
        for _ in 0..4 {
            self.press(paw.offset(0., -30.));
            self.live(1.5);
            if self.names() > names {
                self.live(4.);
                return;
            }
        }
        panic!("лапа не приняла лепесток");
    }

    /// Сколько голосов поёт за озером вместе с рощей.
    fn names(&self) -> usize {
        let song = &self.world.echo.song;
        usize::from(song.color != 0) + song.words.len()
    }

    /// Показать на ядро и держать E: рядом бывает и дверь чужого домика. Полторы минуты до отправки сигнала проверяет
    /// tests/rainbow.rs.
    fn signal(&mut self, at: Vec2) {
        self.go_out();
        self.come(at);
        let hands = Hands {
            at,
            ..Hands::default()
        };
        let input = Input {
            hands,
            touch: true,
            points: true,
            ..Input::default()
        };
        self.act(input, 3.1);
        self.play(Input::default());
        assert!(self.world.rainbow.hold.is_some(), "отсчёт пошёл");
        self.world.rainbow.hold = Some(STEP * 0.5);
        self.live(STEP);
        for _ in 0..2400 {
            if self.world.rainbow.concert.is_none() {
                // В горах площадку под ядро он выкопал, а в яму карточка с делами не лезет.
                let camp = yard::bell_center(self.world.land.camp);
                return self.come(camp);
            }
            self.live(STEP);
        }
        panic!("за 40 секунд огоньки не улетели");
    }

    fn tap(&mut self) {
        for touch in [true, false] {
            self.play(Input {
                touch,
                ..Input::default()
            });
        }
    }
}

// ---------------------------------------------------------------------- ЧТО КОТИК ДЕЛАЕТ САМ

impl Walk {
    /// Пролог: от стука до первого цветка и имени рощи. Пока росток тянется к свету, котик занят своим. Ночью
    /// тень может погасить горелку — тогда карточка просит угля снова.
    fn meet(&mut self) {
        self.follow();
        assert_eq!(self.world.knock.stage, KnockStage::Done);
        for _ in 0..3 {
            for _ in 0..240 {
                if !self.is_blooming() {
                    self.live(1.);
                }
            }
            self.follow();
            // Озера тут может и не быть: тогда лепестки едут с котиком в Мурград.
            let has_petals = SCALE
                .map(petal)
                .iter()
                .any(|&petal| self.world.bag.count_of(petal) > 0);
            if self.names() == 1 || self.world.echo.shore.is_none() && has_petals {
                return;
            }
        }
        panic!("роща не запела");
    }

    /// Двор делает новое дело, на ростке раскрывается новый цветок — и карточка ведёт к лапе за каждым именем.
    fn teach(&mut self) {
        for (shape, color) in NAMES {
            self.bloom(shape, color);
            self.follow();
            if self.names() == 3 {
                self.dream();
                assert!(self.has("Гость во сне"));
            }
        }
        assert_eq!(self.names(), 7, "у котёнка семь имён");
    }

    /// Росток, за которым котик ухаживает.
    fn bud(&self) -> usize {
        self.find_bud().expect("росток посажен")
    }

    fn find_bud(&self) -> Option<usize> {
        let is_bud = |i: &usize| matches!(self.world.buildings[*i].work, Work::Bud(_));
        (0..self.world.buildings.len()).find(is_bud)
    }

    fn is_blooming(&self) -> bool {
        match &self.world.buildings[self.bud()].work {
            Work::Bud(bud) => bud.bloom != 0,
            _ => false,
        }
    }

    fn bloom(&mut self, shape: Shape, color: u8) {
        self.world.echo.song.remember(shape);
        let bud = self.bud();
        let Cell { x, y } = self.world.buildings[bud].cell;
        let mut beside = (x - BURNER..=x + BURNER).map(|x| Cell { x, y });
        let burner = beside.find_map(|cell| {
            let i = self.world.building_at(cell)?;
            (self.world.buildings[i].kind == Machine::Burner).then_some(i)
        });
        let burner = burner.expect("горелка там, куда показала рамка");
        // На прежнем угле росток мог уже набрать другого цвета.
        *self.flower(bud) = Default::default();
        self.burn(burner, 60., color);
        self.live(0.5);
        self.flower(bud).grow = 0.9999;
        self.live(1.5);
        self.burn(burner, 0., color);
    }

    fn flower(&mut self, i: usize) -> &mut Bud {
        match &mut self.world.buildings[i].work {
            Work::Bud(flower) => flower,
            _ => unreachable!(),
        }
    }

    fn burn(&mut self, i: usize, seconds: f64, color: u8) {
        let Work::Burner(burner) = &mut self.world.buildings[i].work else {
            unreachable!();
        };
        (burner.left, burner.color) = (seconds, color);
    }

    /// Спокойная ночь у озера.
    fn dream(&mut self) {
        let camp = yard::bell_center(self.world.land.camp);
        self.come(camp);
        self.world.clock.time = 0.95;
        self.live(10.);
        self.sleep();
    }

    /// Ближайшее к двору место, где площадку не зальёт, а Мурград и чужие двери далеко: там клавиша E зовёт внутрь, а в
    /// колодцы можно провалиться. Терминал и указатель не сдвинешь. Негде — то, где до дверей дальше всего.
    fn dry_ground(&self) -> i32 {
        let land = &self.world.land;
        let is_dry = |home: &i32| {
            (home - 23..=home + 23).all(|x| {
                let top = i32::from(self.world.land.surface[x as usize]);
                let mut rows = top - 20..top + 8;
                rows.all(|y| !Tile(self.world.cells.tile(x, y)).is_liquid())
            })
        };
        let signs = land.signs.iter().map(|sign| sign.cell.x);
        let things = signs.chain(land.terminals.iter().map(|terminal| terminal.cell.x));
        let things: Vec<i32> = things.collect();
        let is_clear = |home: &i32| !things.iter().any(|x| (x - home).abs() < 24);
        // Клеток до ближней двери: дальше 34 — всё равно.
        let doors = |home: &i32| {
            let is_street = |it: &&Village| (it.cell.x - home).abs() < 70;
            if land.village.as_ref().filter(is_street).is_some() {
                return 0;
            }
            let lots = land.houses.iter().map(|lot| (lot.cell.x - home).abs());
            lots.min().unwrap_or(34).min(34)
        };
        let camp = land.camp.x;
        let steps = (120..camp - 30).chain(40..120);
        let sites = steps.flat_map(|away| [camp - away, camp + away]);
        let sites = sites.filter(|home| home + 30 < WIDTH as i32);
        let dry: Vec<i32> = sites.filter(is_dry).collect();
        let clear: Vec<i32> = dry.iter().copied().filter(is_clear).collect();
        let sites = if clear.is_empty() { dry } else { clear };
        let quiet = sites.iter().copied().find(|home| doors(home) == 34);
        let site = quiet.or_else(|| sites.into_iter().max_by_key(doors));
        site.expect("сухое место есть")
    }

    /// Поставить постройку в первой свободной клетке ряда: фонарь или нору с места не сдвинешь.
    fn place(&mut self, kind: Machine, y: i32, columns: std::ops::RangeInclusive<i32>) -> Cell {
        let mut cells = columns.map(|x| Cell { x, y });
        let cell = cells.find(|&cell| self.world.build(kind, cell).is_ok());
        cell.expect("на площадке есть место")
    }

    /// Котолёт и Радужное ядро с шестью дугами. Как их строят, проверяют tests/voyage.rs и rainbow.rs. Котик сюда прилетел
    /// — котолёт у него уже есть.
    fn prepare(&mut self) {
        let home = self.dry_ground();
        let floor = i32::from(self.world.land.surface[home as usize]);
        for x in home - 20..=home + 20 {
            for y in 0..floor {
                self.world.set_tile(x, y, Tile::AIR.0);
            }
            for y in floor..floor + 4 {
                self.world.set_tile(x, y, Tile::DIRT.0);
            }
        }
        let y = floor - 1;
        self.come(center((home - 2, y)));
        if self.world.voyage.rocket.is_none() {
            let board = self.place(Machine::Storage, y, home..=home + 4);
            let chest = self.place(Machine::Chest, y, board.x + 1..=home + 6);
            self.live(0.5);
            let chest = self.world.building_at(chest).unwrap();
            let slots = &mut self.world.buildings[chest].chest.as_mut().unwrap().slots;
            for (slot, line) in slots.iter_mut().zip(&self.world.voyage.cargo) {
                *slot = Stack::new(line.item, line.need);
            }
            self.live(0.5);
            assert_eq!(self.world.build_rocket(), None);
            self.live(4.1);
        }
        self.place(Machine::RainbowCore, y, home - 14..=home - 7);
        // Росток остался там, где котик начинал: здесь он сажает новый.
        if self.find_bud().is_none() {
            let burner = self.place(Machine::Burner, y, home + 13..=home + 16);
            self.place(Machine::LightBud, y, burner.x + 2..=burner.x + BURNER);
        }
        self.world.rainbow.arcs = 0x3f;
        self.live(0.5);
    }

    /// Облететь планету: в окно залетает письмо. Груз в трюме, бак полон.
    fn lap(&mut self) {
        let here = self.world.land.biome;
        let rocket = self.world.voyage.rocket.as_mut().unwrap();
        (rocket.fuel, rocket.hold) = (1., Some(here.into()));
        let Cell { x, y } = rocket.cell;
        self.world.hero.teleport(center((x, y)));
        self.tap();
        let corner = self.world.room().expect("котик в кабине").corner;
        self.world.hero.position = corner.offset(168., -11.);
        self.tap();
        assert!(self.world.voyage.countdown.is_some());
        self.live(990. * STEP);
        assert!(self.world.voyage.flight.is_none());
        assert!(self.world.room().is_some(), "после облёта он в кабине");
        self.go_out();
        self.world.clock.time = MORNING;
    }

    /// Выйти из комнаты, если котик в ней.
    fn go_out(&mut self) {
        if let Some(room) = self.world.room() {
            self.world.hero.position = room.threshold();
            self.tap();
            assert!(self.world.room().is_none(), "вышел");
        }
    }

    /// Долететь до этого края: в нынешнем деревне уже помогли, бак полон, груз в трюме.
    fn fly(&mut self, to: Biome) {
        // К линзе он заходил в домик Звёздочки.
        self.go_out();
        self.world.favors[0].level = 3;
        self.world.favors[1].level = 2;
        self.live(0.5);
        self.depart(to.into());
        self.world.clock.time = MORNING;
    }

    /// Бак полон, груз в трюме: сесть в котолёт и долететь.
    fn depart(&mut self, to: Port) {
        let _ = self.world.set_course(to);
        assert_eq!(self.world.course(), Some(to));
        let rocket = self.world.voyage.rocket.as_mut().unwrap();
        (rocket.fuel, rocket.hold) = (1., Some(to));
        let Cell { x, y } = rocket.cell;
        let me = self.who;
        for who in (0..self.world.players()).chain([me]) {
            self.who = who;
            self.world.pass_turn(who);
            if self.world.room().is_none() {
                self.world.hero.teleport(center((x, y)));
                self.tap();
            }
        }
        let corner = self.world.room().expect("котик в кабине").corner;
        self.world.hero.position = corner.offset(168., -11.);
        self.tap();
        if self.world.is_universe {
            self.live(13.2);
            self.cross();
        } else {
            self.live(990. * STEP);
        }
        assert_eq!(self.world.harbour(), to);
    }

    /// Середина полёта: сервер переносит котика в тот край, куда он летит. Что нашли в прежнем, там уже знают.
    fn cross(&mut self) {
        let uid = self.world.uid;
        let (to, traveler) = self.world.traveler(uid).expect("котик в пути");
        self.world.part(uid);
        let known = self.lands.iter().position(|land| land.harbour() == to);
        let mut next = match known {
            Some(land) => self.lands.remove(land),
            None => self.world.open_land(to, None).unwrap(),
        };
        next.keep_time(&self.world);
        next.share_common(&self.world.common());
        next.take_turn(&Turn {
            crossings: vec![Crossing::Land(traveler.into())],
            inputs: vec![Input::default()],
            ..Turn::default()
        });
        self.lands.push(std::mem::replace(&mut self.world, next));
        self.who = self.world.seat_of(uid).unwrap();
        self.world.pass_turn(self.who);
    }

    /// Слетать в каждый из этих краёв и сложить тамошнее письмо.
    fn collect(&mut self, lands: &[Biome]) {
        for &land in lands {
            self.fly(land);
            self.follow();
            assert!(self.world.diary.is_whole(land as u8 - 1), "{land:?}");
        }
        self.fly(Biome::Meadow);
        self.follow();
    }

    /// Слетать туда, где растёт семечко. Карточка просит взять гостинцы, поздороваться с семёркой, дать имена местам, у
    /// которых их нет, построить дачи друзьям со звёзд и встретить первый вечер, а потом молчит: котик сам решает, что строить.
    fn settle_new_world(&mut self) {
        assert_eq!(
            self.world.course(),
            Some(Port::Cradle),
            "курс выбран в линзе"
        );
        self.go_out();
        self.depart(Port::Cradle);
        self.follow();
        // Друзья со звёзд слетают по одному и в тишине: карточка о них узнаёт, когда они уже здесь.
        for _ in 0..ROUND {
            if self.world.awaited_friend().is_some() {
                self.live(20.);
                self.follow();
            }
        }
        // Друг нарадуется новой даче — и цветок зовут спеть на ночь.
        self.live(10.);
        self.follow();
        let cradle = self.world.cradle.as_ref().unwrap();
        let places = cradle.places();
        assert!(
            places.iter().all(|place| !place.notes.is_empty()),
            "{places:?}"
        );
        assert!(self.world.now(false).is_none());
        let (named, all) = self.world.story_page()[0].count.unwrap();
        assert!(named == all && all >= 9, "{named} из {all}");
        assert_eq!(self.world.bag.count_of(Item::APPLE), 0, "семёрка угощена");
        let homes = self.world.cradle.as_ref().unwrap().homes();
        assert_eq!(homes.len(), self.world.afar.count().min(ROUND), "дачи");
        assert!(homes.iter().all(|home| home.is_built), "{homes:?}");
        let is_evening = self.steps.contains(&StoryStep::CradleEvening);
        assert_eq!(
            is_evening,
            !homes.is_empty(),
            "вечер приходит с первой дачей"
        );
        let is_named = self.world.echo.song.twin_title().is_some();
        assert_eq!(is_named, is_evening, "а с ним и тот, кто ждал имени");
        // Во вселенной посадка случается, пока котика ещё несут, и здесь её не видно.
        let steps = [StoryStep::CradleName, StoryStep::CradleVisit];
        let steps = &steps[..2 - usize::from(self.world.is_universe)];
        assert!(steps.iter().all(|step| self.steps.contains(step)));
        self.depart(Biome::Meadow.into());
        assert!((0..7).all(|seat| self.world.bag.count_of(toy(seat)) == 0));
        assert!(self.world.echo.song.visited && self.world.awaited_friend().is_none());
        if self.world.echo.song.promise == Promise::Given {
            self.knock_for_the_kitten();
        }
        let is_kept = self.world.echo.song.promise == Promise::Kept;
        assert_eq!(is_kept, is_evening, "после первого вечера отзывается он");
        self.look();
        let lived = |moment| self.moments.contains(&moment);
        let evening = [Moment::Home, Moment::Evening, Moment::Reply];
        assert!(
            lived(Moment::Cradle) && evening.into_iter().all(|moment| lived(moment) == is_kept)
        );
    }

    /// Дослушать сказку. Котёнок после неё засыпает, а на поляну выходит его самый старый сон.
    fn hear_the_tale(&mut self) {
        for _ in 0..240 {
            self.live(0.5);
            let cradle = self.world.cradle.as_ref().unwrap();
            if cradle.is_kitten_asleep() {
                return self.live(6.);
            }
        }
        panic!("котёнок не уснул");
    }

    /// Идти в эту сторону или в обратную.
    fn walk(&mut self, at: Vec2, is_away: bool, seconds: f64) {
        let is_right = (at.x() > self.world.hero.position.x()) != is_away;
        let keys = Keys {
            right: is_right,
            left: !is_right,
            ..Keys::default()
        };
        let input = Input {
            keys,
            ..Input::default()
        };
        self.act(input, seconds);
    }

    /// Бежать к двойнику: он пугается и прячется, а карточка подсказывает, как быть.
    fn chase(&mut self, at: Vec2) {
        for _ in 0..60 {
            self.walk(at, false, 0.1);
            if !self.world.cradle.as_ref().unwrap().twin_hides() {
                return;
            } else if self.world.cradle.as_ref().unwrap().twin_is_shy() {
                return self.live(2.);
            }
        }
    }

    /// Отвернулся — и двойник подходит сам.
    fn turn_from(&mut self, at: Vec2) {
        self.walk(at, true, 2. * STEP);
        for _ in 0..30 {
            if !self.world.cradle.as_ref().unwrap().twin_hides() {
                return;
            }
            self.live(0.5);
        }
    }

    /// Дать двойнику следующий слог имени, которого ни у кого тут нет.
    fn name_twin(&mut self, at: Vec2, given: usize) {
        let places = self.world.cradle.as_ref().unwrap().places();
        let pairs = (0..7).flat_map(|first| (2..7).map(move |second| [first, second]));
        let mut free = pairs.filter(|pair| {
            let sung = pair.map(|seat| SCALE[seat]);
            !places.iter().any(|place| place.notes == sung)
        });
        let pair = free.next().unwrap();
        self.come(at);
        self.take(toy(pair[given]));
        self.press(at);
        self.live(1.);
    }

    /// Вся история началась со стука снизу. Дома стемнело — и теперь стучит котик, а отзывается котёнок.
    fn knock_for_the_kitten(&mut self) {
        self.world.clock.time = DUSK_START - 0.0001;
        self.live(6.);
        let card = self.look().expect("котёнок ждёт");
        assert_eq!(card.text, "Постучи котёнку", "{card:?}");
        assert!(self.headings.contains(&Heading::Reply));
        self.obey(&card);
        assert!(self.steps.contains(&StoryStep::KittenReply));
        assert_eq!(self.world.echo.song.promise, Promise::Kept);
    }

    /// Котик был в новом мире — и назавтра об этом говорит вся деревня, каждый по-своему.
    fn hear_the_village(&mut self) {
        self.sleep();
        for (npc, line) in Tiding::Cradle.lines().into_iter().enumerate() {
            self.come(self.world.villagers[npc].body.at);
            let is_heard = (0..30).any(|_| {
                self.live(1.);
                let speech = self.world.villagers[npc].body.speech.as_ref();
                speech.is_some_and(|speech| speech.text == line)
            });
            assert!(is_heard, "«{line}» не сказано");
        }
    }

    /// Семёрка отозвалась, котёнок спел, семечко посажено — и тем же вечером стучит первая звезда. На сервере с одним
    /// краем они молчат.
    fn finish(&self) {
        // Восьмыми зовут всех, кто в мире.
        let mut asked = self
            .said
            .iter()
            .filter(|line| line.contains("«А кто восьмой?»"));
        assert!(asked.any(|line| line.contains(NICK)));
        assert!(self.world.heard_eighth());
        assert_eq!(self.world.echo.song.gift, SCALE[0]);
        assert!(self.world.aerial.case.is_solved(), "и дело раскрыто");
        use StoryStep::*;
        let told = [
            Knock,
            Answer,
            Gift,
            Grove,
            StarWord,
            StarDream,
            Luminara,
            KittenSong,
            Eighth,
            MeetingGift,
            AfarCall,
        ];
        let told = &told[..told.len() - usize::from(self.world.is_alone())];
        let steps = &self.steps;
        assert!(told.iter().all(|step| steps.contains(step)), "{steps:?}");
        let (first, last) = (&told[..4], &told[8..]);
        // Хор зовёт вечером, а вечер бывает и между перекличкой и прогулкой к роще.
        let mut others = steps.clone();
        others.retain(|&step| step != Luminara);
        assert!(
            steps.starts_with(first) && others.ends_with(last),
            "{steps:?}"
        );
        self.check_headings();
        self.check_album();
    }

    /// У каждой важной минуты в альбоме свой снимок, и идут они так, как всё и было.
    fn check_album(&self) {
        use Moment::*;
        let place = |moment| {
            let mut seen = self.moments.iter();
            let place = seen.position(|&seen| seen == moment);
            place.unwrap_or_else(|| panic!("нет {moment:?}: {:?}", self.moments))
        };
        assert!(
            [Answer, Gift, Bloom, Named(Shape::Grove), RollCall, Meeting]
                .map(place)
                .is_sorted()
        );
        let names = self.moments.iter();
        let names = names.filter(|moment| matches!(moment, Named(_))).count();
        let letters = (0..LETTER_COUNT).map(|land| place(Letter(land)));
        assert!(names == 7 && letters.max() < Some(place(RollCall)));
    }

    /// Каждая часть истории началась со своего заглавия, и шли они по порядку: письма и имена можно собирать вперемешку.
    fn check_headings(&self) {
        use Heading::*;
        let place = |heading| {
            let mut seen = self.headings.iter();
            let place = seen.position(|&seen| seen == heading);
            place.unwrap_or_else(|| panic!("нет {heading:?}: {:?}", self.headings))
        };
        assert!([Knock, Paw, Voices, Song, Meeting].map(place).is_sorted());
        assert!(place(Song) < place(Luminara));
        assert!([Letters, Answer, Meeting].map(place).is_sorted());
        assert!(place(RollCall) < place(Meeting));
        let now = self.world.story_headings().expect("история идёт дома");
        assert_eq!(now.contains(&Stars), !self.world.is_alone(), "{now:?}");
    }
}

fn cell(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell { x, y }
}

/// Сперва все имена, потом все письма, а игру не закрывают ни разу.
#[test]
fn the_card_leads_to_the_new_world_in_one_sitting() {
    let mut walk = Walk::new(false);
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
    walk.settle_new_world();
    walk.hear_the_village();
}

/// Кто и как играет, решает зерно: один, в гостях, во вселенной или закрывая игру после каждого дела.
fn anyone(seed: i64, land: Biome) -> Walk {
    let walk = Walk::settle(seed, land, seed % 4 == 3);
    match seed % 4 {
        1 => walk.visiting(),
        2 => walk.universal(),
        _ => walk,
    }
}

/// Вся история в мире с этим зерном, от первого вечера в Мурграде.
fn tell_whole(seed: i64) {
    let mut walk = anyone(seed, Biome::Meadow);
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
    if seed % 2 == 0 {
        walk.settle_new_world();
    }
}

/// То же, если игру начали в другом краю: стук, подарок и первый цветок — там, а потом котолёт везёт в Мурград, и
/// дальше всё как у всех.
fn tell_from_afar(seed: i64) {
    let land = Biome::ALL[1 + seed as usize % 7];
    println!("мир {seed}, начали в крае {land:?}");
    let mut walk = anyone(seed, land);
    walk.meet();
    walk.prepare();
    walk.fly(Biome::Meadow);
    walk.follow();
    assert_eq!(walk.names(), 1, "лепестки прилетели домой с котиком");
    walk.prepare();
    walk.teach();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
    if seed % 2 == 0 {
        walk.settle_new_world();
    }
}

/// В Городе котик живёт у чужих дверей, а в Адском и Костяном краю нет озера, и лапе там жить негде.
#[test]
fn the_story_that_began_far_from_home_goes_on_there() {
    [2, 4, 13].into_iter().for_each(tell_from_afar);
}

/// К сороковому дню у Большого дерева тесно: выросли деревья, сел котолёт, стоит росток с горелкой. В этих мирах
/// радистам негде было встать, и история оставалась без доски улик, рупора и театра.
#[test]
fn a_crowded_glade_does_not_stop_the_story() {
    [41, 60, 98, 147].into_iter().for_each(tell_whole);
}

/// Миры бывают разные: где-то озеро за горой, где-то двор на обрыве. `MUR_SEEDS=1-500 cargo test --test story
/// any_world -- --ignored` проходит историю в каждом из них и говорит, где она застряла.
#[test]
#[ignore = "долгий: сотни миров"]
fn the_story_goes_to_its_end_in_any_world() {
    in_many_worlds(tell_whole);
}

/// И то же, начиная с любого края: `any_land` вместо `any_world`.
#[test]
#[ignore = "долгий: сотни миров"]
fn the_story_begins_in_any_land() {
    in_many_worlds(tell_from_afar);
}

fn in_many_worlds(tell: fn(i64)) {
    let seeds = std::env::var("MUR_SEEDS").expect("MUR_SEEDS=1-500");
    let (first, last) = seeds.split_once('-').expect("от и до");
    let (first, last): (i64, i64) = (first.parse().unwrap(), last.parse().unwrap());
    let next = std::sync::atomic::AtomicI64::new(first);
    let stuck = std::sync::Mutex::new(Vec::new());
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| loop {
                let seed = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                if seed > last {
                    return;
                }
                if std::panic::catch_unwind(|| tell(seed)).is_err() {
                    println!("=== застряла в мире {seed}");
                    stuck.lock().unwrap().push(seed);
                }
            });
        }
    });
    let stuck = stuck.into_inner().unwrap();
    assert!(stuck.is_empty(), "{} миров: {stuck:?}", stuck.len());
}

/// Друг в чужом мире доходит по своей карточке туда же.
#[test]
fn the_card_leads_a_friend_there_too() {
    let mut walk = Walk::new(false).visiting();
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
}

/// И гость сервера — тоже. Других краёв там нет: письма залетают в окно, пока котолёт облетает планету. К звёздам с
/// сервера не летают, поэтому история кончается семечком.
#[test]
fn the_card_leads_a_guest_of_a_server_there_too() {
    let mut walk = Walk::new(false).served();
    walk.meet();
    walk.teach();
    walk.prepare();
    for land in 0..Biome::ALL.len() as u8 - 1 {
        walk.lap();
        assert!(walk.world.diary.is_whole(land), "письмо {land}");
        walk.follow();
    }
    walk.finish();
}

/// А во вселенной за письмами летают по краям, как в своей игре, и вечером после семечка стучит звезда.
#[test]
fn the_card_leads_through_the_lands_of_a_universe() {
    let mut walk = Walk::new(false).universal();
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
    assert_eq!(walk.lands.len(), Biome::ALL.len() - 1);
    walk.settle_new_world();
}

/// Сервер держит другой край, и в Мурград оттуда не попасть. Письма всё равно прилетают.
#[test]
fn a_server_in_another_land_gets_its_letters_too() {
    let mut walk = Walk::begin(Biome::Snow, false).served();
    walk.prepare();
    for land in 0..Biome::ALL.len() as u8 - 1 {
        assert!(!walk.world.diary.is_whole(land));
        walk.lap();
        assert!(walk.world.diary.is_whole(land), "письмо {land}");
        // За следующим страница истории зовёт в новый облёт.
        let page = walk.world.story_page();
        let mut todos = page.iter().flat_map(|act| &act.todos);
        let is_called = todos.any(|todo| todo.text == "Облети планету на котолёте");
        assert_eq!(is_called, land + 2 < Biome::ALL.len() as u8, "{page:?}");
    }
}

/// Котик живёт вдали от колокольчика и закрывает игру после каждого дела. Сперва письма, потом имена: первый
/// голос слышно уже после первого письма. За остальными он летает в соседнем тесте.
#[test]
fn the_card_leads_there_when_every_step_is_a_new_sitting() {
    let mut walk = Walk::new(true);
    let far = walk.world.land.camp.x + 130;
    let grass = i32::from(walk.world.land.surface[far as usize]);
    walk.come(center((far, grass - 1)));
    walk.meet();
    assert!(walk.asked[0].ends_with("Постучи лапой там, где светится земля"));
    walk.prepare();
    walk.collect(&Biome::ALL[1..2]);
    assert!(walk.has("На перекличке 1 из 7!"));
    assert!(walk.steps.contains(&StoryStep::RollCall));
    walk.reopen(&Biome::ALL[2..]);
    walk.follow();
    assert!(walk.has("Вся Первая семёрка на связи! А котёнок пока только повторяет."));
    walk.teach();
    walk.finish();
}

/// Мир возят на сервер и обратно после каждого дела. История идёт с того же места, и каждый раз котик в ней тот же.
#[test]
fn the_story_moves_to_a_server_and_back_with_its_cat() {
    let mut walk = Walk::new(false);
    walk.moves = true;
    walk.give(Item::BUTTON, 5);
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..3]);
    assert!(walk.has("На перекличке 2 из 7!"));
    walk.moves = false;
    if walk.world.is_served() {
        walk.move_house();
    }
    walk.reopen(&Biome::ALL[3..]);
    walk.moves = true;
    walk.follow();
    walk.finish();
    assert_eq!(walk.world.bag.count_of(Item::BUTTON), 5);
    assert!(walk.asked.len() > 30, "{}", walk.asked.len());
}

/// К первому подарку карточка ведёт сама: лента говорит «загляни», и карточка в ту же секунду тоже. Котик взял росток —
/// стрелка покажет, где его посадить, посадил — чем посветить. А не идёт — через пять минут карточка вернётся к двору.
#[test]
fn the_first_gift_leads_the_card_until_the_light_is_on() {
    for land in [Biome::Meadow, Biome::Bones, Biome::Snow] {
        let mut walk = Walk::new(false);
        walk.world = GameWorld::new(HOME, land, PLAYER);
        walk.world.sower.nick = NICK.into();
        walk.world.clock.time = MORNING;
        walk.live(0.5);
        let knock = walk.ask().unwrap();
        walk.obey(&knock);
        walk.sleep();
        let text = |walk: &mut Walk| walk.world.now(false).unwrap().text;
        let is_home = land == Biome::Meadow;
        let look = if is_home {
            "Загляни под колокольчик"
        } else {
            "Загляни туда, где стучали"
        };
        assert_eq!(text(&mut walk), look, "{land:?}");
        let gift = walk.world.now(false).unwrap().at.unwrap();
        walk.come(gift);
        walk.press(gift);
        assert_eq!(walk.world.knock.stage, KnockStage::Done);

        // Место найдено рядом, росток там встаёт, и рядом хватит места горелке.
        let plant = walk.world.now(false).unwrap();
        assert_eq!(plant.text, "Посади росток света");
        let site = cell(plant.at.expect("стрелка на мягкую землю"));
        assert!((site.x - walk.world.land.camp.x).abs() < 40, "{site:?}");
        walk.come(center((site.x, site.y)));
        walk.put(Item::LIGHT_BUD, site);
        let next = text(&mut walk);
        assert!(!next.contains("удочк") && !next.contains("склад"), "{next}");

        // Занят своим — карточка отстанет.
        for _ in 0..4 {
            walk.world.clock.seconds += MINUTE;
            assert_eq!(walk.world.now(false).unwrap().title, "Кто стучит?");
        }
        walk.world.clock.seconds += MINUTE;
        assert_ne!(walk.world.now(false).unwrap().title, "Кто стучит?");
    }
}

/// Росток раскрылся — и карточка сразу ведёт дальше: сорвать лепестки и показать их лапе из озера. Ни минуты, ни
/// завтрашнего дня ждать не надо. Показал — она снова о дворе.
#[test]
fn the_first_flower_leads_the_card_to_the_lake() {
    let mut walk = Walk::new(false);
    walk.world.knock.stage = KnockStage::Done;
    let card = |walk: &mut Walk| walk.world.now(false).unwrap();
    for (thing, text) in [
        (Item::LIGHT_BUD, "Посади росток света"),
        (Item::BURNER, "Поставь горелку у ростка"),
        (Item::COAL, "Положи уголь в горелку"),
    ] {
        walk.give(thing, 1);
        walk.give(thing, if thing == Item::COAL { 9 } else { 0 });
        let next = card(&mut walk);
        assert_eq!((next.text.as_str(), next.paw), (text, Some(thing)));
        walk.obey(&next);
        walk.live(0.5);
    }
    assert_ne!(card(&mut walk).title, "Кто стучит?", "растёт сам");

    let bud = walk.bud();
    walk.flower(bud).grow = 0.9999;
    walk.live(1.5);
    let pluck = card(&mut walk);
    assert_eq!(pluck.text, "Сорви лепестки");
    walk.obey(&pluck);
    let show = card(&mut walk);
    assert_eq!(show.text, "Отнеси лепесток к озеру");
    assert_eq!(show.paw, Some(show.icon));
    walk.obey(&show);
    assert_eq!(walk.names(), 1);
    assert_ne!(card(&mut walk).title, "Кто там, в озере?");
}

/// Новых лепестков два: какой котик взял в лапку, такой карточка и просит донести. Первый слог имени выбирает он.
#[test]
fn the_card_asks_for_the_petal_the_cat_has_chosen() {
    let mut walk = Walk::new(false);
    walk.world.knock.stage = KnockStage::Done;
    let song = &mut walk.world.echo.song;
    (song.fallen, song.awake) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    song.remember(Shape::Lake);
    walk.live(2.);
    let [mi, mur] = [SCALE[2], SCALE[4]].map(petal);
    for petal in [petal(SCALE[0]), mi, mur] {
        walk.give(petal, 1);
    }
    // Красный лепесток уже поёт за рощу.
    for (held, asked) in [(mur, mur), (mi, mi), (petal(SCALE[0]), mi)] {
        let card = loop {
            walk.take(held);
            let card = walk.ask().unwrap();
            if card.text == "Отнеси лепесток к озеру" {
                break card;
            }
            walk.obey(&card);
        };
        assert_eq!((card.icon, card.paw), (asked, Some(asked)));
    }
}

/// Котик не идёт — к одному и тому же шагу карточка зовёт пять дней. Сделал он его сам — зовёт к следующему.
#[test]
fn a_call_ends_after_five_days_and_the_next_step_has_its_own() {
    let mut walk = Walk::new(false);
    let knock = walk.ask().unwrap();
    walk.obey(&knock);
    walk.sleep();
    let gift = |card: Card| card.text == "Загляни под колокольчик";
    // Сперва она ведёт к нему сама, пять минут.
    assert!(walk.world.now(false).is_some_and(gift));
    walk.world.clock.seconds += 5. * MINUTE;
    assert!(!walk.world.now(false).is_some_and(gift));
    let mut days = Vec::new();
    for _ in 0..7 {
        days.push(walk.look().is_some_and(gift));
        walk.world.clock.seconds += MINUTE;
        assert!(
            !walk.world.now(false).is_some_and(gift),
            "сегодня уже звали"
        );
        walk.sleep();
    }
    assert_eq!(days, [true, true, true, true, true, false, false]);
    let bell = yard::bell_center(walk.world.land.camp);
    walk.come(bell);
    walk.press(bell);
    assert_eq!(walk.look().unwrap().text, "Посади росток света");
}
