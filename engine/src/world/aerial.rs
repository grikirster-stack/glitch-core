//! Радисты Тим и Кир у Большого дерева: когда приходят, где ставят антенну и когда начинают сценку. Сами
//! сценки и рисунок — в [`crate::aerial`].
//!
//! Они услышали тот же стук, что и игрок, и приходят наутро после первого ответа. Клеток радисты не занимают:
//! копать и строить на их месте можно, и тогда они переедут рядом. На Godot их нет, поэтому сверки с ней
//! включают [`GameWorld::bell_only`], и радисты остаются дома.

mod clues;

pub use clues::Case;

use super::{knock::Stage, GameWorld, Memo, Speech, StoryStep, STEP};
use crate::{
    aerial::{
        case_skit, murra_skit, name_skit, skit, CaseTalk, Line, Site, Voice, NAMES_TOLD, RIG,
        SKITS, STAR_NOISE,
    },
    body::cell_of,
    catalog::Tile,
    godot::Variant,
    hero::Hero,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::WIDTH,
    theater::MIDDLE,
    worldgen::Cell,
    yard_sign,
};
use core::{
    mem::replace,
    ops::{Range, RangeInclusive},
};

/// Слева от мачты три клетки занимает ящик с Тимом, а справа через одну стоит Кир.
const DESK: i32 = -3;
const KIR: i32 = 2;
/// Столько клеток над травой под мачтой свободно.
const TALL: i32 = 4;
/// Ближе к лагерю стоят указатель справа и батут слева. Место ищут в стольких клетках оттуда, а нет его — во дворе и
/// только потом дальше.
const NEAR: (i32, i32) = (19, 21);
const CLOSE: i32 = 12;
const FAR: i32 = 90;
/// Во дворе мачта стоит в стольких клетках правее колокольчика: между терминалом и краем настила места хватает всем.
const YARD: i32 = 10;
/// Котолёту нужны свои три клетки и дверца.
const PAD: i32 = 6;
/// Как часто смотрят, цело ли место, и как часто ищут новое, если его нигде нет.
const TICK: f64 = 0.5;
const SEARCH: f64 = 5.0;

/// С такого расстояния до мачты радистов видно, ближе они начинают сценку сами, а дальше — бросают.
const SEEN: f64 = 230.0;
const MEETS: f64 = 84.0;
const LEAVES: f64 = 250.0;
/// До котика достаёт клавиша E.
const TALK: f64 = 46.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Звёзды слушают не чаще раза в столько дней.
const STAR_EVERY: i64 = 4;
/// Между разговорами у доски улик столько секунд тишины.
const REST: f64 = 1.2;
/// Лампа над трансивером и огни рампы, когда на его месте театр.
const LAMP: f64 = 0.45;
const RAMP: f64 = 0.9;

const NEWS: &str =
    "Тим и Кир тоже услышали стук и поставили у Большого дерева антенну. Подойди к ним!";

/// Радисты одного мира.
#[derive(Clone, Debug, Default, State)]
pub struct Aerial {
    /// Где стоит антенна. `None` — ещё не пришли, или встать негде.
    pub site: Option<Site>,
    /// Часы рисунка.
    pub time: f64,
    /// Через сколько секунд снова посмотреть на место.
    wait: f64,
    lamp: Option<LightId>,
    /// Лампа светит сцене: антенну накрыли балаганчиком ([`super::Theater`]).
    is_stage: bool,
    /// Об антенне уже сказали.
    is_known: bool,
    /// Сколько сценок сыграно, не считая [`STAR_NOISE`]: по этому счёту идёт следующая.
    played: i64,
    /// В какой день сценку в последний раз начали сами и в какой — слушали звёзды.
    day: i64,
    star_day: i64,
    /// Сколько разговоров о звёздах уже позади: [`crate::aerial::STAR_TALKS`].
    talks: i64,
    /// Который раз Мурра потягивалась, когда они о ней говорили.
    stretches: i64,
    /// Сколько разговоров о песне из имён уже позади: [`crate::aerial::NAME_TALKS`].
    songs: i64,
    /// Доска улик: Кир расследует, кто стучит.
    pub case: Case,
    play: Option<Play>,
    /// Сколько секунд ещё помолчать, прежде чем начать самим.
    rest: f64,
}

/// Сценка, которую сейчас играют.
#[derive(Clone, Copy, Debug, State)]
struct Play {
    skit: usize,
    line: usize,
    /// Сколько секунд висит реплика.
    age: f64,
}

