//! Котики, которые играют в одном мире вместе (ADR-041). Своё у каждого — тело, рюкзак, лапы, навыки и
//! кошелёк, остальное общее.
//!
//! Мир всегда говорит об одном котике, том, чей сейчас ход: он лежит прямо в полях [`GameWorld`], а
//! остальные ждут в `mates`. Поэтому системе, которой нужен ближайший котик, хватает передать ему ход и
//! работать как в одиночной игре. Когда дело касается всех, ход общий: поля котика тогда у хозяина мира, а
//! слова и звуки без места достаются каждому.

use super::{
    effort::Effort,
    explore::Scout,
    fountain::Days,
    ghost::{Ghost, Lead},
    greet::Greets,
    muster::Answer,
    now::Focus,
    phantom::Glimpse,
    plight::Doze,
    potion::Nose,
    rental::Rentals,
    roof::Roof,
    voyage::{Covered, Departure},
    wings::Fuse,
    word::Brought,
    work::{owner_of, Taught},
    Best, Calls, Denial, Ear, GameWorld, GiftNews, Gifts, Key, Lift, Mark, Memo, Player, Plight,
    Potion, Purse, Reply, Singer, Sower, Taken, Tended, Thing, Visit, Welcome, Work, NPCS,
};
use crate::{
    afar::Name,
    campaign::Chapter,
    cat::patch::Sewn,
    clockwork::tasks::Solved,
    drops::{Event, Taker},
    godot::Variant,
    hero::{Hero, Traits},
    inventory::{Inventory, Stack},
    math::Vec2,
    paws::Paws,
    rng::Rng,
    skills::{Perks, Skills},
    state::State,
    terrain::Lands,
    worldgen::Cell,
};
use alloc::{boxed::Box, string::String, vec::Vec};

