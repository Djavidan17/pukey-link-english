#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <wincrypt.h>
#include <bcrypt.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include "lua.h"
#include "lauxlib.h"

static int random_token(lua_State *L) {
    unsigned char data[32];
    char hex[64];
    int n = lua_toboolean(L,1) ? 32 : 16;
    if (BCryptGenRandom(NULL, data, n, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) return 0;
    for (int i = 0; i < n; i++) {
        hex[i*2] = "0123456789ABCDEF"[data[i]>>4];
        hex[i*2+1] = "0123456789ABCDEF"[data[i]&15];
    }
    lua_pushlstring(L,hex,n*2);
    SecureZeroMemory(data,sizeof data);
    SecureZeroMemory(hex,sizeof hex);
    return 1;
}

// Only one request can run. The worker never calls Lua or accesses the game.
typedef struct {
    volatile LONG state;
    WCHAR host[254];
    char body[1536], response[20481];
    DWORD length, status, received, latency;
    bool cold;
} Exchange;
static Exchange job;
static DWORD WINAPI exchange(LPVOID ignored) {
    (void)ignored;
    static HINTERNET session, connection;
    static ULONGLONG lastResponse;
    static WCHAR connected[254];
    HINTERNET request = NULL;
    DWORD disable = WINHTTP_DISABLE_REDIRECTS | WINHTTP_DISABLE_COOKIES | WINHTTP_DISABLE_AUTHENTICATION;
    DWORD tls = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
    DWORD status = 0, size = sizeof(status), used = 0;
    LARGE_INTEGER sent, headers, frequency;
    job.latency = 0;
    if (!session) {
        session = WinHttpOpen(L"PhantomToast/20",WINHTTP_ACCESS_TYPE_NO_PROXY,NULL,NULL,0);
        if (!session) goto finish;
        if (!WinHttpSetOption(session,WINHTTP_OPTION_SECURE_PROTOCOLS,&tls,sizeof tls) ||
            !WinHttpSetTimeouts(session,3000,3500,3500,3500)) {
            WinHttpCloseHandle(session); session = NULL;
            goto finish;
        }
    }
    if (connection && wcscmp(job.host,connected)) {
        WinHttpCloseHandle(connection);
        connection = NULL;
    }
    if (!connection) {
        connection = WinHttpConnect(session,job.host,INTERNET_DEFAULT_HTTPS_PORT,0);
        if (!connection) goto finish;
        wcscpy_s(connected,254,job.host);
    }
    request = WinHttpOpenRequest(connection,L"POST",L"/v20",NULL,NULL,NULL,WINHTTP_FLAG_SECURE);
    if (!request || !WinHttpSetOption(request,WINHTTP_OPTION_DISABLE_FEATURE,&disable,sizeof disable)) goto finish;
    // Synchronous WinHTTP may dispatch SENDING_REQUEST after the reply is
    // already buffered. Measure from the call boundary through the headers.
    job.cold = !lastResponse || GetTickCount64()-lastResponse>30000;
    QueryPerformanceCounter(&sent);
    if (!WinHttpSendRequest(request,L"Content-Type: text/plain\r\n",(DWORD)-1,job.body,job.length,job.length,0)) goto finish;
    if (!WinHttpReceiveResponse(request,NULL)) goto finish;
    QueryPerformanceCounter(&headers);
    QueryPerformanceFrequency(&frequency);
    LONGLONG elapsed = ((headers.QuadPart - sent.QuadPart)*1000 + frequency.QuadPart/2) / frequency.QuadPart;
    if (sent.QuadPart && elapsed >= 0 && elapsed < 10000) job.latency = elapsed ? (DWORD)elapsed : 1;
    if (!WinHttpQueryHeaders(request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,NULL,&status,&size,NULL)) goto finish;
    if (status==200 || status==204) lastResponse=GetTickCount64();
    if (status == 200) {
        while (true) {
            DWORD n = 0;
            if (!WinHttpReadData(request,job.response+used,(DWORD)sizeof job.response-used,&n)) {
                status = 0; break;
            }
            used += n;
            if (used >= sizeof job.response) { status = 0; break; }
            if (!n) break;
        }
    }
finish:
    if (request) WinHttpCloseHandle(request);
    SecureZeroMemory(job.body,sizeof job.body);
    job.status = status;
    job.received = status == 200 ? used : 0;
    InterlockedExchange(&job.state,2);
    return 0;
}

static int submit(lua_State *L) {
    size_t n, m;
    const char *host = luaL_checklstring(L,1,&m);
    const char *data = luaL_checklstring(L,2,&n);
    if (strcmp(host,"jiugui.youyishe.vip") || !m || m > 253 || strspn(host,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-") != m ||
        !n || n > sizeof job.body || InterlockedCompareExchange(&job.state,1,0) != 0) return 0;
    HMODULE module;
    // Retain the DLL while Windows owns a worker and cached connection handles.
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_PIN,
        (LPCWSTR)&job,&module)) { InterlockedExchange(&job.state,0); return 0; }
    for (size_t i=0; i<=m; i++) job.host[i] = (WCHAR)host[i];
    memcpy(job.body,data,n);
    job.length = (DWORD)n;
    HANDLE thread = CreateThread(NULL,0,exchange,NULL,0,NULL);
    if (!thread) { SecureZeroMemory(job.body,sizeof job.body); InterlockedExchange(&job.state,0); return 0; }
    CloseHandle(thread);
    lua_pushboolean(L,1);
    return 1;
}

