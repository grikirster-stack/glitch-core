//! Что бывает с самим котиком: устаёт, спит, гибнет и просыпается дома (`_tick_fatigue`,
//! `sleep_on_bed`, `_die`, `respawn_at` из scripts/entities/player.gd, `_respawn` из
//! scripts/main.gd). А в игре с одной жизнью мир на этом заканчивается (`--hardcore`).

use super::{clock::STEP, effort::Effort, mates::takers, GameWorld, Loot, Pace};
use crate::{
    body::{center, Walker},
    catalog::{balance::*, Tile},
    drops::{Drop, Taker},
    hero::{Hero, Keys, Nap, BURIED_RADIUS, SIZE},
    inventory::Stack,
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Медленнее стольких пикселей в секунду котик стоит (`MOVE_EPS`).
const STANDS: f64 = 12.0;
/// О «крепко спит» напоминаем не чаще, секунды.
const REMIND: f64 = 3.0;
/// «Девять жизней»: сколько здоровья остаётся и сколько секунд котика не ранить.
const LIFE_HP: f64 = 15.0;
const LIFE_INVULN: f64 = 2.0;
/// Мешок погибшего идёт в лапы не сразу.
const SACK_DELAY: f64 = 1.0;
/// Погибший ночью просыпается сразу после рассвета. Часы переводят в два шага, как игра.
const BEFORE_DAWN: f64 = 0.0005;
const OVER_DAWN: f64 = 0.001;

/// Что случилось с котиком на последнем шаге. Слова — дело клиента.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Plight {
    /// Устал и зевает.
    Tired,
    /// Засыпает на ходу.
    Drowsy,
    /// Свалился с ног и уснул на земле.
    Collapsed,
    /// Уснул на лежанке.
    Slept,
    /// Бодрый и здоровый на лежанку не ложится.
    Fresh,
    /// Выспался.
    Rested,
    /// Проснулся на земле, не выспавшись.
    Groggy,
    /// Его подняли с лежанки раньше времени.
    Roused,
    /// На земле он спит крепко, клавиши его не будят.
    Sound,
    /// Разбудил удар.
    Startled,
    /// «Девять жизней»: удар свалил бы котика, но он устоял.
    Spared,
    /// Погиб. Быстрый ряд остался в мешке на этом месте.
    Fell,
    /// Проснулся дома.
    Home,
    /// Удар свалил бы котика, но он на звезде, и она его подхватила. В Godot звёзд нет, а остальное там идёт по
    /// номерам, поэтому своё — последнее.
    Caught,
    /// То же в новом мире: там подхватил его котёнок.
    Cradled,
    /// Проснулся дома, а мешок ему уже несут: второй раз подряд в той же беде за ним не ходят.
    HomeSafe,
}

/// Что котик успел за всю игру (`_base_stats` из scripts/main.gd).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Results {
    /// Который день он встретил.
    pub day: i64,
    pub mined: i64,
    pub crafted: i64,
    pub shades: i64,
    /// Сколько заданий терминалов выполнено и сколько их всего.
    pub tasks: [i64; 2],
    pub seconds: f64,
}

/// Память сна и гибели.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(super) struct Doze {
    /// Сколько раз уже сказали об усталости: зевает, засыпает.
    told: u8,
    /// Клавишу, которая будит, держали на прошлом шаге.
    stirs: bool,
    /// Когда снова напомнить, что котик крепко спит.
    remind: f64,
    /// В какой день «Девять жизней» уже спасли. −1 — ещё ни разу.
    pub life_day: i64,
    lost: Option<Lost>,
}

/// Погибший котик ждёт, когда проснётся дома.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Lost {
    /// Осталось секунд.
    left: f64,
    /// Какой был день.
    day: i64,
    /// Бодрых котиков в мире не осталось: ночь проиграна и кончится, когда они проснутся.
    ends_night: bool,
}

impl Default for Doze {
    fn default() -> Self {
        Self {
            told: 0,
            stirs: false,
            remind: 0.0,
            life_day: -1,
            lost: None,
        }
    }
}

impl GameWorld {
    /// Через сколько секунд погибший котик проснётся дома. `None` — он жив.
    pub fn sleeps_for(&self) -> Option<f64> {
        self.doze.lost.map(|lost| lost.left)
    }

    // ------------------------------------------------------------------ УСТАЛОСТЬ И СОН

