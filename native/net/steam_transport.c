#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include "lua.h"
#include "lauxlib.h"

/* Flat Steamworks exports from the SDK already loaded by the game. */
typedef uint64_t SteamId;
typedef uint64_t SteamCall;
typedef struct { int type, count; uint32_t data[32]; } Identity;
typedef struct { void *data; int size; uint32_t connection; Identity sender; } Message;
typedef struct { int result; SteamId lobby; } LobbyCreated;
typedef struct { SteamId lobby; uint32_t permissions; bool locked; uint32_t response; } LobbyEntered;

_Static_assert(sizeof(Identity) == 136 && offsetof(Message, sender) == 16, "Steam networking ABI");
_Static_assert(sizeof(LobbyCreated) == 16 && sizeof(LobbyEntered) == 24, "Windows Steam callback ABI");

enum { InvisibleLobby = 3, ResultOK = 1, ChatRoomSuccess = 1, Reliable = 8, NoNagle = 1,
       LobbyCreatedCallback = 513, LobbyEnteredCallback = 504, Channel = 7431, MaxFrame = 16416 };

#define STEAM_FUNCTIONS(X) \
    X(int, activeUser, (void), GetHSteamUser) \
    X(void *, matchmaking, (void), SteamMatchmaking_v009) \
    X(void *, utils, (void), SteamUtils_v010) \
    X(void *, networking, (void), SteamNetworkingMessages_SteamAPI_v002) \
    X(SteamCall, create, (void *, int, int), ISteamMatchmaking_CreateLobby) \
    X(SteamCall, join, (void *, SteamId), ISteamMatchmaking_JoinLobby) \
    X(void, leave, (void *, SteamId), ISteamMatchmaking_LeaveLobby) \
    X(SteamId, owner, (void *, SteamId), ISteamMatchmaking_GetLobbyOwner) \
    X(int, memberCount, (void *, SteamId), ISteamMatchmaking_GetNumLobbyMembers) \
    X(SteamId, member, (void *, SteamId, int), ISteamMatchmaking_GetLobbyMemberByIndex) \
    X(bool, joinable, (void *, SteamId, bool), ISteamMatchmaking_SetLobbyJoinable) \
    X(bool, completed, (void *, SteamCall, bool *), ISteamUtils_IsAPICallCompleted) \
    X(bool, result, (void *, SteamCall, void *, int, int, bool *), ISteamUtils_GetAPICallResult) \
    X(void, setIdentity, (Identity *, SteamId), SteamNetworkingIdentity_SetSteamID64) \
    X(SteamId, getIdentity, (const Identity *), SteamNetworkingIdentity_GetSteamID64) \
    X(bool, accept, (void *, const Identity *), ISteamNetworkingMessages_AcceptSessionWithUser) \
    X(bool, close, (void *, const Identity *, int), ISteamNetworkingMessages_CloseChannelWithUser) \
    X(int, send, (void *, const Identity *, const void *, uint32_t, int, int), ISteamNetworkingMessages_SendMessageToUser) \
    X(int, receive, (void *, int, Message **, int), ISteamNetworkingMessages_ReceiveMessagesOnChannel) \
    X(void, release, (Message *), SteamNetworkingMessage_t_Release)

#define DECLARE(type, field, args, export) typedef type (__cdecl *steam_##field) args;
STEAM_FUNCTIONS(DECLARE)
#undef DECLARE
#define FIELD(type, field, args, export) steam_##field field;
static struct { STEAM_FUNCTIONS(FIELD) } api;
#undef FIELD

