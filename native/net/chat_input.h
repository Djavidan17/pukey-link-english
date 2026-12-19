// Included by the Unreal window subclass on its owning thread. The native
// layer owns chat hotkeys and pointer capture. Slate's EditableText owns all
// Unicode text and IME composition.
static int chat_enabled, chat_edit, chat_wheel, chat_release, chat_submit, chat_skip_key;
static int chat_bar, chat_picker, chat_scroll, chat_press, chat_click, chat_x, chat_y, chat_page;
static ULONGLONG chat_hold, chat_updated;
static LPARAM chat_down;
/*
 * Keep the original v1.3.1 text path as the authoritative editor input.
 * Slate still owns the window focus and IME context, but a transparent
 * EditableText is not a reliable source of committed text in every UE4SS
 * build.  The native window therefore queues committed WM_CHAR/IME result
 * text and Lua applies it to the same visible draft row as the first build.
 */
static char chat_text[4096];
static unsigned chat_text_len;
static WCHAR chat_high_surrogate;
static int chat_skip_return_char, chat_skip_backspace_char;
static ULONGLONG chat_suppress_ime_char_until;
static int chat_cursor_balance, chat_cursor_active;
static int chat_ime_ready;
static int chat_ime_active;
static unsigned chat_ime_char_start;
static HWND chat_input_window;
static ATOM chat_input_class;
static int chat_window(HWND w, UINT msg, WPARAM key, LPARAM lp);
static LRESULT CALLBACK chat_input_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam);

static void chat_input_destroy(void) {
    HWND window=chat_input_window;
    chat_input_window=NULL;
    if (window && IsWindow(window)) DestroyWindow(window);
}

static void chat_text_clear(void) {
    chat_text_len = 0;
    chat_high_surrogate = 0;
    chat_skip_return_char = chat_skip_backspace_char = 0;
    chat_suppress_ime_char_until = 0;
    chat_ime_ready = 0;
    chat_ime_active = 0;
    chat_ime_char_start = 0;
}

static void chat_text_bytes(const char *text, int count) {
    if (!text || count <= 0) return;
    if (count > (int)sizeof(chat_text) - 1 - (int)chat_text_len)
        count = (int)sizeof(chat_text) - 1 - (int)chat_text_len;
    if (count <= 0) return;
    memcpy(chat_text + chat_text_len, text, (size_t)count);
    chat_text_len += (unsigned)count;
    chat_text[chat_text_len] = 0;
}

static void chat_text_utf16(const WCHAR *text, int count) {
    if (!text || count <= 0) return;
    int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
                                    text, count, NULL, 0, NULL, NULL);
    if (bytes <= 0)
        bytes = WideCharToMultiByte(CP_UTF8, 0, text, count, NULL, 0, NULL, NULL);
    if (bytes <= 0 || bytes > (int)sizeof(chat_text) - 1 - (int)chat_text_len) return;
    WideCharToMultiByte(CP_UTF8, 0, text, count,
                        chat_text + chat_text_len, bytes, NULL, NULL);
    chat_text_len += (unsigned)bytes;
    chat_text[chat_text_len] = 0;
}

static void chat_text_codeunit(WCHAR value) {
    WCHAR pair[2];
    if (chat_high_surrogate) {
        if (value >= 0xDC00 && value <= 0xDFFF) {
            pair[0] = chat_high_surrogate; pair[1] = value;
            chat_text_utf16(pair, 2);
            chat_high_surrogate = 0;
            return;
        }
        chat_text_utf16(&chat_high_surrogate, 1);
        chat_high_surrogate = 0;
    }
    if (value >= 0xD800 && value <= 0xDBFF) {
        chat_high_surrogate = value;
        return;
    }
    chat_text_utf16(&value, 1);
}

static void chat_text_codepoint(unsigned value) {
    if (value <= 0xFFFF) {
        chat_text_codeunit((WCHAR)value);
        return;
    }
    if (value > 0x10FFFF) return;
    value -= 0x10000;
    WCHAR pair[2]={(WCHAR)(0xD800+(value>>10)),(WCHAR)(0xDC00+(value&0x3FF))};
    chat_text_utf16(pair,2);
}

