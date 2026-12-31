//! Постройка из файла: общие поля (`MachineBase.save_state`), ячейки сундука и то, как она
//! ведёт себя на луче сразу после загрузки (`load_state` и `recall_light` из scripts/machines).

use super::{
    owners::{self, Padlock},
    power::Work,
    save_stack, stack,
    work::owner_of,
};
use crate::{
    beams::{Accumulator, Delay, Device, Placed, Pulse, Seen, Signal, BLUE, GREEN, RED, WHITE},
    catalog::{
        balance::{ACCUMULATOR_CAP, BLINK_TICKS, COUNTER_BASES, DELAY_TICKS, MACHINE_HP},
        Catalog, Item, Machine as Kind,
    },
    godot::{Dictionary, Variant},
    inventory::{stow, Stack},
    state::State,
    worldgen::{self, Cell},
};
use alloc::{string::ToString, vec, vec::Vec};

/// Соседи по ярмарке (`NetCodec.FAIR_FISHER_UID`, `FAIR_TRADER_UID`). Их сундуки служат
/// только их постройкам, а сундуки игрока — его.
pub(super) const YARDS: [i64; 2] = [0x6E42_0000_0000_0001, 0x6E42_0000_0000_0002];

pub(crate) fn is_fair_neighbor(owner: i64) -> bool {
    YARDS.contains(&owner)
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Chest {
    pub slots: [Stack; Self::SIZE],
    /// Хозяин. `None` — сундук ничей.
    pub owner: Option<i64>,
    /// Висит замочек.
    pub locked: bool,
    /// Замок со значками и кто их угадал.
    pub padlock: Padlock,
    pub solvers: Vec<i64>,
}

impl Chest {
    pub const SIZE: usize = 24;

    /// Сколько здесь этой вещи.
    pub(super) fn count_of(&self, item: Item) -> u32 {
        let same = self.slots.iter().filter(|slot| slot.item == item);
        same.map(|slot| slot.count).sum()
    }

    /// В одном ли дворе ярмарки сундук и постройка, которую поставил `builder`.
    pub(super) fn shares_yard(&self, builder: i64) -> bool {
        let yard = |uid: i64| YARDS.iter().position(|&yard| yard == uid);
        self.owner.and_then(yard) == yard(builder)
    }

    fn save(&self, file: &mut Variant) {
        file.set(
            "slots",
            self.slots.iter().map(save_stack).collect::<Variant>(),
        );
        let crops = self.slots.iter().enumerate();
        let crops = crops.filter(|(_, slot)| !slot.is_empty() && slot.crop > 0);
        let crops: Vec<_> = crops
            .map(|(i, slot)| ((i as i64).into(), slot.crop.min(slot.count).into()))
            .collect();
        let known = !crops.is_empty();
        let crops = known.then_some(Variant::Dictionary(Dictionary(crops)));
        file.set_or_drop("garden_crop", crops);
        file.set_or_drop("owner_uid", self.owner);
        file.set_or_drop("stash", self.locked.then_some(true));
        let padlock = self.padlock.code();
        file.set_or_drop(
            "lk",
            padlock.filter(|_| self.owner.is_some_and(|uid| uid > 0)),
        );
        let solvers = self.solvers.iter().map(|&uid| Variant::Int(uid));
        let solvers = (!self.solvers.is_empty()).then(|| solvers.collect::<Variant>());
        file.set_or_drop("lw", solvers);
    }
}

/// Постройка мира. Куда она повёрнута и что делает с лучом, хранят [`Beams`](crate::beams::Beams):
/// у каждой постройки там запись с тем же номером.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Building {
    pub kind: Kind,
    pub cell: Cell,
    /// Номер установки в сеансе мастерской. У исходных построек ноль.
    pub(crate) placement: u64,
    pub hp: f64,
    pub max_hp: f64,
    /// Доля готовности.
    pub progress: f64,
    /// Секунды полезной работы.
    pub work_time: f64,
    /// Поставил мир или глава, разобрать нельзя. `turn_free` всё же разрешает крутить.
    pub permanent: bool,
    pub turn_free: bool,
    /// Держит сосед по миру, забрать нельзя.
    pub kept: bool,
    /// Остановлена налётом, пока не починят.
    pub broken: bool,
    /// Кто поставил. 0 — мир или неизвестно кто.
    pub builder: i64,
    /// Есть у сундука, ящика заказа и ящика червя.
    pub chest: Option<Chest>,
    /// Топка, часы и всё, что меняется, пока постройка работает.
    pub work: Work,
    /// Запись целиком, как в файле. Своё из неё возьмёт система этого вида, когда её перенесут.
    pub record: Variant,
}