    /// Учитывать ли усталость в игре и на шкале (`Game.fatigue_on`). В новом мире утро не кончается, и спать некогда.
    pub fn fatigue_on(&self) -> bool {
        let is_free = self.is_workshop() || self.is_story() || self.is_cradle();
        self.tires && self.rules.weariness > 0. && !is_free
    }

    /// Усталость копится, пока котик не спит, а во сне проходит.
    pub(super) fn tire(&mut self, sprint: bool) {
        self.doze.remind = (self.doze.remind - STEP).max(0.0);
        let tires = self.fatigue_on();
        let hero = &mut self.hero;
        if let Some(nap) = hero.nap {
            let rate = match nap {
                Nap::Bed => SLEEP_BED_RATE,
                Nap::Floor => SLEEP_GROUND_RATE,
            };
            hero.fatigue = (hero.fatigue - rate * STEP).max(0.0);
            let full = self.traits.max_hp;
            if nap == Nap::Bed && hero.hp < full {
                hero.hp = (hero.hp + SLEEP_BED_HEAL * STEP).min(full);
            }
            let rested = match nap {
                Nap::Bed => hero.fatigue <= 0.0 && hero.hp >= full,
                Nap::Floor => hero.fatigue <= SLEEP_GROUND_WAKE || !tires,
            };
            if rested {
                let plight = match nap {
                    _ if hero.fatigue <= 0.5 => Some(Plight::Rested),
                    Nap::Floor => Some(Plight::Groggy),
                    Nap::Bed => None,
                };
                self.wake(plight);
            }
        } else if tires {
            self.weary(sprint);
        } else {
            (hero.fatigue, self.doze.told) = (0.0, 0);
        }
        self.traits.exhausted = self.hero.fatigue >= FATIGUE_EXHAUSTED;
    }

    fn weary(&mut self, sprint: bool) {
        let moves = self.hero.velocity.x().abs() > STANDS;
        let works = moves && sprint
            || self.paws.progress > 0.0
            || self.chopping.is_some_and(|(_, time)| time > 0.0)
            || self.in_water()
            || self.hero.climbing
            || self.hero.claws > 0.0;
        let mut gain = FATIGUE_BASE;
        for (more, on) in [(FATIGUE_MOVE, moves), (FATIGUE_WORK, works)] {
            if on {
                gain += more;
            }
        }
        gain *= PLAY_FATIGUE_K;
        if self.clock.is_night() {
            gain *= FATIGUE_NIGHT_K;
        }
        let hero = &mut self.hero;
        let more = gain * self.rules.weariness * self.traits.weariness * STEP;
        hero.fatigue = (hero.fatigue + more).min(FATIGUE_MAX);
        let (fatigue, told) = (hero.fatigue, &mut self.doze.told);
        if fatigue < FATIGUE_TIRED - 10.0 {
            *told = 0;
        } else if *told < 1 && fatigue >= FATIGUE_TIRED {
            *told = 1;
            self.plight = Some(Plight::Tired);
        } else if *told < 2 && fatigue >= FATIGUE_EXHAUSTED {
            *told = 2;
            self.plight = Some(Plight::Drowsy);
        }
        // Валится он только на землю: в воде, на стене и в гостях терпит.
        let hero = &self.hero;
        let stands = hero.on_ground && !hero.climbing && !hero.indoors && !self.in_water();
        if fatigue >= FATIGUE_MAX && stands {
            self.fall_asleep(Nap::Floor);
            self.plight = Some(Plight::Collapsed);
            self.hear(Sound::Place, -6.0, 0.55);
        }
    }

    pub fn in_water(&self) -> bool {
        self.space().tile_at(self.hero.position) == Tile::WATER
    }

    fn fall_asleep(&mut self, nap: Nap) {
        if self.hero.fold_wings() {
            self.hear_wings(false);
        }
        self.hero.sleep(nap);
        self.paws.release();
        self.key.leave_task();
        // Зажатая клавиша не будит в тот же миг.
        self.doze.stirs = true;
    }

    fn wake(&mut self, plight: Option<Plight>) {
        self.hero.nap = None;
        self.doze.told = 0;
        self.plight = plight.or(self.plight);
    }

    /// Лечь на лежанку в этой клетке.
    pub(super) fn go_to_bed(&mut self, cell: Cell) {
        // Подушка на точку выше пола.
        self.lie_down(center((cell.x, cell.y)).offset(0.0, 7.0 - SIZE.y() * 0.5));
    }