static void chat_text_result(HWND window) {
    HIMC context = ImmGetContext(window);
    if (!context) return;
    LONG bytes = ImmGetCompositionStringW(context, GCS_RESULTSTR, NULL, 0);
    if (bytes > 0 && bytes <= 2048) {
        WCHAR result[1024];
        LONG got = ImmGetCompositionStringW(context, GCS_RESULTSTR,
                                             result, (DWORD)sizeof(result));
        if (got > 0) {
            if (chat_ime_active && chat_ime_char_start<=chat_text_len) {
                /* Some IMEs echo a result through WM_IME_CHAR before sending
                 * GCS_RESULTSTR. Replace that provisional echo with the
                 * authoritative result string instead of duplicating it. */
                chat_text_len=chat_ime_char_start;
                chat_text[chat_text_len]=0;
            }
            chat_text_utf16(result, got / (LONG)sizeof(WCHAR));
            /* Legacy IMEs can echo the same result through WM_IME_CHAR. */
            chat_suppress_ime_char_until = GetTickCount64()+100;
        }
    }
    ImmReleaseContext(window, context);
}

static void chat_text_clipboard(HWND window) {
    if (!OpenClipboard(window)) return;
    HANDLE handle = GetClipboardData(CF_UNICODETEXT);
    WCHAR *value = handle ? (WCHAR*)GlobalLock(handle) : NULL;
    if (value) {
        for (WCHAR *p=value; *p; ++p) {
            /* A pasted line break must never submit the message implicitly. */
            if (*p=='\r' || *p=='\n') continue;
            if (*p=='\t') chat_text_codeunit(L' ');
            else if (*p>=L' ') chat_text_codeunit(*p);
        }
        GlobalUnlock(handle);
    }
    CloseClipboard();
}

static void chat_ime_attach(HWND window) {
    if (!window || chat_ime_ready) return;
    /* Use the same default HIMC as the active Windows keyboard layout.  This
     * does not load a layout or change its open/conversion state. */
    ImmAssociateContextEx(window, NULL, IACE_DEFAULT);
    if (!chat_input_class) {
        WNDCLASSW klass={0};
        klass.lpfnWndProc=chat_input_proc;
        klass.hInstance=GetModuleHandleW(NULL);
        klass.lpszClassName=L"PhantomToastNativeChatInput";
        /* Keep the native arrow underneath the game's Slate cursor image. */
        klass.hCursor=LoadCursorW(NULL,(LPCWSTR)IDC_ARROW);
        chat_input_class=RegisterClassW(&klass);
    }
    if (!chat_input_window && chat_input_class) {
        chat_input_window=CreateWindowExW(WS_EX_TRANSPARENT,
            L"PhantomToastNativeChatInput",L"",WS_CHILD|WS_VISIBLE,
            0,0,2,2,window,NULL,GetModuleHandleW(NULL),NULL);
        if (chat_input_window) {
            RECT client={0};
            GetClientRect(window,&client);
            int x=client.right>0 ? client.right*52/1920 : 52;
            int y=client.bottom>0 ? client.bottom*979/1080 : 979;
            SetWindowPos(chat_input_window,NULL,x,y,2,2,
                SWP_NOZORDER|SWP_NOACTIVATE|SWP_SHOWWINDOW);
            ImmAssociateContextEx(chat_input_window,NULL,IACE_DEFAULT);
            SetFocus(chat_input_window);
        }
    }
    chat_ime_ready = 1;
}

static int chat_ime_composing(HWND window) {
    if (!window) return 0;
    HIMC context=ImmGetContext(window);
    if (!context) return 0;
    LONG bytes=ImmGetCompositionStringW(context,GCS_COMPSTR,NULL,0);
    ImmReleaseContext(window,context);
    return bytes>0;
}

static void chat_ime_toggle(HWND window) {
    if (!window) return;
    chat_ime_attach(window);
    HIMC context=ImmGetContext(window);
    if (context) {
        ImmSetOpenStatus(context,!ImmGetOpenStatus(context));
        ImmReleaseContext(window,context);
    }
}

