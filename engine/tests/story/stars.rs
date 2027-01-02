//! Глава 6 той же игрой: семь звёзд подряд, театр, раскрытое дело — и стучит восьмая. Как дружат с каждым нравом,
//! проверяет tests/star.rs, а здесь — что дорога от звезды к звезде не обрывается, в каком бы мире ни жил котик и какие бы
//! имена ни придумал.
use super::*;
use mur_glitch_core::{
    afar::{Name, ROUND},
    world::StarPhase,
};

/// Дома о звёздах просит карточка с таким заголовком, а на самой звезде других дел нет.
pub(super) const TITLE: &str = "Звёзды стучат";
/// Чем угощают, из чего строят крышу и чем светят: место в рюкзаке освобождают не за их счёт.
pub(super) const GIFTS: [Item; 3] = [Item::APPLE, Item::LOG, Item::LAMP];
/// Больше дел одна звезда не просит: самый длинный путь — у проказника и домоседа.
const DEEDS: usize = 60;
/// Дольше стольких секунд одну клетку лапой не копают.
const DIGS: f64 = 12.;

impl Walk {
    /// Имя для следующей звезды: у каждой своё, а какое, решает зерно мира.
    fn next_name(&self) -> Name {
        let count = self.world.afar.count() as i64;
        let number = (self.world.home * 31 + count * 47 + 5).rem_euclid(Name::COUNT);
        Name::numbered(number).unwrap()
    }

    /// Жить дальше, пока на Большом дереве не зазвенит столько колокольчиков. Карточка выбрала курс — туда и летят.
    pub(super) fn befriend(&mut self, bells: usize) {
        self.seeks_stars = true;
        while self.world.afar.count() < bells {
            if let Some(Port::Star(name)) = self.course_ahead() {
                self.visit_star(name);
            } else if self.course_ahead() == Some(Port::Cradle) {
                self.settle_new_world();
            } else {
                self.next_deed();
            }
        }
    }

    /// Куда котик собрался и ещё не слетал.
    fn course_ahead(&self) -> Option<Port> {
        let is_ahead = |port: &Port| match port {
            Port::Star(_) => self.world.afar.phase == StarPhase::Named,
            Port::Cradle => {
                let song = &self.world.echo.song;
                let awaits_name = song.promise == Promise::Kept && song.twin.is_empty();
                !song.visited || self.world.awaited_friend().is_some() || awaits_name
            }
            Port::Land(_) | Port::World(_) | Port::Home => false,
        };
        self.world.course().filter(is_ahead)
    }

    /// Одно дело по карточке.
    fn next_deed(&mut self) {
        let card = self
            .ask()
            .expect("карточка замолчала, а история не кончилась");
        self.note(&card);
        self.obey(&card);
        if self.reopens {
            self.reopen(&[]);
        }
    }

    /// Делать, о чём просит карточка, пока она не попросит об этом — и это тоже.
    fn follow_until(&mut self, text: &str) {
        while !self.asked.last().is_some_and(|line| line.contains(text)) {
            self.next_deed();
        }
    }

    fn note(&mut self, card: &Card) {
        let asked = format!("{}: {} — {}", card.title, card.text, card.detail);
        self.asked.push(asked);
    }

    /// Слетать на звезду, подружиться с котёнком и привезти его колокольчик домой.
    fn visit_star(&mut self, name: Name) {
        self.go_out();
        self.depart(Port::Star(name));
        assert!(self.world.is_star());
        for _ in 0..DEEDS {
            let card = self
                .world
                .now(false)
                .expect("на звезде карточка есть всегда");
            self.read_page(Some(&card));
            self.note(&card);
            if card.text == "Вези колокольчик домой" {
                assert_eq!(self.world.afar.phase, StarPhase::Found);
                self.depart(Biome::Meadow.into());
                self.world.clock.time = MORNING;
                return;
            }
            self.obey(&card);
            if self.reopens {
                self.reopen(&[]);
                self.live(0.5);
            }
        }
        panic!("котёнок так и не подружился:\n{}", self.sketch());
    }

    /// Где стоит котёнок (К) и где котик (@): `#` — твердь, `~` — вода, растения и прочее.
    fn sketch(&self) -> String {
        let (x, y) = cell_of(self.world.pal.as_ref().unwrap().body());
        let hero = cell_of(self.world.hero.position);
        let mark = |cell: (i32, i32)| match self.world.cells.tile(cell.0, cell.1) {
            _ if cell == (x, y) => 'К',
            _ if cell == hero => '@',
            0 => '.',
            tile if self.world.cells.solid(tile) => '#',
            _ => '~',
        };
        let row = |row: i32| {
            (x - 12..=x + 12)
                .map(|x| mark((x, row)))
                .collect::<String>()
        };
        (y - 5..=y + 4).map(row).collect::<Vec<_>>().join("\n")
    }

    /// Дать звезде имя, а есть оно — поставить на неё курс. Ответ — у линзы ли котик.
    pub(super) fn use_star_lens(&mut self) -> bool {
        if let Some(name) = self.world.afar.name() {
            let _ = self.world.set_course(Port::Star(name));
            return self.world.course() == Some(Port::Star(name));
        }
        let name = Command::NameStar(self.next_name());
        self.world.fulfil(name) == Outcome::Is(true)
    }