impl Building {
    /// `None` — такой постройки в игре больше нет или клетка за краем мира. `open` отвечает,
    /// видно ли из клетки небо.
    pub(super) fn read(
        mut record: Variant,
        catalog: &Catalog,
        open: impl Fn(Cell) -> bool,
    ) -> Option<Self> {
        let kind = Kind::from_key(record.text("kind", ""))?;
        let cell = super::cell(record.get("cell")?)?;
        if kind == Kind::RequestBox {
            super::request::restore_request(&mut record);
        }
        let holds = matches!(kind, Kind::Chest | Kind::OrderBox | Kind::RequestBox);
        let mut hp = record.float("hp", MACHINE_HP);
        let mut max_hp = record.float("max_hp", MACHINE_HP);
        let mut work = Work::read(kind, &record, catalog, open(cell));
        if let Work::Pharos(pharos) = &mut work {
            // Игра при загрузке ставит прочность и купол заново по цвету луча.
            let dome_up = pharos.dome_up;
            pharos.settle(&mut hp, &mut max_hp);
            pharos.dome_up &= dome_up;
        }
        // Грядка, пресс и росток считают готовность заново.
        let progress = work.progress();
        Some(Self {
            kind,
            cell,
            placement: 0,
            hp,
            max_hp,
            progress: progress.unwrap_or_else(|| record.float("progress", 0.0)),
            work_time: record.float("work_time", 0.0),
            permanent: record.flag("permanent", false),
            turn_free: record.flag("turn_free", false),
            kept: record.flag("kept", false),
            broken: record.flag("raid_stopped", false),
            builder: record.int("by", 0),
            chest: holds.then(|| chest(kind, &record)),
            work,
            record,
        })
    }

    /// Запись для файла: прежняя, а поверх неё всё, что с тех пор изменилось. Её же прочтут
    /// [`Building::read`] и [`Building::device`].
    pub(crate) fn save(&self, placed: &Placed, day: i64) -> Variant {
        let mut file = self.record.clone();
        file.set("dir", placed.dir);
        file.set("hp", self.hp);
        file.set("max_hp", self.max_hp);
        file.set("progress", self.progress);
        file.set("work_time", self.work_time);
        file.set("permanent", self.permanent);
        file.set("raid_stopped", self.broken);
        if let Some(chest) = &self.chest {
            chest.save(&mut file);
        }
        self.work.save(&mut file, day);
        if self.kind == Kind::Screen {
            super::Display::read(self.cell, &self.record).write(&mut file);
        }
        let memory = self.save_device(&placed.device, &mut file);
        let memory = Some(memory).filter(|memory| *memory != Variant::Nil);
        file.set_or_drop("beam_memory", memory);
        file
    }

    /// Помнит ли постройка хозяина. У остальных знают, и то не всегда, только кто поставил.
    pub(super) fn has_owner(&self) -> bool {
        self.chest.is_some()
            || self.kind == Kind::LightBud
            || matches!(
                self.work,
                Work::Place(_) | Work::Pail(_) | Work::Mail(_) | Work::Burrow(_) | Work::Statue(_)
            )
    }

    /// Каким именем её подписал хозяин. Пусто — не подписывал.
    pub(super) fn owner_nick(&self) -> &str {
        match &self.work {
            Work::Place(place) => &place.nick,
            Work::Pail(pail) => &pail.nick,
            Work::Mail(pad) => &pad.nick,
            Work::Burrow(home) => &home.nick,
            Work::Statue(statue) => &statue.owner_nick,
            _ => self.record.text("owner_nick", ""),
        }
    }

    /// Отдать постройку другому хозяину. `None` вместо номера — она теперь ничья, вместо имени — имя прежнее.
    pub(super) fn give_to(&mut self, owner: Option<i64>, nick: Option<&str>) {
        if let Some(chest) = &mut self.chest {
            chest.owner = owner;
        }
        let nick = nick.unwrap_or(self.owner_nick()).to_string();
        self.record.set_or_drop("owner_uid", owner);
        if self.record.get("owner_nick").is_some() {
            let nick = owner.map(|_| nick.as_str());
            self.record.set_or_drop("owner_nick", nick);
        }
        match &mut self.work {
            Work::Place(place) => (place.owner, place.nick) = (owner, nick),
            Work::Pail(pail) => (pail.owner, pail.nick) = (owner, nick),
            Work::Mail(pad) => (pad.owner, pad.nick) = (owner, nick),
            Work::Burrow(home) => (home.owner, home.nick) = (owner, nick),
            Work::Statue(statue) => {
                (statue.owner_uid, statue.owner_nick) = (owner.unwrap_or(-1), nick);
            }
            _ => (),
        }
    }

