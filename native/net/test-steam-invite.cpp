// Run as a standalone Win64 executable with steam_invite.cpp, without Steam.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <assert.h>
#include <string.h>
#include <stdio.h>

extern "C" bool poll_steam_invite(HMODULE, char *);
struct TestCallback {
    virtual void Run(void *) = 0;
    virtual void Run(void *, bool, uint64_t) = 0;
    virtual int GetCallbackSizeBytes() = 0;
    uint8_t flags;
    int id;
};
struct TestRequest { uint64_t sender; char connect[256]; };
static TestCallback *callback;
extern "C" __declspec(dllexport) void SteamAPI_RegisterCallback(TestCallback *listener, int id) {
    assert(id == 337 && !callback && !listener->flags);
    listener->flags = 1;
    listener->id = id;
    callback = listener;
}
int main() {
    HMODULE mock = GetModuleHandleW(nullptr);
    char code[256] = {};
    assert(!poll_steam_invite(mock, code));
    assert(callback && callback->GetCallbackSizeBytes() == sizeof(TestRequest));
    TestRequest foreign = {12, "other-game"};
    callback->Run(&foreign);
    assert(!poll_steam_invite(mock, code));
    TestRequest invite = {42, "+phantom_join 109775241234567001-AABBCCDDEEFF"};
    callback->Run(&invite, true, 1);
    assert(!poll_steam_invite(mock, code));
    callback->Run(&invite);
    assert(poll_steam_invite(mock, code) && !strcmp(code, invite.connect));
    assert(!poll_steam_invite(mock, code));
    memset(invite.connect + 14, '0', sizeof(invite.connect) - 14);
    callback->Run(&invite);
    assert(!poll_steam_invite(mock, code));
    puts("Steam invitation callback: registration, filtering and one-shot delivery passed.");
}