/// Своё у каждого котика. Из этого списка выходят и [`Mate`], и смена хода.
macro_rules! own {
    ($($(#[$note:meta])* $field:ident: $kind:ty,)*) => {
        /// Котик, который ждёт своего хода.
        #[derive(State)]
        pub(super) struct Mate {
            $($(#[$note])* pub(super) $field: $kind,)*
        }

        impl Mate {
            fn trade_places(&mut self, world: &mut GameWorld) {
                $(core::mem::swap(&mut self.$field, &mut world.$field);)*
            }
        }

        /// Новое поле мира или своё, или общее. Своё — допишите в список выше, общее — сюда.
        const _: fn(&GameWorld) = |GameWorld {
            $($field: _,)*
            title: _,
            catalog: _,
            land: _,
            cells: _,
            backs: _,
            walls: _,
            explored: _,
            renewals: _,
            recap: _,
            ledges: _,
            cable: _,
            records: _,
            rent_rules: _,
            buildings: _,
            placement: _,
            events: _,
            blooms: _,
            crew: _,
            farms: _,
            feast: _,
            fair: _,
            roll_call: _,
            talk: _,
            owners: _,
            waters: _,
            critters: _,
            rainbow: _,
            cards: _,
            schemes: _,
            host_cards: _,
            rules: _,
            tale: _,
            city: _,
            chronicle: _,
            print: _,
            fireworks: _,
            voyage: _,
            sisters: _,
            is_universe: _,
            far_friends: _,
            outbox: _,
            woke: _,
            mission: _,
            diary: _,
            home: _,
            secret: _,
            villagers: _,
            neighbour: _,
            favors: _,
            lock_quest: _,
            cheered: _,
            knock: _,
            aerial: _,
            lodge: _,
            afar: _,
            skybook: _,
            parade: _,
            pal: _,
            cradle: _,
            visits: _,
            echo: _,
            new_year: _,
            murra: _,
            is_idle: _,
            bell_only: _,
            citizens: _,
            beams: _,
            doors: _,
            door_wait: _,
            lights: _,
            beam_lights: _,
            paths: _,
            phantoms: _,
            ninjas: _,
            stars: _,
            squad: _,
            giant: _,
            is_giant_called: _,
            kitten: _,
            kitten_day: _,
            wilds: _,
            den: _,
            birds: _,
            flock: _,
            splash: _,
            flasks: _,
            thrown: _,
            balls: _,
            gossip: _,
            night: _,
            raid: _,
            eruption: _,
            omens: _,
            scenery: _,
            threat: _,
            on_paper: _,
            grates: _,
            gnawed: _,
            plants: _,
            yard_apple: _,
            ores: _,
            regrowth: _,
            drops: _,
            loot: _,
            graves: _,
            grave_watch: _,
            fountain_flowers: _,
            tires: _,
            team: _,
            clock: _,
            unix: _,
            rng: _,
            spawn: _,
            rest: _,
            mates: _,
            turn: _,
            warden: _,
        }| ();
    };
}

own! {
    /// Номер профиля: по нему узнают своё хозяйство, сундук и мешок. У хозяина мира — ноль.
    uid: i64,
    hero: Hero,
    potions: Vec<Potion>,
    nose: Nose,
    mix_pick: Option<usize>,
    skills: Skills,
    gifts: Gifts,
    gift_news: Vec<GiftNews>,
    traits: Traits,
    visit: Option<Visit>,
    handled: Option<(Thing, bool)>,
    doze: Doze,
    fountain_days: Days,
    plight: Option<Plight>,
    paws: Paws,
    denied: Option<Denial>,
    taken: Option<Taken>,
    taking: bool,
    pulsing: bool,
    key: Key,
    reply: Option<Reply>,
    distracted: bool,
    /// Свет у котика, каким его видят тени.
    hero_light: Glimpse,
    bag: Inventory,
    hand: Stack,
    chest: Option<Cell>,
    purse: Purse,
    book: Lands,
    album: Lands,
    laurels: [u8; Chapter::ALL.len()],
    sower: Sower,
    statue_look: Option<u16>,
    sewn: Sewn,
    brought: Brought,
    greets: Greets,
    chopping: Option<(usize, f64)>,
    chopped: i64,
    tended: Option<Tended>,
    scout: Scout,
    vista: bool,
    lift: Option<Lift>,
    bests: Vec<Best>,
    solved: Solved,
    rentals: Rentals,
    fuse: Fuse,
    roof: Roof,
    ear: Ear,
    said: Vec<String>,
    recited: Vec<String>,
    lessons: Lessons,
    singer: Singer,
    effort: Effort,
    covered: Covered,
    answer: Answer,
    guessed: f64,
    ghost: Option<Ghost>,
    lead: Lead,
    flown: Option<Departure>,
    welcome: Welcome,
    since: Option<f64>,
    entry: Variant,
    deaths: i64,
    marks: [Mark; NPCS.len()],
    #[state(skip)]
    focus: Focus,
    #[state(skip)]
    calls: Calls,
    #[state(skip)]
    memos: Option<Vec<Memo>>,
}

/// Мир на сервере никому не принадлежит. Котик, который лежит в его файле, — сторож: он на месте, только пока
/// никто не играет, и тогда мир стоит. Первый гость занимает его место, и дальше всё как у хозяина с друзьями.
#[derive(Default, State)]
pub(super) enum Warden {
    /// Сторожа нет: у мира есть хозяин.
    #[default]
    None,
    /// Сторож один в мире.
    Alone,
    /// Играют гости, а он ждёт здесь.
    Aside(Box<Mate>),
}

/// С чем котик приходит в чужой мир. Всё это из его профиля.
#[derive(Clone, Debug, State)]
pub struct Guest {
    /// Номер профиля, не ноль.
    pub uid: i64,
    pub player: Player,
    pub purse: Purse,
    pub book: Lands,
    pub album: Lands,
    pub laurels: [u8; Chapter::ALL.len()],
    pub sower: Sower,
    /// Окрас для памятника.
    pub look: Option<u16>,
    /// Что он вышил в Ателье.
    pub sewn: Sewn,
    /// Слово, которое хор у его озера в последний раз повторил на все миры.
    pub word: Option<Name>,
    /// Чей привет он везёт и кто его уже получил.
    pub greets: Greets,
}

impl Guest {
    /// Котик без вещей из профиля.
    pub(super) fn blank(uid: i64, player: Player) -> Self {
        Self {
            uid,
            player,
            purse: Purse::default(),
            book: Lands::default(),
            album: Lands::default(),
            laurels: Default::default(),
            sower: Sower::default(),
            look: None,
            sewn: Sewn::default(),
            word: None,
            greets: Greets::default(),
        }
    }
}

impl Mate {
    pub(super) fn new(guest: Guest, spawn: Vec2) -> Self {
        let Guest {
            uid,
            player,
            purse,
            book,
            album,
            laurels,
            sower,
            look,
            sewn,
            word,
            greets,
        } = guest;
        let traits = Traits {
            auto_step: player.auto_step,
            ..Traits::of(player.skills, Perks::default())
        };
        let mut hero = Hero::new(spawn);
        hero.hp = traits.max_hp;
        let mut bag = Inventory::new(player.hotbar);
        bag.set_open(player.skills.bag_slots());
        Self {
            uid,
            hero,
            potions: Vec::new(),
            nose: Nose::default(),
            mix_pick: None,
            skills: player.skills,
            gifts: Gifts::default(),
            gift_news: Vec::new(),
            traits,
            visit: None,
            handled: None,
            doze: Doze::default(),
            fountain_days: Days::default(),
            plight: None,
            paws: Paws::default(),
            denied: None,
            taken: None,
            taking: false,
            pulsing: false,
            key: Key::default(),
            reply: None,
            distracted: false,
            hero_light: Glimpse::default(),
            bag,
            hand: Stack::EMPTY,
            chest: None,
            purse,
            book,
            album,
            laurels,
            sower,
            statue_look: look,
            sewn,
            brought: Brought::new(word),
            greets: greets.trimmed(),
            chopping: None,
            chopped: 0,
            tended: None,
            scout: Scout::default(),
            vista: false,
            lift: None,
            bests: Vec::new(),
            solved: Solved::default(),
            rentals: Rentals::default(),
            fuse: Fuse::default(),
            roof: Roof::default(),
            ear: Ear::default(),
            said: Vec::new(),
            recited: Vec::new(),
            lessons: Lessons::default(),
            singer: Singer::default(),
            effort: Effort::default(),
            covered: Covered::default(),
            answer: Answer::default(),
            guessed: f64::NEG_INFINITY,
            ghost: None,
            lead: Lead::default(),
            flown: None,
            welcome: Welcome::default(),
            since: None,
            entry: Variant::Nil,
            deaths: 0,
            marks: Default::default(),
            focus: Focus::default(),
            calls: Calls::default(),
            memos: None,
        }
    }
}

/// Что котику уже рассказали. Об этом говорят один раз, поэтому и в новый край это летит с ним.
#[derive(Clone, Copy, Debug, State)]
pub(super) struct Lessons {
    /// Что делать с пером.
    pub feather: bool,
    /// Что воткнувшуюся звёздочку можно забрать.
    pub star: bool,
    /// Что лапа из озера ловит солнечного зайчика.
    pub glint: bool,
    /// Что новый сундук на сервере открыт всем.
    pub open_chest: bool,
    /// Время игры, когда в последний раз сказали «Чары треснули», что червь шипит на копателя, а Большой
    /// Мур — на теней и что он играет в пас.
    pub cracked: f64,
    pub hissed: f64,
    pub scared: f64,
    pub passes: f64,
    /// Как устроено хозяйство.
    pub farm: Taught,
}

impl Default for Lessons {
    fn default() -> Self {
        Self {
            feather: false,
            star: false,
            glint: false,
            open_chest: false,
            cracked: f64::NEG_INFINITY,
            hissed: f64::NEG_INFINITY,
            scared: f64::NEG_INFINITY,
            passes: f64::NEG_INFINITY,
            farm: Taught::default(),
        }
    }
}

/// Кто-то один из списка мест.
pub(super) fn pick(rng: &mut Rng, seats: &[usize]) -> usize {
    seats[rng.int(0, seats.len() as i32 - 1) as usize]
}

/// Все, кому вещи идут в лапы, по местам. Ход общий: первым стоит хозяин мира.
pub(super) fn takers<'a>(own: Taker<'a>, mates: &'a mut [Mate]) -> Vec<Taker<'a>> {
    let mates = mates.iter_mut().skip(1).map(|mate| Taker {
        uid: mate.uid,
        hero: &mate.hero,
        bag: &mut mate.bag,
        traits: &mate.traits,
    });
    core::iter::once(own).chain(mates).collect()
}

impl GameWorld {
    /// Пускает ли мир друзей. Пока они не пришли, хозяин играет в нём один.
    pub fn is_open_to_friends(&self) -> bool {
        !self.mates.is_empty()
    }

    /// Сколько котиков играет.
    pub fn players(&self) -> usize {
        self.mates.len().max(1)
    }

    /// Держит ли мир сервер: хозяина в нём нет, все здесь гости.
    pub fn is_served(&self) -> bool {
        !matches!(self.warden, Warden::None)
    }

    /// Место котика, который сейчас в полях мира.
    pub fn seated(&self) -> usize {
        self.turn.unwrap_or(0)
    }

    /// О нём ли эта новость.
    pub fn is_own(&self, who: Option<usize>) -> bool {
        who == Some(self.seated())
    }

    /// Передать ход котику на этом месте. Хозяин мира — на нулевом.
    pub fn pass_turn(&mut self, who: usize) {
        self.change_turn(Some(who));
    }

    /// Вернуть общий ход. С ним мир шагает, пишется в снимок и сверяется.
    pub fn share_turn(&mut self) {
        self.change_turn(None);
    }

    /// Рассадить тех же котиков в новом мире.
    pub(super) fn seat_as(&mut self, old: &Self) {
        self.talk = old.talk.clone();
        let spawn = self.spawn;
        let blank = |mate: &Mate| Mate::new(Guest::blank(mate.uid, self.player()), spawn);
        self.mates = old.mates.iter().map(blank).collect();
    }

    /// Что о котике знает его профиль.
    pub(super) fn player(&self) -> Player {
        Player {
            hotbar: self.bag.hotbar(),
            skills: self.skills,
            auto_step: self.traits.auto_step,
        }
    }

    fn change_turn(&mut self, turn: Option<usize>) {
        if self.mates.is_empty() {
            return;
        }
        let from = self.seated();
        self.turn = turn;
        let to = self.seated();
        if from == to {
            return;
        }
        // На месте того, чей ход, лежит пустышка: с ней он и меняется.
        let mut mates = core::mem::take(&mut self.mates);
        for who in [from, to] {
            mates[who].trade_places(self);
        }
        self.mates = mates;
    }

    /// Забрать из мира котика, чей ход, со всем, что у него есть. На его месте остаётся пустышка.
    pub(super) fn lift_cat(&mut self) -> Mate {
        let blank = Guest::blank(self.uid, self.player());
        let mut cat = Mate::new(blank, self.spawn);
        cat.trade_places(self);
        cat
    }

    /// Он же байтами, а сам остаётся на месте.
    pub(super) fn copy_cat(&mut self) -> Vec<u8> {
        let mut cat = self.lift_cat();
        let mut bytes = Vec::new();
        cat.write(&mut bytes);
        cat.trade_places(self);
        bytes
    }

    /// Убрать котика с этого места. Нулевое пустым не бывает: его занимает следующий.
    pub(super) fn vacate(&mut self, who: usize) {
        self.share_turn();
        if who == 0 {
            self.pass_turn(1);
            self.turn = None;
        }
        self.mates.remove(who);
    }

    /// Пришёл первый гость сервера: место сторожа — его.
    pub(super) fn relieve_warden(&mut self) {
        self.pass_turn(1);
        self.turn = None;
        self.warden = Warden::Aside(self.mates.remove(0).into());
    }

    /// Сделать общее дело посреди чужого хода.
    pub(super) fn together(&mut self, act: impl FnOnce(&mut Self)) {
        let turn = self.turn;
        self.share_turn();
        act(self);
        self.change_turn(turn);
    }

    /// Сделать что-то за котика на этом месте и вернуть ход тому, у кого он был.
    pub(super) fn as_cat<T>(&mut self, who: usize, act: impl FnOnce(&mut Self) -> T) -> T {
        let turn = self.turn;
        self.pass_turn(who);
        let done = act(self);
        self.change_turn(turn);
        done
    }

    /// Дать ход каждому по очереди и вернуть его тому, у кого он был.
    pub(super) fn each_cat(&mut self, mut act: impl FnMut(&mut Self)) {
        let turn = self.turn;
        for who in 0..self.players() {
            self.pass_turn(who);
            act(self);
        }
        self.change_turn(turn);
    }

    /// Личные песни всех котиков, без передачи хода и перестановки рюкзаков.
    pub(super) fn singers_mut(&mut self) -> impl Iterator<Item = &mut Singer> {
        let own = self.seated();
        let others = self
            .mates
            .iter_mut()
            .enumerate()
            .filter_map(move |(who, mate)| (who != own).then_some(&mut mate.singer));
        core::iter::once(&mut self.singer).chain(others)
    }

    /// Сказать всем.
    pub(super) fn tell_all(&mut self, words: &str) {
        self.said.push(words.into());
        self.tell_friends(words);
    }

    /// Сказать одному котику. Его нет в мире — и слова пропадают: остальным их слышать незачем.
    pub(super) fn tell_one(&mut self, uid: i64, words: &str) {
        if let Some(who) = self.seat_of(uid) {
            self.as_cat(who, |world| world.said.push(words.into()));
        }
    }

    /// Сказать всем, кроме котика, чей ход.
    pub(super) fn tell_friends(&mut self, words: &str) {
        let own = self.seated();
        for (who, mate) in self.mates.iter_mut().enumerate() {
            if who != own {
                mate.said.push(words.into());
            }
        }
    }

    /// Сказать словами истории: их слышит и тот, кто не читает ([`GameWorld::recited`]).
    pub(super) fn recite(&mut self, words: impl Into<String>) {
        let words = words.into();
        self.recited.push(words.clone());
        self.said.push(words);
    }

    /// То же всем.
    pub(super) fn recite_all(&mut self, words: &str) {
        self.recite(words);
        self.recite_friends(words);
    }

    /// То же одному, как [`Self::tell_one`].
    pub(super) fn recite_one(&mut self, uid: i64, words: &str) {
        if let Some(who) = self.seat_of(uid) {
            self.as_cat(who, |world| world.recite(words));
        }
    }

    /// То же всем, кроме котика, чей ход.
    pub(super) fn recite_friends(&mut self, words: &str) {
        let own = self.seated();
        let mates = self.mates.iter_mut().enumerate();
        for (_, mate) in mates.filter(|(who, _)| *who != own) {
            mate.recited.push(words.into());
            mate.said.push(words.into());
        }
    }

    /// Котик на этом месте.
    pub fn cat(&self, who: usize) -> &Hero {
        if who == self.seated() {
            &self.hero
        } else {
            &self.mates[who].hero
        }
    }

    /// Все котики по местам.
    pub fn cats(&self) -> impl Iterator<Item = &Hero> + '_ {
        (0..self.players()).map(|who| self.cat(who))
    }

    /// Места живых котиков, а если все погибли — хозяина мира.
    pub(super) fn awake(&self) -> Vec<usize> {
        let mut awake: Vec<usize> = (0..self.players())
            .filter(|&who| !self.cat(who).is_dead())
            .collect();
        if awake.is_empty() {
            awake.push(0);
        }
        awake
    }

    pub(super) fn bag_of(&self, who: usize) -> &Inventory {
        if who == self.seated() {
            &self.bag
        } else {
            &self.mates[who].bag
        }
    }

    pub(super) fn traits_of(&self, who: usize) -> &Traits {
        if who == self.seated() {
            &self.traits
        } else {
            &self.mates[who].traits
        }
    }

    /// В какой он комнате. `None` — на улице.
    pub(super) fn visit_of(&self, who: usize) -> Option<&Visit> {
        if who == self.seated() {
            self.visit.as_ref()
        } else {
            self.mates[who].visit.as_ref()
        }
    }

    /// Живой ли он и в кабине ли котолёта.
    pub fn is_aboard(&self, who: usize) -> bool {
        let cat = self.cat(who);
        let house = self.visit_of(who).and_then(Visit::house);
        !cat.is_dead() && cat.indoors && house.is_none()
    }

    /// Как его зовут. Без имени — пусто.
    pub fn nick_of(&self, who: usize) -> &str {
        if who == self.seated() {
            &self.sower.nick
        } else {
            &self.mates[who].sower.nick
        }
    }

    /// Каков он собой, номер вида.
    pub fn face_of(&self, who: usize) -> u16 {
        let look = if who == self.seated() {
            self.statue_look
        } else {
            self.mates[who].statue_look
        };
        look.unwrap_or(0)
    }

    /// Что вышил котик на этом месте.
    pub fn sewn_of(&self, who: usize) -> &Sewn {
        if who == self.seated() {
            &self.sewn
        } else {
            &self.mates[who].sewn
        }
    }

    /// Как котика, чей ход, назвать друзьям.
    pub(super) fn shown_nick(&self) -> String {
        match self.sower.nick.as_str() {
            "" => "Котик".into(),
            nick => nick.into(),
        }
    }

    /// Котик на этом месте копает или смотрит в окно: по сторонам он не глядит.
    pub(super) fn is_engrossed(&self, who: usize) -> bool {
        let (paws, distracted) = if who == self.seated() {
            (&self.paws, self.distracted)
        } else {
            let mate = &self.mates[who];
            (&mate.paws, mate.distracted)
        };
        paws.target.is_some() || distracted
    }

    /// Место ближайшего к точке котика из тех, кто подходит.
    pub(super) fn cat_near(&self, at: Vec2, fits: impl Fn(&Hero) -> bool) -> Option<usize> {
        let mut best: Option<(f64, usize)> = None;
        for (who, hero) in self.cats().enumerate().filter(|(_, hero)| fits(hero)) {
            let gap = hero.position.distance_squared_to(at);
            if best.is_none_or(|(near, _)| gap < near) {
                best = Some((gap, who));
            }
        }
        best.map(|(_, who)| who)
    }

    /// Где стоит ближайший к точке котик.
    pub(super) fn cat_beside(&self, at: Vec2) -> Vec2 {
        self.cat(self.cat_near(at, |_| true).unwrap_or(0)).position
    }

    /// Что на последнем шаге попало с земли в рюкзак котику, чей ход.
    pub fn picked(&self) -> impl Iterator<Item = Stack> + '_ {
        let mine = self.seated();
        self.drops
            .events
            .iter()
            .filter_map(move |event| match *event {
                Event::Taken(who, stack) if who == mine => Some(stack),
                _ => None,
            })
    }

    /// Вещь с земли не влезла ему в рюкзак.
    pub fn is_crammed(&self) -> bool {
        let mine = self.seated();
        let mut events = self.drops.events.iter();
        events.any(|event| matches!(event, Event::Full(who, _) if *who == mine))
    }

    /// Кто поставил постройку. `None` — ничья.
    pub(super) fn owner(&self, i: usize) -> Option<i64> {
        let building = &self.buildings[i];
        match &building.work {
            Work::Place(place) => place.owner,
            Work::Pail(pail) => pail.owner,
            Work::Mail(pad) => pad.owner,
            Work::Burrow(home) => home.owner,
            Work::Statue(statue) => Some(statue.owner_uid).filter(|&uid| uid >= 0),
            _ => {
                let chest = building.chest.as_ref();
                chest.map_or_else(|| owner_of(&building.record), |chest| chest.owner)
            }
        }
    }

    /// Дать ход хозяину постройки, пока с ней возятся. Его нет в игре — ход общий: чужого хозяйства хозяин
    /// мира своим не считает.
    pub(super) fn as_owner<T>(&mut self, i: usize, act: impl FnOnce(&mut Self) -> T) -> T {
        let turn = self.turn;
        self.change_turn(self.owner(i).and_then(|uid| self.seat_of(uid)));
        let done = act(self);
        self.change_turn(turn);
        done
    }

    /// Мир открыт друзьям, а хозяина этой постройки в игре нет.
    pub(super) fn is_deserted(&self, i: usize) -> bool {
        let owner = self.owner(i).filter(|&uid| uid > 0);
        self.is_open_to_friends() && owner.is_some_and(|uid| self.seat_of(uid).is_none())
    }

    /// Место игрока с этим номером. `None` — его сейчас нет.
    pub fn seat_of(&self, uid: i64) -> Option<usize> {
        (0..self.players()).find(|&who| self.uid_of(who) == uid)
    }

    pub fn uid_of(&self, who: usize) -> i64 {
        if who == self.seated() {
            self.uid
        } else {
            self.mates[who].uid
        }
    }
}
