#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <commctrl.h>
#include <windowsx.h>
#include <imm.h>
#pragma comment(lib, "imm32.lib")
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include "lua.h"
#include "lauxlib.h"

#define PEERS 3
#define FRAME 16384
#define BUFFER 65536
#define SOCKET_MT "PhantomToast.Connection"

typedef struct {
    SOCKET socket;
    int connecting;
    unsigned char input[BUFFER], output[BUFFER];
    int received, pending;
} Peer;

typedef struct {
    SOCKET listener;
    Peer peers[PEERS];
    unsigned cursor;
    int initialized;
} Connection;

static int result_error(lua_State *L, const char *message) {
    lua_pushnil(L);
    lua_pushstring(L, message);
    return 2;
}

static int socket_error(lua_State *L, const char *message) {
    int code = WSAGetLastError();
    lua_pushnil(L);
    lua_pushfstring(L, "%s (Winsock %d)", message, code);
    lua_pushinteger(L, code);
    return 3;
}

static int close_peer(Peer *peer) {
    if (peer->socket != INVALID_SOCKET) closesocket(peer->socket);
    peer->socket = INVALID_SOCKET;
    peer->connecting = 0;
    peer->received = 0;
    peer->pending = 0;
    return 0;
}

static Connection *get_connection(lua_State *L) {
    return luaL_checkudata(L, 1, SOCKET_MT);
}

static int reset(Connection *connection) {
    if (connection->listener != INVALID_SOCKET) closesocket(connection->listener);
    connection->listener = INVALID_SOCKET;
    for (int i = 0; i < PEERS; i++) close_peer(&connection->peers[i]);
    return 0;
}

static int close_connection(lua_State *L) {
    return reset(get_connection(L));
}

static int collect(lua_State *L) {
    Connection *connection = get_connection(L);
    reset(connection);
    if (connection->initialized) WSACleanup();
    connection->initialized = 0;
    return 0;
}

static int create_connection(lua_State *L) {
    WSADATA data;
    Connection *connection = lua_newuserdatauv(L, sizeof *connection, 0);
    memset(connection, 0, sizeof *connection);
    connection->listener = INVALID_SOCKET;
    for (int i = 0; i < PEERS; i++) connection->peers[i].socket = INVALID_SOCKET;
    luaL_setmetatable(L, SOCKET_MT);
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return result_error(L, "Winsock initialization failed");
    connection->initialized = 1;
    return 1;
}

static int socket_address(lua_State *L, struct sockaddr_in *address, int allow_automatic_port) {
    lua_Integer port = luaL_checkinteger(L, 3);
    const char *host = luaL_checkstring(L, 2);
    memset(address, 0, sizeof *address);
    address->sin_family = AF_INET;
    if ((port != 0 || !allow_automatic_port) && (port < 1024 || port > 65535)) return 0;
    if (inet_pton(AF_INET, host, &address->sin_addr) != 1) return 0;
    address->sin_port = htons((u_short)port);
    return 1;
}

static SOCKET new_tcp(void) {
    SOCKET value = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    u_long enabled = 1;
    if (value == INVALID_SOCKET) return value;
    if (ioctlsocket(value, FIONBIO, &enabled) == SOCKET_ERROR) {
        closesocket(value);
        return INVALID_SOCKET;
    }
    return value;
}

static int host_room(lua_State *L) {
    Connection *connection = get_connection(L);
    struct sockaddr_in address;
    if (!socket_address(L, &address, 1)) return result_error(L, "Invalid IPv4 address or port");
    reset(connection);
    connection->listener = new_tcp();
    if (connection->listener == INVALID_SOCKET) return socket_error(L, "Socket unavailable");
    BOOL exclusive = TRUE;
    setsockopt(connection->listener, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, (const char *)&exclusive, sizeof exclusive);
    int address_length = sizeof address;
    if (bind(connection->listener, (const struct sockaddr *)&address, sizeof address) ||
        listen(connection->listener, PEERS) ||
        getsockname(connection->listener, (struct sockaddr *)&address, &address_length)) {
        int result = socket_error(L, "Unable to open room");
        reset(connection);
        return result;
    }
    lua_pushinteger(L, ntohs(address.sin_port));
    return 1;
}

