using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyVersion(PhantomToast.Native.Program.Release + ".0")]
[assembly: AssemblyFileVersion(PhantomToast.Native.Program.Release + ".0")]
[assembly: AssemblyInformationalVersion(PhantomToast.Native.Program.Release)]

namespace PhantomToast.Native
{
    // Separate Windows entry point. Never fall through to game discovery or preparation.
    internal static class StandaloneUpdater
    {
        [STAThread]
        private static void Main()
        {
            UpdateLauncher.Run(new[] { "--check-update" }, Program.Release, Program.Home, Program.Project);
        }
    }

    internal static class Program
    {
        internal const string Project = "PUKEY_GODDESS_SHOT_TRICK";
        internal const string Release = "2.0.0";
        private const string ExecutableName = Project + "-Win64-Shipping.exe";
        private const string Binary = Project + @"\Binaries\Win64";
        private const string Toc = Project + @"\Content\Paks\" + Project + "-Windows.utoc";
        private const string ExpectedLoader = "251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45";
        private sealed class GameBuild
        {
            public readonly string Id, ExecutableHash, ContentHash;
            public readonly int SaveCompanyRva;

            public GameBuild(string id, string executableHash, string contentHash, int saveCompanyRva)
            {
                Id = id;
                ExecutableHash = executableHash;
                ContentHash = contentHash;
                SaveCompanyRva = saveCompanyRva;
            }
        }

        private static readonly GameBuild[] SupportedBuilds = {
            new GameBuild("27430232", "9c657b7870bdf0cb08d55b69c1507cf6adcf12938b225bd1109d7616cc5aa082",
                "6a4290fe24af158daa1630ae76bb4a34b855ae01df088b4e911c7aec40ba89e0", 0x793B368),
            new GameBuild("27229662", "498b3bd52c0a5b8131d474858ada084de1a419ed41862414fde3948dd8784297",
                "ecc47f9fe5d81e2d5b95e552f92fb07d4d1ca243726c0d4091ec2b641f91cb25", 0x7936418),
            new GameBuild("27263398", "aae6cb98ba6a8cc109ca9708174995a997b34c9e2d7ad2c29d2068f2975ae1b7",
                "00c693216ea657fa7c85bc3e63359ff469732ec37c39747533037f641e71d212", 0x793C598)
        };
#if JIUGUI_PROJECT_ROOT
        private static readonly string Package = Path.Combine(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location), "native");
        // Keep the runtime path short for .NET Framework and separate from release saves.
        private static readonly string DevProfile = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhantomToastNative", "Development", Release);
#else
        private static readonly string Package = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
#if JIUGUI_DEVELOPMENT
        private static readonly string DevProfile = Path.Combine(Package, ".sandbox", "dev-v20-" + Release);
#endif
#endif
        internal static readonly string Home = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhantomToastNative", "Versions", Release);

        private sealed class ProfileVersionException : InvalidOperationException
        {
            public ProfileVersionException(string message) : base(message) { }
        }