impl Play {
    fn line(&self) -> &'static Line {
        &skit(self.skit)[self.line]
    }
}

impl Aerial {
    pub(super) fn read(game: &Variant) -> Self {
        let Some(file) = game.get("aerial") else {
            return Self::default();
        };
        let number = |key| file.int(key, 0).max(0);
        Self {
            is_known: true,
            played: number("played"),
            day: number("day"),
            star_day: number("star_day"),
            talks: number("talks"),
            stretches: number("stretches"),
            songs: number("songs"),
            case: Case::read(file),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        if !self.is_known {
            return game.set_or_drop("aerial", None::<Variant>);
        }
        let mut file = Variant::Nil;
        file.set("played", self.played);
        file.set("day", self.day);
        file.set("star_day", self.star_day);
        file.set("talks", self.talks);
        if self.stretches > 0 {
            file.set("stretches", self.stretches);
        }
        if self.songs > 0 {
            file.set("songs", self.songs);
        }
        self.case.save(&mut file);
        game.set("aerial", file);
    }

    /// Играют ли сейчас сценку.
    pub(super) fn talks(&self) -> bool {
        self.play.is_some()
    }

    /// Потягивалась ли Мурра с тех пор, как они о ней говорили. `count` — сколько раз всего.
    pub(super) fn has_missed_stretch(&self, count: i64) -> bool {
        count > self.stretches
    }

    /// Реплика, которая сейчас звучит, и её облачко.
    pub fn line(&self) -> Option<(&'static Line, Speech)> {
        let play = self.play.as_ref()?;
        let line = play.line();
        let speech = Speech {
            text: line.words.into(),
            age: play.age,
            left: line.lasts() - play.age,
        };
        Some((line, speech))
    }

    /// Какой разговор о песне пора начать, если за озером столько имён. О тех, что пропустили, не вспоминают.
    fn song_talk(&self, names: usize) -> Option<usize> {
        let talk = NAMES_TOLD.iter().rposition(|&told| names >= told)?;
        (talk as i64 >= self.songs).then_some(talk)
    }

    /// Какая сценка следующая. Первая — знакомство, потом — свежие новости, а пока звёзды молчат, иногда вечером слушают их.
    fn next_skit(&mut self, (day, is_dark): (i64, bool), news: News) -> usize {
        let news = if self.played > 0 {
            news
        } else {
            News::default()
        };
        if let Some(case) = news.case {
            self.case.note(case);
            return case_skit(case.number());
        }
        if let Some(talk) = news.star.filter(|&talk| talk as i64 >= self.talks) {
            self.talks = talk as i64 + 1;
            return SKITS.len() + talk;
        }
        if let Some(stretch) = news.stretch {
            self.stretches = stretch;
            return murra_skit(stretch as usize - 1);
        }
        if let Some(talk) = news.song {
            self.songs = talk as i64 + 1;
            return name_skit(talk);
        }
        let is_time = self.star_day == 0 || day >= self.star_day + STAR_EVERY;
        if self.played > 0 && is_dark && is_time {
            self.star_day = day;
            return STAR_NOISE;
        }
        let round = SKITS.len() as i64 - 2;
        let skit = match self.played {
            0 => 0,
            played => STAR_NOISE + 1 + ((played - 1) % round) as usize,
        };
        self.played += 1;
        skit
    }
}

/// О чём им не терпится рассказать.
#[derive(Default)]
struct News {
    /// Дело на доске улик.
    case: Option<CaseTalk>,
    /// Что нового у звезды.
    star: Option<usize>,
    /// Который раз потянулась Мурра.
    stretch: Option<i64>,
    /// Песня из имён стала длиннее.
    song: Option<usize>,
}

impl GameWorld {
    /// Пришли ли радисты: дома, когда на первый стук уже ответили.
    fn has_aerial(&self) -> bool {
        self.knock.stage >= Stage::Gift
            && !self.bell_only
            && self.has_prologue()
            && self.yard_stands()
    }

