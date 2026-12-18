// Included by the Unreal window subclass on its owning thread. Only collect
// committed characters while the local room editor is active.
static int chat_enabled, chat_edit, chat_wheel, chat_release, chat_skip_key;
static int chat_bar, chat_picker, chat_scroll, chat_press, chat_click, chat_x, chat_y;
static ULONGLONG chat_hold, chat_updated;
static LPARAM chat_down;
static void chat_clear(void) {
    if (chat_edit) name_count = ime_echo = composing = 0;
    chat_edit = chat_wheel = chat_release = chat_skip_key = 0;
    chat_hold = chat_scroll = chat_press = chat_click = chat_picker = 0;
}
static int chat_hit(HWND w, LPARAM pos) {
    if (chat_wheel) return 1;
    RECT r;
    if (!GetClientRect(w,&r) || !r.right || !r.bottom) return 0;
    double scale = min(r.right/1920.,r.bottom/1080.);
    double x = 960+(GET_X_LPARAM(pos)-r.right*.5)/scale;
    double y = 540+(GET_Y_LPARAM(pos)-r.bottom*.5)/scale;
    return chat_edit && ((x>=24 && x<=664 && y>=602 && y<=1056) ||
           (chat_picker && x>=676 && x<=1046 && y>=690 && y<=1056));
}
static int chat_window(HWND w, UINT msg, WPARAM key, LPARAM lp) {
    if (!chat_enabled) return 0;
    if (msg==WM_KILLFOCUS || msg==WM_CANCELMODE || msg==WM_NCDESTROY ||
        GetTickCount64()-chat_updated>1500) {
        chat_clear(); chat_enabled=0; return 0;
    }
    if (msg==WM_KEYDOWN) {
        int repeat=(lp & (1L<<30))!=0;
        if (key==VK_ESCAPE && (chat_hold || chat_edit || chat_wheel)) {
            if (composing) return 0;
            chat_clear(); escape_down=1; return 1;
        }
        if (chat_edit) {
            // TranslateMessage may deliver the opening T after its key-up.
            // Only a fresh printable key can start another T.
            if (key=='T' && !repeat) chat_skip_key=0;
            if (key==VK_RETURN && !repeat && !composing && name_count<ARRAYSIZE(name_text))
                name_text[name_count++]=L'\r';
            // WM_CHAR is produced by TranslateMessage, independent of Slate.
            return 1;
        }
        if (chat_hold || chat_wheel) return 1;
        if (!repeat && !(GetKeyState(VK_CONTROL)&0x8000) && !(GetKeyState(VK_MENU)&0x8000)) {
            if (key=='T' || key==VK_RETURN) {
                chat_edit=1; name_count=ime_echo=0; chat_skip_key=(int)key; return 1;
            }
            if (key=='E') {
                chat_hold=GetTickCount64(); chat_down=lp; return 1;
            }
        }
    }
    if (msg==WM_KEYUP) {
        if (key=='E' && chat_hold) {
            // A tap in exploration must still operate the stock interaction.
            chat_hold=0;
            if (chat_wheel) chat_release=1;
            else if (chat_bar) {
                DefSubclassProc(w,WM_KEYDOWN,'E',chat_down);
                DefSubclassProc(w,WM_KEYUP,'E',lp);
            }
            return 1;
        }
        // Other key releases pass through so movement never stays latched.
    }
    if (msg==WM_CHAR) {
        if (chat_edit) {
            if (chat_skip_key=='T' && (key=='T'||key=='t')) return 1;
            else if (ime_echo) --ime_echo;
            else if (!composing) name_char((WCHAR)key);
            return 1;
        }
        if (chat_hold || chat_wheel) return 1;
    }
    if (msg==WM_MOUSEWHEEL && chat_edit) {
        POINT p={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
        if (ScreenToClient(w,&p) && chat_hit(w,MAKELPARAM(p.x,p.y))) {
            chat_scroll+=GET_WHEEL_DELTA_WPARAM(key)/WHEEL_DELTA; return 1;
        }
    }
    if (msg==WM_LBUTTONDOWN || msg==WM_LBUTTONDBLCLK) {
        if (chat_hit(w,lp)) { chat_press=1;return 1; }
    } else if (msg==WM_LBUTTONUP && chat_press) {
        chat_press=0;
        if (chat_hit(w,lp)) {
            chat_x=GET_X_LPARAM(lp); chat_y=GET_Y_LPARAM(lp); chat_click=1;
        }
        return 1;
    }
    return 0;
}
static int chat_poll(lua_State *L) {
    int enable=guarded_window && lua_toboolean(L,1);
    if (!enable) {chat_clear();chat_enabled=0;return 0;}
    chat_updated=GetTickCount64();
    chat_enabled=1;chat_bar=lua_toboolean(L,2);chat_picker=lua_toboolean(L,3);
    if (lua_toboolean(L,4)) {chat_clear();chat_edit=1;name_count=0;}
    if (chat_hold && !chat_wheel && chat_updated-chat_hold>=320) chat_wheel=1;
    lua_pushstring(L,chat_edit?"edit":chat_release?"send":chat_wheel?"wheel":"idle");
    if (chat_release) chat_wheel=chat_release=0;
    if (chat_edit && name_count) {
        char bytes[sizeof name_text*2];
        int n=(int)name_count-!!IS_HIGH_SURROGATE(name_text[name_count-1]);
        int size=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,name_text,n,bytes,sizeof bytes,NULL,NULL);
        lua_pushlstring(L,bytes,size);
        name_count-=n;
        if (name_count) name_text[0]=name_text[n];
    } else lua_pushliteral(L,"");
    lua_pushinteger(L,chat_scroll);chat_scroll=0;
    RECT r;
    if (chat_click && GetClientRect(guarded_window,&r) && r.right && r.bottom) {
        chat_click=0;
        lua_pushinteger(L,chat_x);lua_pushinteger(L,chat_y);
        lua_pushinteger(L,r.right);lua_pushinteger(L,r.bottom);
        return 7;
    }
    return 3;
}
