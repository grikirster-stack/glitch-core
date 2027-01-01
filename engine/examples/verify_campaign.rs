//! Сверка глав кампании с Godot по свежей выгрузке tools/campaign_reference.gd: слова книги, приборы на
//! случайных нажатиях, базы глав, их прохождение от первой станции до звёзд и путевой журнал.
use mur_glitch_core::{
    body::{cell_of, center, TILE},
    campaign::{props::WINDOW, Cargo, Chapter, Device, Dial, Station},
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    world::{save, Command, GameWorld, Mission, Outcome, Player, Stop, Task, Work, ARCS},
    worldgen::Cell,
};
use std::fmt::Debug;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Больше расхождений не печатаем: дальше они уже друг из-за друга.
const SHOWN: usize = 40;
/// Что говорят о телескопе тому, кто уже на его островке, и что в Godot — всем.
const BESIDE_SCOPE: &str = "Телескоп рядом, на этом же островке. Подойди к нему и нажми E.";
const FAR_SCOPE: &str = "Телескоп стоит на островке в небе. Лезь по лиане у фонтана: держи W.";

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/campaign.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/campaign_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let mut check = Check::default();
    check.book(dump.list("book"));
    let presses = check.devices(dump.list("devices"));
    let walks = dump.list("walks");
    let (mut actions, mut frames) = (0, 0);
    for walk in walks {
        let (done, lived) = check.walk(walk);
        actions += done;
        frames += lived;
    }
    assert_eq!(check.failures, 0, "Количество расхождений");
    println!(
        "Кампания в Godot и Rust одинакова: {presses} нажатий на приборы, {} прохождений, {actions} \
         действий, {frames} кадров, {} записей журнала",
        walks.len(),
        check.files
    );
}

#[derive(Default)]
struct Check {
    failures: usize,
    files: usize,
}

fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}

fn text(value: &Variant) -> &str {
    value.as_str().expect("строка")
}

fn texts(list: &[Variant]) -> Vec<&str> {
    list.iter().map(text).collect()
}

fn whole(value: &Variant) -> i64 {
    value.as_int().expect("целое число")
}

fn point(value: &Variant) -> Vec2 {
    match *value {
        Variant::Vector2([x, y]) => Vec2 { x, y },
        ref other => panic!("не точка: {other:?}"),
    }
}

fn points(list: &[Variant]) -> Vec<Vec2> {
    list.iter().map(point).collect()
}

fn cell(value: &Variant) -> Cell {
    match *value {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("не клетка: {other:?}"),
    }
}

fn station(name: &str) -> Station {
    Station::from_name(name).unwrap_or_else(|| panic!("нет станции {name}"))
}

fn stop(name: &str) -> Stop {
    match name {
        "@cargo" => Stop::Crate,
        "@sled" => Stop::Sled,
        name => Stop::Station(station(name)),
    }
}

fn stop_name(stop: Stop) -> &'static str {
    match stop {
        Stop::Crate => "@cargo",
        Stop::Sled => "@sled",
        Stop::Station(station) => station.name(),
    }
}

/// Прибор под именем из игры.
fn device(kind: &str) -> Device {
    match kind {
        "cat" => Device::Cat,
        "shutter" => Device::Shutter,
        "observe" => Device::Observe,
        "bearing" => Device::Bearing,
        "read" => Device::Read,
        "deck" => Device::Deck,
        "card" => Device::Card,
        "scope" => Device::Scope,
        "probe" => Device::Probe,
        "beam" => Device::Beam,
        "beam_short" => Device::BeamShort,
        "beam_return" => Device::BeamReturn,
        "glass" => Device::Glass,
        "forge" => Device::Forge,
        "signal" => Device::Signal,
        "crew" => Device::Crew,
        "fault" => Device::Fault,
        "order" => Device::Order,
        "sled" => Device::Sled,
        "load" => Device::Load,
        "kit" => Device::Kit,
        "hull" => Device::Hull,
        "defend" => Device::Defend,
        "trial" => Device::Trial,
        "arcs" => Device::Arcs,
        "fuel" => Device::Fuel,
        "land" => Device::Land,
        "cross" => Device::Cross,
        "escort" => Device::Escort,
        "trail" => Device::Trail,
        "guard" => Device::Guard,
        "stow" => Device::Stow,
        "deck_far" => Device::DeckFar,
        "gallery" => Device::Tunnel,
        "gallery_far" => Device::TunnelFar,
        kind => panic!("незнакомый прибор {kind}"),
    }
}

