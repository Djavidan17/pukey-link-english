// Synchronous WinHTTP runs off the game thread. One reader owns the handles,
// one writer sends queued frames. Lua only touches bounded queues and events.
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0602
#include <windows.h>
#include <winhttp.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include "lua.h"
#include "lauxlib.h"

#define MT "PhantomToast.Relay"
#define MAX_FRAME 16416
#define MAX_QUEUE (1024 * 1024)
typedef struct Frame {
    struct Frame *next;
    DWORD length;
    char data[];
} Frame;
typedef struct { Frame *first, *last; DWORD bytes; } Queue;
typedef struct {
    volatile LONG refs;
    CRITICAL_SECTION lock;
    Queue incoming, outgoing;
    HANDLE stop, ready;
    HINTERNET ws;
    WCHAR host[254];
    INTERNET_PORT port;
    bool local;
    LARGE_INTEGER pingStart;
    volatile LONG rtt;
} Relay;

static volatile LONG workers;
static bool push(Relay *r, Queue *q, const char *src, DWORD len) {
    if (!len || len > MAX_FRAME) return false;
    Frame *f = malloc(sizeof(Frame) + len);
    if (!f) return false;
    f->next = NULL; f->length = len;
    memcpy(f->data,src,len);
    EnterCriticalSection(&r->lock);
    if (q->bytes + len + sizeof(Frame) > MAX_QUEUE) {
        LeaveCriticalSection(&r->lock); free(f); return false;
    }
    if (q->last) q->last->next = f;
    else q->first = f;
    q->last = f;
    q->bytes += len + (DWORD)sizeof(Frame);
    LeaveCriticalSection(&r->lock);
    return true;
}
static Frame *pop(Relay *r, Queue *q) {
    EnterCriticalSection(&r->lock);
    Frame *f = q->first;
    if (f) {
        q->first = f->next;
        if (!q->first) q->last = NULL;
        q->bytes -= f->length + (DWORD)sizeof(Frame);
    }
    LeaveCriticalSection(&r->lock);
    return f;
}
static void release(Relay *r) {
    if (InterlockedDecrement(&r->refs)) return;
    Frame *f;
    while ((f=pop(r,&r->incoming)) != NULL) free(f);
    while ((f=pop(r,&r->outgoing)) != NULL) free(f);
    DeleteCriticalSection(&r->lock);
    if (r->ready) CloseHandle(r->ready);
    if (r->stop) CloseHandle(r->stop);
    free(r);
}
static bool stopped(Relay *r) { return WaitForSingleObject(r->stop,0) == WAIT_OBJECT_0; }

static DWORD WINAPI writer(LPVOID arg) {
    Relay *r = arg;
    HANDLE events[] = {r->stop,r->ready};
    for (;;) {
        WaitForMultipleObjects(2,events,FALSE,INFINITE);
        Frame *f;
        while ((f=pop(r,&r->outgoing)) != NULL) {
            if ((f->length == 1 && f->data[0] == 'P') ||
                (f->length >= 5 && !memcmp(f->data,"AUTH ",5))) {
                EnterCriticalSection(&r->lock);
                QueryPerformanceCounter(&r->pingStart);
                LeaveCriticalSection(&r->lock);
            }
            DWORD error = WinHttpWebSocketSend(r->ws,WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE,
                                                f->data,f->length);
            SecureZeroMemory(f->data,f->length); free(f);
            if (error) { SetEvent(r->stop); break; }
        }
        if (stopped(r)) break;
    }
    WinHttpWebSocketShutdown(r->ws,WINHTTP_WEB_SOCKET_SUCCESS_CLOSE_STATUS,NULL,0);
    return 0;
}

