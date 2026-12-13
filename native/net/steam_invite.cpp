// Win64 Steamworks callback for GameRichPresenceJoinRequested_t. Use the
// game's existing callback pump. No Lua or Unreal calls on Steam's thread.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <string.h>

namespace {
struct JoinRequest {
    uint64_t friendId;
    char connect[256];
};
static_assert(sizeof(JoinRequest) == 264, "Steam rich presence payload");
SRWLOCK guard = SRWLOCK_INIT;
char pending[256];

// Keep the overloads in Steamworks CCallbackBase declaration order (MSVC).
struct Callback {
    virtual void Run(void *) = 0;
    virtual void Run(void *, bool, uint64_t) = 0;
    virtual int GetCallbackSizeBytes() = 0;
    uint8_t flags = 0;
    int id = 0;
};
static_assert(sizeof(Callback) == 16, "Steam Win64 callback layout");
struct Listener final : Callback {
    int GetCallbackSizeBytes() override { return sizeof(JoinRequest); }
    void Run(void *data, bool failed, uint64_t) override { if (!failed) Run(data); }
    void Run(void *data) override {
        if (!data) return;
        const auto *request = static_cast<const JoinRequest *>(data);
        const char *code = request->connect;
        if (strncmp(code, "+phantom_join ", 14) || !memchr(code, '\0', sizeof(request->connect))) return;
        AcquireSRWLockExclusive(&guard);
        strcpy_s(pending, sizeof(pending), code);
        ReleaseSRWLockExclusive(&guard);
    }
};
}

extern "C" bool poll_steam_invite(HMODULE steam, char *out) {
    static Listener listener;
    static bool registered = false;
    if (!registered) {
        using Register = void (__cdecl *)(Callback *, int);
        auto subscribe = reinterpret_cast<Register>(GetProcAddress(steam, "SteamAPI_RegisterCallback"));
        if (!subscribe) return false;
        // The game owns Steam shutdown. Keep the listener and code alive even
        // across UE4SS Lua VM restarts, registering only once per process.
        HMODULE self;
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            reinterpret_cast<LPCWSTR>(&listener), &self)) return false;
        subscribe(&listener, 337);
        registered = true;
    }
    AcquireSRWLockExclusive(&guard);
    bool available = pending[0] != '\0';
    if (available) {
        memcpy(out, pending, sizeof(pending));
        SecureZeroMemory(pending, sizeof(pending));
    }
    ReleaseSRWLockExclusive(&guard);
    return available;
}
