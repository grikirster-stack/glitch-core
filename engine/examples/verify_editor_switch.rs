//! Сверка нажатий в мастерской по tools/editor_switch_reference.gd.
mod editor_switch;

fn main() {
    editor_switch::check("editor_switch", (47, 11, 7, 94));
}
