// The native plugin's list reader against made-up game memory. Runs on this Mac:
// clang++ -std=c++20 -fsanitize=address,undefined -I native tests/worn_test.cpp -o /tmp/worn_test && /tmp/worn_test
#include "worn.h"

#include <cstdio>
#include <cstdlib>
#include <map>
#include <vector>

#define CHECK(x) ((x) ? void() : (std::printf("FAILED line %d: %s\n", __LINE__, #x), std::exit(1)))

std::map<uint64_t, std::vector<uint8_t>> memory;

template <typename T>
void put(uint64_t region, size_t at, T value) { std::memcpy(memory[region].data() + at, &value, sizeof value); }

bool read(uint64_t address, void* out, size_t size)
{
    auto it = memory.upper_bound(address);
    if (it == memory.begin())
        return false;
    --it;
    const size_t at = address - it->first;
    if (at + size > it->second.size())
        return false;
    std::memcpy(out, it->second.data() + at, size);
    return true;
}

int main()
{
    constexpr uint64_t meta = 0x100000, blocks = 0x200000, defs = 0x300000, records = 0x400000;
    memory[meta].resize(0x200);
    memory[blocks].resize(0x400);
    memory[defs].resize(0x400);
    memory[records].resize(0x400);
    put<uint32_t>(meta, 0x160, 4); // four pieces, so a second block of three
    put<uint64_t>(meta, 0x168, blocks);
    put<uint64_t>(meta, 0x170, blocks + 0x200);
    for (uint32_t i = 0; i < 4; ++i) {
        const size_t entry = (i / 3) * 0x200 + (i % 3) * 0x28;
        put<uint64_t>(blocks, entry, defs + i * 0x100);
        put<uint64_t>(blocks, entry + 8, records + i * 0x100);
        put<uint32_t>(defs, i * 0x100 + 0x50, 0xA0000001 + i);
        put<uint32_t>(defs, i * 0x100 + 0x54, 0xC0000001 + i);
        if (i != 2) { // the third has no look key
            put<uint32_t>(records, i * 0x100 + 0x10, 0xA0000001 + i);
            put<uint32_t>(records, i * 0x100 + 0x14, 0x12345678);
            put<uint32_t>(records, i * 0x100 + 0x18, 0xFF000001);
        }
    }

    std::string text;
    const auto collect = [&](const worn::Piece& p) { worn::append_piece(text, p); };
    CHECK(worn::each(meta, read, collect));
    CHECK(text == "A0000001 C0000001 010000A078563412010000FF;"
                  "A0000002 C0000002 020000A078563412010000FF;"
                  "A0000003 C0000003 -;"
                  "A0000004 C0000004 040000A078563412010000FF;");

    put<uint32_t>(meta, 0x160, 513);
    CHECK(!worn::each(meta, read, collect)); // not a list
    put<uint32_t>(meta, 0x160, 7);
    CHECK(!worn::each(meta, read, collect)); // the third block is missing
    CHECK(!worn::each(0x900000, read, collect));

    const std::string_view json = R"({"item":"0A7953EE","ped":"0100000000000000000000000000000F","id":"77-1"})";
    uint32_t item = 0;
    uint8_t ref[16];
    CHECK(worn::field(json, "id") == "77-1");
    CHECK(!worn::field(json, "category"));
    CHECK(worn::parse_hash(*worn::field(json, "item"), &item) && item == 0x0A7953EE);
    CHECK(worn::parse_bytes(*worn::field(json, "ped"), ref, 16) && ref[0] == 1 && ref[15] == 0x0F);
    CHECK(!worn::parse_bytes("01", ref, 16));
    CHECK(!worn::parse_hash("0A7953EX", &item));
    CHECK(worn::is_body(0x34596CE1) && !worn::is_body(0xC0000001));

    std::vector<worn::Piece> items;
    CHECK(worn::parse_items("0A7953EE B82D0DBA;00000002 1B3E549C;", items));
    CHECK(items.size() == 2 && items[0].item == 0x0A7953EE && items[1].category == 0x1B3E549C);
    for (const char* bad : {"", "0A7953EE B82D0DBA", "0A7953EE-B82D0DBA;", "00000000 B82D0DBA;",
                            "00000002 1B3E549C;00000011 34596CE1;"}) { // the last takes part of the body
        std::vector<worn::Piece> none;
        CHECK(!worn::parse_items(bad, none));
    }
    std::puts("worn_test passed");
}