    /// Лечь спать на эту подушку, если котик устал или ушибся.
    pub(super) fn lie_down(&mut self, pillow: Vec2) {
        let hero = &mut self.hero;
        if hero.fatigue < SLEEP_MIN && hero.hp >= self.traits.max_hp {
            self.plight = Some(Plight::Fresh);
            return;
        }
        hero.position = pillow;
        self.fall_asleep(Nap::Bed);
        self.plight = Some(Plight::Slept);
    }

    /// Клавиши спящего. С лежанки его поднимает шаг или прыжок, на земле он спит, пока не отдохнёт.
    pub(super) fn stir(&mut self, keys: Keys) {
        let stirs = keys.jump || keys.up || keys.left || keys.right;
        let held = core::mem::replace(&mut self.doze.stirs, stirs);
        if !stirs || held {
            return;
        }
        if self.hero.nap == Some(Nap::Bed) {
            self.wake(Some(Plight::Roused));
        } else if self.doze.remind <= 0.0 {
            self.doze.remind = REMIND;
            self.plight = Some(Plight::Sound);
        }
    }

    // ------------------------------------------------------------------ ГИБЕЛЬ

    /// Смертельный удар оставит котика на лапах: на звезде и в новом мире всегда, а «Девять жизней» выручают раз в день.
    /// Врагов там нет, и засыпать не от чего: упал в темноте с обрыва — и ищи котёнка дальше.
    pub(super) fn has_spare_life(&self) -> bool {
        self.is_beyond() || self.traits.lives && self.doze.life_day != self.clock.day
    }

    /// Удар мог уже пройти: спящего он будит. Если он свалил котика, того спасают звезда или «Девять
    /// жизней», а без них он гибнет.
    pub(super) fn check_life(&mut self) {
        if core::mem::take(&mut self.hero.startled) {
            self.wake(Some(Plight::Startled));
        }
        if !self.hero.is_dead() || self.doze.lost.is_some() {
            return;
        }
        let day = self.clock.day;
        if self.has_spare_life() {
            self.hero.hp = LIFE_HP.min(self.traits.max_hp);
            self.hero.invuln = LIFE_INVULN;
            self.plight = Some(if self.is_star() {
                Plight::Caught
            } else if self.is_cradle() {
                Plight::Cradled
            } else {
                self.doze.life_day = day;
                Plight::Spared
            });
            self.hear(Sound::Pickup, -4.0, 0.7);
            return;
        }
        self.hero.hp = 0.0;
        self.hero.velocity = Vec2::default();
        (self.hero.ride, self.hero.glide) = (None, None);
        if self.hero.is_bird() {
            // Птичкой не погибают: перо гаснет вместе с котиком.
            self.hero.turn_cat();
        }
        self.end_potion();
        self.paws.progress = 0.0;
        self.key.leave_task();
        self.lose(day);
        self.effort = Effort::default();
        self.count("stats_deaths", 1);
        self.deaths += 1;
        self.mark_fall();
        self.release_rentals();
        self.drop_sack();
        self.bury();
        self.plight = Some(Plight::Fell);
    }

    /// Когда он проснётся. Пока друзья на лапах, он ждёт дольше, а часы идут сами. Погибли все — просыпаются
    /// вместе и сразу после ночи, как в одиночной игре.
    fn lose(&mut self, day: i64) {
        let alone = self.cats().all(Hero::is_dead);
        let lost = Lost {
            left: if alone {
                RESPAWN_DELAY
            } else {
                MP_RESPAWN_DELAY
            },
            day,
            ends_night: alone,
        };
        if alone {
            self.each_cat(|world| world.doze.lost = Some(lost));
        } else {
            self.doze.lost = Some(lost);
        }
    }

    /// Быстрый ряд падает мешком там, где котик погиб. Остальной рюкзак остаётся при нём.
    fn drop_sack(&mut self) {
        let hotbar = self.bag.hotbar();
        let row = self.bag.slots[..hotbar].iter_mut().map(core::mem::take);
        let bag: Vec<Stack> = row.filter(|stack| !stack.is_empty()).collect();
        let Some(first) = bag.first() else { return };
        let mut drop = Drop::new(Stack::new(first.item, 1), self.hero.position);
        drop.velocity = self.drops.leap();
        (drop.keeps, drop.delay) = (true, SACK_DELAY);
        self.drops.enroll(&mut drop);
        self.loot.push(Loot {
            drop,
            bag,
            bag_owner: (self.players() > 1).then_some(self.uid),
        });
    }