    /// Записать, кто её поставил. Хозяина мира в файле не подписывают.
    pub(super) fn sign(&mut self, builder: i64) {
        self.builder = builder;
        let builder = Some(builder).filter(|&uid| uid != 0);
        self.record.set_or_drop("by", builder);
    }

    /// Сложить сюда вещи, как в рюкзак: сначала к таким же, потом в пустые ячейки. В ящик заказа
    /// идёт только заказанное. Возвращает то, чему не хватило места.
    pub(super) fn stow(&mut self, catalog: &Catalog, parcel: Stack) -> Stack {
        let most = if self.kind == Kind::OrderBox {
            self.ordered(parcel.item).min(parcel.count)
        } else {
            parcel.count
        };
        let Some(Chest { slots, .. }) = &mut self.chest else {
            return parcel;
        };
        let left = stow(catalog, slots, Stack::new(parcel.item, most)).count;
        Stack::new(parcel.item, parcel.count - most + left)
    }

    /// Другая постройка кладёт сюда одну вещь (`Chest.receive_item`). `None` — это не ящик.
    pub(super) fn receive(&mut self, catalog: &Catalog, item: Item) -> Option<bool> {
        if self.kind == Kind::OrderBox {
            return Some(self.stow(catalog, Stack::new(item, 1)).is_empty());
        }
        let Chest { slots, .. } = self.chest.as_mut()?;
        let limit = catalog.item(item).stack.into();
        let mut slots = slots.iter_mut();
        let slot = slots.find(|slot| slot.is_empty() || slot.item == item && slot.count < limit);
        let Some(slot) = slot else {
            return Some(false);
        };
        if slot.is_empty() {
            *slot = Stack::new(item, 1);
        } else {
            slot.count += 1;
        }
        Some(true)
    }

    /// Что постройка помнит о луче. Возвращает память входов (`light_memory`), у немногих
    /// видов она есть.
    fn save_device(&self, device: &Device, file: &mut Variant) -> Variant {
        let mut memory = Variant::Nil;
        let mut recall = |input: &Pulse| {
            if input.primed {
                memory.set("prev", input.was_lit);
            }
        };
        match device {
            Device::Burner { stopped, .. } => {
                file.set_or_drop("light_stop", stopped.then_some(true));
            }
            Device::Ember { color, .. } => file.set("color", *color),
            Device::Accumulator(store) => {
                file.set("stored", store.stored);
                file.set("color", store.color);
                file.set("mode", i32::from(store.giving));
            }
            Device::Mirror { split } => file.set_or_drop("half", split.then_some(true)),
            Device::Glass { filter, .. } => file.set("filter", *filter),
            Device::Shutter { yes, side, .. } => {
                file.set("mode", i32::from(*yes));
                if side.last != 0 {
                    memory.set("held", side.last);
                }
            }
            Device::Gate { passed, .. } if self.kind == Kind::Piano => {
                if passed.last != 0 {
                    memory.set("lit", true);
                }
            }
            // Ворота и кольцо открыты, только пока мигает забитый мяч.
            Device::Gate { .. } if matches!(self.kind, Kind::Goal | Kind::Hoop) => {}
            Device::Gate { open, .. } => file.set("on", *open),
            Device::Blinker { open, .. } => {
                if !open {
                    memory.set("off", true);
                }
            }
            Device::Delay(delay) => {
                let (old, new) = delay.ring.split_at(delay.head);
                let ring: Vec<u8> = new.iter().chain(old).map(|&signal| pack(signal)).collect();
                let (last, out) = (pack(delay.last), pack(delay.out));
                if last != 0 || out != 0 || ring.iter().any(|&signal| signal != 0) {
                    memory.set("buf", ring);
                    memory.set("in", last);
                    memory.set("out", out);
                }
            }
            Device::Latch { on, out, input } => {
                file.set("on", *on);
                file.set("color", out.color);
                file.set("out_dir", out.dir);
                recall(input);
            }
            Device::Counter {
                value,
                carry,
                out,
                input,
            } => {
                file.set("value", *value);
                recall(input);
                if let Some(until) = *carry {
                    memory.set("color", out.color);
                    memory.set("out_dir", out.dir);
                    memory.set("until", until);
                }
            }
            Device::Neuron {
                weights,
                threshold,
                firing,
                sides,
            } => {
                let weights = weights.map(i32::from);
                file.set("weights", Variant::from_iter(weights));
                file.set("threshold", i32::from(*threshold));
                for name in ["lessons", "mistakes"] {
                    file.set(name, self.record.int(name, 0).max(0));
                }
                if sides.last != 0 || *firing {
                    memory.set("in", sides.last);
                    memory.set("fire", *firing);
                }
            }
            Device::Eye(seen) if matches!(self.kind, Kind::Dispenser | Kind::Launcher) => {
                if seen.last != 0 {
                    memory.set("lit", true);
                }
            }
            Device::Eye(seen) if matches!(self.kind, Kind::Dynamite | Kind::AtomBomb) => {
                file.set_or_drop("beam", (seen.last != 0).then_some(true));
            }
            // Счёт «пока тебя не было» идёт раньше первого перестроения лучей: приказ помнит файл.
            Device::Order(seen) if !self.forgets_order() => {
                file.set_or_drop("light", Some(seen.last).filter(|&order| order != 0));
            }
            Device::Eye(_)
            | Device::Start { .. }
            | Device::Screen(_)
            | Device::Order(_)
            | Device::Wall { .. }
            | Device::Collector { .. }
            | Device::Prism
            | Device::Mixer { .. } => {}
        }
        memory
    }

