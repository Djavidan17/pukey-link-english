// Included inside character_files.cpp. Only this process chooses cache paths.
// Each room transfer owns an isolated folder; a worker retains it until decoding ends.
struct PeerMedia {
    fs::path parent,root,source;
    std::ofstream out;
    size_t size=0, total=0;
    unsigned count=0;
    bool film=false,failed=false;
    std::atomic<bool> done{false};
    bool busy=false;
    Item result{};
    ~PeerMedia(){
        out.close();
        if(parent.empty())return;
        std::error_code ec;
        // Only remove the flat files of this locally created session.
        if(!root.empty() && !(GetFileAttributesW(root.c_str()) & FILE_ATTRIBUTE_REPARSE_POINT)){
            fs::directory_iterator it(root,ec),end;
            while(!ec && it!=end){
                DeleteFileW(it->path().c_str());
                it.increment(ec);
            }
            RemoveDirectoryW(root.c_str());
        }
        RemoveDirectoryW(parent.c_str());
    }
};
using PeerRef=std::shared_ptr<PeerMedia>;
constexpr const char* peerType="PhantomToast.PeerMedia";
int gcPeer(lua_State* L){
    static_cast<PeerRef*>(luaL_checkudata(L,1,peerType))->~PeerRef();
    return 0;
}
int newPeer(lua_State* L){
    auto ref=new(lua_newuserdatauv(L,sizeof(PeerRef),0)) PeerRef();
    if(luaL_newmetatable(L,peerType)){
        lua_pushcfunction(L,gcPeer);lua_setfield(L,-2,"__gc");
    }
    lua_setmetatable(L,-2);
    try{
        auto name=L"PeerArt-"+stage();
        auto base=directory().parent_path()/name;
        auto state=std::make_shared<PeerMedia>();
        if(!fs::create_directory(base))return 0;
        state->parent=base;
        state->root=base/L"Characters";
        if(!fs::create_directory(state->root))return 0;
        *ref=state;
        lua_pushstring(L,std::string(name.begin(),name.end()).c_str());
        return 2;
    }catch(...){return 0;}
}
DWORD WINAPI decodePeer(LPVOID ptr){
    std::unique_ptr<PeerRef> ref(static_cast<PeerRef*>(ptr));
    auto& s=**ref;
    HRESULT init=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    bool mf=false;
    try{
        ok(init);
        if(s.film){ok(MFStartup(MF_VERSION));mf=true;}
        ComPtr<IWICImagingFactory> factory;
        ok(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&factory)));
        s.result=add(factory.Get(),s.root,s.source);
        auto bytes=fs::file_size(s.root/(s.result.hash+".png"));
        s.total+=bytes;
        if(s.total>256ull*1024*1024)s.failed=true;
    }catch(...){s.failed=true;}
    DeleteFileW(s.source.c_str());
    if(mf)MFShutdown();
    if(SUCCEEDED(init))CoUninitialize();
    s.done=true;
    return 0;
}
int pushPeer(lua_State* L){
    auto& ref=*static_cast<PeerRef*>(luaL_checkudata(L,1,peerType));
    if(!ref||ref->busy||ref->failed)return 0;
    auto& s=*ref;
    size_t n=0;
    auto data=luaL_checklstring(L,2,&n);
    bool film=lua_toboolean(L,3)!=0;
    if(!n||n>15360||s.size+n>128ull*1024*1024||s.total+n>256ull*1024*1024)return 0;
    try{
        if(!s.size){
            if(++s.count>224||n<12)return 0;
            if(film?memcmp(data+4,"ftyp",4)!=0:memcmp(data,"\x89PNG\r\n\x1a\n",8)!=0)return 0;
            s.film=film;
            s.source=s.root/(film?L"incoming.mp4":L"incoming.png");
            s.out.open(s.source,std::ios::binary|std::ios::trunc);
        }
        if(s.film!=film||!s.out.write(data,n))return 0;
        s.size+=n;s.total+=n;
        if(lua_toboolean(L,4)){
            s.out.close();
            if(!s.out)return 0;
            s.busy=true;s.done=false;
            auto task=std::make_unique<PeerRef>(ref);
            auto thread=CreateThread(nullptr,0,decodePeer,task.get(),0,nullptr);
            if(!thread)return 0;
            task.release();CloseHandle(thread);
        }
        lua_pushboolean(L,1);return 1;
    }catch(...){return 0;}
}
int pollPeer(lua_State* L){
    auto& ref=*static_cast<PeerRef*>(luaL_checkudata(L,1,peerType));
    if(!ref||!ref->busy||!ref->done)return 0;
    auto& s=*ref;
    s.busy=false;s.size=0;
    if(s.failed){lua_pushboolean(L,0);return 1;}
    lua_createtable(L,0,4);
    lua_pushstring(L,s.result.hash.c_str());lua_setfield(L,-2,"hash");
    lua_pushinteger(L,s.result.ms);lua_setfield(L,-2,"ms");
    lua_pushstring(L,s.result.fit.text().c_str());lua_setfield(L,-2,"fit");
    lua_pushboolean(L,s.result.chroma);lua_setfield(L,-2,"chroma");
    return 1;
}