// One bounded retry on the WinHTTP worker. Never accept server-selected work factors.
#include <bcrypt.h>
#include <stdio.h>
static bool proof_header(Relay *r, HINTERNET request, WCHAR *header) {
    WCHAR nonce[33];
    DWORD len=sizeof nonce;
    if (!WinHttpQueryHeaders(request,WINHTTP_QUERY_CUSTOM,L"X-JG-Challenge",nonce,&len,NULL) ||
        len!=32*sizeof(WCHAR)) return false;
    char input[48];
    for (int i=0;i<32;i++) {
        if (!((nonce[i]>=L'0' && nonce[i]<=L'9') || (nonce[i]>=L'a' && nonce[i]<=L'f'))) return false;
        input[i]=(char)nonce[i];
    }
    input[32]=':';
    BCRYPT_ALG_HANDLE alg=NULL;
    if (BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,NULL,0)<0) return false;
    ULONGLONG until=GetTickCount64()+2200;
    bool ok=false;
    for (unsigned i=0;i<1048576;i++) {
        if (!(i%256) && (stopped(r) || GetTickCount64()>=until)) break;
        int n=sprintf_s(input+33,sizeof input-33,"%u",i);
        BYTE hash[32];
        BCRYPT_HASH_HANDLE h=NULL;
        if (n<1 || BCryptCreateHash(alg,&h,NULL,0,NULL,0,0)<0) break;
        NTSTATUS status=BCryptHashData(h,(PUCHAR)input,33+n,0);
        if (status>=0) status=BCryptFinishHash(h,hash,sizeof hash,0);
        BCryptDestroyHash(h);
        if (status<0) break;
        if (!hash[0] && !hash[1]) {
            ok=swprintf_s(header,80,L"X-JG-Proof: %hs\r\n",input)>0;
            break;
        }
    }
    BCryptCloseAlgorithmProvider(alg,0);
    return ok;
}

static DWORD WINAPI reader(LPVOID arg) {
    Relay *r = arg;
    HINTERNET session = NULL, connection = NULL, request = NULL;
    HANDLE sender = NULL;
    DWORD disable = WINHTTP_DISABLE_REDIRECTS | WINHTTP_DISABLE_COOKIES | WINHTTP_DISABLE_AUTHENTICATION;
    DWORD tls = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
    DWORD status = 0, size = sizeof(status), used = 0;
    char packet[MAX_FRAME];
    session = WinHttpOpen(L"PhantomToastRelay/20",WINHTTP_ACCESS_TYPE_NO_PROXY,NULL,NULL,0);
    if (!session || !WinHttpSetOption(session,WINHTTP_OPTION_SECURE_PROTOCOLS,&tls,sizeof tls) ||
        !WinHttpSetTimeouts(session,3000,4000,4000,22000)) goto done;
    connection = WinHttpConnect(session,r->host,r->port,0);
    if (!connection || stopped(r)) goto done;
    WCHAR proof[80]={0};
retry_upgrade:
    request = WinHttpOpenRequest(connection,L"GET",L"/relay/v20",NULL,NULL,NULL,r->local ? 0 : WINHTTP_FLAG_SECURE);
    if (!request || !WinHttpSetOption(request,WINHTTP_OPTION_DISABLE_FEATURE,&disable,sizeof disable) ||
        !WinHttpSetOption(request,WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET,NULL,0) ||
        !WinHttpSendRequest(request,proof[0]?proof:NULL,proof[0]?(DWORD)-1:0,NULL,0,0,0) || !WinHttpReceiveResponse(request,NULL) ||
        !WinHttpQueryHeaders(request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,NULL,&status,&size,NULL) ||
        stopped(r)) goto done;
    if (status==401 && !proof[0] && proof_header(r,request,proof)) {
        WinHttpCloseHandle(request); request=NULL;
        size=sizeof(status);
        goto retry_upgrade;
    }
    if (status!=101) goto done;
    r->ws = WinHttpWebSocketCompleteUpgrade(request,0);
    if (!r->ws) goto done;
    WinHttpCloseHandle(request); request = NULL;
    sender = CreateThread(NULL,0,writer,r,0,NULL);
    if (!sender) goto done;
    while (!stopped(r)) {
        DWORD n = 0;
        WINHTTP_WEB_SOCKET_BUFFER_TYPE type;
        if (WinHttpWebSocketReceive(r->ws,packet+used,MAX_FRAME-used,&n,&type)) break;
        used += n;
        if (type == WINHTTP_WEB_SOCKET_BINARY_FRAGMENT_BUFFER_TYPE && used < MAX_FRAME) continue;
        if (type != WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE) break;
        if ((used == 1 && packet[0]=='P') || (used>=2 && !memcmp(packet,"T ",2))) {
            LARGE_INTEGER stop, start, frequency;
            QueryPerformanceCounter(&stop);
            EnterCriticalSection(&r->lock);
            start = r->pingStart;
            r->pingStart.QuadPart = 0;
            LeaveCriticalSection(&r->lock);
            QueryPerformanceFrequency(&frequency);
            if (start.QuadPart) {
                LONGLONG ms = ((stop.QuadPart - start.QuadPart)*1000 + frequency.QuadPart/2) / frequency.QuadPart;
                if (ms>=0 && ms<10000) InterlockedExchange(&r->rtt, ms ? (LONG)ms : 1);
            }
        }
        if (!push(r,&r->incoming,packet,used)) break;
        used = 0;
    }
done:
    SetEvent(r->stop);
    if (sender) { WaitForSingleObject(sender,INFINITE); CloseHandle(sender); }
    if (r->ws) WinHttpCloseHandle(r->ws);
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    if (session) WinHttpCloseHandle(session);
    release(r);
    InterlockedDecrement(&workers);
    return 0;
}