static void chat_cursor(int enable) {
    if (!enable) {
        while (chat_cursor_balance>0) {
            ShowCursor(FALSE);
            --chat_cursor_balance;
        }
        chat_cursor_active=0;
        return;
    }
    if (!guarded_window) return;
    CURSORINFO info={sizeof(info)};
    int visible=GetCursorInfo(&info) && (info.flags & CURSOR_SHOWING);
    if (!visible) {
        /* The game can start with a negative process cursor count.  A bounded
         * repair makes the pointer visible without the old infinite wait. */
        SetCursor(LoadCursorW(NULL,(LPCWSTR)IDC_ARROW));
        int attempts=chat_cursor_active?1:32;
        while (!visible && attempts-->0) {
            int result=ShowCursor(TRUE);
            ++chat_cursor_balance;
            visible=result>=0;
            if (!visible) {
                info.cbSize=sizeof(info);
                visible=GetCursorInfo(&info) && (info.flags & CURSOR_SHOWING);
            }
        }
    }
    chat_cursor_active=1;
}
static void chat_clear(void) {
    chat_cursor(0);
    chat_input_destroy();
    chat_text_clear();
    chat_edit = chat_wheel = chat_release = chat_submit = chat_skip_key = 0;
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
    // IME candidate windows and layout switches can temporarily move native
    // focus away from Unreal. Do not tear down an active editor on WM_KILLFOCUS
    // or the candidate composition is lost before it can commit to Slate.
    if (msg==WM_NCDESTROY ||
        (!chat_edit && !chat_hold && !chat_wheel && GetTickCount64()-chat_updated>1500)) {
        chat_clear(); chat_enabled=0; return 0;
    }
    // Keep focus, IME composition and layout changes on the normal Windows
    // path.  Only committed text is copied below.  No layout or conversion
    // mode is selected here, so the player remains free to switch IMEs.
    if (chat_edit && (msg==WM_SETFOCUS || msg==WM_KILLFOCUS ||
        msg==WM_INPUTLANGCHANGEREQUEST || msg==WM_INPUTLANGCHANGE)) return 0;
    if (msg==WM_IME_STARTCOMPOSITION && chat_edit) {
        chat_ime_active=1;
        chat_ime_char_start=chat_text_len;
        return 0;
    }
    if (msg==WM_IME_ENDCOMPOSITION && chat_edit) {
        chat_ime_active=0;
        return 0;
    }
    if (msg==WM_IME_COMPOSITION && chat_edit) {
        if (lp & GCS_RESULTSTR) chat_text_result(w);
        /* Let Slate and the system IME finish the composition lifecycle too.
         * Lua consumes the native UTF-8 result, so forwarding this message
         * does not duplicate visible text. */
        return 0;
    }
    if (msg==WM_KEYDOWN || msg==WM_SYSKEYDOWN) {
        int repeat=(lp & (1L<<30))!=0;
        if (key==VK_ESCAPE && (chat_hold || chat_edit || chat_wheel)) {
            if (composing) return 0;
            chat_clear(); escape_down=1; return 1;
        }
        if (chat_edit) {
            // Enter is a command handled by Lua after it reads the current
            // EditableText value. Every other key continues to Slate so
            // editing, selection, clipboard shortcuts and IME processing
            // stay native. Movement and camera input are blocked by the
            // per-frame controller lock in chat_ui.lua.
            if (key==VK_RETURN && !repeat && !composing) {
                /* A few UE/IME combinations do not deliver
                 * WM_IME_STARTCOMPOSITION to the subclass, but the HIMC
                 * still contains a live pre-edit string.  Let the IME use
                 * Enter to confirm its candidate in that case. */
                if (chat_ime_composing(w)) return 0;
                chat_submit=1;
                chat_text_bytes("\r",1);
                chat_skip_return_char=1;
                return 1;
            }
            if (key==VK_BACK) {
                if (chat_ime_composing(w)) return 0;
                if (!repeat) chat_skip_backspace_char=1;
                chat_text_bytes("\b",1);
                return 1;
            }
            /* Ctrl+Space is the standard player-controlled Chinese
             * IME-mode switch.  Toggle the current IME only, without loading
             * or selecting a keyboard layout.  Win+Space and other Windows
             * layout shortcuts continue through the normal window path. */
            if (!repeat && key==VK_SPACE &&
                (GetKeyState(VK_CONTROL)&0x8000) &&
                !(GetKeyState(VK_MENU)&0x8000)) {
                chat_ime_toggle(w);
                return 1;
            }
            if (!repeat && key=='V' &&
                (GetKeyState(VK_CONTROL)&0x8000) &&
                !(GetKeyState(VK_MENU)&0x8000)) {
                chat_text_clipboard(w);
                return 1;
            }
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
                chat_edit=1; chat_submit=0; chat_skip_key=(int)key;
                chat_cursor(1); return 1;
            }
            if (key=='E') {
                chat_hold=GetTickCount64(); chat_down=lp; return 1;
            }
        }
    }
    if (msg==WM_KEYUP || msg==WM_SYSKEYUP) {
        if (chat_edit) return 0;
        if (chat_wheel && key!='E') return 1;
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
            if (chat_skip_key && ((chat_skip_key=='T' && (key=='T'||key=='t')) ||
                (chat_skip_key==VK_RETURN && key=='\r'))) {
                chat_skip_key=0;
                return 1;
            }
            chat_skip_key=0;
            if (key=='\r' && chat_skip_return_char) {
                chat_skip_return_char=0;
                return 1;
            }
            if (key=='\b' && chat_skip_backspace_char) {
                chat_skip_backspace_char=0;
                return 1;
            }
            if (composing) return 1;
            chat_text_codeunit((WCHAR)key);
            return 1;
        }
        if (chat_hold || chat_wheel) return 1;
    }
    if (msg==WM_IME_CHAR && chat_edit) {
        if (GetTickCount64()<chat_suppress_ime_char_until) return 1;
        if (!chat_ime_active) {
            chat_ime_active=1;
            chat_ime_char_start=chat_text_len;
        }
        chat_text_codepoint((unsigned)key);
        return 1;
    }
    if (msg==WM_UNICHAR && chat_edit && key!=UNICODE_NOCHAR) {
        chat_text_codepoint((unsigned)key);
        return 1;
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

static LRESULT CALLBACK chat_input_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    /* Do not let the child teardown recurse into chat_clear while the parent
     * Unreal window is being destroyed. */
    if (message==WM_NCDESTROY) {
        if (chat_input_window==window) {
            chat_input_window=NULL;
            chat_ime_ready=0;
        }
        return DefWindowProcW(window,message,wparam,lparam);
    }
    if (message==WM_NCHITTEST) return HTTRANSPARENT;
    if (chat_window(window,message,wparam,lparam)) return 0;
    if (message==WM_PAINT) {
        PAINTSTRUCT paint;
        BeginPaint(window,&paint);
        EndPaint(window,&paint);
        return 0;
    }
    if (message==WM_ERASEBKGND) return 1;
    return DefWindowProcW(window,message,wparam,lparam);
}

