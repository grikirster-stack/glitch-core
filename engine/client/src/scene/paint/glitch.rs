//! Пиксельный вариант шейдера GlitchFx. Читаем цвета до сдвига, в том числе
//! когда два соседних блока ссылаются друг на друга. Хватает запаса в одну строку.

use super::{blend, bytes, Canvas};
use mur_glitch_core::{
    art::pal,
    catalog::Rgba,
    glitch::{Frame, DANGER},
};

fn ink(c: Rgba) -> u32 {
    let [r, g, b, _] = bytes(c);
    u32::from_be_bytes([255, r, g, b])
}

/// `dot` — сколько точек экрана Godot в точке холста.
pub(super) fn draw(canvas: &mut Canvas, fx: Frame, dot: f32) {
    if fx.calm {
        let color = ink(fx.tint());
        let share = (fx.alpha() * 256.).round() as i32;
        for y in 0..canvas.size.1 {
            for dot in canvas.row(y) {
                *dot = 0xff000000 | blend(*dot, color, share);
            }
        }
        return;
    }
    let seed = fx.seed as f32 * 0.731;
    // Те же коэффициенты и fract, что и у h(vec2) в shader_code.
    let hash = |x: f32, y: f32| {
        let v = (x * 12.9898 + y * 78.233 + seed).sin() * 43_758.547;
        v - v.floor()
    };
    let px = fx.px / dot;
    let (w, h) = canvas.size;
    let mut source = vec![0; w as usize];
    // UV проходит через середину точки кадра. Текстура за краем повторяет крайний цвет.
    // При дробном зуме переход между блоками задаёт floor(p / span) из шейдера.
    // Обратное умножение на точной границе может ошибиться на одну точку.
    let edge = |index: f32, span: f32| {
        let start = (index * span - 0.5).ceil() as i32;
        if (start as f32 + 0.5) / span < index {
            start + 1
        } else if (start as f32 - 0.5) / span >= index {
            start - 1
        } else {
            start
        }
    };
    let sample = |x: f32| (x.floor() as i32).clamp(0, w - 1) as usize;

    if fx.blocks > 0. {
        let side = 8. * px;
        let half = side / 2.;
        let block = |c: f32| (c / (8. * fx.px)).floor() as i32;
        let (cx, cy) = (block(fx.center.x), block(fx.center.y));
        let reach = (fx.radius / (8. * fx.px)).round() as i32;
        for by in cy - reach..=cy + reach {
            for iy in [0., 1.] {
                let top = by as f32 * 2. + iy;
                let rows = edge(top, half).max(0)..edge(top + 1., half).min(h);
                if rows.is_empty() {
                    continue;
                }
                let sy = (((top + 0.5) * half).floor() as i32).clamp(0, h - 1);
                source.copy_from_slice(canvas.row(sy));
                for bx in cx - reach..=cx + reach {
                    let (x, y) = (bx as f32, by as f32);
                    if hash(x, y) >= fx.strength * fx.blocks {
                        continue;
                    }
                    let shift = ((hash(x + 3.1, y + 3.1) * 3.).floor() - 1.) * side;
                    let tint = hash(x + 7.7, y + 7.7);
                    for ix in [0., 1.] {
                        let left = x * 2. + ix;
                        let dot = source[sample((left + 0.5) * half + shift)];
                        let color = if tint < 0.22 {
                            blend(dot, ink(DANGER), 141)
                        } else if tint < 0.44 {
                            blend(dot, ink(pal::BIO), 115)
                        } else {
                            dot
                        };
                        let start = edge(left, half);
                        canvas.rect(
                            start,
                            rows.start,
                            edge(left + 1., half) - start,
                            rows.end - rows.start,
                            color,
                        );
                    }
                }
            }
        }
    } else if fx.tear > 0. {
        let rh = 4. * px;
        let cy = (fx.center.y / (4. * fx.px)).floor();
        for row in 0..(h as f32 / rh).ceil() as i32 {
            let r = row as f32;
            if fx.radius > 0. && (r - cy).abs() * 4. * fx.px > fx.radius {
                continue;
            }
            if hash(r, 1.) >= fx.strength * fx.tear {
                continue;
            }
            let shift = ((hash(r, 2.) * 9.).floor() - 4.) * 2. * px;
            for y in edge(r, rh)..edge(r + 1., rh).min(h) {
                let line = canvas.row(y);
                source.copy_from_slice(line);
                for (x, dot) in line.iter_mut().enumerate() {
                    let x = x as f32 + 0.5 + shift;
                    *dot = 0xff000000
                        | (source[sample(x + px)] & 0xff0000)
                        | (source[sample(x)] & 0xff00)
                        | (source[sample(x - px)] & 0xff);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{super::ZOOM, *};
    use mur_glitch_core::{
        glitch::{Glitch, Kind, View},
        math::Vec2,
    };

    fn frame(kind: Kind, calm: bool, zoom: f32) -> Frame {
        let view = View {
            size: Vec2::new(114., 98.),
            origin: Vec2::new(57., 49.),
            zoom,
        };
        let mut fx = Glitch::new(4242);
        assert!(fx.fire(kind, Vec2::default(), 0., calm, view));
        fx.frame(view).unwrap()
    }

    #[test]
    fn sample_the_center_of_the_mosaic_at_fractional_zoom() {
        let mut src: Vec<_> = (0..57 * 49).map(|p| 0xff000000 | (p * 37)).collect();
        let original = src.clone();
        let fx = frame(Kind::RelayStart, false, 0.55);
        draw(&mut Canvas::new(&mut src, (57, 49)), fx, ZOOM as f32);
        // Центр источника в точности на стыке двух точек. Берётся правая.
        assert_eq!(src[11 * 57 + 27], original[11 * 57 + 30]);
        assert_ne!(src, original);
    }

    #[test]
    fn only_a_soft_solid_tint_reaches_the_frame_in_calm_mode() {
        let mut dots = vec![0xff404040; 57 * 49];
        draw(
            &mut Canvas::new(&mut dots, (57, 49)),
            frame(Kind::DoppelReveal, true, 2.),
            ZOOM as f32,
        );
        let expected = 0xff000000 | blend(0x404040, 0xf0306a, 36);
        assert!(dots.iter().all(|&dot| dot == expected));
    }

    #[test]
    fn torn_lines_split_channels_but_never_sample_an_adjacent_row() {
        let original: Vec<u32> = (0..49)
            .flat_map(|y| (0..57).map(move |x| 0xff000000 | y << 8 | x << 16 | x))
            .collect();
        let mut dots = original.clone();
        draw(
            &mut Canvas::new(&mut dots, (57, 49)),
            frame(Kind::DoppelStrike, false, 2.),
            ZOOM as f32,
        );
        assert_ne!(dots, original);
        for (old, new) in original.into_iter().zip(dots) {
            assert_eq!(old & 0xff00ff00, new & 0xff00ff00);
            if old != new {
                let red = (new >> 16) & 255;
                let blue = new & 255;
                assert!((blue == 0 || red == 56 || red == blue + 2) && blue <= red);
            }
        }
    }
}
