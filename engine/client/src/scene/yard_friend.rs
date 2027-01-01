//! Пушок-сосед на крыльце Большого дерева (YardNeighbour._draw).
use super::{folk, Scene};
use mur_glitch_core::{
    beast::Beast,
    canvas::{Canvas, Rect},
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    hero,
    math::Vec2,
    nap, shadow,
    terrain::Biome,
    worker,
    world::{Mark, Speech, Spell},
    yard::{Neighbour, NAME},
    yard_sign,
};

const REACH: Rect = Rect::new(-150., -130., 300., 150.);

/// Низ метки над головой. Имя занимает ещё одну строку.
fn top(friend: &Neighbour) -> i32 {
    if friend.show_name {
        -36
    } else {
        -26
    }
}

impl Scene {
    fn neighbour_in_frame(&self, frame: Rect) -> bool {
        !self.world.hero.indoors
            && REACH.moved(self.world.neighbour.pos).intersects(frame)
            && yard_sign::visible(&self.world)
    }

    pub(super) fn draw_neighbour(&self, sketch: &mut Canvas, frame: Rect) {
        if !self.neighbour_in_frame(frame) {
            return;
        }
        let friend = &self.world.neighbour;
        let biome = self.world.land.biome;
        // Village.NEIGHBOUR_NPC: [11, 4, 0, 3]. В Грибном лесу у жителей шляпки.
        let look = Look(if biome == Biome::Mushroom {
            0x344b
        } else {
            0x304b
        });
        let mut pose = folk::pose(friend.facing, 0., friend.breath);
        let outfit = Outfit::of(biome);
        if let Some(spell) = friend.spell {
            // Даже задремав, Пушок в чарах мигает стоящим котиком с открытыми глазами.
            self.draw_spell(sketch, spell, look, friend.pos, &pose, &outfit);
            // Имя, «z Z» и метка остаются над крыльцом, когда мячик подпрыгивает.
            sketch.move_to(friend.pos);
        } else {
            if !friend.awake {
                pose.stance = Stance::Sled;
            }
            sketch.move_to(friend.pos);
            worker::shadow(sketch);
            cat::draw(sketch, look, &pose, &Mood::default(), &outfit);
            if !friend.awake {
                nap::draw_lids(sketch, look, &pose, true);
            }
        }
        if friend.show_name {
            folk::draw_name(sketch, &self.lang.shout(self.lang.text(NAME)));
        }
        let mut low = top(friend);
        if !friend.awake {
            zzz(sketch, Vec2::new(6., f64::from(low + 2)), friend.breath);
            low -= 8;
        }
        if friend.say_t <= 0. && !self.sights.marker.is_empty() {
            let mark = if self.sights.marker == "?" {
                Mark::Ready
            } else {
                Mark::Asks
            };
            folk::draw_mark(sketch, mark, low, friend.breath);
        }
        sketch.move_to(Vec2::default());
    }

    /// Чары склянки на жителе. Тень у куклы есть и тогда, когда сквозь зверя виден котик.
    pub(super) fn draw_spell(
        &self,
        sketch: &mut Canvas,
        spell: Spell,
        look: Look,
        pos: Vec2,
        pose: &Pose,
        outfit: &Outfit,
    ) {
        let (beast, at) = Beast::enchanted(spell, pos, pose.facing, pose.walk, pose.breath);
        let grounded = at.y >= pos.y;
        let space = self.space();
        sketch.move_to(Vec2::default());
        if let Some(mut beast) = beast {
            beast.calm = self.less_glitch;
            beast.draw_shadow(sketch, &space, at, grounded);
            beast.draw(sketch, at, look);
        } else {
            // У мышки середина ниже, но лапы там же. В прыжке тень ищет землю под мячиком.
            let center = if grounded { pos } else { at };
            let feet = center.offset(0., hero::SIZE.y() * 0.5);
            shadow::draw(sketch, &space, feet, grounded, shadow::CAT);
            sketch.move_to(at);
            cat::draw(sketch, look, pose, &Mood::default(), outfit);
        }
    }

    /// Облачко остаётся светлым и ночью, как у жителей Мурграда.
    pub(super) fn draw_neighbour_speech(&self, sketch: &mut Canvas, frame: Rect) {
        let friend = &self.world.neighbour;
        if friend.say_t <= 0. || !self.neighbour_in_frame(frame) {
            return;
        }
        let speech = Speech {
            text: friend.say.clone(),
            age: mur_glitch_core::yard::SAY_TIME - friend.say_t,
            left: friend.say_t,
        };
        // Пушок говорит на языке игрока и его кнопками, как жители.
        let words = self.tell(&friend.say);
        let bubble = folk::Bubble::told(&speech, &words, 26, top(friend) - 2, self.lang);
        // Крыльцо высоко: с земли облачко видно только под верхними плашками.
        let (at, bubble, room) = self.unveiled((friend.pos, bubble, frame));
        sketch.move_to(at);
        bubble.draw(sketch, at, room);
        sketch.move_to(Vec2::default());
    }
}

/// Обе буквы у Пушка справа, куда бы он ни смотрел.
fn zzz(sketch: &mut Canvas, at: Vec2, breath: f64) {
    let time = breath * 0.5 % 2.;
    let ink = Rgba::rgb(0.88, 0.92, 1.);
    nap::draw_letter(sketch, at.offset(0., -time * 4.), 4, ink);
    nap::draw_letter(
        sketch,
        at.offset(6., -9. - time * 4.),
        5,
        ink.alpha(1. - time * 0.35),
    );
}