static Relay **check(lua_State *L) { return luaL_checkudata(L,1,MT); }
static int relay_close(lua_State *L) {
    Relay **p=check(L), *r=*p;
    if (r) { *p=NULL; SetEvent(r->stop); release(r); }
    return 0;
}
static int relay_send(lua_State *L) {
    Relay *r=*check(L);
    size_t n;
    const char *data=luaL_checklstring(L,2,&n);
    if (!r || stopped(r) || n>MAX_FRAME) return 0;
    if (!push(r,&r->outgoing,data,(DWORD)n)) { SetEvent(r->stop); return 0; }
    SetEvent(r->ready);
    lua_pushboolean(L,1);
    return 1;
}
static int relay_poll(lua_State *L) {
    Relay *r=*check(L);
    bool ended=!r || stopped(r);
    Frame *f=r ? pop(r,&r->incoming) : NULL;
    if (f) { lua_pushlstring(L,f->data,f->length); free(f); return 1; }
    if (ended) { lua_pushboolean(L,0); return 1; }
    return 0;
}
static int relay_latency(lua_State *L) {
    Relay *r=*check(L);
    LONG ms=r ? InterlockedCompareExchange(&r->rtt,0,0) : 0;
    if (ms <= 0) return 0;
    lua_pushinteger(L,ms);
    return 1;
}
static int relay_open(lua_State *L) {
    size_t n;
    const char *host=luaL_checklstring(L,1,&n);
    // Unencrypted WebSocket is restricted to explicit local loopback tests.
    bool local=!strcmp(host,"127.0.0.1") && !lua_isnoneornil(L,2);
    lua_Integer port=local ? luaL_checkinteger(L,2) : INTERNET_DEFAULT_HTTPS_PORT;
    if ((!local && strcmp(host,"pukeylink.xyz")) || port < 1 || port > 65535 || !n || n>253 ||
        strspn(host,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")!=n) return 0;
    HMODULE module;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_PIN,
                            (LPCWSTR)&workers,&module)) return 0;
    Relay **p=lua_newuserdatauv(L,sizeof(Relay *),0);
    *p=NULL;
    luaL_setmetatable(L,MT);
    if (InterlockedIncrement(&workers)>12) { InterlockedDecrement(&workers); return 0; }
    Relay *r=calloc(1,sizeof(Relay));
    if (!r) { InterlockedDecrement(&workers); return 0; }
    r->refs=2;
    r->port=(INTERNET_PORT)port; r->local=local;
    for (size_t i=0; i<n; i++) r->host[i]=(WCHAR)host[i];
    InitializeCriticalSection(&r->lock);
    r->stop=CreateEventW(NULL,TRUE,FALSE,NULL);
    r->ready=CreateEventW(NULL,FALSE,FALSE,NULL);
    HANDLE thread=r->stop && r->ready ? CreateThread(NULL,0,reader,r,0,NULL) : NULL;
    if (!thread) { r->refs=1; release(r); InterlockedDecrement(&workers); return 0; }
    *p=r;
    CloseHandle(thread);
    return 1;
}
void register_relay(lua_State *L) {
    const luaL_Reg methods[]={{"__gc",relay_close},{"close",relay_close},{"send",relay_send},{"poll",relay_poll},{"latency",relay_latency},{NULL,NULL}};
    luaL_newmetatable(L,MT);
    lua_pushvalue(L,-1); lua_setfield(L,-2,"__index");
    luaL_setfuncs(L,methods,0);
    lua_pop(L,1);
    lua_pushcfunction(L,relay_open); lua_setfield(L,-2,"relayOpen");
}