    /// Приказ луча копилке, носильщику и продавцу в файл не пишется.
    fn forgets_order(&self) -> bool {
        matches!(self.kind, Kind::OrderBox | Kind::Pail | Kind::Stall)
    }

    /// Сколько положений у постройки: сторон, наклонов или настроек. Одно — её не крутят.
    pub fn positions(&self) -> u8 {
        match self.kind {
            Kind::Burner | Kind::Mirror | Kind::Piano | Kind::RequestBox => 8,
            Kind::Sensor => 7,
            Kind::Delay => DELAY_TICKS.len() as u8,
            Kind::Blinker => BLINK_TICKS.len() as u8,
            Kind::Counter => COUNTER_BASES.len() as u8,
            Kind::Accumulator
            | Kind::Cart
            | Kind::Collector
            | Kind::Dispenser
            | Kind::Ember
            | Kind::Mixer
            | Kind::Neuron
            | Kind::Press
            | Kind::Prism
            | Kind::SporeBed => 4,
            Kind::SkiRental => 3,
            Kind::Shutter | Kind::Clockwork | Kind::Goal | Kind::Hoop => 2,
            _ => 1,
        }
    }

    /// Повернёт ли её правая кнопка.
    pub fn turns(&self) -> bool {
        self.positions() > 1
    }

    /// Положение из файла.
    pub(super) fn dir(&self) -> u8 {
        // Постамент нельзя повернуть рукой. Лицом к хозяину он встаёт при установке.
        if self.kind == Kind::Statue {
            return if self.record.int("dir", 0) == 2 { 2 } else { 0 };
        }
        // В том числе у неповоротных рычагов и сундуков сохраняется
        // направление, заданное зеркалом (MachineBase.load_state).
        let positions = match self.positions() {
            1 => 4,
            count => i64::from(count),
        };
        self.record.int("dir", 0).rem_euclid(positions) as u8
    }