    /// Чего просит карточка о звёздах и карточка на самой звезде.
    pub(super) fn obey_stars(&mut self, card: &Card) {
        let Some(at) = card.at else {
            assert_eq!(card.text, "Найди, кто стучит", "{card:?}");
            // Прислушивается: не нашёл — карточка покажет сама.
            return self.live(5.);
        };
        match card.text.as_str() {
            "Ответь звезде" => self.knock_back(at),
            "Повесь колокольчик на дерево" => {
                self.come(at);
                self.press(at);
            }
            "Посмотри сказку в театре" => self.watch(at),
            "Ответь другу со звезды" => {
                self.come(at);
                self.press(at);
                self.live(1.);
            }
            "Возьми гостинцы с собой"
            | "Возьми гостинец из сундука"
            | "Возьми брёвна из сундука"
            | "Возьми лампу из сундука" => self.pick(at, card.icon),
            "Найди, кто стучит" => self.find(at),
            "Догони его" => {
                self.approach(at);
                self.live(3.);
            }
            "Подойди к нему" | "Угости его" => {
                self.approach(at);
                self.press(at);
            }
            "Докопайся до него" => self.dig_to(at),
            "Залезь к нему" => self.climb_post(at),
            "Построй ему крышу" | "Посвети ему" => {
                self.lay(card.paw.expect("из чего"), cell(at));
            }
            "Спой ему имя" => {
                self.approach(at);
                self.press(at);
                let name = self.world.star_name().unwrap();
                let sung = self.world.fulfil(Command::SingToPal(name));
                assert_eq!(sung, Outcome::Is(true), "певун узнал своё имя");
                self.live(0.5);
            }
            text => panic!("«{text}» — такого история не просила: {card:?}"),
        }
    }

    /// Досмотреть сказку: E листает реплики. После последней E показала бы её с начала. Раскопали полянку вечерние тени —
    /// театр переезжает во двор, и наутро карточка зовёт туда.
    fn watch(&mut self, seat: Vec2) {
        let (mut seat, mut site) = (seat, self.world.aerial.site);
        self.come(seat);
        const END: &str = "сказка понравилась и Мурре";
        for _ in 0..200 {
            self.live(0.5);
            if !self.has(END) {
                if self.world.aerial.site != site {
                    self.sleep();
                    let card = self.look().expect("сказка ждёт и на новом месте");
                    assert_eq!(card.text, "Посмотри сказку в театре", "{card:?}");
                    (seat, site) = (card.at.unwrap(), self.world.aerial.site);
                    self.come(seat);
                }
                self.press(seat);
            } else if !self.world.afar.theater.is_on() {
                return self.said.retain(|line| !line.contains(END));
            }
        }
        panic!("сказку не показали");
    }

    /// Дослушать радистов: дело звёзд Кир открывает и закрывает сам, карточка об этом не просит. В день театра, а раз в
    /// неделю он приходит со старой сказкой, им не до того.
    fn hear_the_case(&mut self) {
        let camp = yard::bell_center(self.world.land.camp);
        self.come(camp);
        self.sleep();
        if self.world.theater_round().is_some() {
            self.sleep();
        }
        let site = self.world.aerial.site.expect("радисты у дерева");
        let kir = site.seat(Voice::Kir);
        self.come(kir);
        for _ in 0..400 {
            self.live(0.5);
            let is_silent = self.world.aerial.line().is_none();
            if is_silent && self.world.aerial.case.is_closed(0) {
                return;
            }
            self.press(kir);
        }
        panic!("дело звёзд не раскрыто");
    }

    /// Взять из сундука один гостинец.
    fn pick(&mut self, at: Vec2, item: Item) {
        let chest = self.world.building_at(cell(at)).expect("сундук");
        let chest = self.world.buildings[chest].chest.as_mut().unwrap();
        let mut slots = chest.slots.iter_mut();
        let slot = slots.find(|slot| slot.item == item).expect("гостинцы");
        let count = slot.count.min(4);
        slot.count -= count;
        if slot.count == 0 {
            *slot = Stack::EMPTY;
        }
        self.give(item, count);
        self.live(STEP);
    }

    // ------------------------------------------------------------------ НА ЗВЕЗДЕ

    fn solid(&self, x: i32, y: i32) -> bool {
        self.world.cells.solid(self.world.cells.tile(x, y))
    }

    /// Сначала туда приходят по земле, а не услышал — спускаются к нему.
    fn find(&mut self, at: Vec2) {
        self.stand_over(at);
        self.live(1.);
        if !self.world.pal.as_ref().unwrap().is_met() {
            self.approach(at);
            self.live(1.);
        }
    }

    /// Встать на землю над этой точкой.
    fn stand_over(&mut self, at: Vec2) {
        let (x, _) = cell_of(at);
        let ground = (1..).find(|&y| self.solid(x, y)).unwrap();
        self.world
            .hero
            .teleport(center((x, ground - 1)).offset(0., -3.));
        self.live(0.3);
    }