fn mission(world: &GameWorld) -> &Mission {
    world.mission.as_ref().expect("идёт глава")
}

/// Место из записи Godot — в мире Rust. Ставню закрывают у окна кузницы, а в Godot метка стояла на самом Рыжике.
fn moved(mission: &Mission, at: Vec2) -> Vec2 {
    let window = mission.place(Station::Shutter);
    let is_smith = |window: &Vec2| window.offset(f64::from(WINDOW) * TILE, 0.0) == at;
    window.filter(is_smith).unwrap_or(at)
}

/// Постройка строкой, как в инструменте.
fn building(world: &GameWorld, i: usize) -> String {
    let building = &world.buildings[i];
    let stock: Vec<Stack> = match (&building.work, &building.chest) {
        (Work::Burner(burner), _) => burner.fuel.clone(),
        (_, Some(chest)) if building.kind == Machine::Chest => {
            let full = chest.slots.iter().filter(|slot| !slot.is_empty());
            full.copied().collect()
        }
        _ => Vec::new(),
    };
    let stock: Vec<String> = stock
        .iter()
        .map(|stack| format!("{}×{}", stack.item.0, stack.count))
        .collect();
    format!(
        "{} {} {} {} {} {} [{}]",
        building.kind.key(),
        building.cell.x,
        building.cell.y,
        world.beams.placed()[i].dir,
        building.permanent,
        building.turn_free,
        stock.join(" ")
    )
}

impl Check {
    fn same<T: Debug + PartialEq>(&mut self, when: &str, what: &str, godot: T, rust: T) {
        if godot == rust {
            return;
        }
        self.failures += 1;
        if self.failures <= SHOWN {
            eprintln!("{when}, {what}:\n  Godot {godot:?}\n  Rust  {rust:?}");
        }
    }

    // -------------------------------------------------------------- СЛОВА И ПРИБОРЫ

    fn book(&mut self, saved: &[Variant]) {
        let [chapters, routes, help, names] = saved else {
            panic!("в книге четыре части");
        };
        let names = texts(names.as_array().unwrap());
        // Шестая глава есть только на Rust.
        let godot = Chapter::ALL.into_iter();
        let godot = godot.filter(|&chapter| chapter != Chapter::Mine);
        self.same(
            "Книга",
            "главы",
            names,
            godot.map(Chapter::id).collect::<Vec<_>>(),
        );
        let routes = &routes.as_dictionary().unwrap().0;
        let help = help.as_dictionary().unwrap();
        for (chapter, saved) in Chapter::ALL.into_iter().zip(chapters.as_array().unwrap()) {
            let (book, when) = (chapter.book(), format!("Глава {}", chapter.number()));
            let about = ["title", "brief", "teaches", "outro"].map(|key| saved.text(key, "-"));
            let words = [book.title, book.brief, book.teaches, book.outro];
            self.same(&when, "слова", about, words);
            self.same(
                &when,
                "минуты",
                saved.int("minutes", 0),
                book.minutes.into(),
            );
            let spots = saved.list("spots");
            self.same(&when, "станций", spots.len(), book.spots.len());
            for (saved, spot) in spots.iter().zip(book.spots) {
                let station = spot.station;
                let when = format!("{when}, станция {}", station.name());
                let known = ["key", "label", "text", "after", "button"];
                let known = known.map(|key| saved.text(key, "-"));
                let words = [
                    station.name(),
                    spot.label,
                    spot.text,
                    station.after(),
                    station.button(),
                ];
                self.same(&when, "слова", known, words);
                let place = ["x", "height"].map(|key| saved.int(key, 0));
                self.same(&when, "место", place, [spot.x.into(), spot.height.into()]);
                let kind = device(saved.text("kind", ""));
                self.same(&when, "прибор", kind, spot.device);
                let needs = spot.needs.iter().map(|need| task_name(need));
                let needs = needs.collect::<Vec<_>>().join(" ");
                self.same(&when, "что раньше", saved.text("prior", "-"), &needs);
                let instruction = help.get(station.name()).map_or("", text);
                self.same(&when, "подсказка", instruction, station.help());
            }
            let episodes = saved.list("episodes");
            self.same(&when, "этапов", episodes.len(), book.episodes.len());
            for (saved, episode) in episodes.iter().zip(book.episodes) {
                let known = ["title", "line"].map(|key| saved.text(key, "-"));
                self.same(&when, "этап", known, [episode.title, episode.line]);
                let tasks: Vec<String> = episode.tasks.iter().map(|task| task_name(task)).collect();
                let tasks = tasks.iter().map(String::as_str).collect();
                self.same(&when, "задачи", texts(saved.list("tasks")), tasks);
            }
        }
        self.same("Книга", "равных путей", routes.len(), 5);
    }

