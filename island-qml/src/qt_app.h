#pragma once

#include <cstdint>
#include "rust/cxx.h"

class QQmlApplicationEngine;

namespace monolith {

bool create_qapplication();
int32_t exec_qapplication();
void exit_qapplication(int32_t code);
void destroy_qapplication();
bool register_font_bytes(rust::Slice<const uint8_t> data);

bool set_clipboard_text(rust::Str text);
bool is_gui_thread();
rust::String current_thread_id_str();

bool attach_root_window(QQmlApplicationEngine &engine);
rust::String primary_screen_geometry(int32_t x, int32_t y);
bool multiple_screens();
void show_root_window();
void configure_window_placement(int32_t x, int32_t y, int32_t w, int32_t h, bool centered_top, rust::Str output);
void apply_mask_and_blur(rust::Slice<const int32_t> input_flat, rust::Slice<const int32_t> blur_flat);
void set_focus_mode(int32_t mode);
void note_shell_still(bool still);

void create_system_tray(rust::Slice<const uint8_t> icon_png, bool autostart_on);
void update_system_tray(bool dnd, bool game_mode, bool autostart_on, rust::Str tooltip);
void destroy_system_tray();

rust::String read_window_debug_info(int32_t corner_x, int32_t corner_y, int32_t center_x, int32_t center_y);
bool grab_window_png(rust::Str path);
rust::Vec<int64_t> get_frame_timestamps_ns();
void clear_frame_timestamps();
rust::String get_press_positions();
void clear_press_positions();
void release_memory_caches();

} // namespace monolith
