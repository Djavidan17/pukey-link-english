// File selection and media decoding run off the game thread. Network data
// never supplies file names or paths. Peer media uses an isolated cache.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <commdlg.h>
#include <wincodec.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>
#include <bcrypt.h>
#include <filesystem>
#include <vector>
#include <string>
#include <algorithm>
#include <fstream>
#include <atomic>
#include <memory>
#include <stdexcept>
extern "C" {
#include "lua.h"
#include "lauxlib.h"
}
#pragma comment(lib,"ole32.lib")
#pragma comment(lib,"uuid.lib")
#pragma comment(lib,"comdlg32.lib")
#pragma comment(lib,"windowscodecs.lib")
#pragma comment(lib,"mfplat.lib")
#pragma comment(lib,"mfreadwrite.lib")
#pragma comment(lib,"mfuuid.lib")
using Microsoft::WRL::ComPtr;
namespace fs=std::filesystem;
namespace {
void ok(HRESULT r){ if(FAILED(r)) throw std::runtime_error("Couldn't decode the file. Check its format"); }
// Normalized to 1/10000 of the input canvas. Ignore isolated specks
// and store one stable envelope per take to avoid pumping during playback.
struct Bounds {
    unsigned x0=10000,y0=10000,x1=0,y1=0;
    void include(const std::vector<BYTE>& bgra,unsigned w,unsigned h) {
        std::vector<unsigned> rows(h),cols(w);
        for(unsigned y=0;y<h;y++) for(unsigned x=0;x<w;x++){
            if(bgra[(size_t(y)*w+x)*4+3]>=96){rows[y]++;cols[x]++;}
        }
        unsigned l=w,t=h,r=0,b=0;
        for(unsigned x=0;x<w;x++)if(cols[x]>h/300){l=std::min(l,x);r=x+1;}
        for(unsigned y=0;y<h;y++)if(rows[y]>w/300){t=std::min(t,y);b=y+1;}
        if(l>=r||t>=b)return;
        x0=std::min(x0,l*10000/w);x1=std::max(x1,(r*10000+w-1)/w);
        y0=std::min(y0,t*10000/h);y1=std::max(y1,(b*10000+h-1)/h);
    }
    std::string text()const {
        if(x1<=x0+200||y1<=y0+200)return "0.0.10000.10000";
        return std::to_string(x0)+"."+std::to_string(y0)+"."+std::to_string(x1)+"."+std::to_string(y1);
    }
};
struct Item { std::string hash; unsigned ms; bool chroma, fresh; Bounds fit; };
struct Job {
    HWND owner{};
    fs::path root;
    std::vector<Item> media;
    std::string error;
    unsigned rejected=0;
    std::atomic<bool> done{false};
};
// Only the game thread modifies this pointer. The worker releases its last
// reference through done. Never run a C++ destructor on a live worker at exit.
Job* job=nullptr;
fs::path directory(){
    wchar_t root[32768];
    DWORD n=GetEnvironmentVariableW(L"PHANTOM_NATIVE_PROFILE",root,32768);
    if(!n||n>=32768||!fs::path(root).is_absolute())throw std::runtime_error("No character folder");
    return fs::path(root)/L"Characters";
}
std::wstring stage(){
    ULONGLONG token;
    if(BCryptGenRandom(nullptr,(PUCHAR)&token,sizeof(token),BCRYPT_USE_SYSTEM_PREFERRED_RNG))
        throw std::runtime_error("Couldn't create a temporary file");
    return L"stage-"+std::to_wstring(token);
}
void dimensions(unsigned w,unsigned h){
    if(!w||!h||w>8192||h>8192||uint64_t(w)*h>16777216)
        throw std::runtime_error("Resolution too high. Use media under 16 megapixels");
}
// A green edge is evidence of a backdrop, not a green costume. Keep
// transparent artwork intact. Movies use the original shader at runtime.
bool keyPreview(std::vector<BYTE>& pixels,unsigned w,unsigned h){
    auto green=[](const BYTE* p){return int(p[1])-std::max(int(p[0]),int(p[2]));};
    unsigned hits=0;
    for(unsigned i=0;i<64;i++){
        const unsigned x=i*(w-1)/63,y=i*(h-1)/63;
        for(unsigned n:{x,(h-1)*w+x,y*w,y*w+w-1}){
            auto p=&pixels[size_t(n)*4];
            if(p[3]<250)return false;
            if(p[1]>=160 && green(p)>=110)hits++;
        }
    }
    if(hits<192)return false;
    for(size_t i=0;i<pixels.size();i+=4){
        auto p=pixels.data()+i;
        int excess=green(p);
        if(excess<=18)continue;
        int alpha=std::clamp((116-excess)*255/98,0,255);
        p[3]=BYTE(p[3]*alpha/255);
        p[1]=BYTE(p[1]-excess+12);
    }
    return true;
}
bool png(IWICImagingFactory* factory,IWICBitmapSource* image,const fs::path& target,Bounds& fit){
    UINT w=0,h=0;
    ok(image->GetSize(&w,&h)); dimensions(w,h);
    ComPtr<IWICStream> stream;
    ok(factory->CreateStream(&stream));
    ok(stream->InitializeFromFilename(target.c_str(),GENERIC_WRITE));
    ComPtr<IWICBitmapEncoder> enc;
    ok(factory->CreateEncoder(GUID_ContainerFormatPng,nullptr,&enc));
    ok(enc->Initialize(stream.Get(),WICBitmapEncoderNoCache));
    ComPtr<IWICBitmapFrameEncode> frame;
    ok(enc->CreateNewFrame(&frame,nullptr));
    ok(frame->Initialize(nullptr)); ok(frame->SetSize(w,h));
    WICPixelFormatGUID format=GUID_WICPixelFormat32bppBGRA;
    ok(frame->SetPixelFormat(&format));
    ComPtr<IWICBitmapSource> converted;
    ok(WICConvertBitmapSource(format,image,&converted));
    if(format!=GUID_WICPixelFormat32bppBGRA)throw std::runtime_error("Couldn't convert the file");
    std::vector<BYTE> pixels(size_t(w)*h*4);
    ok(converted->CopyPixels(nullptr,w*4,(UINT)pixels.size(),pixels.data()));
    bool chroma=keyPreview(pixels,w,h);
    fit.include(pixels,w,h);
    ok(frame->WritePixels(h,w*4,(UINT)pixels.size(),pixels.data()));
    ok(frame->Commit());ok(enc->Commit());
    return chroma;
}
bool picture(IWICImagingFactory* factory,const fs::path& file,const fs::path& target,Bounds& fit){
    ComPtr<IWICBitmapDecoder> decoder;
    ok(factory->CreateDecoderFromFilename(file.c_str(),nullptr,GENERIC_READ,WICDecodeMetadataCacheOnDemand,&decoder));
    GUID container{};
    ok(decoder->GetContainerFormat(&container));
    if(container!=GUID_ContainerFormatPng && container!=GUID_ContainerFormatJpeg && container!=GUID_ContainerFormatBmp)
        throw std::runtime_error("Only PNG, JPG and BMP images are supported");
    ComPtr<IWICBitmapFrameDecode> source;
    ok(decoder->GetFrame(0,&source));
    return png(factory,source.Get(),target,fit);
}
unsigned video(IWICImagingFactory* factory,const fs::path& file,const fs::path& target,bool& chroma,Bounds& fit){
    ComPtr<IMFAttributes> attributes;
    ok(MFCreateAttributes(&attributes,1));
    ok(attributes->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING,TRUE));
    ComPtr<IMFSourceReader> reader;
    ok(MFCreateSourceReaderFromURL(file.c_str(),attributes.Get(),&reader));
    const DWORD stream=MF_SOURCE_READER_FIRST_VIDEO_STREAM;
    ComPtr<IMFMediaType> original;
    ok(reader->GetNativeMediaType(stream,0,&original));
    GUID codec{};
    ok(original->GetGUID(MF_MT_SUBTYPE,&codec));
    if(codec!=MFVideoFormat_H264) throw std::runtime_error("Use an H.264 MP4");
    PROPVARIANT duration{};
    ok(reader->GetPresentationAttribute(MF_SOURCE_READER_MEDIASOURCE,MF_PD_DURATION,&duration));
    ULONGLONG ticks=duration.vt==VT_UI8 ? duration.uhVal.QuadPart : 0;
    PropVariantClear(&duration);
    if(!ticks || ticks>60000000ULL) throw std::runtime_error("Animations must be longer than 0 and at most 6 seconds");
    UINT32 w=0,h=0;
    ok(MFGetAttributeSize(original.Get(),MF_MT_FRAME_SIZE,&w,&h));
    dimensions(w,h);
    ComPtr<IMFMediaType> type;
    ok(MFCreateMediaType(&type));
    ok(type->SetGUID(MF_MT_MAJOR_TYPE,MFMediaType_Video));
    ok(type->SetGUID(MF_MT_SUBTYPE,MFVideoFormat_RGB32));
    ok(reader->SetCurrentMediaType(stream,nullptr,type.Get()));
    ComPtr<IMFMediaType> active;
    ok(reader->GetCurrentMediaType(stream,&active));
    ok(MFGetAttributeSize(active.Get(),MF_MT_FRAME_SIZE,&w,&h));
    dimensions(w,h);
    auto readFrame=[&]() {
        ComPtr<IMFSample> sample;
        for(int i=0;!sample&&i<16;i++){
            DWORD flags=0;
            ok(reader->ReadSample(stream,0,nullptr,&flags,nullptr,&sample));
            if(flags&(MF_SOURCE_READERF_ENDOFSTREAM|MF_SOURCE_READERF_ERROR|MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED))break;
        }
        if(!sample)throw std::runtime_error("The animation's first frame can't be read");
        ComPtr<IMFMediaBuffer> buffer;
        ok(sample->ConvertToContiguousBuffer(&buffer));
        std::vector<BYTE> pixels(size_t(w)*h*4);
        ComPtr<IMF2DBuffer> plane;
        if(SUCCEEDED(buffer.As(&plane))){
            BYTE* top=nullptr;LONG pitch=0;
            ok(plane->Lock2D(&top,&pitch));
            auto hr=MFCopyImage(pixels.data(),w*4,top,pitch,w*4,h);
            plane->Unlock2D();ok(hr);
        }else{
            DWORD len=0;BYTE* data=nullptr;
            ok(buffer->Lock(&data,nullptr,&len));
            if(len==pixels.size())memcpy(pixels.data(),data,len);
            buffer->Unlock();
            if(len!=pixels.size())throw std::runtime_error("Invalid animation frame format");
        }
        for(size_t i=3;i<pixels.size();i+=4)pixels[i]=255;
        return pixels;
    };
    auto pixels=readFrame();
    ComPtr<IWICBitmap> bitmap;
    ok(factory->CreateBitmapFromMemory(w,h,GUID_WICPixelFormat32bppBGRA,w*4,(UINT)pixels.size(),pixels.data(),&bitmap));
    chroma=png(factory,bitmap.Get(),target,fit);
    if(chroma && ticks>2000000){
        bitmap.Reset();
        std::vector<BYTE>().swap(pixels);
        // Keep the first frame as the picker preview. Only sample additional
        // frames for sizing. A failed seek must not invalidate a usable clip.
        for(int i=1;i<=4;i++){
            PROPVARIANT pos{};pos.vt=VT_I8;pos.hVal.QuadPart=ticks*i/5;
            if(FAILED(reader->SetCurrentPosition(GUID_NULL,pos)))break;
            try{
                auto sample=readFrame();
                if(keyPreview(sample,w,h))fit.include(sample,w,h);
            }catch(const std::runtime_error&){break;}
        }
    }
    return (unsigned)((ticks+9999)/10000);
}
std::string digest(const fs::path& path){
    BCRYPT_ALG_HANDLE alg=nullptr;BCRYPT_HASH_HANDLE hash=nullptr;
    unsigned char out[32]{};
    std::ifstream in(path,std::ios::binary);
    std::vector<unsigned char> buf(65536);
    bool good=in && BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,nullptr,0)==0 &&
        BCryptCreateHash(alg,&hash,nullptr,0,nullptr,0,0)==0;
    while(good && in.read((char*)buf.data(),buf.size()).gcount())
        good=BCryptHashData(hash,buf.data(),(ULONG)in.gcount(),0)==0;
    good=good && in.eof() && !in.bad() && BCryptFinishHash(hash,out,sizeof out,0)==0;
    if(hash) BCryptDestroyHash(hash);
    if(alg) BCryptCloseAlgorithmProvider(alg,0);
    if(!good) throw std::runtime_error("Couldn't read the file");
    std::string result;
    for(auto b:out) { result+="0123456789abcdef"[b>>4]; result+="0123456789abcdef"[b&15]; }
    return result;
}
struct Temp {
    fs::path file;
    ~Temp(){ if(!file.empty())DeleteFileW(file.c_str()); }
    void commit(const fs::path& dest){
        if(!MoveFileExW(file.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH))
            throw std::runtime_error("Couldn't save the file");
        file.clear();
    }
};
Item add(IWICImagingFactory* factory,const fs::path& dir,const fs::path& src){
    if(!src.is_absolute() || !fs::is_regular_file(src) || fs::file_size(src)>128ULL*1024*1024)
        throw std::runtime_error("Use a local file under 128 MB");
    const bool film=_wcsicmp(src.extension().c_str(),L".mp4")==0;
    // Decode only the local copy so the file cannot change between inspection and storage.
    auto stem=stage();
    fs::path tmp=dir/(stem+(film?L".mp4":L".img"));
    if(!CopyFileW(src.c_str(),tmp.c_str(),TRUE))throw std::runtime_error("Couldn't copy the file");
    SetFileAttributesW(tmp.c_str(),FILE_ATTRIBUTE_NORMAL);
    Temp input{tmp};
    Temp preview{dir/(stem+L".png")};
    unsigned ms=0;
    bool chroma=false;
    Bounds fit;
    if(film)ms=video(factory,tmp,preview.file,chroma,fit);
    else chroma=picture(factory,tmp,preview.file,fit);
    const std::string key=digest(tmp);
    const bool fresh=!fs::exists(dir/(key+".png")) && !fs::exists(dir/(key+".mp4"));
    if(film)input.commit(dir/(key+".mp4"));
    preview.commit(dir/(key+".png"));
    return {key,ms,chroma,fresh,fit};
}
void process(Job& state,const std::vector<fs::path>& paths){
    if(paths.empty())return;
    fs::create_directories(state.root);
    auto attr=GetFileAttributesW(state.root.c_str());
    if(attr==INVALID_FILE_ATTRIBUTES || (attr&FILE_ATTRIBUTE_REPARSE_POINT))throw std::runtime_error("The character folder is unavailable");
    ComPtr<IWICImagingFactory> factory;
    ok(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&factory)));
    bool media=SUCCEEDED(MFStartup(MF_VERSION));
    for(auto& file:paths){
        try {
            if(state.media.size()>=16)throw std::runtime_error("Choose up to 16 files at a time");
            state.media.push_back(add(factory.Get(),state.root,file));
        }catch(const std::runtime_error& e){
            state.rejected++;
            state.error=dynamic_cast<const fs::filesystem_error*>(&e)?"Couldn't read the file":e.what();
        }catch(...){state.rejected++;state.error="Couldn't read the file";}
    }
    if(media)MFShutdown();
}
DWORD WINAPI selectFiles(LPVOID arg){
    Job& state=*(Job*)arg;
    const HRESULT init=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    try {
        ok(init);
        std::vector<wchar_t> buf(65536);
        OPENFILENAMEW ofn={sizeof ofn};
        ofn.hwndOwner=state.owner;
        ofn.lpstrFilter=L"Images and animations\0*.png;*.jpg;*.jpeg;*.bmp;*.mp4\0Images\0*.png;*.jpg;*.jpeg;*.bmp\0MP4 animations\0*.mp4\0\0";
        ofn.lpstrTitle=L"Choose character media (multiple allowed, animations up to 6 seconds)";
        ofn.lpstrFile=buf.data(); ofn.nMaxFile=(DWORD)buf.size();
        ofn.Flags=OFN_ALLOWMULTISELECT|OFN_EXPLORER|OFN_FILEMUSTEXIST|OFN_PATHMUSTEXIST|OFN_NOCHANGEDIR|OFN_DONTADDTORECENT;
        if(GetOpenFileNameW(&ofn)){
            std::vector<fs::path> files;
            fs::path first(buf.data());
            const wchar_t* item=buf.data()+wcslen(buf.data())+1;
            if(!*item)files.push_back(first);
            else while(*item){files.push_back(first/item); item+=wcslen(item)+1;}
            process(state,files);
        }else if(CommDlgExtendedError())state.error="Couldn't open the file picker. Choose fewer files at once";
    }catch(...){state.error="Couldn't open the character media";}
    if(SUCCEEDED(init))CoUninitialize();
    state.done=true;
    return 0;
}
int pick(lua_State* L){
    if(job)return 0;
    HMODULE module;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_PIN,
                           (LPCWSTR)&job,&module))return 0;
    auto task=std::make_unique<Job>();
    try {task->root=directory();}catch(...){return 0;}
    task->owner=GetForegroundWindow();
    DWORD pid=0;GetWindowThreadProcessId(task->owner,&pid);
    if(pid!=GetCurrentProcessId())task->owner=nullptr;
    HANDLE thread=CreateThread(nullptr,0,selectFiles,task.get(),0,nullptr);
    if(!thread)return 0;
    job=task.release();CloseHandle(thread);
    lua_pushboolean(L,1);return 1;
}
int poll(lua_State* L){
    if(!job||!job->done)return 0;
    lua_createtable(L,(int)job->media.size(),0);
    int i=0;
    for(auto& item:job->media){
        lua_createtable(L,0,5);
        lua_pushstring(L,item.hash.c_str());lua_setfield(L,-2,"hash");
        lua_pushinteger(L,item.ms);lua_setfield(L,-2,"ms");
        lua_pushstring(L,item.fit.text().c_str());lua_setfield(L,-2,"fit");
        lua_pushboolean(L,item.chroma);lua_setfield(L,-2,"chroma");
        lua_pushboolean(L,item.fresh);lua_setfield(L,-2,"fresh");
        lua_rawseti(L,-2,++i);
    }
    if(job->error.empty())lua_pushnil(L);else lua_pushstring(L,job->error.c_str());
    delete job;job=nullptr;return 2;
}
int save(lua_State* L){
    size_t len=0;
    auto data=luaL_checklstring(L,1,&len);
    if(job||!len||len>4194304)return 0;
    try {
        auto root=directory();
        auto attr=GetFileAttributesW(root.c_str());
        if(attr==INVALID_FILE_ATTRIBUTES || (attr&FILE_ATTRIBUTE_REPARSE_POINT))return 0;
        Temp tmp{root/(stage()+L".txt")};
        std::ofstream out(tmp.file,std::ios::binary);
        out.write(data,len);out.close();
        if(!out)return 0;
        tmp.commit(root/L"roles.txt");
    }catch(...){return 0;}
    lua_pushboolean(L,1);return 1;
}
#include "peer_media.inl"
}
extern "C" void register_character_files(lua_State* L){
    lua_pushcfunction(L,newPeer);lua_setfield(L,-2,"peerMedia");
    lua_pushcfunction(L,pushPeer);lua_setfield(L,-2,"peerWrite");
    lua_pushcfunction(L,pollPeer);lua_setfield(L,-2,"peerPoll");
    lua_pushcfunction(L,save);lua_setfield(L,-2,"characterSave");
    lua_pushcfunction(L,pick);lua_setfield(L,-2,"characterPick");
    lua_pushcfunction(L,poll);lua_setfield(L,-2,"characterPoll");
}
