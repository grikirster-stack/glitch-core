//! Готовые панели и волокно в обзоре. Сверка с tools/editor_output_reference.gd.
mod editor_switch;

fn main() {
    editor_switch::check("editor_output", (12, 6, 2, 6));
}
