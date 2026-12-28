//! Сверка нажатий в мастерской по tools/editor_controls_reference.gd.
mod editor_switch;

fn main() {
    editor_switch::check("editor_controls", (69, 25, 10, 115));
}