    /// Встать на твёрдую землю рядом с этой точкой: на той же высоте, а на склоне — чуть выше или ниже.
    fn approach(&mut self, at: Vec2) {
        let (x, y) = cell_of(at);
        let is_dry = |x: i32, y: i32| !Tile(self.world.cells.tile(x, y)).is_liquid();
        let is_stand = |&(x, y): &(i32, i32)| {
            let is_free = !self.solid(x, y) && !self.solid(x, y - 1);
            is_free && self.solid(x, y + 1) && is_dry(x, y)
        };
        let rows = [0, -1, 1, -2, 2].into_iter();
        let mut spots = rows.flat_map(|up| [-2, 2, -1, 1, 0].map(|side| (x + side, y + up)));
        let Some(spot) = spots.find(is_stand) else {
            return self.stand_over(at);
        };
        self.world.hero.teleport(center(spot).offset(0., -3.));
        self.live(0.3);
    }

    /// Выкопать лапами колодец до него и спрыгнуть.
    fn dig_to(&mut self, at: Vec2) {
        self.stand_over(at);
        let (x, bottom) = cell_of(at);
        for y in cell_of(self.world.hero.position).1..bottom {
            let hands = Hands {
                at: center((x, y)),
                dig: true,
                place: false,
            };
            let input = Input {
                hands,
                ..Input::default()
            };
            let mut left = DIGS;
            while self.solid(x, y) {
                self.act(input, 0.1);
                left -= 0.1;
                let tile = Tile(self.world.cells.tile(x, y));
                assert!(left > 0., "до копуши не докопаться: {tile:?} на {x}, {y}");
            }
            self.live(0.2);
        }
        self.live(1.);
        self.press(at);
    }

    /// Залезть на когтеточку прыжками с зажатым «вверх», как на крыши домов.
    fn climb_post(&mut self, at: Vec2) {
        let floor = self.world.land.den.unwrap().floor();
        self.world.hero.teleport(floor.offset(4., -11.));
        self.live(0.3);
        let up = Keys {
            up: true,
            ..Keys::default()
        };
        for _ in 0..12 {
            if self.world.pal_at_hand().is_some() {
                break;
            }
            for (keys, seconds) in [(Keys { jump: true, ..up }, 0.4), (up, 0.5)] {
                let input = Input {
                    keys,
                    ..Input::default()
                };
                self.act(input, seconds);
            }
            self.live(0.2);
        }
        assert!(
            self.world.pal_at_hand().is_some(),
            "на когтеточку не залезть"
        );
        self.press(at);
    }

    /// Положить блок из лапы в эту клетку, встав рядом на землю.
    pub(super) fn lay(&mut self, item: Item, cell: Cell) {
        let Cell { x, y } = cell;
        let floor = |x: i32| (y..y + 6).find(|&y| self.solid(x, y + 1));
        let stand = |side: &i32| {
            let column = x + side;
            let row = floor(column)?;
            let is_free = !self.solid(column, row) && !self.solid(column, row - 1);
            is_free.then_some((column, row))
        };
        let place = [-2, 2, -3, 3].iter().find_map(stand);
        let place = place.expect("рядом есть где встать");
        self.world.hero.teleport(center(place).offset(0., -3.));
        self.live(0.2);
        self.take(item);
        let hands = Hands {
            at: center((x, y)),
            place: true,
            ..Hands::default()
        };
        let input = Input {
            hands,
            ..Input::default()
        };
        self.act(input, 0.2);
        assert!(
            self.world.cells.tile(x, y) != Tile::AIR.0,
            "{item:?} не встал в {cell:?}"
        );
        self.live(0.6);
    }
}

/// Семь звёзд, сказка, раскрытое дело — и стучит восьмая.
fn tell_the_round(mut walk: Walk) {
    walk.meet();
    walk.teach();
    walk.prepare();
    walk.collect(&Biome::ALL[1..]);
    walk.finish();
    walk.befriend(ROUND);
    walk.follow_until("Посмотри сказку в театре");
    walk.hear_the_case();
    walk.follow_until("Ответь звезде");
}

#[test]
fn seven_stars_in_a_row_become_a_tale() {
    tell_the_round(Walk::new(false));
}

/// В третьем мире игру закрывают после каждого дела, а в сто четырнадцатом, во вселенной сервера, театр стоит под обрывом:
/// у рамки, что пряталась в холме, сказка не начиналась.
#[test]
fn seven_stars_become_a_tale_in_odd_worlds() {
    [3, 114]
        .into_iter()
        .for_each(|seed| tell_the_round(anyone(seed, Biome::Meadow)));
}

/// Звёзды во всех мирах: `MUR_SEEDS=1-300 cargo test --test story any_round -- --ignored`.
#[test]
#[ignore = "долгий: сотни миров"]
fn seven_stars_become_a_tale_in_any_round() {
    in_many_worlds(|seed| tell_the_round(anyone(seed, Biome::Meadow)));
}