static int poll(lua_State *L) {
    if (InterlockedCompareExchange(&job.state,2,2) != 2) return 0;
    lua_pushinteger(L,job.status);
    lua_pushlstring(L,job.response,job.received);
    SecureZeroMemory(job.response,sizeof job.response);
    if (job.latency && (job.status == 200 || job.status == 204)) lua_pushinteger(L,job.latency);
    else lua_pushnil(L);
    lua_pushboolean(L,job.cold);
    InterlockedExchange(&job.state,0);
    return 4;
}

typedef struct { unsigned char bytes[512]; } PingLocation;
typedef void *(__cdecl *NetworkingUtils)(void);
static int ping(lua_State *L) {
    HMODULE steam = GetModuleHandleW(L"steam_api64.dll");
    if (!steam) return 0;
    NetworkingUtils get = (NetworkingUtils)GetProcAddress(steam,"SteamAPI_SteamNetworkingUtils_SteamAPI_v004");
    void *utils = get ? get() : NULL;
    if (!utils) return 0;
    PingLocation loc = {0};
#define UTILS(name) GetProcAddress(steam,"SteamAPI_ISteamNetworkingUtils_" #name)
    if (lua_isnoneornil(L,1)) {
        typedef bool (__cdecl *Check)(void *,float);
        typedef float (__cdecl *Local)(void *,PingLocation *);
        typedef void (__cdecl *Format)(void *,const PingLocation *,char *,int);
        Check check = (Check)UTILS(CheckPingDataUpToDate);
        Local local = (Local)UTILS(GetLocalPingLocation);
        Format format = (Format)UTILS(ConvertPingLocationToString);
        char output[1024] = {0};
        if (!check || !local || !format) return 0;
        check(utils,300.0f);
        if (local(utils,&loc) < 0) return 0;
        format(utils,&loc,output,sizeof output);
        output[1023] = 0;
        if (!output[0]) return 0;
        lua_pushstring(L,output);
    } else {
        typedef bool (__cdecl *Parse)(void *,const char *,PingLocation *);
        typedef int (__cdecl *Estimate)(void *,const PingLocation *);
        Parse parse = (Parse)UTILS(ParsePingLocationString);
        Estimate estimate = (Estimate)UTILS(EstimatePingTimeFromLocalHost);
        size_t n;
        const char *input = luaL_checklstring(L,1,&n);
        if (n == 0 || n >= 1024 || !parse || !estimate || !parse(utils,input,&loc)) return 0;
        int ms = estimate(utils,&loc);
        if (ms < 0 || ms > 9999) return 0;
        lua_pushinteger(L,ms);
    }
    return 1;
}
extern size_t jg_wire(unsigned char, const char*,size_t,const char*,size_t,char*);
static int wire(lua_State *L) {
    int op = (int)luaL_checkinteger(L,1);
    size_t n,m; const char *a=luaL_checklstring(L,2,&n), *b=luaL_checklstring(L,3,&m);
    char output[16384];
    size_t len=jg_wire((unsigned char)op,a,n,b,m,output);
    if (!len || len>sizeof output) return 0;
    lua_pushlstring(L,output,len);
    SecureZeroMemory(output,len);
    return 1;
}
static int protect(lua_State *L) {
    size_t len;
    const char *input=luaL_checklstring(L,1,&len);
    if(!len || len>4096)return 0;
    DATA_BLOB src={(DWORD)len,(BYTE*)input},dst={0};
    BOOL ok=lua_toboolean(L,2)?CryptUnprotectData(&src,NULL,NULL,NULL,NULL,CRYPTPROTECT_UI_FORBIDDEN,&dst)
        :CryptProtectData(&src,L"Jiugui v20",NULL,NULL,NULL,CRYPTPROTECT_UI_FORBIDDEN,&dst);
    if(!ok)return 0;
    lua_pushlstring(L,(const char*)dst.pbData,dst.cbData);
    SecureZeroMemory(dst.pbData,dst.cbData);LocalFree(dst.pbData);
    return 1;
}
void register_directory(lua_State *L) {
    const luaL_Reg methods[] = {
        {"wire",wire},{"protect",protect},{"randomToken",random_token},{"directorySend",submit},{"directoryPoll",poll},{"pingLocation",ping},{NULL,NULL}
    };
    luaL_setfuncs(L,methods,0);
}