static int join_room(lua_State *L) {
    Connection *connection = get_connection(L);
    struct sockaddr_in address;
    if (!socket_address(L, &address, 0)) return result_error(L, "Invalid IPv4 address or port");
    reset(connection);
    Peer *peer = &connection->peers[0];
    peer->socket = new_tcp();
    if (peer->socket == INVALID_SOCKET) return socket_error(L, "Socket unavailable");
    if (connect(peer->socket, (const struct sockaddr *)&address, sizeof address) == SOCKET_ERROR &&
        WSAGetLastError() != WSAEWOULDBLOCK) {
        int result = socket_error(L, "Unable to connect");
        close_peer(peer);
        return result;
    }
    peer->connecting = 1;
    lua_pushboolean(L, 1);
    return 1;
}

static int event(lua_State *L, const char *type, int number) {
    lua_pushstring(L, type);
    lua_pushinteger(L, number + 1);
    return 2;
}

static int disconnected(lua_State *L, Peer *peer, int number) {
    close_peer(peer);
    return event(L, "closed", number);
}

static int drain(Peer *peer) {
    if (peer->pending == 0) return 1;
    int wrote = send(peer->socket, (char *)peer->output, peer->pending, 0);
    if (wrote == SOCKET_ERROR) return WSAGetLastError() == WSAEWOULDBLOCK;
    peer->pending -= wrote;
    memmove(peer->output, peer->output + wrote, peer->pending);
    return 1;
}

static int poll_room(lua_State *L) {
    Connection *connection = get_connection(L);
    if (connection->listener != INVALID_SOCKET) {
        SOCKET accepted = accept(connection->listener, NULL, NULL);
        if (accepted != INVALID_SOCKET) {
            u_long enabled = 1;
            if (ioctlsocket(accepted, FIONBIO, &enabled) == SOCKET_ERROR) {
                closesocket(accepted);
                return 0;
            }
            for (int i = 0; i < PEERS; i++) {
                Peer *peer = &connection->peers[i];
                if (peer->socket != INVALID_SOCKET) continue;
                peer->socket = accepted;
                return event(L, "accepted", i);
            }
            closesocket(accepted);
        }
    }
    for (int p = 0; p < PEERS; p++) {
        int index = (connection->cursor++ % PEERS);
        Peer *peer = &connection->peers[index];
        if (peer->socket == INVALID_SOCKET) continue;
        if (peer->connecting) {
            fd_set success, failure;
            struct timeval now = {0, 0};
            FD_ZERO(&success); FD_ZERO(&failure);
            FD_SET(peer->socket, &success); FD_SET(peer->socket, &failure);
            if (select(0, NULL, &success, &failure, &now) == SOCKET_ERROR || FD_ISSET(peer->socket, &failure))
                return disconnected(L, peer, index);
            if (!FD_ISSET(peer->socket, &success)) continue;
            peer->connecting = 0;
            return event(L, "connected", index);
        }
        if (!drain(peer)) return disconnected(L, peer, index);
        if (peer->received < BUFFER) {
            int length = recv(peer->socket, (char *)peer->input + peer->received, BUFFER - peer->received, 0);
            if (length == 0 || (length == SOCKET_ERROR && WSAGetLastError() != WSAEWOULDBLOCK))
                return disconnected(L, peer, index);
            if (length > 0) peer->received += length;
        }
        if (peer->received < 2) continue;
        int frame = (peer->input[0] << 8) | peer->input[1];
        if (frame < 1 || frame > FRAME) return disconnected(L, peer, index);
        if (peer->received < frame + 2) continue;
        event(L, "data", index);
        lua_pushlstring(L, (const char *)peer->input + 2, frame);
        peer->received -= frame + 2;
        memmove(peer->input, peer->input + frame + 2, peer->received);
        return 3;
    }
    return 0;
}