static bool load_steam(void) {
    static bool loaded;
    if (loaded) return true;
    HMODULE module = GetModuleHandleW(L"steam_api64.dll");
    if (!module) return false;
#define LOAD(type, field, args, export) \
    api.field = (steam_##field)GetProcAddress(module, "SteamAPI_" #export); \
    if (!api.field) return false;
    STEAM_FUNCTIONS(LOAD)
#undef LOAD
    loaded = true;
    return true;
}

static SteamId check_id(lua_State *L, int index) {
    lua_Integer id = luaL_checkinteger(L, index);
    luaL_argcheck(L, id > 0, index, "invalid Steam ID");
    return (SteamId)id;
}

static int create_lobby(lua_State *L) {
    lua_Integer size = luaL_checkinteger(L, 1);
    luaL_argcheck(L, size >= 2 && size <= 4, 1, "invalid lobby size");
    SteamCall call = api.create(api.matchmaking(), InvisibleLobby, (int)size);
    if (!call) return 0;
    lua_pushinteger(L, (lua_Integer)call);
    return 1;
}

static int join_lobby(lua_State *L) {
    SteamCall call = api.join(api.matchmaking(), check_id(L, 1));
    if (!call) return 0;
    lua_pushinteger(L, (lua_Integer)call);
    return 1;
}

static int poll_lobby(lua_State *L) {
    SteamCall call = (SteamCall)luaL_checkinteger(L, 1);
    bool creation = lua_toboolean(L, 2);
    bool failed = false;
    void *utils = api.utils();
    if (!api.completed(utils, call, &failed) && !failed) return 0;

    SteamId lobby = 0;
    int status = 0;
    if (creation && !failed) {
        LobbyCreated result = {0};
        if (api.result(utils, call, &result, sizeof result, LobbyCreatedCallback, &failed) && !failed) {
            status = result.result;
            if (status == ResultOK) lobby = result.lobby;
        }
    } else if (!failed) {
        LobbyEntered result = {0};
        if (api.result(utils, call, &result, sizeof result, LobbyEnteredCallback, &failed) && !failed) {
            status = result.response;
            if (status == ChatRoomSuccess) lobby = result.lobby;
        }
    }
    if (lobby) lua_pushinteger(L, (lua_Integer)lobby);
    else lua_pushboolean(L, 0);
    lua_pushinteger(L, status);
    return 2;
}

static int lobby_members(lua_State *L) {
    void *matchmaking = api.matchmaking();
    SteamId lobby = check_id(L, 1);
    SteamId owner = api.owner(matchmaking, lobby);
    if (!owner) return 0;
    int count = api.memberCount(matchmaking, lobby);
    if (count < 1 || count > 4) return 0;
    lua_pushinteger(L, (lua_Integer)owner);
    lua_createtable(L, count, 0);
    for (int index = 0; index < count; index++) {
        lua_pushinteger(L, (lua_Integer)api.member(matchmaking, lobby, index));
        lua_rawseti(L, -2, index + 1);
    }
    return 2;
}

static int leave_lobby(lua_State *L) {
    api.leave(api.matchmaking(), check_id(L, 1));
    return 0;
}

static int set_joinable(lua_State *L) {
    lua_pushboolean(L, api.joinable(api.matchmaking(), check_id(L, 1), lua_toboolean(L, 2)));
    return 1;
}

static Identity peer_identity(lua_State *L) {
    Identity peer = {0};
    api.setIdentity(&peer, check_id(L, 1));
    return peer;
}

static int accept_peer(lua_State *L) {
    Identity peer = peer_identity(L);
    api.accept(api.networking(), &peer);
    return 0;
}

static int close_peer(lua_State *L) {
    Identity peer = peer_identity(L);
    api.close(api.networking(), &peer, Channel);
    return 0;
}

static int send_peer(lua_State *L) {
    Identity peer = peer_identity(L);
    size_t size;
    const char *data = luaL_checklstring(L, 2, &size);
    luaL_argcheck(L, size > 0 && size <= MaxFrame, 2, "invalid Steam message length");
    // The last packet of an action/response can flush without changing reliable ordering.
    int flags = Reliable | (lua_toboolean(L, 3) ? NoNagle : 0);
    int result = api.send(api.networking(), &peer, data, (uint32_t)size, flags, Channel);
    lua_pushboolean(L, result == ResultOK);
    return 1;
}

static int receive_peer(lua_State *L) {
    Message *message = NULL;
    if (api.receive(api.networking(), Channel, &message, 1) != 1) return 0;
    SteamId sender = api.getIdentity(&message->sender);
    bool valid = sender && message->size > 0 && message->size <= MaxFrame;
    if (valid) {
        lua_pushinteger(L, (lua_Integer)sender);
        lua_pushlstring(L, message->data, message->size);
    }
    api.release(message);
    return valid ? 2 : 0;
}

static int copy_room_code(lua_State *L) {
    size_t size;
    const char *code = luaL_checklstring(L, 1, &size);
    if (!size || size > 96 || strspn(code, "0123456789ABCDEFabcdef-") != size) return 0;
    HWND window = GetActiveWindow();
    if (!window || !OpenClipboard(window)) return 0;
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, (size + 1) * sizeof(wchar_t));
    bool copied = false;
    if (memory) {
        wchar_t *buffer = GlobalLock(memory);
        if (buffer) {
            for (size_t i = 0; i <= size; i++) buffer[i] = (unsigned char)code[i];
            GlobalUnlock(memory);
            copied = EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, memory) != NULL;
        }
        if (!copied) GlobalFree(memory);
    }
    CloseClipboard();
    lua_pushboolean(L, copied);
    return 1;
}

