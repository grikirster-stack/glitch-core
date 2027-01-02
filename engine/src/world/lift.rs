//! Котик и канатка: сесть в гондолу и выйти, позвать её к опоре, натянуть канат, повесить гондолу
//! и снять её. Правила — `_local_interaction_input`, `_hang_gondola`, `_pylon_placed`
//! и `_try_pickup` из scripts/entities/player.gd, `interact` из scripts/machines/pylon.gd.

use super::{station, Building, Cabin, GameWorld, Snag, Taken};
use crate::{
    beams::{Device, Placed},
    body::{center, Space, TILE},
    catalog::{Item, Machine as Kind},
    hero::Hero,
    inventory::Stack,
    math::round,
    paws::REACH,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// До гондолы дотягиваются с такого расстояния от неё, пиксели.
const CABIN_REACH: f64 = 12.;
/// Если гондола стоит у самой опоры, E по опоре сажает и отсюда.
const PYLON_REACH: f64 = 64.;
/// Под курсором ищем и опору, чья мачта тут стоит.
const MAST: i32 = 3;

/// Что на последнем шаге вышло с канаткой. Слова и звук — дело клиента.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Lift {
    /// Котик в гондоле.
    Boarded,
    /// Гондола едет: ни сесть, ни выйти.
    Moving,
    /// Гондола поехала к этой опоре.
    Called,
    /// К опоре не идёт канат: ни позвать гондолу, ни повесить её.
    Bare,
    /// На канате нет гондолы.
    Empty,
    /// Канат натянут, столько клеток. `true` — гондола на нём уже есть.
    Roped(i32, bool),
    /// Канат не натянуть. `None` — рядом нет второй опоры.
    Loose(Option<Snag>),
    /// Опора стоит, и вторая рядом, а троса в рюкзаке нет.
    NoRope,
    /// Гондола повешена. `true` — у линии ждёт ящик заказа, и она возит груз.
    Hung(bool),
    /// Ящик заказа встал у опоры с канатом.
    Boxed,
    /// Под курсором нет опоры, на которую её вешают.
    NoPylon,
    /// Опора под курсором, но слишком далеко.
    Far,
    /// На этом канате гондола уже есть.
    Taken,
    /// В гондоле едет друг, и снять её нельзя.
    Ridden,
}

/// Опора под лучом (`Pylon.lit`).
fn is_lit((building, placed): (&Building, &Placed)) -> bool {
    let is_seen = matches!(placed.device, Device::Eye(seen) if seen.last != 0);
    building.kind == Kind::Pylon && is_seen
}

impl GameWorld {
    fn lit_pylons(&self) -> Vec<Cell> {
        let built = self.buildings.iter().zip(self.beams.placed());
        let lit = built.filter(|&pylon| is_lit(pylon));
        lit.map(|(building, _)| building.cell).collect()
    }

    pub(super) fn is_pylon(&self, cell: Cell) -> bool {
        let built = self.building_at(cell);
        built.is_some_and(|i| self.buildings[i].kind == Kind::Pylon)
    }

    /// Ходит ли гондола сама: луч в любую опору её линии.
    pub fn is_automatic(&self, cabin: &Cabin) -> bool {
        self.cable.is_lit(cabin, &self.lit_pylons())
    }

    /// Гондола, которой достанется E: та, в которой котик едет, или та, у которой он стоит.
    pub fn cabin_at_hand(&self) -> Option<&Cabin> {
        let own = self.hero.ride.and_then(|id| self.cable.cabin(id));
        own.or_else(|| self.cable.cabin_near(self.hero.position, CABIN_REACH))
    }