static int send_frame(lua_State *L) {
    Connection *connection = get_connection(L);
    lua_Integer number = luaL_checkinteger(L, 2);
    size_t length;
    const char *data = luaL_checklstring(L, 3, &length);
    if (number < 1 || number > PEERS || length == 0 || length > FRAME) return result_error(L, "Invalid frame");
    Peer *peer = &connection->peers[number - 1];
    if (peer->socket == INVALID_SOCKET || peer->connecting) return result_error(L, "Not connected");
    if (peer->pending + length + 2 > BUFFER) return result_error(L, "Send queue full");
    peer->output[peer->pending++] = (unsigned char)(length >> 8);
    peer->output[peer->pending++] = (unsigned char)length;
    memcpy(peer->output + peer->pending, data, length);
    peer->pending += (int)length;
    if (!drain(peer)) return result_error(L, "Send failed");
    lua_pushboolean(L, 1);
    return 1;
}

static int drop_peer(lua_State *L) {
    Connection *connection = get_connection(L);
    lua_Integer number = luaL_checkinteger(L, 2);
    if (number < 1 || number > PEERS) return result_error(L, "Invalid peer");
    close_peer(&connection->peers[number - 1]);
    return 0;
}

static HWND guarded_window;
static int suppress_release;
static int capture_clicks, captured_press, queued_click, capture_back, queued_escape, escape_down;
static int last_click_x, last_click_y;
static int queued_x, queued_y;
static ULONGLONG last_click_at;
static int room_code_input;
static WPARAM room_code_shortcut;
static int room_name_focus, composing;
// Only committed text for the focused in-game editor, never IME pre-edit keys.
static WCHAR name_text[96];
static unsigned name_count, ime_echo;
static void name_char(WCHAR c) {
    if (name_count < ARRAYSIZE(name_text) && (c == L'\b' || (c >= L' ' && c != 127)))
        name_text[name_count++] = c;
}

static void name_commit(HWND window) {
    HIMC context = ImmGetContext(window);
    if (!context) return;
    WCHAR result[96];
    LONG bytes = ImmGetCompositionStringW(context, GCS_RESULTSTR, NULL, 0);
    if (bytes > 0 && bytes <= (LONG)sizeof result &&
        ImmGetCompositionStringW(context, GCS_RESULTSTR, result, sizeof result) == bytes) {
        for (LONG i = 0; i < bytes / (LONG)sizeof(WCHAR); ++i) name_char(result[i]);
        ime_echo = bytes / sizeof(WCHAR);
    }
    ImmReleaseContext(window, context);
}

static int chat_ime_key(WPARAM key) {
    return key == VK_PROCESSKEY || key == VK_PACKET || key == VK_KANA ||
        key == VK_HANGUL || key == VK_JUNJA || key == VK_FINAL ||
        key == VK_HANJA || key == VK_CONVERT || key == VK_NONCONVERT ||
        key == VK_MODECHANGE || key == VK_IME_ON || key == VK_IME_OFF;
}

// The original menu uses WASD and other printable keys for navigation.
// Keep these key events out of the menu while Windows sends translated
// WM_CHAR/IME text to Slate. Keep editor shortcuts and navigation intact.
static int name_key(WPARAM key) {
    return room_name_focus && !composing && !(GetKeyState(VK_CONTROL) & 0x8000) &&
        !(GetKeyState(VK_MENU) & 0x8000) && (key == VK_SPACE ||
        (key >= '0' && key <= '9') || (key >= 'A' && key <= 'Z') ||
        (key >= VK_NUMPAD0 && key <= VK_NUMPAD9));
}

// The room-code editor is a Slate widget, but the original title menu still
// sees ordinary printable key messages on the native window. Consume those
// messages while letting WM_CHAR and IME composition reach Slate. Keep Backspace
// inside the focused widget too. The stock title menu treats VK_BACK as a
// page-navigation command, so letting its keydown through makes the room-code
// editor appear to edit while also moving the main page.
static int room_code_key(WPARAM key) {
    if (!room_code_input || chat_ime_key(key) ||
        (GetKeyState(VK_CONTROL) & 0x8000) || (GetKeyState(VK_MENU) & 0x8000)) return 0;
    return (key == VK_BACK || (key >= 0x20 && key <= 0x7e) ||
         (key >= VK_NUMPAD0 && key <= VK_NUMPAD9));
}

