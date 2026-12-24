using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace PhantomToast.Native
{
    internal static class Updates
    {
        internal const string Repo = "carbondioxidec3d2/pukey-link";
        internal const string Latest = "https://api.github.com/repos/" + Repo + "/releases/latest";
        internal const string Releases = "https://github.com/" + Repo + "/releases";
        internal const string PackagePrefix = "PUKEY GODDESS SHOT TRICK Phantom Toast v";
        internal const int MaxZip = 64 * 1024 * 1024;
        internal const int IdleTimeoutMs = 5 * 60 * 1000;
        internal static readonly string Root = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhantomToastNative", "Updates");
        private const string VersionPattern = @"(?:0|[1-9][0-9]{0,4})(?:\.(?:0|[1-9][0-9]{0,4})){2}";
        private static readonly string[] Required = { "together.exe", "UE4SS_v4.0.0.zip",
            @"Mods\PhantomToastNative\Scripts\main.lua", @"Mods\PhantomToastNative\Scripts\phantomnet.dll" };

        [DataContract]
        private sealed class Release
        {
            [DataMember(IsRequired=true)] public string tag_name { get; set; }
            [DataMember(IsRequired=true)] public bool prerelease { get; set; }
            [DataMember(IsRequired=true)] public bool draft { get; set; }
            [DataMember] public string body { get; set; }
            [DataMember] public Asset[] assets { get; set; }
        }
        [DataContract]
        private sealed class Asset
        {
            [DataMember] public string name { get; set; }
            [DataMember] public string state { get; set; }
            [DataMember] public long id { get; set; }
            [DataMember] public long size { get; set; }
            [DataMember] public string digest { get; set; }
        }
        internal sealed class Offer
        {
            internal string Version, Notes, Digest, Mirror, ZipName;
            internal long Size, ZipId, SignatureId;
            internal bool Signed;
            internal string ZipUrl { get { return Releases + "/download/v" + Version + "/" + ZipName; } }
        }
        internal static string QuarkLink(string notes)
        {
            // Accept only share links. Never run arbitrary release text or follow
            // a third-party URL as an installation source.
            var match = Regex.Match(notes ?? "",
                @"(?:^|[\s(<（：:【])(?<url>https://pan\.quark\.cn/s/[a-zA-Z0-9_-]{1,128}(?:\?[a-zA-Z0-9_.%&=+~-]{1,256})?)(?=$|[\s)>）】。，、；,])",
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            return match.Success ? match.Groups["url"].Value : null;
        }
        internal static void CacheMirror(string root, string url)
        {
            if (String.IsNullOrEmpty(url) || QuarkLink(url) != url) return;
            try
            {
                Directory.CreateDirectory(root);
                Plain(root);
                string file = Path.Combine(root, "quark.txt");
                if (File.Exists(file)) Plain(file);
                File.WriteAllText(file, url, Encoding.ASCII);
            }
            catch (IOException) { }
            catch (InvalidDataException) { }
            catch (UnauthorizedAccessException) { }
        }
        internal static string CachedMirror(string root)
        {
            try
            {
                string file = Path.Combine(root, "quark.txt");
                if (!File.Exists(file) || new FileInfo(file).Length > 512) return null;
                Plain(root);
                Plain(file);
                var text = File.ReadAllText(file).Trim();
                return QuarkLink(text) == text ? text : null;
            }
            catch (IOException) { return null; }
            catch (InvalidDataException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
        }
        internal static Offer Parse(Stream data, string installed, Action<string> remember = null)
        {
            var release = (Release)new DataContractJsonSerializer(typeof(Release)).ReadObject(data);
            if (release == null || release.draft || release.prerelease ||
                !Regex.IsMatch(release.tag_name ?? "", @"\Av" + VersionPattern + @"\z"))
                throw new InvalidDataException("Could not read the release information.");
            var version = release.tag_name.Substring(1);
            var mirror = QuarkLink(release.body);
            if (mirror != null && remember != null) remember(mirror);
            if (new Version(version) <= new Version(installed)) return null;
            var name = PackagePrefix + version + ".zip";
            var legacy = "PhantomToast-Native-" + version + ".zip";
            var assets = (release.assets ?? new Asset[0]).Where(a => a != null && a.state == "uploaded").ToList();
            var zip = assets.SingleOrDefault(a => a.name == name) ?? assets.SingleOrDefault(a => a.name == legacy);
            var actualName = zip == null ? name : zip.name;
            var sig = assets.SingleOrDefault(a => a.name == actualName + ".sig");
            var text = Regex.Replace(release.body ?? "", @"[\p{Cf}\x00-\x08\x0b\x0c\x0e-\x1f]", "");
            return new Offer {
                Version = version, Mirror = mirror, Notes = text.Substring(0, Math.Min(5000, text.Length)),
                Size = zip == null ? 0 : zip.size, Digest = zip == null ? null : zip.digest,
                ZipName = actualName, ZipId = zip == null ? 0 : zip.id, SignatureId = sig == null ? 0 : sig.id,
                Signed = zip != null && zip.size > 0 && zip.size <= MaxZip && sig != null && sig.size == 384
            };
        }

        internal static bool Allowed(Uri url, bool api)
        {
            if (!url.IsAbsoluteUri || url.Scheme != Uri.UriSchemeHttps || !url.IsDefaultPort ||
                url.UserInfo.Length != 0 || url.Fragment.Length != 0) return false;
            if (api) return url.AbsoluteUri == Latest;
            if (url.Host == "api.github.com") return Regex.IsMatch(url.AbsolutePath,
                @"\A/repos/" + Regex.Escape(Repo) + @"/releases/assets/[1-9][0-9]{0,18}\z");
            if (url.Host == "github.com") return url.AbsolutePath.StartsWith("/" + Repo + "/releases/download/", StringComparison.Ordinal);
            return url.Host == "release-assets.githubusercontent.com" || url.Host == "objects.githubusercontent.com";
        }

        // Only the fixed GitHub endpoint or its release asset hosts, without credentials or cookies.
        internal static void Fetch(string address, Stream target, long limit, bool api, Action<long> progress,
            CancellationToken cancel = default(CancellationToken))
        {
            var url = new Uri(address);
            for (int redirects = 0; redirects <= 3 && Allowed(url, api); ++redirects)
            {
                cancel.ThrowIfCancellationRequested();
                var request = (HttpWebRequest)WebRequest.Create(url);
                request.AllowAutoRedirect = false;
                request.UserAgent = "PhantomToastNative-Updater";
                request.Accept = api ? "application/vnd.github+json" : "application/octet-stream";
                request.Timeout = request.ReadWriteTimeout = IdleTimeoutMs;
                request.UseDefaultCredentials = false;
                request.KeepAlive = false;
                using (cancel.Register(request.Abort))
                using (var response = (HttpWebResponse)request.GetResponse())
                {
                    int code = (int)response.StatusCode;
                    if (!api && (code == 301 || code == 302 || code == 303 || code == 307 || code == 308))
                    {
                        url = new Uri(url, response.Headers["Location"]);
                        continue;
                    }
                    if (code != 200 || response.ContentLength > limit)
                        throw new InvalidDataException("The update server returned unexpected content.");
                    using (var input = response.GetResponseStream())
                    {
                        var buffer = new byte[65536];
                        long total = 0;
                        int n;
                        while ((n = input.Read(buffer, 0, buffer.Length)) > 0)
                        {
                            total += n;
                            cancel.ThrowIfCancellationRequested();
                            if (total > limit) throw new InvalidDataException("The update file has an unexpected size.");
                            if (progress != null) progress(total);
                            target.Write(buffer, 0, n);
                        }
                        if (!api && total != limit) throw new InvalidDataException("The update download is incomplete.");
                    }
                    return;
                }
            }
            throw new InvalidDataException("An untrusted download address was refused.");
        }
        internal static void Download(Offer offer, bool signature, Stream stream, Action<long> progress,
            CancellationToken cancel = default(CancellationToken))
        {
            long id = signature ? offer.SignatureId : offer.ZipId;
            long size = signature ? 384 : offer.Size;
            if (id > 0)
            {
                try
                {
                    Fetch("https://api.github.com/repos/" + Repo + "/releases/assets/" + id, stream, size, false, progress, cancel);
                    return;
                }
                catch (WebException error)
                {
                    cancel.ThrowIfCancellationRequested();
                    if (error.Status == WebExceptionStatus.Timeout) throw;
                    if (progress != null) progress(0);
                    stream.SetLength(0);
                    stream.Position = 0;
                }
            }
            Fetch(offer.ZipUrl + (signature ? ".sig" : ""), stream, size, false, progress, cancel);
        }
        internal static Offer Check(string version, CancellationToken cancel = default(CancellationToken),
            Action<string> remember = null)
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            using (var json = new MemoryStream())
            {
                Fetch(Latest, json, 512 * 1024, true, null, cancel);
                json.Position = 0;
                return Parse(json, version, remember);
            }
        }

        internal static string Hash(Stream file)
        {
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "").ToLowerInvariant();
        }
        internal static byte[] Message(string version, string sha)
        {
            return Encoding.ASCII.GetBytes("PhantomToastNative/release/1\n" + version + "\n" + sha + "\n");
        }
        internal static void Verify(Stream input, string version, byte[] signature, string publicKey, string digest)
        {
            if (input.Length > MaxZip || signature.Length != 384 || !Regex.IsMatch(version, @"\A" + VersionPattern + @"\z"))
                throw new InvalidDataException("The update package format is invalid.");
            input.Position = 0;
            var hash = Hash(input);
            input.Position = 0;
            if (!String.IsNullOrEmpty(digest) && digest != "sha256:" + hash)
                throw new InvalidDataException("The package does not match the checksum on the release page.");
            using (var key = new RSACryptoServiceProvider(new CspParameters(24) { Flags=CspProviderFlags.CreateEphemeralKey }))
            {
                key.PersistKeyInCsp = false;
                key.ImportCspBlob(Convert.FromBase64String(publicKey));
                if (!key.PublicOnly || key.KeySize != 3072 || !key.VerifyData(Message(version, hash), "SHA256", signature))
                    throw new InvalidDataException("The publisher's signature could not be verified. Update stopped.");
            }
        }

        private static void Plain(string path)
        {
            if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                throw new InvalidDataException("The update folder contains a link.");
        }
        private static string Relative(string raw)
        {
            var path = raw.Replace('/', '\\').TrimEnd('\\');
            foreach (var part in path.Split('\\'))
                if (part.Length == 0 || part.Length > 100 || part.EndsWith(".") || part.EndsWith(" ") ||
                    part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
                    Regex.IsMatch(part, @"^(?:con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\.|$)", RegexOptions.IgnoreCase))
                    throw new InvalidDataException("The package contains an invalid path.");
            return path;
        }
        private static void Audit(string folder, HashSet<string> expected)
        {
            Plain(folder);
            foreach (var entry in Directory.EnumerateFileSystemEntries(folder))
            {
                Plain(entry);
                if (Directory.Exists(entry)) Audit(entry, expected);
                else if (!expected.Remove(entry)) throw new InvalidDataException("Unexpected files were found in the update folder.");
            }
        }

        // A new directory is built once. On later launches compare its contents against the signed ZIP.
        internal static void Files(Stream input, string app, bool install)
        {
            var expected = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            long remaining = 192L * 1024 * 1024;
            using (var zip = new ZipArchive(input, ZipArchiveMode.Read, true))
            {
                if (zip.Entries.Count > 1024) throw new InvalidDataException("The package contains too many files.");
                foreach (var entry in zip.Entries)
                {
                    string rel = Relative(entry.FullName);
                    if (entry.FullName.EndsWith("/") || entry.FullName.EndsWith("\\")) continue;
                    var path = Path.GetFullPath(Path.Combine(app, rel));
                    if (!path.StartsWith(app + "\\", StringComparison.OrdinalIgnoreCase) || !expected.Add(path)
                        || (remaining -= entry.Length) < 0)
                        throw new InvalidDataException("The package has duplicate paths or is too large when extracted.");
                    if (install)
                    {
                        Directory.CreateDirectory(Path.GetDirectoryName(path));
                        entry.ExtractToFile(path, false);
                    }
                }
                if (Required.Any(item => !expected.Contains(Path.Combine(app, item))))
                    throw new InvalidDataException("The package is missing required files.");
                Audit(app, expected);
                if (expected.Count != 0) throw new InvalidDataException("The installed update is incomplete.");
                foreach (var entry in zip.Entries)
                {
                    if (entry.FullName.EndsWith("/") || entry.FullName.EndsWith("\\")) continue;
                    using (var file = File.OpenRead(Path.Combine(app, Relative(entry.FullName))))
                    using (var original = entry.Open())
                        if (file.Length != entry.Length || Hash(file) != Hash(original))
                            throw new InvalidDataException("The installed files do not match the release package.");
                }
            }
        }

        internal static string Validate(string folder, string version, bool install, string digest, string publicKey)
        {
            var app = Path.Combine(folder, "app");
            var archive = Path.Combine(folder, "package.zip");
            var signature = archive + ".sig";
            Plain(folder);
            Plain(archive);
            Plain(signature);
            if (new FileInfo(signature).Length != 384) throw new InvalidDataException("The signature file has an unexpected size.");
            using (var file = File.OpenRead(archive))
            {
                Verify(file, version, File.ReadAllBytes(signature), publicKey, digest);
                if (install && Directory.Exists(app)) throw new InvalidDataException("The install location already exists.");
                Files(file, app, install);
            }
            var exe = Path.Combine(app, "together.exe");
            if (FileVersionInfo.GetVersionInfo(exe).ProductVersion != version)
                throw new InvalidDataException("The launcher version does not match the release tag.");
            return exe;
        }

        internal static void Switch(string root, string id)
        {
            string temp = Path.Combine(root, Guid.NewGuid().ToString("N") + ".tmp");
            File.WriteAllText(temp, id, Encoding.ASCII);
            string active = Path.Combine(root, "active.txt");
            if (File.Exists(active)) File.Replace(temp, active, null);
            else File.Move(temp, active);
        }
        internal static string Active(string root, string installed, string publicKey)
        {
            var marker = Path.Combine(root, "active.txt");
            if (!File.Exists(marker)) return null;
            Plain(root);
            Plain(marker);
            if (new FileInfo(marker).Length > 64) throw new InvalidDataException("The update marker is invalid.");
            var id = File.ReadAllText(marker);
            var match = Regex.Match(id, @"\A(" + VersionPattern + @")-[a-f0-9]{32}\z");
            if (!match.Success) throw new InvalidDataException("The update marker is invalid.");
            var version = match.Groups[1].Value;
            if (new Version(version) <= new Version(installed)) return null;
            return Validate(Path.Combine(root, id), version, false, null, publicKey);
        }
    }
}
