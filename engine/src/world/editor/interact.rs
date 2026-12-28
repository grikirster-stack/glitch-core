//! Player.edit_use: сбросить счёт, набрать воды, собрать лепестки или осмотреть фонарик.
use super::{center, GameWorld, Sound};
use crate::{
    catalog::balance::{
        BARREL_CAP, BARREL_PER_SHIFT, BARREL_SKY_CELLS, LIGHT_BUD_PETALS, LIGHT_BUD_RAINBOW_COLORS,
        LIGHT_THREAD_PETALS, LIGHT_THREAD_RAINBOW,
    },
    world::{Bud, Reply, Work, COLORS, RAINBOW},
};
use alloc::{format, string::String};

impl GameWorld {
    /// В обзоре игрок остаётся дома, а всё, что не влезло, падает возле самой постройки.
    pub fn editor_use_fixture(&mut self, i: usize, light_threads: u8) -> bool {
        if !self.is_workshop() {
            return false;
        }
        let Some(building) = self.buildings.get(i) else {
            return false;
        };
        let cell = building.cell;
        let at = center((cell.x, cell.y));
        match &building.work {
            Work::Goal(_) | Work::Hoop(_) => self.clear_score(i),
            Work::Barrel(barrel) => {
                let water = barrel.buckets();
                let open = barrel.open;
                let message = if matches!(self.draw_water(i, at), Reply::Switched(_)) {
                    format!(
                        "Ведро воды набрано. В бочке осталось: {} из {BARREL_CAP}.",
                        water - 1
                    )
                } else if water > 0 {
                    "Нужно пустое ведро: два медных слитка — и оно в рюкзаке.".into()
                } else if !open {
                    format!("Бочке нужно открытое небо: над ней {BARREL_SKY_CELLS} пустых клеток — тогда в неё попадёт дождь.")
                } else if self.rain() <= 0. {
                    "В этом краю дождя не бывает: бочка останется пустой. Воду сюда привозят вёдрами.".into()
                } else {
                    let often = if self.rain() > BARREL_PER_SHIFT {
                        "полдня"
                    } else {
                        "день"
                    };
                    format!("Бочка копит дождь: ведро воды — раз в {often}. Загляни позже с пустым ведром.")
                };
                self.said.push(message);
            }
            Work::Bud(bud) if bud.bloom == 0 => self.said.push(waiting(bud, building.broken)),
            Work::Bud(bud) => {
                let color = bud.bloom;
                if let Reply::Plucked(item, found) = self.pluck(i, at) {
                    let name = self.catalog.item_name(item).to_lowercase();
                    self.said.push(format!("Сорвано: {name} × {LIGHT_BUD_PETALS}. Цветок снова бутон: посвети — раскроется ещё раз."));
                    if let Some(count) = found {
                        let color = COLORS[usize::from(color)][0];
                        self.said.push(format!(
                            "В гербарии света новый цветок: {color}. Собрано {count} из 8."
                        ));
                    }
                    let have = self.bag.count_of(item);
                    if light_threads & (1 << (color - 1)) == 0 {
                        self.said.push(thread(color, have));
                    }
                    if found == Some(RAINBOW.into()) {
                        self.said.push("Гербарий света собран: все восемь цветков выросли у тебя! Держи салют в честь сада.".into());
                    }
                }
            }
            // Лапа пуста, даже когда в поясе выбран лепесток.
            Work::FlowerLamp(lamp) => {
                self.said.push(if building.broken {
                    "Фонарик помят после налёта. Почини камнем или хламом.".into()
                } else if lamp.petal == 0 {
                    "Фонарик-цветок пуст. Возьми в лапу лепесток цветка света и нажми E — засветится его цветом.".into()
                } else {
                    let name = COLORS[usize::from(lamp.petal)][0];
                    format!("Фонарик-цветок светит: {name}. Возьми в лапу другой лепесток и нажми E — сменишь цвет.")
                });
            }
            _ => return false,
        }
        self.hear(Sound::Pickup, -12., 1.2);
        true
    }
}

fn waiting(bud: &Bud, broken: bool) -> String {
    let pct = bud.percent();
    if broken {
        "Росток помят после налёта. Почини камнем или хламом.".into()
    } else if bud.lit != 0 {
        let color = COLORS[usize::from(bud.lit)][1];
        let hint = if bud.colors() >= LIGHT_BUD_RAINBOW_COLORS {
            "В бутоне три цвета — раскроется радужным!"
        } else if bud.colors() == LIGHT_BUD_RAINBOW_COLORS - 1 {
            "В бутоне уже два цвета — третий сделает цветок радужным."
        } else {
            "Луч погаснет — росток подождёт. Раскроется — позовёт."
        };
        format!("Росток света растёт под {color} лучом: {pct} %. {hint}")
    } else if bud.grow > 0. {
        format!("Темно: росток света ждёт луч и не вянет. Выросло {pct} %.")
    } else {
        "Росток света растёт только под лучом. Направь на него горелку или коллектор: какого цвета луч — такого будет цветок.".into()
    }
}

fn thread(color: u8, have: u32) -> String {
    let which = [
        "",
        "красную",
        "зелёную",
        "жёлтую",
        "синюю",
        "пурпурную",
        "голубую",
        "белую",
        "радужную",
    ][usize::from(color)];
    let need = if color == RAINBOW {
        LIGHT_THREAD_RAINBOW
    } else {
        LIGHT_THREAD_PETALS
    };
    if have >= need as u32 {
        format!("Лепестков хватает на {which} нитку света: возьми их в лапу и поставь, как блок.")
    } else {
        format!("На {which} нитку света: {have} из {need} лепестков.")
    }
}