extern bool poll_steam_invite(HMODULE steam, char *out);

static int poll_invite(lua_State *L) {
    if (!load_steam() || !api.activeUser()) return 0;
    char connect[256];
    if (!poll_steam_invite(GetModuleHandleW(L"steam_api64.dll"), connect)) return 0;
    lua_pushstring(L, connect);
    return 1;
}

static int show_invite(lua_State *L) {
    typedef void *(__cdecl *Friends)(void);
    typedef bool (__cdecl *OverlayEnabled)(void *);
    typedef void (__cdecl *InviteDialog)(void *, const char *);
    size_t size;
    const char *connect = luaL_checklstring(L, 1, &size);
    if (size <= 14 || size >= 256 || strncmp(connect, "+phantom_join ", 14) ||
        strspn(connect + 14, "0123456789abcdefABCDEF-") != size - 14) return 0;
    HMODULE steam = GetModuleHandleW(L"steam_api64.dll");
    if (!steam || !api.activeUser()) return 0;
    Friends friends = (Friends)GetProcAddress(steam, "SteamAPI_SteamFriends_v018");
    OverlayEnabled enabled = (OverlayEnabled)GetProcAddress(steam, "SteamAPI_ISteamUtils_IsOverlayEnabled");
    InviteDialog invite = (InviteDialog)GetProcAddress(steam, "SteamAPI_ISteamFriends_ActivateGameOverlayInviteDialogConnectString");
    void *instance = friends ? friends() : NULL;
    void *utils = api.utils();
    if (!instance || !enabled || !utils || !enabled(utils) || !invite) return 0;
    invite(instance, connect);
    lua_pushboolean(L, true);
    return 1;
}

static int open_steam(lua_State *L) {
    if (!load_steam() || !api.activeUser() || !api.matchmaking() || !api.utils() || !api.networking()) return 0;
    static const luaL_Reg methods[] = {
        {"host", create_lobby}, {"join", join_lobby}, {"pollLobby", poll_lobby}, {"members", lobby_members},
        {"leave", leave_lobby}, {"joinable", set_joinable}, {"accept", accept_peer}, {"close", close_peer},
        {"send", send_peer}, {"receive", receive_peer}, {"copyCode", copy_room_code},
        {"invite", show_invite}, {NULL, NULL}
    };
    lua_newtable(L);
    luaL_setfuncs(L, methods, 0);
    return 1;
}

void register_steam_transport(lua_State *L) {
    lua_pushcfunction(L, poll_invite);
    lua_setfield(L, -2, "pollSteamInvite");
    lua_pushcfunction(L, open_steam);
    lua_setfield(L, -2, "steamTransport");
    lua_pushcfunction(L, copy_room_code);
    lua_setfield(L, -2, "copyRoomCode");
}