    pub(super) fn tend_aerial(&mut self) {
        // Пока мир живёт без котика, они ждут его там же, где стояли.
        if self.on_paper {
            return;
        }
        self.aerial.wait -= STEP;
        if self.aerial.wait <= 0.0 {
            self.aerial.wait = TICK;
            self.settle_aerial();
        }
        if let Some(site) = self.aerial.site {
            self.aerial.time += STEP;
            self.aerial.case.tick();
            let gap = self.aerial_gap(site);
            if let Some(round) = self.theater_round() {
                self.aerial.play = None;
                self.afar.horn.hush();
                return self.tend_theater(site, round, gap);
            }
            if gap < SEEN && !replace(&mut self.aerial.is_known, true) {
                self.recite_all(NEWS);
            }
            if !self.tend_horn(site) {
                self.play_skit(site, gap);
            }
        }
    }

    /// Далеко ли от мачты ближайший котик.
    fn aerial_gap(&self, site: Site) -> f64 {
        let at = site.root();
        let sees = |hero: &Hero| !hero.is_dead() && !hero.indoors;
        let gaps = self.cats().filter(|hero| sees(hero));
        let gaps = gaps.map(|hero| hero.position.distance_to(at));
        gaps.fold(f64::INFINITY, f64::min)
    }

    /// Место застроили, раскопали или на нём сел котолёт — радисты переезжают на ближайшее свободное.
    fn settle_aerial(&mut self) {
        let old = self.aerial.site;
        let is_good = |site: &Site| self.holds_site(*site);
        let find = || self.has_aerial().then(|| self.find_site());
        let site = old.filter(|_| self.has_aerial()).filter(is_good);
        let site = site.or_else(find);
        if !site.as_ref().is_some_and(is_good) {
            self.aerial.wait = SEARCH;
        }
        if site != old {
            (self.aerial.site, self.aerial.play) = (site, None);
            self.afar.theater.leave();
            self.afar.horn.hang_up();
        }
        self.settle_case();
        let is_stage = self.theater_round().is_some();
        if !is_stage {
            // Утро: гости разлетелись по своим звёздам.
            self.afar.theater.pack();
        }
        if site == old && is_stage == self.aerial.is_stage {
            return;
        }
        self.aerial.is_stage = is_stage;
        if let Some(lamp) = self.aerial.lamp.take() {
            self.lights.remove(lamp);
        }
        let (right, power) = if is_stage {
            (MIDDLE, RAMP)
        } else {
            (RIG, LAMP)
        };
        self.aerial.lamp = site.map(|site| {
            let air = site.seat(Voice::Air);
            let Vec2 { x, y } = air.offset(right - RIG, -14.0);
            self.lights.add(Light {
                x,
                y,
                radius: RADIUS + RADIUS_PER_POWER * power,
                power,
            })
        });
    }

    /// Стоят ли в этом столбце или вплотную к нему радисты со своей антенной и доской.
    pub(super) fn is_by_aerial(&self, Cell { x, .. }: Cell) -> bool {
        let masts = self.aerial.site.iter().map(|site| site.mast.x);
        let mut lots = masts.map(|mast| mast + DESK - 1..=mast + KIR + 1);
        lots.any(|lot| lot.contains(&x)) || self.aerial.case.is_by(x)
    }

    /// Куда встать с антенной: на поляну у Большого дерева, а тесно там — прямо во двор, справа от ствола. Занял игрок и
    /// двор — подальше. Негде и там — всё равно во двор: клеток радисты не занимают, а без них у истории нет ни доски
    /// улик, ни рупора, ни театра.
    fn find_site(&self) -> Site {
        let yard = self.yard_site();
        let clear = self.is_site_clear(yard).then_some(yard);
        let close = self.find_level(0..CLOSE).or(clear);
        close
            .or_else(|| self.find_level(CLOSE..FAR))
            .unwrap_or(yard)
    }

    fn yard_site(&self) -> Site {
        let Cell { x, y } = self.land.camp;
        Site {
            mast: Cell { x: x + YARD, y },
            desk: 0,
            kir: 0,
        }
    }

    /// Можно ли остаться на прежнем месте.
    fn holds_site(&self, site: Site) -> bool {
        if site.mast == self.yard_site().mast {
            self.is_site_clear(site)
        } else {
            self.is_site_free(site)
        }
    }

