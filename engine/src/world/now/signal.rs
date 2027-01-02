//! Сигнал Радужного ядра: шесть этапов свободной игры и что построить дальше (`update_objective`,
//! `free_build_step` из scripts/autoload/game.gd, `_compute_after_signal` из scripts/ui/hud.gd).

use super::{middle, Card, Picto};
use crate::{
    beams::{BLUE, GREEN, RED, WHITE},
    catalog::{
        balance::{FREE_NIGHTS_NEED, FREE_ORE_NEED, RELAY_TIME},
        Item, Machine as Kind,
    },
    godot::Variant,
    math::{floor, Vec2},
    sound::Sound,
    terrain::WIDTH,
    world::{power::tick, Building, GameWorld, Work, ARCS},
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

/// Этапы: горелка, руда, ночь, дуги, запуск, удержание. Назад они не идут, а смотрят на них раз
/// в четверть секунды.
const LAST: i64 = 6;
const PERIOD: f64 = 0.25;
/// Из чего делают горелку.
const STONE: u32 = 4;
const CLAY: u32 = 2;
/// Руду копают в стороне от лагеря, на столько столбцов левее.
const SHAFT: i32 = 18;

/// Стёкла маяка в том порядке, в каком их проще зажечь.
const GLASS: [(u8, &str); 7] = [
    (RED, "Красный"),
    (GREEN, "Зелёный"),
    (BLUE, "Синий"),
    (RED | GREEN, "Жёлтый"),
    (GREEN | BLUE, "Голубой"),
    (RED | BLUE, "Пурпурный"),
    (WHITE, "Белый"),
];

#[derive(Debug, Default)]
pub(super) struct Memory {
    /// Какими цветами уже горел маяк: бит на цвет.
    seen: u8,
}

fn is_burner(building: &Building) -> bool {
    matches!(building.work, Work::Burner(_))
}

impl GameWorld {
    /// Счётчик из раздела игры, у которого в ядре нет своего поля.
    pub(in crate::world) fn tally(&self, key: &str) -> i64 {
        let game = self.rest.get("game");
        game.map_or(0, |game| game.int(key, 0))
    }

    /// Ведёт ли котолёт карточку ещё до доски склада. Нет — только в старом мире без чертежей, с
    /// которыми теперь начинают: там собирали сигнал, и его доводят до конца.
    pub(super) fn leads_voyage(&self) -> bool {
        self.rainbow.sent
            || self.tally("objective_stage") <= 1
            || self.known().has_blueprint(Item::SPORE_BED)
    }

    /// Удержание уже объявляли. Повторный запуск ядра этап цели не меняет.
    pub fn reached_hold(&self) -> bool {
        self.tally("objective_stage") >= LAST
    }

    /// До какого этапа игрок дошёл.
    fn reached(&self) -> i64 {
        // Чертёж с терминала — любой, кроме тех двух, с которыми начинают.
        let given = [Item::COLLECTOR, Item::SPORE_BED];
        let mut plans = self.team.blueprints.iter();
        let settled = self.tally("tasks_done") > 0
            || plans.any(|plan| !given.contains(&plan))
            || self.buildings.iter().any(is_burner);
        if self.rainbow.hold.is_some() {
            LAST
        } else if !settled {
            1
        } else if self.tally("stats_ore") < FREE_ORE_NEED.into() {
            2
        } else if self.tally("nights_survived") < FREE_NIGHTS_NEED.into() {
            3
        } else if self.rainbow.next_arc().is_some() {
            4
        } else {
            5
        }
    }

    pub(in crate::world) fn tend_signal(&mut self) {
        if tick(&mut self.rainbow.look, PERIOD) {
            self.advance_signal();
        }
    }

    /// Перейти на следующий этап. Пока карточку ведёт котолёт, лента о сигнале молчит: иначе целей
    /// было бы две сразу.
    pub(in crate::world) fn advance_signal(&mut self) {
        let stage = self.reached();
        if self.is_workshop() || self.is_story() || stage <= self.tally("objective_stage") {
            return;
        }
        self.set_game("objective_stage", Variant::Int(stage));
        if self.follows_voyage() {
            return;
        }
        if stage == 5 {
            self.together(|world| world.hear(Sound::Power, -8.0, 1.0));
        }
        self.tell_all(&match stage {
            1 => return,
            2 => format!("Цель 2/6: накопай {FREE_ORE_NEED} руды. Камень и глина не считаются."),
            3 => "Цель 3/6: переживи ночь. Дождись рассвета.".into(),
            4 => "Цель 4/6: зажги шесть дуг. Белый луч не считается.".into(),
            5 => "Шесть дуг горят. Цель 5/6: удерживай E у ядра 3 с.".into(),
            _ => {
                format!("Цель 6/6: удержать сигнал {RELAY_TIME:.0} с. Тени идут — держись у ядра!")
            }
        });
    }

    /// Дело ради сигнала, когда лететь некуда.
    pub(super) fn signal_card(&mut self) -> Card {
        let core = Item::RAINBOW_CORE;
        if let Some(left) = self.rainbow.hold {
            let have = (RELAY_TIME as i32 + floor(-left)).max(0) as u32;
            let at = self.rainbow.cell.map(middle);
            return Card::new("Держись у ядра", core, at).counted(have, RELAY_TIME as u32);
        } else if self.rainbow.sent {
            return self.beacon_card();
        } else if let Some(card) = self.build_card() {
            return card;
        }
        // До первой ночи без сундука ведём к маяку. После неё
        // пропавший сундук не должен оставлять ложную метку цели.
        let chest = self.camp_chest();
        let camp = Some(middle(chest.unwrap_or(self.land.camp)));
        let arcs = |text| {
            let at = self.rainbow.cell.or(chest).map(middle);
            Card::new(text, core, at).counted(self.rainbow.lit(), ARCS.len() as u32)
        };
        match self.tally("objective_stage") {
            ..=1 => Card::new("Поставь горелку", Item::BURNER, camp),
            2 => {
                let Cell { x, y } = self.land.camp;
                let x = (x - SHAFT).clamp(2, WIDTH as i32 - 3);
                let card = Card::new("Накопай руды", Item::COAL, Some(middle(Cell { x, y })));
                card.counted(self.tally("stats_ore") as u32, FREE_ORE_NEED as u32)
            }
            3 => {
                let (need, been) = (FREE_NIGHTS_NEED, self.tally("nights_survived"));
                let card = Card::new("Переживи ночь", Item::LAMP, camp);
                card.counted(been.min(need.into()) as u32, need as u32)
            }
            4 => arcs("Зажги шесть дуг"),
            _ => arcs("Пошли сигнал"),
        }
    }

    /// Что построить: перед ночью — горелку с углём, потом ядро и его дуги.
    fn build_card(&self) -> Option<Card> {
        let stage = self.tally("objective_stage");
        let dark = self.clock.is_dusk() || self.clock.is_night();
        let burners = (0..self.buildings.len()).filter(|&i| is_burner(&self.buildings[i]));
        if stage == 3 || stage == 2 && dark {
            let last = burners.clone().next_back();
            if burners.clone().all(|i| !self.burns(i)) {
                return Some(last.map_or_else(
                    || self.burner_card(),
                    |i| {
                        let at = middle(self.buildings[i].cell);
                        Card::new("Положи уголь в горелку", Item::COAL, Some(at))
                    },
                ));
            }
        }
        if stage != 4 {
            return None;
        }
        let item = Item::RAINBOW_CORE;
        let Some(core) = self.rainbow.cell else {
            return Some(if self.bag.count_of(item) > 0 {
                Card::new("Поставь Радужное ядро", item, None)
            } else {
                Card::new(
                    "Возьми ядро из сундука",
                    item,
                    self.camp_chest().map(middle),
                )
            });
        };
        let card = Card {
            at: Some(middle(core)),
            ..self.color_card(self.rainbow.next_arc()?)
        };
        Some(card.counted(self.rainbow.lit(), ARCS.len() as u32))
    }

    /// Горелки ещё нет: из чего её сделать и куда поставить.
    pub(super) fn burner_card(&self) -> Card {
        let count = |item| self.bag.count_of(item);
        let (stone, clay) = (count(Item::STONE), count(Item::CLAY));
        let base = Some(middle(self.base_mark()));
        if count(Item::BURNER) > 0 {
            Card::new("Поставь горелку у базы", Item::BURNER, base)
        } else if stone >= STONE && clay >= CLAY {
            Card {
                at: base,
                ..Card::craft("Сделай горелку", Item::BURNER)
            }
        } else if stone < STONE {
            Card::new("Накопай 4 камня", Item::STONE, None).counted(stone, STONE)
        } else {
            Card::new("Накопай 2 глины", Item::CLAY, None).counted(clay, CLAY)
        }
    }

    /// Чем зажечь эту дугу. Смеси здесь делают смесителем.
    fn color_card(&self, arc: usize) -> Card {
        let burns = |color: u8| {
            let mut burners = self.buildings.iter().enumerate();
            burners.any(|(i, building)| {
                let own = matches!(&building.work, Work::Burner(burner) if burner.color == color);
                own && self.burns(i)
            })
        };
        let ready = |item, color| self.bag.count_of(item) > 0 || burns(color);
        let mixer = Item::MIXER;
        let mut buildings = self.buildings.iter();
        let mixes = self.bag.count_of(mixer) > 0 || buildings.any(|b| b.kind == Kind::Mixer);
        let (text, item) = match arc {
            0 => ("Направь красный луч в ядро", Item::COAL),
            1 if ready(Item::COPPER_ORE, GREEN) => ("Направь зелёный луч в ядро", Item::COPPER_ORE),
            1 => ("Накопай медную руду", Item::COPPER_ORE),
            2 if ready(Item::CRYSTAL, BLUE) => ("Направь синий луч в ядро", Item::CRYSTAL),
            2 => ("Накопай кристалл в глубине", Item::CRYSTAL),
            _ if !self.known().has_blueprint(mixer) => ("Найди чертёж смесителя", mixer),
            _ if !mixes => return Card::craft("Сделай смеситель", mixer),
            3 => ("Смешай красный и зелёный", mixer),
            4 => ("Смешай зелёный и синий", mixer),
            _ => ("Смешай красный и синий", mixer),
        };
        Card::new(text, item, None)
    }

    /// Сигнал ушёл: прочесть терминалы, потом зажечь маяк цветом, которого ещё не было, а были
    /// все — дожить до рассвета.
    fn beacon_card(&mut self) -> Card {
        let away = |at: &Vec2| at.distance_squared_to(self.hero.position);
        let terminals = self.land.terminals.iter();
        let terminals = terminals.map(|terminal| middle(terminal.cell));
        if let Some(at) = terminals.min_by(|a, b| away(a).total_cmp(&away(b))) {
            let done = self.tally("tasks_done").max(0) as u32;
            let all = done + self.land.terminals.len() as u32;
            let card = Card::new("Прочитай терминал", Item::NONE, Some(at));
            return card.drawn(Picto::Terminal).counted(done, all);
        }
        let mut beacons: Vec<Vec2> = Vec::new();
        for building in &self.buildings {
            if let Work::Pharos(pharos) = &building.work {
                beacons.push(middle(building.cell));
                if pharos.color != 0 {
                    self.focus.signal.seen |= 1 << (pharos.color & WHITE);
                }
            }
        }
        let seen = self.focus.signal.seen;
        let fresh = GLASS.iter().find(|(color, _)| seen >> color & 1 == 0);
        if let Some((_, name)) = fresh.filter(|_| seen != 0 || !beacons.is_empty()) {
            let away = |at: &Vec2| at.distance_squared_to(self.hero.position);
            let near = beacons.into_iter();
            let near = near.min_by(|a, b| away(a).total_cmp(&away(b)));
            let at = near.or(self.rainbow.cell.map(middle));
            let card = Card::new(format!("Зажги {name} маяк"), Item::PHAROS, at);
            return card.counted(seen.count_ones(), GLASS.len() as u32);
        }
        self.call_card().unwrap_or_else(|| {
            let card = Card::new("Смени день", Item::NONE, None).drawn(Picto::Moon);
            card.counted(self.clock.day as u32, 1)
        })
    }
}