    /// Что постройка делает с лучом. `sunny` — день, и над ней открытое небо.
    pub(super) fn device(&self, sunny: bool) -> Device {
        let saved = &self.record;
        let memory = saved.get("beam_memory").unwrap_or(&Variant::Nil);
        let color = |data: &Variant, key| (data.int(key, 0) & 7) as u8;
        let or_red = |color| if color == 0 { RED } else { color };
        let signal = |data, side: &str| Signal {
            dir: (Variant::int(data, side, 0) & 7) as u8,
            color: or_red(color(data, "color")),
        };
        match self.kind {
            Kind::Burner => {
                let burns = saved.flag("enabled", true) && saved.float("burn_left", 0.0) > 0.0;
                let stopped = saved.flag("light_stop", false);
                Device::Burner {
                    flame: if burns { color(saved, "color") } else { 0 },
                    stopped,
                    order: stopped,
                }
            }
            Kind::Collector => Device::Collector {
                on: sunny && !self.broken,
            },
            // Про солнце огонёк узнаёт на первом шаге: до него светит только уголь.
            Kind::Ember => {
                let fuel = saved.float("burn_left", 0.0) > 0.0 || saved.int("coal", 0) > 0;
                Device::Ember {
                    color: match color(saved, "color") {
                        color @ (RED | GREEN | BLUE) => color,
                        _ => RED,
                    },
                    on: !self.broken && fuel,
                }
            }
            Kind::Accumulator => {
                let stored = saved.float("stored", 0.0).clamp(0.0, ACCUMULATOR_CAP);
                let color = if stored > 0.0 {
                    color(saved, "color")
                } else {
                    0
                };
                let giving = saved.int("mode", 0) == 1;
                Device::Accumulator(Accumulator {
                    stored,
                    color,
                    giving,
                    // Есть ли вход, пока неизвестно: «копить» молчит, «отдавать» светит сразу.
                    idle: 0.0,
                    emitting: giving && color != 0,
                    fed: Seen::default(),
                })
            }
            Kind::Mirror => Device::Mirror {
                split: saved.flag("half", false),
            },
            Kind::Prism => Device::Prism,
            Kind::Mixer => Device::mixer(),
            Kind::ColorGlass => Device::glass(match saved.int("filter", 0) {
                filter @ 1..7 => filter as u8,
                _ => RED,
            }),
            Kind::Shutter => {
                let held = color(memory, "held");
                Device::Shutter {
                    yes: saved.int("mode", 0) == 1,
                    side: Seen {
                        last: held,
                        now: held,
                    },
                    passed: Seen::default(),
                }
            }
            Kind::Lever | Kind::Button | Kind::Plate | Kind::Sensor => {
                Device::gate(saved.flag("on", false))
            }
            Kind::Piano => Device::gate(true),
            // Открыты, пока мигает забитый мяч.
            Kind::Goal | Kind::Hoop => Device::gate(false),
            Kind::Blinker => Device::Blinker {
                open: !memory.flag("off", false),
                passed: Seen::default(),
            },
            Kind::Delay => delay(memory),
            Kind::Latch => Device::Latch {
                on: saved.flag("on", false),
                out: signal(saved, "out_dir"),
                input: pulse(memory),
            },
            Kind::Counter => {
                let base = i64::from(COUNTER_BASES[usize::from(self.dir())]);
                Device::Counter {
                    value: saved.int("value", 0).clamp(0, base - 1) as u8,
                    carry: memory.get("until").and_then(Variant::as_int),
                    out: signal(memory, "out_dir"),
                    input: pulse(memory),
                }
            }
            Kind::Neuron => {
                let weights = saved.list("weights");
                // Neuron.load_state принимает только целую четвёрку.
                let weights: Option<&[Variant; 4]> = weights.try_into().ok();
                let weight = |side: usize| weights.and_then(|w| w[side].as_int()).unwrap_or(0);
                let lit = (memory.int("in", 0) & 15) as u8;
                Device::Neuron {
                    weights: [0, 1, 2, 3].map(|side| weight(side).clamp(-5, 5) as i8),
                    threshold: saved.int("threshold", 1).clamp(-5, 9) as i8,
                    firing: memory.flag("fire", false),
                    sides: Seen {
                        last: lit,
                        now: lit,
                    },
                }
            }
            Kind::SignalLamp
            | Kind::Dispenser
            | Kind::Launcher
            | Kind::Pylon
            | Kind::Dynamite
            | Kind::AtomBomb => Device::Eye(Seen::default()),
            Kind::Clockwork => Device::start(),
            Kind::Screen => Device::Screen(Default::default()),
            Kind::Basket
            | Kind::Bench
            | Kind::Cart
            | Kind::Lumber
            | Kind::OrderBox
            | Kind::Pail
            | Kind::Rod
            | Kind::Stall => {
                let order = color(saved, "light");
                let known = if self.forgets_order() { 0 } else { order };
                Device::Order(Seen {
                    last: known,
                    now: known,
                })
            }
            Kind::Pharos => Device::Wall {
                lit: color(saved, "color"),
            },
            _ => Device::Wall { lit: 0 },
        }
    }
}