    /// Первые `count` мешков падают и летят к котику, а опустевшие исчезают.
    pub(super) fn step_loot(&mut self, count: usize) {
        // Котик играет один — и чужой мешок, который остался от гостей, его.
        let is_shared = self.players() > 1;
        let Self {
            loot,
            drops,
            uid,
            hero,
            bag,
            traits,
            mates,
            catalog,
            cells,
            ..
        } = self;
        let own = Taker {
            uid: *uid,
            hero,
            bag,
            traits,
        };
        let mut takers = takers(own, mates);
        for sack in &mut loot[..count] {
            let owner = sack.waits_for().filter(|_| is_shared);
            drops.step_sack(
                &mut sack.drop,
                &mut sack.bag,
                owner.as_ref().map(core::slice::from_ref),
                catalog,
                cells,
                &mut takers,
                STEP,
            );
        }
        loot.retain(|sack| !sack.bag.is_empty());
    }

    /// Погибший лежит три секунды, потом просыпается дома.
    pub(super) fn wait_home(&mut self) {
        for who in 0..self.players() {
            self.pass_turn(who);
            self.step_parcel();
            if let Some(lost) = &mut self.doze.lost {
                lost.left -= STEP;
                if lost.left <= 0.0 {
                    self.wake_home();
                }
            }
        }
        self.share_turn();
    }

    /// Погибший просыпается дома сразу. Без этого мир, который пишут в файл, пока он ещё лежит,
    /// открылся бы с погибшим котиком.
    pub fn wake_home(&mut self) {
        if self.is_over() {
            return;
        }
        let Some(lost) = self.doze.lost.take() else {
            return;
        };
        self.respawn();
        self.skip_night(lost);
        self.plight = Some(if self.send_parcel() {
            Plight::HomeSafe
        } else {
            Plight::Home
        });
    }

    /// Ночь, которую проиграли все, кончается, когда они проснулись.
    fn skip_night(&mut self, lost: Lost) {
        if !lost.ends_night || !self.clock.is_night() || self.clock.pace != Pace::Game {
            return;
        }
        if self.clock.day == lost.day {
            // Проиграна только ночь: день у погибшего днём идёт дальше.
            self.clock.time = NIGHT_END - BEFORE_DAWN + OVER_DAWN;
            self.clock.day += 1;
            self.together(|world| world.dawn(false));
        } else {
            self.clock.time = NIGHT_END;
        }
    }

    // ------------------------------------------------------------------ ОДНА ЖИЗНЬ

    /// Дать котику одну жизнь: выбьется из сил — и мир закончится. Решают это один раз, для нового мира.
    /// Правило летит с котиком в другие края вместе с остальным общим.
    pub fn set_one_life(&mut self) {
        let home = self.land.biome.id();
        self.set_game("one_life", home.into());
    }

    /// Край, с которого началась игра с одной жизнью. `None` — игра обычная.
    ///
    /// С друзьями жизней сколько угодно: котиков в таком мире много, и закончить его за всех некому.
    pub fn one_life(&self) -> Option<Biome> {
        let game = self.rest.get("game").filter(|_| self.mates.is_empty())?;
        let home = game.text("one_life", "");
        Biome::ALL.into_iter().find(|land| land.id() == home)
    }

    /// Котик с одной жизнью выбился из сил: этот мир закончился, и дома он уже не проснётся.
    pub fn is_over(&self) -> bool {
        self.doze.lost.is_some() && self.one_life().is_some()
    }

    pub fn results(&self) -> Results {
        Results {
            day: self.clock.day,
            mined: self.tally("stats_mined"),
            crafted: self.tally("stats_crafted"),
            shades: self.tally("stats_kills"),
            tasks: ["tasks_done", "tasks_total"].map(|key| self.tally(key)),
            seconds: self.clock.seconds,
        }
    }

    /// Котик снова дома, здоровый и бодрый. Дом — там, где стоит Радужное ядро, а без него — лагерь.
    pub(super) fn respawn(&mut self) {
        if let Some(home) = self.beside_core() {
            self.hero.revive(home, &self.traits);
            return;
        }
        let taken = |x, y| self.is_occupied(x, y);
        let space = self.space();
        // У своего лагеря могли построить что угодно.
        let home = if space.blocked(Walker::Hero, self.spawn, SIZE) {
            space.free_spot(self.spawn, SIZE, BURIED_RADIUS, taken)
        } else {
            None
        };
        self.hero.revive(home.unwrap_or(self.spawn), &self.traits);
    }
}
