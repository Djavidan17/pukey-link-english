// Included by the Unreal window subclass on its owning thread. Only collect
// committed characters while the local room editor is active.
static int chat_enabled, chat_edit, chat_wheel, chat_release, chat_skip_key;
static int chat_bar, chat_picker, chat_scroll, chat_press, chat_click, chat_x, chat_y, chat_page;
static ULONGLONG chat_hold, chat_updated;
static LPARAM chat_down;
static HKL chat_previous_layout;
static int chat_layout_saved;
static void chat_ime_focus(int enable) {
    if (!guarded_window) return;
    if (enable && !chat_layout_saved) {
        chat_previous_layout=GetKeyboardLayout(0);
        chat_layout_saved=1;
        HKL layouts[32];
        int count=GetKeyboardLayoutList(ARRAYSIZE(layouts),layouts);
        for (int i=0;i<count;i++) {
            LANGID language=LOWORD((ULONG_PTR)layouts[i]);
            if (PRIMARYLANGID(language)==LANG_CHINESE) {
                ActivateKeyboardLayout(layouts[i],0);
                break;
            }
        }
    }
    HIMC context = ImmGetContext(guarded_window);
    if (context) {
        if (enable) {
            ImmSetOpenStatus(context, TRUE);
            ImmSetConversionStatus(context, IME_CMODE_NATIVE, IME_SMODE_NONE);
        } else {
            ImmSetOpenStatus(context, FALSE);
        }
        ImmReleaseContext(guarded_window, context);
    }
    if (!enable && chat_layout_saved) {
        if (chat_previous_layout) ActivateKeyboardLayout(chat_previous_layout,0);
        chat_previous_layout=NULL;
        chat_layout_saved=0;
    }
}
static void chat_ime_toggle(void) {
    if (!guarded_window) return;
    HIMC context = ImmGetContext(guarded_window);
    if (!context) return;
    ImmSetOpenStatus(context, !ImmGetOpenStatus(context));
    ImmReleaseContext(guarded_window, context);
}
static void chat_clear(void) {
    if (chat_edit) {
        name_count = ime_echo = composing = 0;
        chat_ime_focus(0);
    }
    chat_edit = chat_wheel = chat_release = chat_skip_key = 0;
    chat_hold = chat_scroll = chat_press = chat_click = chat_picker = chat_page = 0;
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
    if (msg==WM_KILLFOCUS || msg==WM_NCDESTROY ||
        (!chat_edit && !chat_hold && !chat_wheel && GetTickCount64()-chat_updated>1500)) {
        chat_clear(); chat_enabled=0; return 0;
    }
    if (msg==WM_KEYDOWN || msg==WM_SYSKEYDOWN) {
        int repeat=(lp & (1L<<30))!=0;
        if (key==VK_ESCAPE && (chat_hold || chat_edit || chat_wheel)) {
            if (composing) return 0;
            chat_clear(); escape_down=1; return 1;
        }
        if (chat_edit) {
            // IME uses VK_PROCESSKEY (and related VK_IME_* messages) to start
            // and advance composition. Let the window/IME process those keys.
            if (chat_ime_key(key)) return 0;
            // Keep the original menu from seeing input-method switching keys.
            // Ctrl+Space is the Microsoft Pinyin open/close shortcut. Other
            // IME-specific combinations are offered to ImmProcessKey first.
            if (!repeat && key==VK_SPACE &&
                (GetKeyState(VK_CONTROL)&0x8000) &&
                !(GetKeyState(VK_MENU)&0x8000)) {
                chat_ime_toggle(); return 1;
            }
            if (key==VK_SHIFT || key==VK_CONTROL || key==VK_MENU ||
                key==VK_LSHIFT || key==VK_RSHIFT || key==VK_LCONTROL ||
                key==VK_RCONTROL || key==VK_LMENU || key==VK_RMENU) {
                DefSubclassProc(w,msg,key,lp); return 1;
            }
            // TranslateMessage may deliver the opening T after its key-up.
            // Only a fresh printable key can start another T.
            if (key=='T' && !repeat) chat_skip_key=0;
            if (key==VK_RETURN && !repeat && !composing && name_count<ARRAYSIZE(name_text)) {
                name_text[name_count++]=L'\r';
                return 1;
            }
            // WM_CHAR is produced by TranslateMessage, independent of Slate.
            // Let the focused EditableText receive regular keys and IME input.
            return 0;
        }
        if (chat_wheel && !repeat &&
            !(GetKeyState(VK_CONTROL)&0x8000) && !(GetKeyState(VK_MENU)&0x8000)) {
            if (key=='A') { chat_page=-1; return 1; }
            if (key=='D') { chat_page=1; return 1; }
        }
        if (chat_hold || chat_wheel) return 1;
        if (!repeat && !(GetKeyState(VK_CONTROL)&0x8000) && !(GetKeyState(VK_MENU)&0x8000)) {
            if (key=='T' || key==VK_RETURN) {
                chat_edit=1; name_count=ime_echo=0; chat_skip_key=(int)key;
                chat_ime_focus(1); return 1;
            }
            if (key=='E') {
                chat_hold=GetTickCount64(); chat_down=lp; return 1;
            }
        }
    }
    if (msg==WM_KEYUP || msg==WM_SYSKEYUP) {
        if (chat_edit && (key==VK_SHIFT || key==VK_CONTROL || key==VK_MENU ||
            key==VK_LSHIFT || key==VK_RSHIFT || key==VK_LCONTROL ||
            key==VK_RCONTROL || key==VK_LMENU || key==VK_RMENU)) {
            DefSubclassProc(w,msg,key,lp); return 1;
        }
        if ((chat_edit || chat_wheel) && key!='E') return 1;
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
            return 0;
        }
        if (chat_hold || chat_wheel) return 1;
    }
    if (msg==WM_IME_COMPOSITION && chat_edit && (lp & GCS_RESULTSTR)) {
        return 0;
    }
    if (msg==WM_IME_CHAR && chat_edit) {
        return 0;
    }
    if (msg==WM_UNICHAR && chat_edit && key != UNICODE_NOCHAR) {
        return 0;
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
    if (lua_toboolean(L,4)) {chat_clear();chat_edit=1;name_count=0;chat_ime_focus(1);}
    if (chat_hold && !chat_wheel && chat_updated-chat_hold>=320) chat_wheel=1;
    lua_pushstring(L,chat_edit?"edit":chat_release?"send":chat_wheel?"wheel":chat_hold?"hold":"idle");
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
    lua_pushinteger(L,chat_page);chat_page=0;
    RECT r;
    if (chat_click && GetClientRect(guarded_window,&r) && r.right && r.bottom) {
        chat_click=0;
        lua_pushinteger(L,chat_x);lua_pushinteger(L,chat_y);
        lua_pushinteger(L,r.right);lua_pushinteger(L,r.bottom);
        return 8;
    }
    return 4;
}
