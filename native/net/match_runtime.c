#include <limits.h>
#include "lua.h"
#include "lauxlib.h"
#include "quickjs.h"

#define MATCH_MT "PhantomToast.Match"
#define JSON_LIMIT 16384

typedef struct {
    JSRuntime *runtime;
    JSContext *context;
} MatchRuntime;

static int failure(lua_State *L, const char *reason) {
    lua_pushnil(L);
    lua_pushstring(L, reason);
    return 2;
}

static int js_failure(lua_State *L, JSContext *ctx) {
    JSValue error = JS_GetException(ctx);
    const char *message = JS_ToCString(ctx, error);
    int result = failure(L, message ? message : "Rule processing failed");
    JS_FreeCString(ctx, message);
    JS_FreeValue(ctx, error);
    return result;
}

static int collect_match(lua_State *L) {
    MatchRuntime *match = luaL_checkudata(L, 1, MATCH_MT);
    if (match->context) JS_FreeContext(match->context);
    if (match->runtime) JS_FreeRuntime(match->runtime);
    match->context = NULL;
    match->runtime = NULL;
    return 0;
}

static int create_match(lua_State *L) {
    size_t length = 0;
    const char *source = luaL_optlstring(L, 1, NULL, &length);
    MatchRuntime *match = lua_newuserdatauv(L, sizeof(*match), 0);
    match->runtime = JS_NewRuntime();
    match->context = NULL;
    luaL_setmetatable(L, MATCH_MT);
    if (!match->runtime) return failure(L, "Could not create the match rules runtime");
    JS_SetMemoryLimit(match->runtime, 16 * 1024 * 1024);
    JS_SetMaxStackSize(match->runtime, 256 * 1024);
    match->context = JS_NewContext(match->runtime);
    if (!match->context) return failure(L, "Could not create the match rules context");
    if (source) {
        JSValue result = JS_Eval(match->context, source, length, "match-rules.js", JS_EVAL_TYPE_GLOBAL);
        if (JS_IsException(result)) return js_failure(L, match->context);
        JS_FreeValue(match->context, result);
    }
    return 1;
}

// Only primitive inputs are accepted. The game protocol cannot supply executable script.
static int call_match(lua_State *L) {
    MatchRuntime *match = luaL_checkudata(L, 1, MATCH_MT);
    const char *operation = luaL_checkstring(L, 2);
    int count = lua_gettop(L) - 2;
    JSContext *ctx = match->context;
    if (!ctx || count > 8) return failure(L, "Invalid rule call");
    for (int index = 3; index <= lua_gettop(L); index++) {
        if (!lua_isnil(L, index) && !lua_isinteger(L, index) && lua_type(L, index) != LUA_TSTRING)
            return failure(L, "Invalid rule argument");
    }
    JSValue arguments[8];
    for (int index = 0; index < count; index++) {
        if (lua_isinteger(L, index + 3)) arguments[index] = JS_NewInt64(ctx, lua_tointeger(L, index + 3));
        else if (lua_isnil(L, index + 3)) arguments[index] = JS_UNDEFINED;
        else arguments[index] = JS_NewString(ctx, lua_tostring(L, index + 3));
    }
    JSValue global = JS_GetGlobalObject(ctx);
    JSValue api = JS_GetPropertyStr(ctx, global, "phantomMatch");
    JSValue method = JS_GetPropertyStr(ctx, api, operation);
    JSValue result = JS_Call(ctx, method, api, count, arguments);
    for (int index = 0; index < count; index++) JS_FreeValue(ctx, arguments[index]);
    JS_FreeValue(ctx, method);
    JS_FreeValue(ctx, api);
    JS_FreeValue(ctx, global);
    if (JS_IsException(result)) return js_failure(L, ctx);
    const char *value = JS_ToCString(ctx, result);
    if (value) {
        lua_pushstring(L, value);
        JS_FreeCString(ctx, value);
    }
    JS_FreeValue(ctx, result);
    return value ? 1 : js_failure(L, ctx);
}

static int push_json(lua_State *L, JSContext *ctx, JSValueConst value, int depth) {
    if (depth > 16) return 0;
    if (JS_IsNull(value)) lua_pushnil(L);
    else if (JS_IsBool(value)) lua_pushboolean(L, JS_ToBool(ctx, value));
    else if (JS_IsNumber(value)) {
        double number;
        if (JS_ToFloat64(ctx, &number, value) < 0) return 0;
        if (number >= INT_MIN && number <= INT_MAX && number == (int)number) lua_pushinteger(L, (int)number);
        else lua_pushnumber(L, number);
    } else if (JS_IsString(value)) {
        size_t length;
        const char *string = JS_ToCStringLen(ctx, &length, value);
        if (!string) return 0;
        lua_pushlstring(L, string, length);
        JS_FreeCString(ctx, string);
    } else if (JS_IsObject(value)) {
        JSPropertyEnum *properties;
        uint32_t count;
        if (!lua_checkstack(L, 4) || JS_GetOwnPropertyNames(ctx, &properties, &count,
            value, JS_GPN_STRING_MASK | JS_GPN_ENUM_ONLY) < 0) return 0;
        int array = JS_IsArray(value);
        lua_createtable(L, array ? (int)count : 0, array ? 0 : (int)count);
        int ok = 1;
        for (uint32_t index = 0; index < count && ok; index++) {
            const char *name = array ? NULL : JS_AtomToCString(ctx, properties[index].atom);
            if (!array && !name) {
                ok = 0;
                break;
            }
            JSValue child = JS_GetProperty(ctx, value, properties[index].atom);
            ok = push_json(L, ctx, child, depth + 1);
            JS_FreeValue(ctx, child);
            if (ok && array) lua_rawseti(L, -2, index + 1);
            if (ok && !array) lua_setfield(L, -2, name);
            if (name) JS_FreeCString(ctx, name);
        }
        JS_FreePropertyEnum(ctx, properties, count);
        return ok;
    } else return 0;
    return 1;
}

extern size_t jg_wire(unsigned char, const char*,size_t,const char*,size_t,char*);
static int decode_json(lua_State *L) {
    MatchRuntime *match = luaL_checkudata(L, 1, MATCH_MT);
    size_t length;
    const char *json = luaL_checklstring(L, 2, &length);
    if (length > JSON_LIMIT || !match->context) return failure(L, "Invalid match state");
    char checked[JSON_LIMIT+1];
    size_t size=jg_wire(2,"",0,json,length,checked);
    if (!size) return failure(L, "Invalid match message format");
    checked[size]=0;
    JSValue value = JS_ParseJSON(match->context, checked, size, "match-view.json");
    if (JS_IsException(value)) return js_failure(L, match->context);
    int ok = push_json(L, match->context, value, 0);
    JS_FreeValue(match->context, value);
    return ok ? 1 : failure(L, "Could not read the match state");
}

int register_match_runtime(lua_State *L) {
    static const luaL_Reg methods[] = {
        {"call", call_match}, {"decode", decode_json}, {"__gc", collect_match}, {NULL, NULL}
    };
    luaL_newmetatable(L, MATCH_MT);
    luaL_setfuncs(L, methods, 0);
    lua_pushvalue(L, -1);
    lua_setfield(L, -2, "__index");
    lua_pop(L, 1);
    lua_pushcfunction(L, create_match);
    lua_setfield(L, -2, "rules");
    return 0;
}