/// Постройки генератора теми же записями, что и в файле.
pub(super) fn records(machines: Vec<(Cell, worldgen::Machine)>) -> Vec<Variant> {
    let number = |n: u32| Variant::Int(n.into());
    let record = |(cell, machine): (Cell, worldgen::Machine)| {
        let (kind, own) = match machine {
            worldgen::Machine::Chest { items, permanent } => {
                let slot = |stack: Stack| {
                    let id = Variant::Int(stack.item.0.into());
                    Variant::Array(vec![id, number(stack.count)])
                };
                let slots = Variant::Array(items.into_iter().map(slot).collect());
                let fields = vec![("slots", slots), ("permanent", Variant::Bool(permanent))];
                (Kind::Chest, fields)
            }
            worldgen::Machine::Pylon => (Kind::Pylon, Vec::new()),
            worldgen::Machine::SkiRental => (Kind::SkiRental, Vec::new()),
            worldgen::Machine::Scoreboard => (Kind::Scoreboard, Vec::new()),
            worldgen::Machine::Lever { on } => (Kind::Lever, vec![("on", Variant::Bool(on))]),
            worldgen::Machine::Ember { dir, coal } => {
                let fields = vec![("dir", number(dir.into())), ("coal", number(coal.into()))];
                (Kind::Ember, fields)
            }
            worldgen::Machine::Drawn(kind, fields) => {
                let mut record = self::record(kind, cell, Vec::new());
                for (key, value) in fields {
                    record.set(&key, value);
                }
                return record;
            }
        };
        self::record(kind, cell, own)
    };
    machines.into_iter().map(record).collect()
}

/// Запись новой постройки: вид, клетка и своё у каждого вида.
pub(super) fn record(kind: Kind, cell: Cell, own: Vec<(&str, Variant)>) -> Variant {
    let common = [
        ("kind", Variant::String(kind.key().into())),
        ("cell", Variant::Vector2i([cell.x, cell.y])),
    ];
    let fields = common.into_iter().chain(own);
    let fields = fields.map(|(key, value)| (Variant::String(key.into()), value));
    Variant::Dictionary(Dictionary(fields.collect()))
}

fn chest(kind: Kind, record: &Variant) -> Chest {
    let mut slots = [Stack::EMPTY; Chest::SIZE];
    for (slot, saved) in slots.iter_mut().zip(record.list("slots")) {
        *slot = stack(saved);
    }
    let owner = owner_of(record);
    // Сколько плодов принёс сборщик, помнит только собственный сундук хозяйства.
    let own = kind == Kind::Chest
        && owner.is_some()
        && !record.flag("kept", false)
        && !record.flag("permanent", false);
    if let Some(Variant::Dictionary(crops)) = record.get("garden_crop").filter(|_| own) {
        for (slot, count) in &crops.0 {
            let slot = slot.as_int().and_then(|slot| usize::try_from(slot).ok());
            if let Some(slot) = slot.and_then(|slot| slots.get_mut(slot)) {
                slot.crop = count.as_int().unwrap_or(0).clamp(0, slot.count.into()) as u32;
            }
        }
    }
    Chest {
        slots,
        owner,
        locked: record.flag("stash", false),
        padlock: Padlock::read(record.get("lk").and_then(Variant::as_int)),
        solvers: owners::solvers(record.list("lw")),
    }
}

/// Горел ли вход перед сохранением. По нему защёлка и счётчик узнают настоящее зажигание.
fn pulse(memory: &Variant) -> Pulse {
    Pulse {
        was_lit: memory.flag("prev", false),
        primed: memory.get("prev").is_some(),
        ..Pulse::default()
    }
}

/// Свет внутри задержки: кольцо от старого такта к новому, вход и выход.
fn delay(memory: &Variant) -> Device {
    let ring = memory.get("buf").and_then(Variant::as_bytes);
    let Some(ring) = ring.and_then(|ring| <&[u8; 32]>::try_from(ring).ok()) else {
        return Device::delay();
    };
    let input = code(memory.int("in", 0));
    Device::Delay(Delay {
        ring: ring.map(|byte| code(byte.into())),
        head: 0,
        last: input,
        now: input,
        out: code(memory.int("out", 0)),
    })
}

fn pack(signal: Option<Signal>) -> u8 {
    signal.map_or(0, |Signal { dir, color }| 64 | dir << 3 | color)
}

/// Луч одним числом: 64 — есть, сторона, цвет.
fn code(code: i64) -> Option<Signal> {
    let color = code as u8 & WHITE;
    (color != 0).then_some(Signal {
        dir: (code >> 3) as u8 & 7,
        color,
    })
}