    /// Каждый прибор нажимают так же, как в игре. Возвращает число нажатий.
    fn devices(&mut self, saved: &[Variant]) -> usize {
        let mut count = 0;
        for row in saved {
            let row = row.as_array().unwrap();
            let kind = device(text(&row[0]));
            let when = format!("Прибор {kind:?}");
            let options = texts(row[1].as_array().unwrap());
            self.same(&when, "кнопки", options, kind.options().to_vec());
            let mut dial = Dial::default();
            let shown = kind.readout(&dial.hands);
            self.same(&when, "что видно вначале", text(&row[2]), &shown);
            for (i, press) in row[3].as_array().unwrap().iter().enumerate() {
                let press = press.as_array().unwrap();
                let button = usize::try_from(whole(&press[0])).unwrap();
                let is_done = dial.press(kind, button);
                let when = format!("{when}, нажатие {i}, кнопка {button}");
                self.same(&when, "готово", &press[1], &Variant::Bool(is_done));
                self.same(&when, "ответ", text(&press[2]), &dial.note);
                count += 1;
                // Прибор, который сработал, больше никто не увидит.
                if is_done {
                    dial = Dial::default();
                    continue;
                }
                let shown = kind.readout(&dial.hands);
                self.same(&when, "что видно", text(&press[3]), &shown);
            }
        }
        count
    }

    // -------------------------------------------------------------- ГЛАВЫ

    /// Пройти главу теми же действиями. Сколько их было и сколько прошло кадров.
    fn walk(&mut self, saved: &Variant) -> (usize, usize) {
        let id = saved.text("id", "");
        let chapter = Chapter::ALL.into_iter().find(|chapter| chapter.id() == id);
        let chapter = chapter.expect("глава известна");
        let cargo = Cargo::from_id(saved.text("cargo", ""));
        let mut world =
            GameWorld::begin_chapter(chapter, PLAYER, cargo, saved.flag("again", false));
        let when = format!("{id} ({})", saved.text("cargo", ""));
        self.start(&when, saved.get("start").unwrap(), &mut world, cargo);
        let mut frames = 0;
        let log = saved.list("log");
        for (i, row) in log.iter().enumerate() {
            let [action, state] = row.as_array().unwrap() else {
                panic!("в записи действие и что из него вышло");
            };
            let action = action.as_array().unwrap();
            let name = text(&action[0]);
            let when = format!("{when}, действие {i} {name} {:?}", brief(action));
            if self.failures > SHOWN {
                return (i, frames);
            }
            world.said.clear();
            match name {
                "go" => world.hero.position = point(&action[1]),
                "press" => self.press(&when, &mut world, action),
                "stale" => {
                    let number = |i: usize| whole(&action[i]) as usize;
                    let command = Command::Operate {
                        stop: stop(text(&action[1])),
                        button: number(2),
                        version: number(3) as u32,
                        stage: number(4),
                    };
                    let done = world.fulfil(command);
                    self.same(&when, "запоздалое нажатие", Outcome::Is(false), done);
                }
                "frames" => {
                    let mut lines = Vec::new();
                    for _ in 0..whole(&action[1]) {
                        world.step();
                        lines.append(&mut world.said);
                        frames += 1;
                    }
                    world.said = lines;
                }
                "tile" => {
                    let Cell { x, y } = cell(&action[1]);
                    world.set_tile(x, y, whole(&action[2]) as u8);
                }
                "mirror" => world.build(Machine::Mirror, cell(&action[1])).unwrap(),
                "turn" => {
                    let mirror = world.building_at(cell(&action[1])).unwrap();
                    world.turn(mirror).unwrap();
                }
                "take" => {
                    let item = Item(whole(&action[1]) as u16);
                    let slot = world.bag.slots.iter_mut().find(|slot| slot.item == item);
                    slot.unwrap().take(whole(&action[2]) as u32);
                }
                "give" => {
                    let item = Item(whole(&action[1]) as u16);
                    let gift = Stack::new(item, whole(&action[2]) as u32);
                    assert!(world.bag.add(&world.catalog, gift).is_empty());
                }
                "arc" => {
                    let color = whole(&action[1]) as u8;
                    let arc = ARCS.iter().position(|&known| known == color).unwrap();
                    world.rainbow.arcs |= 1 << arc;
                }
                "kill" => world.phantoms.clear(),
                "fly" => {
                    world.hero.indoors = true;
                    world.voyage.countdown = Some(10.0);
                }
                "file" => self.file(&when, &world, action[1].as_bytes().unwrap(), state),
                other => panic!("незнакомое действие {other}"),
            }
            self.state(&when, state, &world, true);
        }
        self.same(
            &when,
            "чем кончилась",
            saved.text("outro", ""),
            &mission(&world).outro(),
        );
        let marks = saved.list("marks").iter();
        let marks: Vec<bool> = marks.map(|mark| *mark == Variant::Bool(true)).collect();
        self.same(&when, "звёзды", marks, world.star_marks().to_vec());
        (log.len(), frames)
    }