    /// Ближайшее к Большому дереву место, где почти ровно. При равном расстоянии — справа.
    fn find_level(&self, away: Range<i32>) -> Option<Site> {
        let camp = self.land.camp.x;
        let (right, left) = NEAR;
        let lots = away.flat_map(|away| [camp + right + away, camp - left - away]);
        let mut lots = lots.filter(|&x| (1 - DESK..WIDTH as i32 - KIR - 1).contains(&x));
        lots.find_map(|x| {
            let floor = |right: i32| self.land.grass(x + right) - 1;
            let y = floor(0);
            let (desk, kir) = (y - floor(-1), y - floor(KIR));
            let is_level = (DESK..0).all(|right| floor(right) == floor(-1));
            let site = Site {
                mast: Cell { x, y },
                desk,
                kir,
            };
            let is_gentle = [desk, kir].iter().all(|up| (-1..=1).contains(up));
            (is_level && is_gentle && self.is_site_free(site)).then_some(site)
        })
    }

    /// Под мачтой, ящиком и котиками твердь, а над ними пусто: ни построек, ни деревьев, ни табличек. На
    /// мостовой Мурграда и во дворе соседа радистов не ждут.
    fn is_site_free(&self, site: Site) -> bool {
        let Cell { x, y } = site.mast;
        let top = y - site.raise() - TALL + 1;
        let columns = x + DESK..=x + KIR;
        // Низ столбца. Между мачтой и Киром никто не стоит: там важно лишь, чтобы не мешала земля.
        let floor = |column: i32| match column - x {
            right if right < 0 => (y - site.desk, true),
            1 => (y - 1, false),
            KIR => (y - site.kir, true),
            _ => (y, true),
        };
        // Дешёвое — раньше: на склоне до построек и растений дело не доходит.
        let is_clear = columns.clone().all(|x| {
            let (y, is_ground) = floor(x);
            let holds =
                || self.cells.solid(self.cells.tile(x, y + 1)) && !self.is_protected(x, y + 1);
            (!is_ground || holds()) && (top..=y).all(|y| self.cells.tile(x, y) == Tile::AIR.0)
        });
        is_clear && self.is_site_clear(site)
    }

    /// Не занято ли это место: постройками, деревьями и котолётом. Фонарь и заборчик двора радистам не мешают.
    fn is_site_clear(&self, site: Site) -> bool {
        let Cell { x, y } = site.mast;
        let top = y - site.raise() - TALL + 1;
        let rocket = self.voyage.rocket.as_ref();
        let is_off_pad = rocket.is_none_or(|rocket| (rocket.cell.x - x).abs() > PAD);
        is_off_pad && self.is_lot_empty(x + DESK..=x + KIR, top..=y + 2)
    }

    /// Нет ли на этом месте ни табличек с указателем, ни терминалов, ни построек, ни деревьев.
    pub(super) fn is_lot_empty(
        &self,
        columns: RangeInclusive<i32>,
        rows: RangeInclusive<i32>,
    ) -> bool {
        let is_here = |cell: Cell| columns.contains(&cell.x) && rows.contains(&cell.y);
        let signs = self.land.signs.iter().map(|sign| sign.cell);
        let (x, y) = cell_of(yard_sign::position(self.land.camp).offset(0.0, -8.0));
        let signs = signs.chain([Cell { x, y }]);
        let terminals = self.land.terminals.iter().map(|terminal| terminal.cell);
        let buildings = self.buildings.iter().map(|building| building.cell);
        let plants = self.plants.iter().filter(|plant| plant.alive);
        let plants = plants.map(|plant| {
            let (x, y) = plant.stands();
            Cell { x, y }
        });
        let mut things = signs.chain(terminals).chain(buildings).chain(plants);
        !things.any(is_here)
    }

    // ------------------------------------------------------------------ СЦЕНКИ

    fn play_skit(&mut self, site: Site, gap: f64) {
        let Some(play) = &mut self.aerial.play else {
            // Пока звонит колокольчик, поёт семёрка или говорит гость, слушают и они.
            let is_quiet = !self.knock.is_ringing()
                && self.rainbow.concert.is_none()
                && self.is_guest_silent();
            self.aerial.rest = (self.aerial.rest - STEP).max(0.0);
            let is_rested = is_quiet && self.aerial.rest == 0.0;
            // Одна сценка в день, а новое письмо до завтра не ждёт. И Мурра, которая только что потянулась, — тоже.
            if gap < MEETS && is_rested {
                let is_new_day = self.aerial.day != self.clock.day;
                let is_news = self.stretch_news().is_some() || self.song_news().is_some();
                if is_new_day || self.has_case_news() || is_news {
                    self.start_skit(site);
                }
            }
            return;
        };
        play.age += STEP;
        if gap > LEAVES {
            self.aerial.play = None;
        } else if play.age >= play.line().lasts() {
            self.next_line(site);
        }
    }

