#pragma once

#include <cstdint>
#include "rust/cxx.h"

namespace monolith {

bool create_qapplication();
int32_t exec_qapplication();
void exit_qapplication(int32_t code);
void destroy_qapplication();
bool set_clipboard_text(rust::Str text);
rust::String current_thread_id_str();

} // namespace monolith