    /// Нажать кнопку прибора и посмотреть, что он ответил.
    fn press(&mut self, when: &str, world: &mut GameWorld, action: &[Variant]) {
        let stop = stop(text(&action[1]));
        let before = mission(world).version(stop);
        self.same(when, "номер прибора", whole(&action[3]), before.into());
        let stage = mission(world).stage;
        let device = mission(world).device(stop);
        world.fulfil(Command::Operate {
            stop,
            button: whole(&action[2]) as usize,
            version: before,
            stage,
        });
        let is_taken = mission(world).version(stop) > before;
        self.same(when, "принято", &action[4], &Variant::Bool(is_taken));
        let blank = Dial::default();
        let dial = mission(world).dial(stop).unwrap_or(&blank);
        self.same(when, "ответ", text(&action[5]), &dial.note);
        // Глава, набор или прибор после дела уже другие: смотрим на тот, что нажимали.
        if is_taken && mission(world).device(stop) == device {
            self.same(
                when,
                "что видно",
                text(&action[6]),
                &device.readout(&dial.hands),
            );
        }
    }

    /// База главы до первого шага и слова у её станций.
    fn start(&mut self, when: &str, saved: &Variant, world: &mut GameWorld, own: Cargo) {
        let when = format!("{when}, начало");
        let spawn = saved.get("spawn").map(point).unwrap();
        self.same(&when, "место котика", spawn, world.spawn);
        let hero = saved.get("hero").map(point).unwrap();
        self.same(&when, "котик", hero, world.hero.position);
        let vents: Vec<Cell> = saved.list("vents").iter().map(cell).collect();
        self.same(&when, "вентиляции", vents, world.land.vents.clone());
        self.same(
            &when,
            "растений",
            saved.int("plants", 0),
            world.plants.len() as i64,
        );
        for (name, place) in &saved.get("places").unwrap().as_dictionary().unwrap().0 {
            let mission = mission(world);
            let at = mission.place(station(text(name)));
            let at = at.map(cell_of);
            let Cell { x, y } = cell(place);
            let godot = cell_of(moved(mission, center((x, y))));
            self.same(&when, text(name), Some(godot), at);
        }
        let bag = saved.list("bag").iter().map(|slot| {
            let slot = slot.as_array().unwrap();
            (whole(&slot[0]), whole(&slot[1]))
        });
        let slots = world.bag.slots.iter();
        let slots = slots.map(|slot| (slot.item.0.into(), slot.count.into()));
        let filled = |&(_, count): &(i64, i64)| count > 0;
        let bag: Vec<_> = bag.filter(filled).collect();
        self.same(&when, "набор", bag, slots.filter(filled).collect());
        let words = saved.list("words");
        for (cargo, words) in [Cargo::Bridge, Cargo::Light].into_iter().zip(words) {
            mission_mut(world).cargo = cargo;
            for row in words.as_array().unwrap() {
                let row = row.as_array().unwrap();
                let stop = stop(text(&row[0]));
                let when = format!("{when}, {}, {}", cargo.id(), stop_name(stop));
                let mission = mission(world);
                self.same(&when, "прибор", device(text(&row[1])), mission.device(stop));
                self.same(&when, "заголовок", text(&row[2]), mission.label(stop));
                self.same(&when, "текст", text(&row[3]), &mission.text(stop));
                let buttons = texts(row[4].as_array().unwrap());
                self.same(&when, "кнопки", buttons, mission.buttons(stop));
            }
        }
        mission_mut(world).cargo = own;
        self.state(&when, saved.get("state").unwrap(), world, true);
    }

