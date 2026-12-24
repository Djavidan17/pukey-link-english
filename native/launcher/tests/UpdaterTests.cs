using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

namespace PhantomToast.Native
{
    internal static class UpdaterTests
    {
        private static void Expect(bool result) { if (!result) throw new Exception("Unexpected updater result"); }
        private static void Reject(Action act)
        {
            try { act(); }
            catch (InvalidDataException) { return; }
            throw new Exception("Invalid update accepted");
        }
        private static Updates.Offer Parse(string data, string old)
        {
            using (var stream = new MemoryStream(Encoding.UTF8.GetBytes(data))) return Updates.Parse(stream, old);
        }
        private static byte[] Archive(params string[] extra)
        {
            using (var stream = new MemoryStream())
            {
                using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true))
                    foreach (var path in new[] { "together.exe", "UE4SS_v4.0.0.zip", "Mods/PhantomToastNative/Scripts/main.lua",
                        "Mods/PhantomToastNative/Scripts/phantomnet.dll" }.Concat(extra))
                        using (var output = zip.CreateEntry(path).Open()) output.WriteByte(42);
                return stream.ToArray();
            }
        }

        public static int Main(string[] args)
        {
            try { Run(args); return 0; }
            catch (Exception e) {
                Console.WriteLine(e.GetType().FullName);
                Console.WriteLine(e.Message);
                Console.WriteLine(e.StackTrace);
                return 1;
            }
        }
        private static void Run(string[] args)
        {
            if (args[0] == "github")
            {
                var online = Updates.Check("0.0.0");
                Console.WriteLine("GitHub latest v{0}, ZIP {1} bytes, signature available = {2}", online.Version, online.Size, online.Signed);
                Expect(online.Size>0);
                if (args.Length==2)
                {
                    using (var memory=new MemoryStream())
                    {
                        Updates.Download(online,false,memory,null);
                        memory.Position=0;
                        using (var local=File.OpenRead(args[1])) Expect(Updates.Hash(local)==Updates.Hash(memory));
                        Console.WriteLine("Public ZIP downloaded into memory and matched local SHA-256. No installation or execution.");
                    }
                }
                return;
            }
            var bin = AppDomain.CurrentDomain.BaseDirectory;
            var launcher = System.Reflection.Assembly.ReflectionOnlyLoadFrom(Path.Combine(bin, "together.exe"));
            var updater = System.Reflection.Assembly.ReflectionOnlyLoadFrom(Path.Combine(bin, "Check for Updates.exe"));
            Expect(launcher.EntryPoint.DeclaringType.FullName == typeof(Program).FullName);
            Expect(updater.EntryPoint.DeclaringType.FullName == typeof(StandaloneUpdater).FullName);
            Expect(updater.EntryPoint.GetParameters().Length == 0);
            Expect(updater.GetName().Version == launcher.GetName().Version);
            Console.WriteLine("Separate launcher and updater entry points and matching versions passed.");
            var root = Path.Combine(Path.GetFullPath(args[0]),"qa-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(root);
            string json = @"{""tag_name"":""v1.0.11"",""prerelease"":false,""draft"":false,""body"":""更新内容"",
                ""assets"":[{""name"":""PUKEY GODDESS SHOT TRICK Phantom Toast v1.0.11.zip"",""size"":9412896,""state"":""uploaded""},
                {""name"":""PUKEY GODDESS SHOT TRICK Phantom Toast v1.0.11.zip.sig"",""size"":384,""state"":""uploaded""}]}";
            var offer = Parse(json,"1.0.9");
            Expect(offer.Signed && offer.Notes=="更新内容" && offer.Size==9412896);
            string legacyJson = json.Replace("PUKEY GODDESS SHOT TRICK Phantom Toast v1.0.11", "PhantomToast-Native-1.0.11");
            var legacyOffer = Parse(legacyJson,"1.0.9");
            Expect(legacyOffer.Signed && legacyOffer.ZipUrl.EndsWith("/PhantomToast-Native-1.0.11.zip"));
            Expect(Parse(json,"1.0.11")==null && Parse(json,"1.1.0")==null);
            Expect(Updates.IdleTimeoutMs==300000);
            const string mirror="https://pan.quark.cn/s/a9BC_1-x?pwd=xy12";
            string linked=json.Replace("更新内容","[夸克网盘]("+mirror+")");
            Expect(Parse(linked,"1.0.10").Mirror==mirror);
            Expect(Updates.QuarkLink("夸克网盘："+mirror+"。")==mirror);
            Expect(Updates.QuarkLink("https://pan.quark.cn.invalid/s/bad")==null);
            Expect(Updates.QuarkLink("https://pan.quark.cn@invalid.com/s/bad")==null);
            Expect(Updates.QuarkLink("http://pan.quark.cn/s/bad")==null);
            Expect(Updates.QuarkLink("https://pan.quark.cn/s/../../redirect")==null);
            Expect(Updates.CachedMirror(root)==null && offer.Mirror==null);
            using (var data = new MemoryStream(Encoding.UTF8.GetBytes(linked)))
                Expect(Updates.Parse(data,"1.0.11",url=>Updates.CacheMirror(root,url))==null);
            Updates.CacheMirror(root, null);
            Updates.CacheMirror(root, "https://example.com/");
            Expect(Updates.CachedMirror(root)==mirror);
            File.WriteAllText(Path.Combine(root,"quark.txt"),mirror+"\r\nextra");
            Expect(Updates.CachedMirror(root)==null);
            Console.WriteLine("Five-minute limit, release notes, cached Quark links and invalid URL rejection passed.");
            Expect(!Parse(json.Replace(".sig",".txt"),"1.0.9").Signed);
            Reject(() => Parse(json.Replace("v1.0.11","v1.0.11-rc1"),"1.0.9"));
            Reject(() => Parse(json.Replace("false","true"),"1.0.9"));
            Expect(Updates.Allowed(new Uri(offer.ZipUrl),false));
            Expect(Updates.Allowed(new Uri(Updates.Latest),true));
            Expect(!Updates.Allowed(new Uri("https://github.com.invalid/"),false));
            Expect(!Updates.Allowed(new Uri("http://release-assets.githubusercontent.com/x"),false));
            Expect(!Updates.Allowed(new Uri("https://github.com/fake/repo/releases/download/x/y"),false));
            Expect(!Updates.Allowed(new Uri("https://example.com@github.com/" + Updates.Repo + "/releases/download/file"),false));
            Console.WriteLine("Stable metadata, numeric versions, unsigned releases and download destinations passed.");
            const string version = Program.Release;
            string id = version + "-" + Guid.NewGuid().ToString("N");
            string folder=Path.Combine(root,id);
            Directory.CreateDirectory(folder);
            string input=Path.Combine(folder,"package.zip");
            File.Copy(args[1],input);
            using (var key = new RSACryptoServiceProvider(3072,new CspParameters(24) {Flags=CspProviderFlags.CreateEphemeralKey}))
            {
                key.PersistKeyInCsp=false;
                string pk=Convert.ToBase64String(key.ExportCspBlob(false));
                string digest;
                using (var stream=File.OpenRead(input)) digest=Updates.Hash(stream);
                var sig=key.SignData(Updates.Message(version,digest),"SHA256");
                File.WriteAllBytes(input+".sig",sig);
                using (var stream=File.OpenRead(input))
                {
                    Reject(() => Updates.Verify(stream,version,sig,UpdateTrust.PublicKey,null));
                    Reject(() => Updates.Verify(stream,"1.0.11",sig,pk,null));
                    Reject(() => Updates.Verify(stream,version,sig,pk,"sha256:abc"));
                    Reject(() => Updates.Verify(stream,version,new byte[0],pk,null));
                    using (var shortFile=new MemoryStream(new byte[4]))
                        Reject(() => Updates.Verify(shortFile,version,sig,pk,null));
                }
                Expect(Updates.Active(root,"1.0.9",pk)==null);
                var exe=Updates.Validate(folder,version,true,"sha256:"+digest,pk);
                Updates.Switch(root,id);
                Expect(Updates.Active(root,"1.0.11",pk)==exe && Updates.Active(root,version,pk)==null);
                var extra=Path.Combine(folder,"app","unexpected.txt");
                File.WriteAllText(extra,"extra");
                Reject(() => Updates.Active(root,"1.0.9",pk));
                File.Delete(extra);
                File.AppendAllText(Path.Combine(folder,"app","Mods","PhantomToastNative","Scripts","main.lua"),"--changed");
                Reject(() => Updates.Active(root,"1.0.9",pk));
                Updates.Switch(root,"../bad");
                Reject(() => Updates.Active(root,"1.0.9",pk));
            }
            foreach (var name in new[] {"../bad","a/../../bad","file.txt:hidden","/bad", "CON.txt", "TOGETHER.EXE","file. ", @"C:\bad"})
                using (var test=new MemoryStream(Archive(name)))
                    Reject(() => Updates.Files(test,Path.Combine(root,"bad-"+Guid.NewGuid().ToString("N")),true));
            Console.WriteLine("Real release layout, test signing key, invalid signatures, truncation, path checks, staged switch and offline tamper checks passed.");
            var old=Path.Combine(root,"old");
            var next=Path.Combine(root,"next");
            Directory.CreateDirectory(Path.Combine(old,"Portraits"));
            File.WriteAllText(Path.Combine(old,"Room.ini"),"settings");
            File.WriteAllText(Path.Combine(old,"Jiugui.device"),"opaque");
            File.WriteAllText(Path.Combine(old,"Portraits","a01.png"),"portrait");
            File.WriteAllText(Path.Combine(old,"Portrait.txt"),"u123456789abcdef01234567");
            var library=Directory.CreateDirectory(Path.Combine(old,"Characters")).FullName;
            var migrated=Path.Combine(next,"Characters");
            string image=new string('a',64), movie=new string('b',64), unused=new string('c',64);
            var still=image+":0@0.0.10000.10000";
            var clip=movie+":6000g@1700.550.7900.10000";
            var roles="u123456789abcdef01234567\t测试角色\t"+still+","+clip+"|"+
                String.Join("|",Enumerable.Repeat(still,6))+"\n";
            File.WriteAllText(Path.Combine(library,"roles.txt"),roles);
            File.WriteAllText(Path.Combine(library,image+".png"),"picture");
            File.WriteAllText(Path.Combine(library,movie+".png"),"preview");
            File.WriteAllText(Path.Combine(library,movie+".mp4"),"video");
            File.WriteAllText(Path.Combine(library,unused+".mp4"),"draft");
            File.WriteAllText(Path.Combine(library,"staging.txt"),"unfinished");
            File.WriteAllText(Path.Combine(old,"GameData.sav"),"before");
            File.WriteAllText(Path.Combine(old,"SystemData.sav"),"sys");
            var saves=Path.Combine(root,"saves");
            using (File.Open(Path.Combine(library,movie+".mp4"),FileMode.Open,FileAccess.Read,FileShare.None))
            {
                bool failed=false;
                try { UpdateLauncher.CopyProfile(old,next,old,saves); }
                catch (IOException) { failed=true; }
                Expect(failed && !Directory.Exists(next) && !Directory.Exists(saves));
                Expect(!Directory.EnumerateDirectories(root,"*.migrating-*").Any());
            }
            UpdateLauncher.CopyProfile(old,next,old,saves);
            Expect(File.ReadAllText(Path.Combine(next,"Portrait.txt"))=="u123456789abcdef01234567");
            Expect(File.ReadAllText(Path.Combine(migrated,"roles.txt"))==roles);
            Expect(File.ReadAllText(Path.Combine(migrated,image+".png"))=="picture");
            Expect(File.ReadAllText(Path.Combine(migrated,movie+".png"))=="preview");
            Expect(File.ReadAllText(Path.Combine(migrated,movie+".mp4"))=="video");
            Expect(Directory.GetFiles(migrated).Length==4);
            File.WriteAllText(Path.Combine(migrated,"roles.txt"),"existing");
            File.WriteAllText(Path.Combine(old,"GameData.sav"),"after");
            UpdateLauncher.CopyProfile(old,next,old,saves);
            Expect(File.ReadAllText(Path.Combine(migrated,"roles.txt"))=="existing");
            Expect(File.ReadAllText(Path.Combine(library,"roles.txt"))==roles);
            UpdateLauncher.CopyProfile(old,Path.Combine(root,"blocked"),old,saves);
            Expect(!Directory.Exists(Path.Combine(root,"blocked")));
            Console.WriteLine("Seven-slot characters, shared images, MP4 and preview, draft exclusion, retry and existing data passed.");
            Expect(File.ReadAllText(Path.Combine(saves,"GameData.sav"))=="before");
            Expect(File.ReadAllText(Path.Combine(saves,"SystemData.sav"))=="sys");
            Expect(File.ReadAllText(Path.Combine(next,"Room.ini"))=="settings");
            Expect(File.ReadAllText(Path.Combine(next,"Jiugui.device"))=="opaque");
            Expect(File.ReadAllText(Path.Combine(next,"Portraits","a01.png"))=="portrait");
            var source = Path.Combine(root, "mod");
            var runtime = Path.Combine(root, "runtime");
            var bundled = Directory.CreateDirectory(Path.Combine(source, @"Scripts\portraits"));
            File.WriteAllText(Path.Combine(bundled.FullName, "a01.png"), "built-in");
            File.WriteAllText(Path.Combine(bundled.FullName, "b01.png"), "second");
            File.WriteAllText(Path.Combine(source, @"Scripts\main.lua"), "script");
            Program.InstallMod(source, runtime);
            Program.InstallMod(source, runtime);
            Expect(!Directory.Exists(Path.Combine(runtime, @"Scripts\portraits")));
            Expect(File.ReadAllText(Path.Combine(runtime, @"Scripts\main.lua")) == "script");
            Expect(File.ReadAllText(Path.Combine(next, @"Portraits\a01.png")) == "portrait");
            Expect(!File.Exists(Path.Combine(next, @"Portraits\b01.png")));
            Console.WriteLine("Retired portraits skipped, existing profile art preserved.");
            Console.WriteLine("Profile and isolated saves copied, existing progress left untouched.");
        }
    }
}