#include "chat_input.h"

static LRESULT CALLBACK single_click_window(HWND window, UINT message, WPARAM wparam, LPARAM lparam,
                                            UINT_PTR id, DWORD_PTR data) {
    (void)data;
    if (chat_window(window,message,wparam,lparam)) return 0;
    switch (message) {
    case WM_IME_STARTCOMPOSITION: composing = 1; ime_echo = 0; break;
    case WM_IME_COMPOSITION:
        if (room_name_focus && (lparam & GCS_RESULTSTR)) name_commit(window);
        break;
    case WM_IME_ENDCOMPOSITION: composing = ime_echo = 0; break;
    case WM_KEYDOWN:
        if (wparam == VK_ESCAPE && !composing && (capture_clicks || capture_back || escape_down)) {
            if (!(lparam & (1L << 30))) queued_escape = escape_down = 1;
            return 0;
        }
        if (name_key(wparam)) return 0;
        if (room_code_key(wparam)) return 0;
        if (room_code_input && (wparam == 'C' || wparam == 'V') &&
            (GetKeyState(VK_CONTROL) & 0x8000) && !(GetKeyState(VK_MENU) & 0x8000)) {
            if (!(lparam & (1L << 30))) room_code_shortcut = wparam;
            return 0;
        }
        break;
    case WM_KEYUP:
        if (name_key(wparam)) return 0;
        if (room_code_key(wparam)) return 0;
        if (wparam == VK_ESCAPE && escape_down) {
            escape_down = 0;
            return 0;
        }
        break;
    case WM_CHAR:
        if (escape_down && wparam == VK_ESCAPE) return 0;
        if (room_code_input && (wparam == 0x03 || wparam == 0x16)) return 0;
        if (room_name_focus) {
            if (ime_echo) --ime_echo;
            else if (!composing) name_char((WCHAR)wparam);
        }
        break;
    case WM_LBUTTONDBLCLK:
        if (!capture_clicks) break;
        suppress_release = 1;
        captured_press = 0;
        return 0;
    case WM_LBUTTONUP:
        if (suppress_release) {
            suppress_release = 0;
            return 0;
        }
        if (capture_clicks) {
            int x = GET_X_LPARAM(lparam), y = GET_Y_LPARAM(lparam);
            if (captured_press && abs(x - last_click_x) <= 12 && abs(y - last_click_y) <= 12) {
                queued_x = x;
                queued_y = y;
                queued_click = 1;
            }
            captured_press = 0;
            return 0;
        }
        break;
    case WM_LBUTTONDOWN: {
        if (!capture_clicks) break;
        ULONGLONG now = GetTickCount64();
        int x = GET_X_LPARAM(lparam), y = GET_Y_LPARAM(lparam);
        if (last_click_at && now - last_click_at < 275 &&
            x >= last_click_x - 12 && x <= last_click_x + 12 && y >= last_click_y - 12 && y <= last_click_y + 12) {
            suppress_release = 1;
            captured_press = 0;
            return 0;
        }
        suppress_release = 0;
        last_click_at = now;
        last_click_x = x;
        last_click_y = y;
        captured_press = 1;
        return 0;
    }
    case WM_KILLFOCUS:
    case WM_CANCELMODE:
        // Opening an IME candidate window can briefly move native focus or
        // send WM_CANCELMODE.  Keep the active chat composition alive until
        // Slate commits it.  Room-name cleanup remains unchanged when the
        // chat editor is not active.
        if (!chat_edit) {
            escape_down = 0;
            room_name_focus = composing = name_count = ime_echo = 0;
            captured_press = queued_click = queued_escape = 0;
            room_code_shortcut = 0;
        } else {
            escape_down = 0;
            captured_press = queued_click = queued_escape = 0;
            room_code_shortcut = 0;
        }
        break;
    case WM_NCDESTROY:
        capture_back = escape_down = 0;
        room_name_focus = composing = name_count = ime_echo = 0;
        RemoveWindowSubclass(window, single_click_window, id);
        guarded_window = NULL;
        suppress_release = 0;
        last_click_at = 0;
        capture_clicks = captured_press = queued_click = queued_escape = 0;
        room_code_input = 0;
        room_code_shortcut = 0;
        break;
    }
    return DefSubclassProc(window, message, wparam, lparam);
}