    /// Что видно в главе прямо сейчас. `exact` — мир жил здесь с самого начала, а не открыт из журнала.
    fn state(&mut self, when: &str, saved: &Variant, world: &GameWorld, exact: bool) {
        let mission = mission(world);
        self.same(when, "этап", saved.int("stage", -1), mission.stage as i64);
        let found = mission.found.iter().map(|station| station.name()).collect();
        self.same(when, "сделано", texts(saved.list("found")), found);
        let spots = mission.chapter.book().spots.iter();
        let open = spots.filter(|spot| mission.is_open(spot.station));
        let open = open.map(|spot| spot.station.name()).collect();
        self.same(when, "открыты", texts(saved.list("open")), open);
        // Открытку взяли на островке — телескоп рядом, и по лиане к нему Rust больше не зовёт. А рубильник у ядра
        // слушается и занятой лапы.
        let in_godot = |words: &str| {
            let words = words.replace(BESIDE_SCOPE, FAR_SCOPE);
            words.replace(" (E).", " (E пустой лапой).")
        };
        self.same(
            when,
            "подсказка",
            saved.text("hint", "-"),
            in_godot(&world.story_hint()).as_str(),
        );
        let goals = saved.list("goals").iter().map(|goal| {
            let goal = goal.as_array().unwrap();
            let [have, need, icon] = [1, 2, 3].map(|i| whole(&goal[i]));
            let at = moved(mission, point(&goal[4]));
            (text(&goal[0]), have, need, icon, at)
        });
        let tasks = world.tasks();
        let tasks = tasks.iter().map(|task: &Task| {
            let at = task.at.expect("у задачи есть место");
            (
                task.text,
                task.have.into(),
                task.need.into(),
                task.icon.0.into(),
                at,
            )
        });
        self.same(when, "задачи", goals.collect::<Vec<_>>(), tasks.collect());
        let near = saved.list("near");
        let near = (!near.is_empty()).then(|| {
            let at = moved(mission, point(&near[2]));
            (text(&near[0]), text(&near[1]), at)
        });
        let at_hand = world.stop_at_hand().map(|stop| {
            let place = world.stop_place(stop).unwrap();
            (stop_name(stop), mission.label(stop), place)
        });
        self.same(when, "остановка", near, at_hand);
        self.same(when, "ящик", saved.text("cargo", ""), mission.cargo.id());
        self.same(when, "тормоз", saved.flag("brake", false), mission.braked);
        self.same(
            when,
            "пройдена",
            saved.flag("won", false),
            !mission.is_running(),
        );
        if let Some(log) = saved.get("log") {
            let known = world.logbook().unwrap();
            let now = in_godot(&known.now);
            let known = [known.title, now, known.lines.join("\n\n")];
            let known = known.iter().map(String::as_str).collect();
            self.same(when, "журнал", texts(log.as_array().unwrap()), known);
        }
        let rocket = world.voyage.rocket.as_ref();
        let rocket = rocket.filter(|_| mission.chapter == Chapter::Snow);
        if let Some(tiles) = saved.get("tiles").and_then(Variant::as_bytes) {
            let ours = world.cells.tiles();
            let wide = mur_glitch_core::terrain::WIDTH;
            // Нижняя ступень лежит прямо на земле: бревно над подходом к ней Rust снимает, а в Godot из-под такой
            // лестницы выбирались только копкой.
            let is_freed = |i: usize| {
                let is_log = |i: usize| Tile(ours[i]) == Tile::LOG;
                let is_bottom = |step: usize| is_log(step) && !is_log(step + wide);
                let steps = [i + 2 * wide - 1, i + 2 * wide + 1];
                Tile(tiles[i]) == Tile::LOG
                    && Tile(ours[i]) == Tile::AIR
                    && steps.into_iter().any(is_bottom)
            };
            // В ямы на дороге Rust кладёт камни, чтобы из них выпрыгивали, а за стабилизаторами котолёта
            // убирает стенки лагеря: их не видно.
            let has_pits = matches!(mission.chapter, Chapter::Cargo | Chapter::Snow);
            let is_near = |i: usize, column: i32| (i % wide).abs_diff(column as usize) <= 2;
            let is_stone = |i: usize| {
                let is_laid = (Tile(tiles[i]), Tile(ours[i])) == (Tile::AIR, Tile::STONE);
                is_laid && has_pits && mission.pits().iter().any(|&pit| is_near(i, pit))
            };
            let is_cleared = |i: usize| {
                let is_gone = (Tile(tiles[i]), Tile(ours[i])) == (Tile::PANEL, Tile::AIR);
                is_gone && rocket.is_some_and(|rocket| is_near(i, rocket.cell.x))
            };
            let is_eased = |i: usize| is_freed(i) || is_stone(i) || is_cleared(i);
            let mut pairs = tiles.iter().zip(ours).enumerate();
            let wrong = pairs.find(|&(i, (godot, rust))| godot != rust && !is_eased(i));
            let wrong = wrong.map(|(i, _)| i);
            let place = |i: usize| (i % wide, i / wide, tiles[i], ours[i]);
            self.same(when, "клетка, Godot и Rust", None, wrong.map(place));
        }
        if !exact {
            return;
        }
        // Где Rust убрал стенку лагеря, котики идут по земле, а в Godot — по стенке, на клетку выше.
        let on_the_ground = |at: Vec2| {
            let (x, y) = cell_of(at);
            let is_cleared = rocket.is_some_and(|rocket| rocket.cell.x.abs_diff(x) == 2);
            if is_cleared && !world.space().def(x, y + 1).solid {
                at.offset(0.0, TILE)
            } else {
                at
            }
        };
        // К горячей печке котики у Rust бегут сами, а в Godot остаются у котолёта.
        if !mission.has(Station::Stove) {
            let party = points(saved.list("party")).into_iter().map(on_the_ground);
            self.same(
                when,
                "сани и котики",
                party.collect(),
                mission.party.clone(),
            );
        }
        let clock = [world.clock.time, world.clock.seconds].map(bits);
        let clock = format!("{} {}", clock[0], clock[1]);
        self.same(when, "часы", saved.text("clock", ""), &clock);
        let lines = world.said.iter().map(String::as_str).collect();
        self.same(when, "что сказано", texts(saved.list("lines")), lines);
        let arcs = saved.int("arcs", 0) as u8;
        self.same(when, "дуги", arcs, world.rainbow.arcs);
        let machines = (0..world.buildings.len()).map(|i| building(world, i));
        let machines: Vec<String> = machines.collect();
        let known = saved
            .text("machines", "")
            .lines()
            .map(String::from)
            .collect();
        self.same(when, "постройки", known, machines);
        let foes = world.phantoms.iter().map(|shade| shade.position).collect();
        self.same(when, "тени", points(saved.list("foes")), foes);
        let ninjas = world.ninjas.iter().map(|ninja| ninja.position).collect();
        self.same(when, "ниндзя", points(saved.list("ninjas")), ninjas);
        let rocket = saved.list("rocket");
        let rocket = (!rocket.is_empty()).then(|| {
            let is_fueling = rocket[2] == Variant::Bool(true);
            (cell(&rocket[0]), text(&rocket[1]).to_owned(), is_fueling)
        });
        let ours = world.voyage.rocket.as_ref().map(|rocket| {
            let fuel = bits(rocket.fuel).to_string();
            (rocket.cell, fuel, world.voyage.siege.fuels)
        });
        self.same(when, "котолёт", rocket, ours);
    }