    /// Есть ли что сказать о песне, которую складывают имена за озером.
    fn song_news(&self) -> Option<usize> {
        self.aerial.song_talk(self.echo.song.voices().count())
    }

    fn start_skit(&mut self, site: Site) {
        let day = self.clock.day;
        // Звезда уже стучит — гадать, кто это в эфире, поздно.
        let is_dark = self.is_awake_below() && !self.afar.is_met();
        self.aerial.day = day;
        let case = self.case_talk().filter(|_| self.aerial.played > 0);
        let news = News {
            case,
            star: self.afar.talk(),
            stretch: self.stretch_news(),
            song: self.song_news(),
        };
        let skit = self.aerial.next_skit((day, is_dark), news);
        if let Some(talk) = case {
            self.settle_case();
            self.sound_case(site, talk);
        }
        let step = match case {
            Some(CaseTalk::Letter(_)) => StoryStep::Clue,
            Some(CaseTalk::Solved(_)) => StoryStep::CaseSolved,
            _ => StoryStep::Aerial,
        };
        self.each_cat(|world| {
            if world.hero.position.distance_to(site.root()) < SEEN {
                world.jot(Memo::Story(step));
            }
        });
        self.say_line(
            site,
            Play {
                skit,
                line: 0,
                age: 0.0,
            },
        );
    }

    fn next_line(&mut self, site: Site) {
        let Some(play) = self.aerial.play.take() else {
            return;
        };
        let line = play.line + 1;
        self.aerial.rest = REST;
        if line < skit(play.skit).len() {
            self.say_line(
                site,
                Play {
                    line,
                    age: 0.0,
                    ..play
                },
            );
        }
    }

    fn say_line(&mut self, site: Site, play: Play) {
        self.aerial.play = Some(play);
        self.voice_from(site, play.line().who);
    }

    /// Тим мяукает пониже, Кир повыше, эфир шипит, а друг со звезды мяукает сквозь шипение.
    pub(super) fn voice_from(&mut self, site: Site, who: Voice) {
        let at = site.seat(who);
        match who {
            Voice::Tim => self.hear_from(at, Sound::CatMeow, -13.0, 0.82..=0.94),
            Voice::Kir => self.hear_from(at, Sound::CatMeow, -12.0, 1.22..=1.42),
            Voice::Air => self.hear_from(at, Sound::LavaHiss, -20.0, 1.5..=1.7),
            Voice::Horn => {
                self.hear_from(at, Sound::LavaHiss, -22.0, 1.5..=1.7);
                self.hear_from(at, Sound::CatMeow, -11.0, 1.5..=1.7);
            }
        }
    }

    /// Тот из двоих, до кого ближе, и далеко ли он от котика, чей ход. У театра хватит подойти и к сцене.
    pub(super) fn aerial_near(&self) -> Option<(f64, Vec2)> {
        let site = self.aerial.site.filter(|_| !self.hero.indoors)?;
        let seats = [Voice::Tim, Voice::Kir].map(|who| site.seat(who));
        let stage = self.aerial.is_stage.then(|| {
            let kir = site.seat(Voice::Kir);
            site.root().offset(MIDDLE, kir.y() - site.root().y())
        });
        let gaps = seats.into_iter().chain(stage);
        let gaps = gaps.map(|at| (self.hero.position.distance_to(at), at));
        gaps.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    /// С кем из радистов заговорит клавиша E: середина его тела.
    pub fn aerial_at_hand(&self) -> Option<Vec2> {
        let (gap, at) = self.aerial_near()?;
        (gap < TALK).then_some(at)
    }

    /// E у радистов: ответить в рупор, дальше по сценке, а если молчат — следующая. Гостя со звезды не перебивают.
    pub(super) fn ask_aerial(&mut self) {
        let Some(site) = self.aerial.site else {
            return;
        };
        if let Some(round) = self.theater_round() {
            return self.ask_theater(site, round);
        } else if self.afar.horn.is_on() {
            return self.ask_horn(site);
        }
        match &self.aerial.play {
            Some(play) if play.age < SKIP => {}
            Some(_) => self.next_line(site),
            None if self.is_guest_silent() => self.start_skit(site),
            // Гость только что слетел и здоровается: слушают и они, а клавиша листает его слова.
            None => self.ask_guest(),
        }
    }
}
