// include/strata/program/qwen_forms.hpp - what the Qwen family shares at the text level: the qwen35 pre-tokenizer.
// (Trimmed port of basalt's qwen_forms.hpp; the tool-call form and token names stay in this engine's own code.)
#pragma once

#include <cstddef>
#include <vector>

namespace strata::program::tokenizer {
/// The qwen35 pre-tokenizer: `ends` gets where each piece of the text ends.
void pretok_qwen35(const char* text, size_t size, std::vector<size_t>& ends);
}  // namespace strata::program::tokenizer