static BOOL CALLBACK find_game_window(HWND window, LPARAM result) {
    wchar_t class_name[64];
    if (IsWindowVisible(window) && GetWindow(window, GW_OWNER) == NULL &&
        GetClassNameW(window, class_name, 64) && wcscmp(class_name, L"UnrealWindow") == 0) {
        *(HWND *)result = window;
        return FALSE;
    }
    return TRUE;
}

static int enable_single_clicks(lua_State *L) {
    if (!guarded_window) {
        // UE4SS calls this from the Unreal game thread, which owns this window.
        HWND window = NULL;
        EnumThreadWindows(GetCurrentThreadId(), find_game_window, (LPARAM)&window);
        if (!window || !SetWindowSubclass(window, single_click_window, 1, 0)) {
            return result_error(L, "Unreal game window is not ready for click filtering");
        }
        guarded_window = window;
    }
    lua_pushboolean(L, 1);
    return 1;
}

static int capture_game_clicks(lua_State *L) {
    int enable = lua_toboolean(L, 1);
    if (!guarded_window) return result_error(L, "Unreal game window is not ready for click capture");
    if (capture_clicks != enable) {
        capture_clicks = enable;
        captured_press = queued_click = queued_escape = 0;
        last_click_at = 0;
    }
    lua_pushboolean(L, 1);
    return 1;
}

static int capture_back_key(lua_State *L) {
    int enable = lua_toboolean(L, 1);
    if (enable != capture_back && !capture_clicks) queued_escape = 0;
    capture_back = enable;
    return 0;
}

static int poll_game_escape(lua_State *L) {
    lua_pushboolean(L, (capture_clicks || capture_back) && queued_escape);
    queued_escape = 0;
    return 1;
}

static int poll_game_click(lua_State *L) {
    RECT client;
    if (!queued_click) return 0;
    queued_click = 0;
    if (!guarded_window || !GetClientRect(guarded_window, &client) || client.right <= 0 || client.bottom <= 0) return 0;
    lua_pushinteger(L, queued_x);
    lua_pushinteger(L, queued_y);
    lua_pushinteger(L, client.right);
    lua_pushinteger(L, client.bottom);
    return 4;
}

static int room_name_text(lua_State *L) {
    int enable = guarded_window && lua_toboolean(L, 1) && GetForegroundWindow() == guarded_window;
    WCHAR tail = 0;
    if (enable && room_name_focus && name_count && IS_HIGH_SURROGATE(name_text[name_count - 1]))
        tail = name_text[--name_count];
    char text[sizeof name_text * 2];
    int n = enable && room_name_focus && name_count ? WideCharToMultiByte(
        CP_UTF8, WC_ERR_INVALID_CHARS, name_text, (int)name_count, text, sizeof text, NULL, NULL) : 0;
    if (n > 0) lua_pushlstring(L, text, n); else lua_pushnil(L);
    room_name_focus = enable;
    if (!enable) ime_echo = 0;
    name_count = 0;
    if (tail) name_char(tail);
    lua_pushboolean(L, enable && composing);
    return 2;
}

static int capture_room_code(lua_State *L) {
    room_code_input = guarded_window && lua_toboolean(L, 1);
    room_code_shortcut = 0;
    lua_pushboolean(L, room_code_input);
    return 1;
}

static int poll_room_code(lua_State *L) {
    WPARAM shortcut = room_code_shortcut;
    room_code_shortcut = 0;
    if (!shortcut) return 0;
    lua_pushstring(L, shortcut == 'V' ? "paste" : "copy");
    return 1;
}