    /// Гондолы едут раньше котика: седок встаёт на место этого шага.
    pub(super) fn run_cabins(&mut self) {
        if self.cable.cabins.is_empty() {
            return;
        }
        let lit = self.lit_pylons();
        let alive = self.cats().filter(|hero| !hero.is_dead());
        let riders: Vec<i64> = alive.filter_map(|hero| hero.ride).collect();
        let space = Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        };
        for halt in self.cable.step(&space, &lit, &riders) {
            if let Some(pylon) = halt.pylon.filter(|_| halt.leaves) {
                self.trade(halt.cabin, pylon);
            }
            self.ring(halt.cue);
            if let Some(pylon) = halt.pylon.filter(|_| !halt.leaves) {
                self.trade(halt.cabin, pylon);
            }
        }
    }

    /// E в гондоле — выйти, рядом с ней — сесть. `true` — котик едет, и лапы у него заняты.
    pub(super) fn ride(&mut self, aim: Cell, held: bool) -> bool {
        if self.sit_with_friends(held) {
            return true;
        }
        if self.key.is_fresh(held) {
            if self.hero.ride.is_some() {
                self.key.spend();
                self.alight();
            } else if let Some(cabin) = self.cabin_to_board(aim) {
                let (id, seat) = (cabin.id, cabin.seat());
                if cabin.is_moving {
                    self.lift = Some(Lift::Moving);
                } else {
                    self.hero.board(id, seat);
                    self.sit_down();
                }
                self.key.spend();
            }
        }
        let rides = self.hero.ride.is_some();
        if rides {
            self.key.wait(held);
            self.paws.release();
        }
        rides
    }

    /// Котик оказался в гондоле.
    pub(super) fn sit_down(&mut self) {
        self.lift = Some(Lift::Boarded);
        self.hear(Sound::Place, -12.0, 1.4);
    }

    /// Гондола рядом с котиком или у опоры, которой досталась бы E.
    pub(super) fn cabin_to_board(&self, aim: Cell) -> Option<&Cabin> {
        if self.hero.indoors {
            return None;
        }
        let near = self.cable.cabin_near(self.hero.position, CABIN_REACH);
        near.or_else(|| {
            // С тросом в лапе E у опоры натягивает канат.
            let pylon = self.thing_at_hand(aim)?.cell;
            let ropes = self.bag.selected_stack().item == Item::CABLE;
            let cabin = self.cable.cabin_on_line(pylon)?;
            let is_near = cabin.seat().distance_to(self.hero.position) <= PYLON_REACH;
            let boards = !ropes && is_near && self.is_pylon(pylon) && cabin.stands_at(pylon);
            boards.then_some(cabin)
        })
    }

    pub(super) fn alight(&mut self) {
        let cabin = self.hero.ride.and_then(|id| self.cable.cabin(id));
        match cabin.map(|cabin| (cabin.is_moving, cabin.floor())) {
            Some((true, _)) => self.lift = Some(Lift::Moving),
            Some((false, floor)) => {
                let mut hero = self.hero;
                hero.alight(&self.space(), floor);
                self.hero = hero;
            }
            None => self.hero.ride = None,
        }
    }

    /// E у опоры: с тросом в лапе — натянуть канат к ближней, без него — позвать гондолу.
    pub(super) fn work_pylon(&mut self, pylon: Cell) {
        self.lift = if self.bag.selected_stack().item == Item::CABLE {
            Some(self.rope(pylon))
        } else {
            self.call(pylon)
        };
        match self.lift {
            Some(Lift::Called | Lift::Empty) => self.hear_at(pylon, Sound::Power, -12.0, 1.2),
            Some(Lift::Roped(..)) => self.hear_at(pylon, Sound::Place, -8.0, 0.8),
            _ => {}
        }
    }

    /// В мастерской по нажатию зовём гондолу. При этом котик не садится
    /// в неё, даже стоя рядом, а выбранный в рюкзаке трос не расходуется.
    pub fn editor_call_pylon(&mut self, pylon: Cell) -> Option<Lift> {
        if !self.is_workshop() || !self.is_pylon(pylon) {
            return None;
        }
        let reply = self.call(pylon);
        if matches!(reply, Some(Lift::Called | Lift::Empty)) {
            self.hear_at(pylon, Sound::Power, -12.0, 1.2);
        }
        reply
    }

    fn call(&mut self, pylon: Cell) -> Option<Lift> {
        if self.cable.tied(pylon).is_empty() {
            return Some(Lift::Bare);
        }
        let Some(cabin) = self.cable.cabin_on_line(pylon) else {
            return Some(Lift::Empty);
        };
        if cabin.stands_at(pylon) {
            // Она уже здесь, и E посадила бы в неё.
            return None;
        }
        let id = cabin.id;
        // Позвали ту, что стоит: она берёт у своей станции то, что заказано на линии.
        let here = cabin.stop().filter(|_| !cabin.is_moving);
        if let Some(here) = here {
            self.trade(id, here);
        }
        if let Some(cue) = self.cable.call(id, pylon) {
            self.ring(cue);
        }
        Some(Lift::Called)
    }

    /// Ближняя опора, к которой натянется канат от этой.
    pub(crate) fn neighbor(&self, pylon: Cell) -> Result<Cell, Option<Snag>> {
        let pylons = self.buildings.iter().filter(|b| b.kind == Kind::Pylon);
        // У подъёмника шестой главы вторая опора своя.
        let partner = self.shaft_partner(pylon);
        let pylons = pylons
            .map(|b| b.cell)
            .filter(|&cell| partner.is_none_or(|own| own == cell));
        self.cable.neighbor(&self.space(), pylon, pylons)
    }

    /// Натянуть канат от этой опоры к ближней. Трос берётся из рюкзака.
    fn rope(&mut self, pylon: Cell) -> Lift {
        let end = match self.neighbor(pylon) {
            Ok(end) => end,
            Err(why) => return Lift::Loose(why),
        };
        if !self.bag.remove(Item::CABLE, 1) {
            return Lift::NoRope;
        }
        self.tie_pylon(pylon, end)
    }

    pub(crate) fn tie_pylon(&mut self, pylon: Cell, end: Cell) -> Lift {
        self.cable.tie(pylon, end);
        let away = station(pylon).distance_to(station(end));
        let has_cabin = self.cable.cabin_on_line(pylon).is_some();
        Lift::Roped(round(away / TILE), has_cabin)
    }

    /// Опору поставили, и канат сам тянется к ближней.
    pub(super) fn raise_pylon(&mut self, pylon: Cell) {
        self.lift = Some(self.rope(pylon));
    }

    /// Опоры не стало: канаты падают тросами, а гондолы с них — вместе с грузом.
    pub(super) fn drop_ropes(&mut self, pylon: Cell) {
        let (ropes, cabins) = self.cable.untie(pylon);
        for cabin in &cabins {
            self.unload(cabin, true);
        }
        let middle = center((pylon.x, pylon.y));
        self.spill(Stack::new(Item::CABLE, ropes), middle.offset(0., -4.), true);
        for cabin in &cabins {
            let at = cabin.floor().offset(0., -8.);
            self.spill(Stack::new(Item::GONDOLA, 1), at, true);
        }
    }

    fn unload(&mut self, cabin: &Cabin, keeps: bool) {
        for stack in cabin.cargo() {
            self.spill(stack, cabin.floor().offset(0., -8.), keeps);
        }
    }

    /// Дотянется ли котик с гондолой до опоры у этой клетки и есть ли на ней канат.
    pub(super) fn can_hang(&self, aim: Cell) -> bool {
        let pylon = self.pylon_at_mast(aim);
        pylon.is_some_and(|pylon| self.reaches_pylon(pylon) && !self.cable.tied(pylon).is_empty())
    }

    fn reaches_pylon(&self, Cell { x, y }: Cell) -> bool {
        center((x, y)).distance_to(self.hero.position) <= REACH + TILE
    }

    /// Повесить гондолу из лапы на канат у опоры под курсором.
    pub(super) fn hang_held(&mut self, aim: Cell) {
        let pylon = self.pylon_at_mast(aim);
        self.lift = Some(match pylon {
            None => Lift::NoPylon,
            Some(pylon) if !self.reaches_pylon(pylon) => Lift::Far,
            Some(pylon) => {
                let hung = self.hang_gondola(pylon);
                if matches!(hung, Lift::Hung(_)) {
                    self.spend_placed();
                }
                hung
            }
        });
    }

    pub(crate) fn pylon_at_mast(&self, aim: Cell) -> Option<Cell> {
        let middle = |Cell { x, y }: Cell| center((x, y));
        let around = (-1..=MAST).flat_map(|dy| {
            (-1..=1).map(move |dx| Cell {
                x: aim.x + dx,
                y: aim.y + dy,
            })
        });
        let away = |pylon: &Cell| middle(*pylon).distance_to(middle(aim));
        let pylons = around.filter(|&cell| self.is_pylon(cell));
        pylons.min_by(|a, b| away(a).total_cmp(&away(b)))
    }

    pub(crate) fn hang_gondola(&mut self, pylon: Cell) -> Lift {
        if self.cable.tied(pylon).is_empty() {
            return Lift::Bare;
        }
        if !self.cable.hang(pylon) {
            return Lift::Taken;
        }
        self.hear(Sound::PlaceMachine, -8.0, 1.2);
        Lift::Hung(self.has_freight(pylon))
    }

    /// Снять гондолу в этой клетке. `None` — здесь её нет или в ней едут.
    pub(super) fn take_cabin(&mut self, cell: Cell) -> Option<Taken> {
        let id = self.cable.cabin_near(center((cell.x, cell.y)), 0.)?.id;
        let rides = |hero: &Hero| !hero.is_dead() && hero.ride == Some(id);
        if self.cats().any(rides) {
            self.lift = Some(Lift::Ridden);
            return None;
        }
        let cabin = self.cable.take(id)?;
        self.unload(&cabin, false);
        let paid = u32::from(!self.is_cradle());
        let dropped = !self.hand_over(Stack::new(Item::GONDOLA, paid));
        self.hear(Sound::Pickup, -10.0, 1.1);
        Some(Taken {
            count: 1,
            item: Item::GONDOLA,
            lens: false,
            dropped,
        })
    }
}