        [STAThread]
        private static int Main(string[] args)
        {
#if JIUGUI_DEVELOPMENT
            if (Value(args, "--profile") == null && !args.Contains("--check-update"))
                args = args.Concat(new[] { "--profile", DevProfile }).ToArray();
#endif
            if (UpdateLauncher.Run(args, Release, Home, Project)) return 0;
            var prepareOnly = args.Contains("--prepare-only");
            var profile = Path.GetFullPath(Value(args, "--profile") ?? Home);
            try
            {
                Directory.CreateDirectory(profile);
                var game = Value(args, "--game") ?? DiscoverGame(profile);
                if (game == null) return 2;
                game = Path.GetFullPath(game);
                if (Inside(game, profile)) throw new InvalidOperationException("The mod's folder must be outside the original game folder.");
                var build = VerifyGame(game);
                var cache = Prepare(game, profile, build);
                File.WriteAllText(Path.Combine(profile, "GameRoot.txt"), game, new UTF8Encoding(false));
                File.Delete(Path.Combine(profile, "LauncherError.txt"));
                if (!prepareOnly) Launch(cache, profile, args, build);
                return 0;
            }
            catch (Exception error)
            {
                if (error is ProfileVersionException) Console.Error.WriteLine(error.Message);
                else if (Directory.Exists(profile))
                    File.WriteAllText(Path.Combine(profile, "LauncherError.txt"), error.ToString());
                if (!prepareOnly) MessageBox.Show(error.Message, "Multiplayer Mod", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }

        private static string Value(string[] args, string option)
        {
            var at = Array.IndexOf(args, option);
            return at >= 0 && args.Length > at + 1 ? args[at + 1] : null;
        }

        private static bool Inside(string parent, string candidate)
        {
            var root = Path.GetFullPath(parent).TrimEnd('\\') + "\\";
            var path = Path.GetFullPath(candidate).TrimEnd('\\') + "\\";
            return path.StartsWith(root, StringComparison.OrdinalIgnoreCase);
        }

        private static void ClaimProfile(string profile)
        {
            var marker = Path.Combine(profile, "ReleaseVersion.txt");
            if (File.Exists(marker))
            {
                var installed = File.ReadAllText(marker).Trim();
                if (installed == Release) return;
                throw new ProfileVersionException("This folder belongs to " + installed + ". Choose a separate folder for " + Release + ".");
            }
            if (Directory.EnumerateDirectories(profile, "Game-*").Any() ||
                File.Exists(Path.Combine(profile, "ModSavePath.txt")))
                throw new ProfileVersionException("This folder holds data from an older version. Choose a separate folder for " + Release + ".");
            File.WriteAllText(marker, Release + Environment.NewLine, Encoding.ASCII);
        }

        private static bool IsGame(string path)
        {
            return !string.IsNullOrEmpty(path) && File.Exists(Path.Combine(path, Binary, ExecutableName))
                && File.Exists(Path.Combine(path, Toc));
        }

        private static string DiscoverGame(string profile)
        {
            var saved = Path.Combine(profile, "GameRoot.txt");
            if (File.Exists(saved))
            {
                var value = File.ReadAllText(saved).Trim();
                if (IsGame(value)) return value;
            }
            for (var folder = new DirectoryInfo(Package); folder != null; folder = folder.Parent)
                if (IsGame(folder.FullName)) return folder.FullName;

            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
            {
                var steam = key == null ? null : key.GetValue("SteamPath") as string;
                if (!string.IsNullOrEmpty(steam))
                    foreach (var library in SteamLibraries(steam))
                    {
                        var game = Path.Combine(library, "steamapps", "common", Project);
                        if (IsGame(game)) return game;
                    }
            }
            using (var select = new FolderBrowserDialog())
            {
                select.ShowNewFolderButton = false;
                select.Description = "Choose the Steam install folder of PUKEY GODDESS SHOT TRICK (Drunken Goddess Reflux)";
                return select.ShowDialog() == DialogResult.OK ? select.SelectedPath : null;
            }
        }

        private static IEnumerable<string> SteamLibraries(string root)
        {
            yield return root;
            var vdf = Path.Combine(root, "steamapps", "libraryfolders.vdf");
            if (!File.Exists(vdf)) yield break;
            foreach (Match match in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s+\"([^\"\r\n]+)\""))
                yield return match.Groups[1].Value.Replace(@"\\", @"\");
        }

        private static string Hash(string path)
        {
            using (var file = File.OpenRead(path))
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "").ToLowerInvariant();
        }

        private static GameBuild VerifyGame(string root)
        {
            if (!IsGame(root)) throw new InvalidOperationException("The game was not found. Choose its Steam install folder.");
            var executableHash = Hash(Path.Combine(root, Binary, ExecutableName));
            var contentHash = Hash(Path.Combine(root, Toc));
            foreach (var build in SupportedBuilds)
                if (build.ExecutableHash == executableHash && build.ContentHash == contentHash) return build;
            throw new InvalidOperationException("The selected install has an unsupported or mixed version. Supported Steam builds: " +
                string.Join(", ", SupportedBuilds.Select(build => build.Id)) + ".\r\n\r\n" +
                "If Steam just updated the game, run \"Check for Updates.exe\" in the mod folder to see whether a compatible version is out.");
        }

        private static string Prepare(string source, string profile, GameBuild build)
        {
            var payload = Path.Combine(Package, "UE4SS_v4.0.0.zip");
            if (!File.Exists(payload) || Hash(payload) != ExpectedLoader)
                throw new InvalidOperationException("The loader file is missing or failed verification. Extract the whole release package.");
            var marker = Path.Combine(profile, "Game-" + build.Id + ".ready");
            var runtime = Path.Combine(profile, "Game-" + build.Id);
            var exe = Path.Combine(runtime, Binary, ExecutableName);
            using (var guard = new FileStream(Path.Combine(profile, "prepare.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
            {
                ClaimProfile(profile);
                if (!File.Exists(marker) || !File.Exists(exe))
                {
                    Directory.CreateDirectory(runtime);
                    CopyTree(Path.Combine(source, "Engine"), Path.Combine(runtime, "Engine"), true);
                    CopyTree(Path.Combine(source, Project), Path.Combine(runtime, Project), true);
                }
                if (VerifyGame(runtime) != build) throw new InvalidOperationException("The multiplayer copy does not match the selected game version.");
                File.WriteAllText(marker, build.ExecutableHash);
                var bin = Path.Combine(runtime, Binary);
                using (var archive = ZipFile.OpenRead(payload))
                    foreach (var entry in archive.Entries)
                    {
                        var name = entry.FullName.Replace('/', '\\');
                        if (name != "dwmapi.dll" && !name.StartsWith("ue4ss\\", StringComparison.OrdinalIgnoreCase)) continue;
                        var target = Path.GetFullPath(Path.Combine(bin, name));
                        if (!Inside(bin, target) || string.IsNullOrEmpty(entry.Name)) continue;
                        Directory.CreateDirectory(Path.GetDirectoryName(target));
                        entry.ExtractToFile(target, true);
                    }
                var mods = Path.Combine(bin, @"ue4ss\Mods");
                InstallMod(Path.Combine(Package, @"Mods\PhantomToastNative"), Path.Combine(mods, "PhantomToastNative"));
                var list = Path.Combine(mods, "mods.txt");
                var defaults = File.Exists(list) ? File.ReadAllLines(list) : new string[0];
                var disabled = defaults.Select(line => Regex.Replace(line, @"^([^;#][^:]*):\s*1(\s*;.*)?\s*$", "$1 : 0$2"));
                File.WriteAllLines(list, disabled.Concat(new[] { "PhantomToastNative : 1" }));
                File.WriteAllText(Path.Combine(bin, "steam_appid.txt"), "4150720\n", Encoding.ASCII);
            }
            return exe;
        }

        internal static void InstallMod(string source, string runtime)
        {
            // Ignore retired bundled art even when unpacked over an older version.
            CopyTree(source, runtime, false, Path.Combine(source, @"Scripts\portraits"));
        }

        private static void CopyTree(string from, string to, bool skipAddOns, string excluded = null)
        {
            Directory.CreateDirectory(to);
            foreach (var file in Directory.EnumerateFiles(from))
            {
                var name = Path.GetFileName(file);
                if (skipAddOns && (name.Equals("dwmapi.dll", StringComparison.OrdinalIgnoreCase) ||
                    name.Equals("steam_appid.txt", StringComparison.OrdinalIgnoreCase))) continue;
                File.Copy(file, Path.Combine(to, name), true);
            }
            foreach (var folder in Directory.EnumerateDirectories(from))
            {
                if (string.Equals(folder, excluded, StringComparison.OrdinalIgnoreCase)) continue;
                var item = new DirectoryInfo(folder);
                if ((item.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                if (skipAddOns && new[] { "Saved", "ue4ss", "Mods" }
                    .Any(name => item.Name.Equals(name, StringComparison.OrdinalIgnoreCase))) continue;
                CopyTree(folder, Path.Combine(to, item.Name), skipAddOns, excluded);
            }
        }

        private static void Launch(string exe, string profile, string[] args, GameBuild build)
        {
            var localTest = args.Contains("--local-test");
            if (localTest && Value(args, "--profile") == null)
                throw new InvalidOperationException("Local two-window testing needs a separate folder for each window.");
            foreach (var running in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(ExecutableName)))
            {
                using (running)
                {
                    if (!localTest || string.Equals(ProcessImagePath(running.Id), exe, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidOperationException("A game window is already running from this multiplayer folder.");
                }
            }
            // Server sessions do not need the Steam transport. The original game retains
            // its startup and ownership checks. Verify Steam when entering a casual lobby.
            var saves = Path.Combine(profile, "ModUserData");
            Directory.CreateDirectory(saves);
            var settings = Path.Combine(profile, "Room.ini");
            if (!File.Exists(settings))
            {
                var bytes = new byte[12];
                using (var generator = RandomNumberGenerator.Create()) generator.GetBytes(bytes);
                var invitation = BitConverter.ToString(bytes).Replace("-", "");
                File.WriteAllText(settings, "address=127.0.0.1\r\nbind=0.0.0.0\r\nport=41737\r\nkey=" + invitation + "\r\n",
                    new UTF8Encoding(false));
            }
            var report = Path.Combine(profile, "NativeMod.log");
            var company = SaveIsolation.CompanyForProfile(profile);
            var gameSave = SaveIsolation.SaveDirectory(company, Project);
            File.WriteAllText(Path.Combine(profile, "ModSavePath.txt"), gameSave, new UTF8Encoding(false));
            var window = args.Contains("--windowed") || localTest ? " -windowed -ResX=1152 -ResY=648" : "";
            int x, y;
            if (localTest && int.TryParse(Value(args, "--win-x"), out x) && int.TryParse(Value(args, "--win-y"), out y))
                window += " -WinX=" + x + " -WinY=" + y;
            var launch = new ProcessStartInfo(exe, "-userdir=\"" + saves + "\"" + window)
            {
                WorkingDirectory = Path.GetDirectoryName(exe),
                UseShellExecute = false
            };
            launch.EnvironmentVariables["PHANTOM_NATIVE_PROFILE"] = profile;
            var pipe = "PhantomToastUpdate-" + Guid.NewGuid().ToString("N");
            launch.EnvironmentVariables["PHANTOM_NATIVE_UPDATE_PIPE"] = pipe;
            launch.EnvironmentVariables["PHANTOM_NATIVE_RELEASE"] = Release;
            launch.EnvironmentVariables["PHANTOM_NATIVE_MOD_LOG"] = report;
            launch.EnvironmentVariables["PHANTOM_NATIVE_SAVE_PATH"] = gameSave;
            launch.EnvironmentVariables["PHANTOM_NATIVE_NET_DLL"] =
                Path.Combine(launch.WorkingDirectory, @"ue4ss\Mods\PhantomToastNative\Scripts\phantomnet.dll");
            var testRole = localTest ? Value(args, "--test-role") : null;
            if (testRole == "host" || testRole == "guest")
            {
                launch.EnvironmentVariables["PHANTOM_NATIVE_TEST_ROLE"] = testRole;
                var testMode = Value(args, "--test-mode");
                launch.EnvironmentVariables["PHANTOM_NATIVE_TEST_MODE"] =
                    testMode == "party" || testMode == "fast" ? testMode : "duel";
                int expectedSeats;
                if (testRole == "host" && int.TryParse(Value(args, "--test-start-seats"), out expectedSeats) &&
                    expectedSeats >= 2 && expectedSeats <= 4)
                    launch.EnvironmentVariables["PHANTOM_NATIVE_TEST_START_SEATS"] = expectedSeats.ToString();
            }
            var pid = SaveIsolation.Start(launch, company, build.SaveCompanyRva);
            File.WriteAllText(Path.Combine(profile, "LastLaunch.txt"),
                "PID=" + pid + Environment.NewLine + "Executable=" + exe + Environment.NewLine,
                new UTF8Encoding(false));
            UpdateLauncher.Listen(pid, pipe, Release, profile, Project,
                !localTest && String.Equals(profile, Home, StringComparison.OrdinalIgnoreCase));
        }

        private static string ProcessImagePath(int id)
        {
            const uint queryLimitedInformation = 0x1000;
            var handle = OpenProcess(queryLimitedInformation, false, id);
            if (handle == IntPtr.Zero) return null;
            try
            {
                var capacity = 32768;
                var path = new StringBuilder(capacity);
                return QueryFullProcessImageName(handle, 0, path, ref capacity) ? path.ToString() : null;
            }
            finally { CloseHandle(handle); }
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inheritHandle, int id);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int size);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);
    }
}