    /// Контрольная точка игры и своя запись того же мира открываются с той же главой.
    fn file(&mut self, when: &str, world: &GameWorld, file: &[u8], state: &Variant) {
        self.files += 1;
        let theirs = LegacySave::read(file).expect("запись читается");
        let ours = save::decode(&save::encode(&world.save())).expect("своя запись читается");
        for (whose, save) in [("запись Godot", theirs), ("своя запись", ours)] {
            let when = format!("{when}, {whose}");
            let again = GameWorld::open(save, PLAYER).expect("мир открывается");
            self.state(&when, state, &again, false);
            let (before, after) = (mission(world), mission(&again));
            for spot in before.chapter.book().spots {
                let stop = Stop::Station(spot.station);
                let dials = [before, after].map(|mission| mission.dial(stop));
                self.same(&when, spot.station.name(), dials[0], dials[1]);
            }
        }
    }
}

fn mission_mut(world: &mut GameWorld) -> &mut Mission {
    world.mission.as_mut().expect("идёт глава")
}

fn task_name(task: &[Station]) -> String {
    let names: Vec<&str> = task.iter().map(|station| station.name()).collect();
    names.join("|")
}

/// Действие в одну строку: сами файлы печатать незачем.
fn brief(action: &[Variant]) -> &[Variant] {
    match text(&action[0]) {
        "file" => &[],
        _ => &action[1..action.len().min(4)],
    }
}
