// tools/strata_tokenize.cpp - the C++ tokenizer on a corpus, for the parity check against tools/strata_tokenizer.py.
//
// The engine has no tokenizer of its own: the server tokenizes in Python and sends ids.  This tool and the
// library behind it are the port of basalt's byte-level BPE (include/strata/program/tokenizer.hpp), so the
// two can be compared id for id.
//
//   strata-tokenize <vocab.json> <merges.txt> <token_type.json> <corpus.bin>
//
// corpus.bin is a sequence of [u32 little-endian length][UTF-8 bytes]; one line of comma-separated ids per string.
#include "strata/program/qwen_forms.hpp"
#include "strata/program/tokenizer.hpp"

#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

static bool read_all(const char* path, std::string& out) {
    FILE* f = std::fopen(path, "rb");
    if (!f) return false;
    if (std::fseek(f, 0, SEEK_END) != 0) { std::fclose(f); return false; }
    const long n = std::ftell(f);
    if (n < 0) { std::fclose(f); return false; }
    std::fseek(f, 0, SEEK_SET);
    out.resize((size_t) n);
    const size_t got = n > 0 ? std::fread(&out[0], 1, (size_t) n, f) : 0;
    std::fclose(f);
    return got == (size_t) n;
}

int main(int argc, char** argv) {
    if (argc < 5) {
        std::fprintf(stderr,
                     "usage: strata-tokenize <vocab.json> <merges.txt> <token_type.json> <corpus.bin>\n"
                     "  corpus.bin: [u32 LE length][UTF-8 bytes] per string; one line of ids per string\n");
        return 2;
    }
    std::string vocab, merges, types, corpus;
    if (!read_all(argv[1], vocab) || !read_all(argv[2], merges) || !read_all(argv[3], types)) {
        std::fprintf(stderr, "strata-tokenize: cannot read the tokenizer tables\n");
        return 2;
    }
    strata::program::Tokenizer tok;
    tok.set_pretokenize(strata::program::tokenizer::pretok_qwen35);
    std::string err;
    if (!tok.load(vocab, merges, types, err)) {
        std::fprintf(stderr, "strata-tokenize: %s\n", err.c_str());
        return 2;
    }
    if (!read_all(argv[4], corpus)) {
        std::fprintf(stderr, "strata-tokenize: cannot read the corpus\n");
        return 2;
    }
    const bool parse_special = argc < 6 || std::string(argv[5]) != "0";
    size_t at = 0;
    while (at + 4 <= corpus.size()) {
        uint32_t n = (uint32_t) (unsigned char) corpus[at] |
                     ((uint32_t) (unsigned char) corpus[at + 1] << 8) |
                     ((uint32_t) (unsigned char) corpus[at + 2] << 16) |
                     ((uint32_t) (unsigned char) corpus[at + 3] << 24);
        at += 4;
        if (at + n > corpus.size()) break;
        const std::string text = corpus.substr(at, n);
        at += n;
        std::vector<int32_t> ids;
        if (!tok.encode(text, parse_special, {}, ids, err)) {
            std::printf("ERR %s\n", err.c_str());
            continue;
        }
        for (size_t i = 0; i < ids.size(); ++i) std::printf(i ? ",%d" : "%d", (int) ids[i]);
        std::printf("\n");
    }
    return 0;
}
