// Clothing & Handcuffs native plugin (Windows x64 .asi, loaded by VISE beside the Luau scripts).
// Answers two events from ch_body.luau: what a person wears, and take pieces off.
// The game has no script native for either, so this calls the game's own functions. It only
// does so on build 1.0.2.1, after checking that each function starts with the expected bytes.
//
// Addresses from Kerosene's metaped.cpp (MIT, see LICENSE-kerosene.txt).
#include <vise.hpp>

#include <windows.h>

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

#include "worn.h"

namespace {

constexpr uint32_t kTimestamp = 0x6AF783D4;
constexpr uint64_t kImageSize = 0x0B06D000;

constexpr uint64_t kResolveRva = 0x0526E340; // CPed* from a 16-byte entity reference
constexpr uint8_t kResolveSig[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8};
constexpr uint64_t kMetaRva = 0x00FE83B0; // what an ECS handle wears
constexpr uint8_t kMetaSig[] = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x06, 0x00};
constexpr uint64_t kRemoveRva = 0x019E50C0; // RemoveMetaPedItem(ecs, item, 0)
constexpr uint8_t kRemoveSig[] = {0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28,
                                  0x44, 0x89, 0xC3, 0x89, 0xD6, 0x89, 0xCD, 0xE8};
constexpr uint64_t kPedEcs = 0x9C;

using ResolveFn = uint64_t (*)(const void*);
using MetaFn = uint64_t (*)(uint32_t);
using RemoveFn = void (*)(uint32_t, uint32_t, uint32_t);

vise::Host session(nullptr);
vise_handle_t worn_event{};
vise_handle_t remove_event{};
uint64_t base = 0;

// Set around every game call. VISE catches a fault in a callback and carries on; the flag is
// then still set, and the plugin stays switched off instead of faulting again.
bool in_game_call = false;

bool read_memory(uint64_t address, void* out, size_t size)
{
    SIZE_T got = 0;
    return address >= 0x10000 &&
           ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void*>(address), out, size, &got) &&
           got == size;
}

template <size_t N>
bool starts_with(uint64_t rva, const uint8_t (&expected)[N])
{
    uint8_t bytes[N];
    return read_memory(base + rva, bytes, N) && std::memcmp(bytes, expected, N) == 0;
}

struct Person {
    uint32_t ecs = 0;
    uint64_t meta = 0;
};

// nullptr on success, otherwise why not.
const char* find_person(std::string_view json, Person& person)
{
    if (in_game_call)
        return "switched off after a fault";
    alignas(16) uint8_t ref[16];
    const auto ped = worn::field(json, "ped");
    if (!ped || !worn::parse_bytes(*ped, ref, sizeof ref))
        return "bad request";
    in_game_call = true;
    const uint64_t entity = reinterpret_cast<ResolveFn>(base + kResolveRva)(ref);
    in_game_call = false;
    if (!entity || !read_memory(entity + kPedEcs, &person.ecs, sizeof person.ecs))
        return "the person is gone";
    in_game_call = true;
    person.meta = reinterpret_cast<MetaFn>(base + kMetaRva)(person.ecs);
    in_game_call = false;
    return person.meta ? nullptr : "the person has no clothes to read";
}

void reply(std::string_view json, const char* why, std::string_view pieces = {})
{
    const auto id = worn::field(json, "id");
    if (!id)
        return;
    std::string text = "{\"id\":\"";
    text.append(*id).append("\",\"ok\":").append(why ? "false" : "true");
    if (why)
        text.append(",\"why\":\"").append(why).append("\"");
    else
        text.append(",\"pieces\":\"").append(pieces).append("\"");
    text += '}';
    session.emit_event("clothing_handcuffs:reply", text);
}

void VISE_CALL on_worn(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view json = vise::view(payload);
    Person person;
    std::string pieces;
    const char* why = find_person(json, person);
    if (!why && !worn::each(person.meta, read_memory, [&](const worn::Piece& p) { worn::append_piece(pieces, p); }))
        why = "the clothes list is unreadable";
    reply(json, why, pieces);
}

void VISE_CALL on_remove(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view json = vise::view(payload);
    const auto text = worn::field(json, "items");
    std::vector<worn::Piece> items;
    if (!text || !worn::parse_items(*text, items))
        return reply(json, "bad request");
    Person person;
    if (const char* why = find_person(json, person))
        return reply(json, why);
    std::vector<worn::Piece> wearing;
    if (!worn::each(person.meta, read_memory, [&](const worn::Piece& p) { wearing.push_back(p); }))
        return reply(json, "the clothes list is unreadable");
    for (const worn::Piece& item : items)
        if (std::none_of(wearing.begin(), wearing.end(), [&](const worn::Piece& p) {
                return p.item == item.item && p.category == item.category;
            }))
            return reply(json, "not wearing it");
    in_game_call = true;
    for (const worn::Piece& item : items)
        reinterpret_cast<RemoveFn>(base + kRemoveRva)(person.ecs, item.item, 0);
    in_game_call = false;
    reply(json, nullptr);
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto status = api.check(); status != VISE_OK)
        return status;
    if (session)
        return VISE_ERR_ALREADY_REGISTERED;
    if (!host->unsubscribe_event || !api.has_events())
        return VISE_ERR_NOT_SUPPORTED;
    if (const auto status = vise::fill_info(info, "Clothing & Handcuffs", "0.3.0", "Local development");
        status != VISE_OK)
        return status;

    vise_target_image_info_v1 image{};
    if (const auto status = api.target_image(&image); status != VISE_OK)
        return status;
    base = image.base_address;
    if (image.coff_timestamp != kTimestamp || image.image_size != kImageSize ||
        !starts_with(kResolveRva, kResolveSig) || !starts_with(kMetaRva, kMetaSig) ||
        !starts_with(kRemoveRva, kRemoveSig)) {
        api.log(VISE_LOG_ERROR, "Clothing & Handcuffs: made for game build 1.0.2.1, so clothing is switched off");
        return VISE_ERR_NOT_SUPPORTED;
    }

    if (const auto status = api.subscribe_event("clothing_handcuffs:worn", on_worn, nullptr, &worn_event);
        status != VISE_OK)
        return status;
    if (const auto status = api.subscribe_event("clothing_handcuffs:remove", on_remove, nullptr, &remove_event);
        status != VISE_OK) {
        api.unsubscribe_event(worn_event);
        return status;
    }
    session = api;
    session.log(VISE_LOG_INFO, "Clothing & Handcuffs native plugin loaded");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (session.get() != host)
        return;
    session.unsubscribe_event(worn_event);
    session.unsubscribe_event(remove_event);
    session = vise::Host(nullptr);
}
