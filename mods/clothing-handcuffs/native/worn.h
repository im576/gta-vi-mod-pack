// Reads the list of pieces a person wears out of the game's memory (build 1.0.2.1).
// `Read` is bool(uint64_t address, void* out, size_t size) and returns false when the memory
// can't be read, so the layout can be tested without the game.
//
// Layout from Kerosene's metaped.cpp (MIT, see LICENSE-kerosene.txt).
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace worn {

inline constexpr uint32_t kMaxPieces = 512;

struct Piece {
    uint32_t item = 0;
    uint32_t category = 0;
    uint8_t key[12] = {};
    bool has_key = false;
};

// Calls visit(piece) for each one. False when the list isn't the expected shape.
template <typename Read, typename Visit>
bool each(uint64_t meta, Read read, Visit visit)
{
    uint32_t count = 0;
    if (!read(meta + 0x160, &count, sizeof count) || count > kMaxPieces)
        return false;
    for (uint32_t i = 0; i < count; ++i) {
        uint64_t block = 0;
        uint64_t entry[2] = {}; // definition, record
        Piece piece;
        if (!read(meta + 0x168 + uint64_t(i / 3) * 8, &block, sizeof block) || !block ||
            !read(block + uint64_t(i % 3) * 0x28, entry, sizeof entry))
            return false;
        if (!entry[0])
            continue;
        if (!read(entry[0] + 0x50, &piece.item, 4) || !read(entry[0] + 0x54, &piece.category, 4))
            return false;
        // The look key: 12 bytes that start with the item and end in FF.
        for (uint64_t at = 0; entry[1] && at <= 0x20 && !piece.has_key; at += 4) {
            uint8_t key[12];
            if (read(entry[1] + at, key, sizeof key) && std::memcmp(key, &piece.item, 4) == 0 && key[11] == 0xFF) {
                std::memcpy(piece.key, key, sizeof key);
                piece.has_key = true;
            }
        }
        visit(piece);
    }
    return true;
}

// Body parts under the clothes. Removing one would leave a hole, whoever asks.
inline bool is_body(uint32_t category)
{
    switch (category) {
    case 0x34596CE1: // basetops
    case 0x4E347DC1: // basebottoms
    case 0x3817131D: // bodyuppers
    case 0x44925BFD: // bodylowers
    case 0xAC82AD6B: // fullbody
    case 0x378AD10C: // heads
    case 0xEA24B45E: // eyes
    case 0x864B03AE: // hair
    case 0x44D2709F: // beard
        return true;
    default:
        return false;
    }
}

// The text of a string field in a flat JSON object VISE wrote. Our fields need no escapes.
inline std::optional<std::string_view> field(std::string_view json, std::string_view name)
{
    std::string quoted = "\"";
    quoted.append(name).append("\"");
    size_t at = json.find(quoted);
    if (at == std::string_view::npos)
        return std::nullopt;
    at = json.find_first_not_of(" \t\r\n", at + quoted.size());
    if (at == std::string_view::npos || json[at] != ':')
        return std::nullopt;
    at = json.find_first_not_of(" \t\r\n", at + 1);
    if (at == std::string_view::npos || json[at] != '"')
        return std::nullopt;
    const size_t end = json.find('"', at + 1);
    if (end == std::string_view::npos)
        return std::nullopt;
    return json.substr(at + 1, end - at - 1);
}

inline int digit(char c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'A' && c <= 'F')
        return c - 'A' + 10;
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    return -1;
}

// Exactly `size` bytes of hex, in memory order.
inline bool parse_bytes(std::string_view hex, uint8_t* out, size_t size)
{
    if (hex.size() != size * 2)
        return false;
    for (size_t i = 0; i < size; ++i) {
        const int high = digit(hex[i * 2]), low = digit(hex[i * 2 + 1]);
        if (high < 0 || low < 0)
            return false;
        out[i] = uint8_t(high * 16 + low);
    }
    return true;
}

// A hash written as 8 hex digits, high digit first.
inline bool parse_hash(std::string_view hex, uint32_t* out)
{
    uint8_t bytes[4];
    if (!parse_bytes(hex, bytes, sizeof bytes))
        return false;
    *out = uint32_t(bytes[0]) << 24 | uint32_t(bytes[1]) << 16 | uint32_t(bytes[2]) << 8 | bytes[3];
    return true;
}

// "ITEM CATEGORY;" for each piece to take, as ch_body.luau writes it. False when any of it is
// malformed, empty or part of the body: then nothing at all is taken.
inline bool parse_items(std::string_view text, std::vector<Piece>& out)
{
    constexpr size_t size = 18; // two hashes, a space and a semicolon
    if (text.empty() || text.size() % size || text.size() / size > kMaxPieces)
        return false;
    for (; !text.empty(); text.remove_prefix(size)) {
        Piece piece;
        if (text[8] != ' ' || text[17] != ';' || !parse_hash(text.substr(0, 8), &piece.item) ||
            !parse_hash(text.substr(9, 8), &piece.category) || !piece.item || is_body(piece.category))
            return false;
        out.push_back(piece);
    }
    return true;
}

inline void append_byte(std::string& text, uint8_t value)
{
    constexpr char digits[] = "0123456789ABCDEF";
    text += digits[value >> 4];
    text += digits[value & 15];
}

inline void append_hash(std::string& text, uint32_t value)
{
    for (int shift = 24; shift >= 0; shift -= 8)
        append_byte(text, uint8_t(value >> shift));
}

// "ITEM CATEGORY KEY;", as ch_body.luau reads it.
inline void append_piece(std::string& text, const Piece& piece)
{
    append_hash(text, piece.item);
    text += ' ';
    append_hash(text, piece.category);
    text += ' ';
    if (piece.has_key)
        for (const uint8_t byte : piece.key)
            append_byte(text, byte);
    else
        text += '-';
    text += ';';
}

} // namespace worn