static int chat_poll(lua_State *L) {
    int enable=guarded_window && lua_toboolean(L,1);
    if (!enable) {chat_clear();chat_enabled=0;return 0;}
    chat_updated=GetTickCount64();
    chat_enabled=1;chat_bar=lua_toboolean(L,2);chat_picker=lua_toboolean(L,3);
    if (lua_toboolean(L,4)) {chat_clear();chat_edit=1;chat_cursor(1);}
    if (chat_edit) {
        chat_ime_attach(guarded_window);
        if (chat_input_window && !composing &&
            !chat_ime_composing(chat_input_window)) SetFocus(chat_input_window);
    }
    if (chat_hold && !chat_wheel && chat_updated-chat_hold>=320) {
        chat_wheel=1;
        chat_cursor(1);
    }
    if (chat_edit || chat_wheel) chat_cursor(1);
    lua_pushstring(L,chat_edit?(chat_submit?"submit":"edit"):chat_release?"send":chat_wheel?"wheel":chat_hold?"hold":"idle");
    chat_submit=0;
    if (chat_release) chat_wheel=chat_release=0;
    if (chat_high_surrogate) {
        chat_text_utf16(&chat_high_surrogate,1);
        chat_high_surrogate=0;
    }
    lua_pushlstring(L,chat_text,(size_t)chat_text_len);
    chat_text_len=0;chat_text[0]=0;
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