static int paste_room_code(lua_State *L) {
    if (!room_code_input || !guarded_window || GetForegroundWindow() != guarded_window ||
        !OpenClipboard(guarded_window)) return 0;
    char text[96];
    size_t length = 0;
    HGLOBAL data = GetClipboardData(CF_UNICODETEXT);
    const wchar_t *source = data ? GlobalLock(data) : NULL;
    if (source) {
        size_t limit = GlobalSize(data) / sizeof *source;
        if (limit > 512) limit = 512;
        for (size_t i = 0; i < limit; i++) {
            wchar_t c = source[i];
            if (!c) break;
            if (c == L' ' || c == L'\t' || c == L'\r' || c == L'\n') continue;
            if (length == sizeof text || !((c >= L'0' && c <= L'9') || (c >= L'A' && c <= L'F') ||
                (c >= L'a' && c <= L'f') || c == L'-')) {
                length = 0;
                break;
            }
            text[length++] = (char)c;
        }
        GlobalUnlock(data);
    }
    CloseClipboard();
    if (!length) return 0;
    lua_pushlstring(L, text, length);
    return 1;
}

static int steam_persona(lua_State *L) {
    HMODULE steam = GetModuleHandleW(L"steam_api64.dll");
    if (!steam) return 0;

    typedef int (__cdecl *GetSteamUser)(void);
    typedef void *(__cdecl *GetSteamFriends)(void);
    typedef const char *(__cdecl *GetPersonaName)(void *);
    GetSteamUser user = (GetSteamUser)GetProcAddress(steam, "SteamAPI_GetHSteamUser");
    GetSteamFriends friends = (GetSteamFriends)GetProcAddress(steam, "SteamAPI_SteamFriends_v018");
    GetPersonaName name = (GetPersonaName)GetProcAddress(steam, "SteamAPI_ISteamFriends_GetPersonaName");
    if (!friends) friends = (GetSteamFriends)GetProcAddress(steam, "SteamAPI_SteamFriends_v017");
    if (!user || !friends || !name || !user()) return 0;

    void *friendsInterface = friends();
    const char *persona = friendsInterface ? name(friendsInterface) : NULL;
    if (!persona || !*persona) return 0;
    lua_pushstring(L, persona);
    return 1;
}

int register_match_runtime(lua_State *L);
void register_directory(lua_State *L);
void register_character_files(lua_State *L);
void register_relay(lua_State *L);
void register_steam_transport(lua_State *L);

__declspec(dllexport) int luaopen_phantomnet(lua_State *L) {
    static const luaL_Reg methods[] = {
        {"host", host_room}, {"join", join_room}, {"poll", poll_room}, {"send", send_frame},
        {"close", close_connection}, {"drop", drop_peer}, {"__gc", collect}, {NULL, NULL}
    };
    luaL_newmetatable(L, SOCKET_MT);
    luaL_setfuncs(L, methods, 0);
    lua_pushvalue(L, -1);
    lua_setfield(L, -2, "__index");
    lua_pop(L, 1);
    lua_createtable(L, 0, 2);
    lua_pushcfunction(L, create_connection);
    lua_setfield(L, -2, "new");
    lua_pushcfunction(L, enable_single_clicks);
    lua_setfield(L, -2, "singleClicks");
    lua_pushcfunction(L, capture_game_clicks);
    lua_setfield(L, -2, "captureClicks");
    lua_pushcfunction(L, poll_game_click);
    lua_setfield(L, -2, "pollClick");
    lua_pushcfunction(L, poll_game_escape);
    lua_setfield(L, -2, "pollEscape");
    lua_pushcfunction(L, capture_back_key);
    lua_setfield(L, -2, "captureBack");
    lua_pushcfunction(L, chat_poll);
    lua_setfield(L, -2, "chatInput");
    lua_pushcfunction(L, room_name_text);
    lua_setfield(L, -2, "roomNameText");
    lua_pushcfunction(L, capture_room_code);
    lua_setfield(L, -2, "captureRoomCode");
    lua_pushcfunction(L, poll_room_code);
    lua_setfield(L, -2, "pollRoomCode");
    lua_pushcfunction(L, paste_room_code);
    lua_setfield(L, -2, "pasteRoomCode");
    lua_pushcfunction(L, steam_persona);
    lua_setfield(L, -2, "steamPersona");
    register_match_runtime(L);
    register_steam_transport(L);
    register_directory(L);
    register_character_files(L);
    register_relay(L);
    return 1;
}
