using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Net;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace PhantomToast.Native
{
    internal static class UpdateLauncher
    {
        private const string Title = "联机酒馆  ·  版本更新";
        private static readonly string Root = Updates.Root;


        private static bool PlainDirectory(string path)
        {
            return Directory.Exists(path) && (File.GetAttributes(path) & FileAttributes.ReparsePoint) == 0;
        }

        private static void CopyFile(string from, string to)
        {
            if (!File.Exists(from) || (File.GetAttributes(from) & FileAttributes.ReparsePoint) != 0) return;
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            File.Copy(from, to, false);
        }

        private static void CopyCharacters(string source, string target)
        {
            var library = Path.Combine(source, "Characters");
            if (!PlainDirectory(library)) return;
            var output = Path.Combine(target, "Characters");
            var index = Path.Combine(output, "roles.txt");
            CopyFile(Path.Combine(library, "roles.txt"), index);
            if (!File.Exists(index)) return;

            // character_library.lua stores seven slots per role. Only use content IDs,
            // never a path from the index. Multiple roles can share the same clip.
            var ids = new System.Collections.Generic.HashSet<string>();
            var media = new Regex(@"(?:[\t|,])([0-9a-f]{64}):[0-9]+g?@");
            foreach (var line in File.ReadLines(index))
                foreach (Match match in media.Matches(line))
                    ids.Add(match.Groups[1].Value);
            foreach (var id in ids)
                foreach (var name in new[] { id + ".png", id + ".mp4" })
                    CopyFile(Path.Combine(library, name), Path.Combine(output, name));
        }

        internal static void CopyProfile(string source, string target, string saves, string destination)
        {
            // Do not merge two existing profiles or follow user-supplied ModSavePath.txt paths.
            if (!PlainDirectory(source) || Directory.Exists(target) || Directory.Exists(destination)) return;
            // An interrupted video copy must not leave a profile that blocks the next attempt.
            var suffix = ".migrating-" + Guid.NewGuid().ToString("N");
            var stage = target + suffix;
            var saveStage = destination + suffix;
            try
            {
                CopyCharacters(source, stage);
                foreach (var file in new[] { "Room.ini", "Jiugui.device", "Portrait.txt", "GameRoot.txt",
                        @"ModUserData\Saved\Config\Windows\GameUserSettings.ini", @"ModUserData\Saved\Config\Windows\UINavigation.ini" })
                    CopyFile(Path.Combine(source, file), Path.Combine(stage, file));
                var portraits = Path.Combine(source, "Portraits");
                if (PlainDirectory(portraits))
                    foreach (var file in Directory.EnumerateFiles(portraits, "*.png"))
                        CopyFile(file, Path.Combine(stage, "Portraits", Path.GetFileName(file)));
                if (PlainDirectory(saves))
                    foreach (var file in new[] { "GameData.sav", "SystemData.sav" })
                        CopyFile(Path.Combine(saves, file), Path.Combine(saveStage, file));

                if (Directory.Exists(saveStage)) Directory.Move(saveStage, destination);
                if (Directory.Exists(stage)) Directory.Move(stage, target);
            }
            finally
            {
                foreach (var dir in new[] { stage, saveStage })
                    if (PlainDirectory(dir)) Directory.Delete(dir, true);
            }
        }
        private static void Carry(string home, string version, string project)
        {
            var dest = Path.Combine(Path.GetDirectoryName(home), version);
            CopyProfile(home, dest,
                SaveIsolation.SaveDirectory(SaveIsolation.CompanyForProfile(home), project),
                SaveIsolation.SaveDirectory(SaveIsolation.CompanyForProfile(dest), project));
        }

        private static bool Start(string exe, string arg)
        {
            using (var child = Process.Start(new ProcessStartInfo(exe, arg) {
                WorkingDirectory = Path.GetDirectoryName(exe), UseShellExecute = false
            })) return child != null;
        }
        private static void Alert(string text)
        {
            MessageBox.Show(text, Title, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        private static string Failure(Exception e)
        {
            if (e is WebException) return "暂时无法从 GitHub 完成下载，请稍后重试。";
            if (e is InvalidDataException) return e.Message;
            if (e is UnauthorizedAccessException) return "无法写入本机更新目录。";
            return "更新未完成，请检查网络、磁盘空间和文件权限。";
        }
        // The control signal has no payload. The game cannot supply paths, URLs
        // or commands, and the listener never contacts GitHub on its own.
        internal static void Listen(int pid, string pipe, string version, string home, string project, bool install)
        {
            try
            {
                using (var game = Process.GetProcessById(pid))
                {
                    while (!game.HasExited)
                    {
                        using (var server = new NamedPipeServerStream(pipe, PipeDirection.Out, 1,
                            PipeTransmissionMode.Byte, PipeOptions.Asynchronous))
                        {
                            var connection = server.BeginWaitForConnection(null, null);
                            using (var wait = connection.AsyncWaitHandle)
                            {
                                while (!wait.WaitOne(400)) if (game.HasExited) return;
                                server.EndWaitForConnection(connection);
                            }
                        }
                        Show(version, home, project, install);
                    }
                }
            }
            catch (ArgumentException) { } // Game already exited.
            catch (IOException) { Alert("无法接收更新请求，请用 together.exe --check-update 手动检查。"); }
        }

        internal static bool Run(string[] args, string version, string home, string project)
        {
            bool manual = args.Contains("--check-update");
            if (args.Any(a => a != "--check-update" && a != "--active-update")) return manual;
            // Retain the offline shortcut to a previously installed, verified build.
            if (!args.Contains("--active-update"))
            {
                try
                {
                    var current = Updates.Active(Root, version, UpdateTrust.PublicKey);
                    if (current != null && Start(current, "--active-update" + (manual ? " --check-update" : ""))) return true;
                }
                catch { Alert("本机新版未能通过检查或启动。仍可使用原目录中的版本。"); }
            }
            if (manual) Show(version, home, project, true);
            return manual;
        }

        private static bool GameRunning(string project)
        {
            var games = Process.GetProcessesByName(project + "-Win64-Shipping");
            foreach (var game in games) game.Dispose();
            return games.Length != 0;
        }

        private static string Install(Updates.Offer offer, string home, string project,
            Action<long> report, CancellationToken cancel)
        {
            string id = offer.Version + "-" + Guid.NewGuid().ToString("N");
            string folder = Path.Combine(Root, id);
            string archive = Path.Combine(folder, "package.zip");
            Directory.CreateDirectory(Root);
            if ((File.GetAttributes(Root) & FileAttributes.ReparsePoint) != 0 || Directory.Exists(folder))
                throw new InvalidDataException("更新位置不可用。");
            Directory.CreateDirectory(folder);
            bool switched = false;
            try
            {
                // Use one inactivity window across redirects and the GitHub
                // attachment fallback. Slow downloads may continue making progress.
                using (var idle = CancellationTokenSource.CreateLinkedTokenSource(cancel))
                {
                    idle.CancelAfter(Updates.IdleTimeoutMs);
                    try
                    {
                        using (var dest = new FileStream(archive + ".sig", FileMode.CreateNew, FileAccess.Write))
                            Updates.Download(offer, true, dest, n => idle.CancelAfter(Updates.IdleTimeoutMs), idle.Token);
                        using (var dest = new FileStream(archive, FileMode.CreateNew, FileAccess.Write))
                            Updates.Download(offer, false, dest, n => {
                                if (n > 0) idle.CancelAfter(Updates.IdleTimeoutMs);
                                report(n);
                            }, idle.Token);
                        idle.Token.ThrowIfCancellationRequested();
                    }
                    catch (Exception)
                    {
                        if (idle.IsCancellationRequested && !cancel.IsCancellationRequested)
                            throw new WebException("GitHub 响应超时", WebExceptionStatus.Timeout);
                        throw;
                    }
                }
                cancel.ThrowIfCancellationRequested();
                var exe = Updates.Validate(folder, offer.Version, true, offer.Digest, UpdateTrust.PublicKey);
                cancel.ThrowIfCancellationRequested();
                if (GameRunning(project))
                    throw new InvalidDataException("请在退出游戏后更新。");
                Carry(home, offer.Version, project);
                cancel.ThrowIfCancellationRequested();
                Updates.Switch(Root, id);
                switched = true;
                return exe;
            }
            finally
            {
                if (!switched)
                {
                    try
                    {
                        var info = new DirectoryInfo(folder);
                        if (info.Parent.FullName == Root && info.Name == id && (info.Attributes & FileAttributes.ReparsePoint) == 0)
                            info.Delete(true);
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
            }
        }

        private static void Show(string version, string home, string project, bool install)
        {
            using (var dialog = new Form())
            using (var normal = new Font("Microsoft YaHei UI", 10))
            using (var heading = new Font(normal.FontFamily, 16, FontStyle.Bold))
            using (var waitForGame = new System.Windows.Forms.Timer { Interval = 600 })
            {
                var ivory = Color.FromArgb(251, 243, 229);
                var gold = Color.FromArgb(241, 191, 119);
                var wine = Color.FromArgb(46, 25, 36);
                dialog.Font = normal;
                dialog.Text = Title;
                dialog.ClientSize = new Size(550, 412);
                dialog.FormBorderStyle = FormBorderStyle.FixedDialog;
                dialog.MaximizeBox = false;
                dialog.StartPosition = FormStartPosition.CenterScreen;
                dialog.BackColor = wine;
                dialog.ForeColor = ivory;
                var label = new Label { Font = heading, ForeColor = gold, Left = 23, Top = 19, Width = 508, Height = 40 };
                var info = new Label { Left = 27, Top = 63, Width = 500, Height = 28 };
                var notes = new TextBox { Left = 28, Top = 100, Width = 494, Height = 145, ReadOnly = true,
                    Multiline = true, ScrollBars = ScrollBars.Vertical, BackColor = Color.FromArgb(61, 37, 50),
                    ForeColor = ivory, BorderStyle = BorderStyle.None };
                var status = new Label { Left = 26, Top = 262, Width = 500, Height = 48 };
                var bar = new ProgressBar { Left = 28, Top = 318, Width = 494, Height = 6 };
                var later = new Button { Text = "取消", Left = 230, Top = 346, Width = 126, Height = 40,
                    FlatStyle = FlatStyle.Flat, ForeColor = ivory };
                var update = new Button { Left = 372, Top = 346, Width = 150, Height = 40,
                    FlatStyle = FlatStyle.Flat, BackColor = gold, ForeColor = wine };
                var link = new LinkLabel { Left = 26, Top = 355, Width = 195, Height = 32,
                    LinkColor = gold, ActiveLinkColor = ivory, VisitedLinkColor = gold, Visible = false };
                dialog.Controls.AddRange(new Control[] {label, info, notes, status, bar, link, later, update});
                dialog.CancelButton = later;
                string cache = install ? Root : Path.Combine(home, "UpdateCheck");
                string url = null;
                Updates.Offer offer = null;
                CancellationTokenSource pending = null;
                bool closing = false;
                Action ready = () => {
                    waitForGame.Stop();
                    status.Text = "保留旧版，首次更新时复制联机存档和自定义角色。";
                    update.Enabled = true;
                };
                waitForGame.Tick += (sender,e) => { if (!GameRunning(project)) ready(); };
                link.LinkClicked += (sender,e) => {
                    try { using (Process.Start(new ProcessStartInfo(url) { UseShellExecute = true })) { } }
                    catch { Alert("无法打开浏览器，请复制上方链接。"); }
                };
                later.Click += (sender,e) => dialog.Close();
                dialog.FormClosing += (sender,e) => {
                    if (pending == null) return;
                    closing = true;
                    e.Cancel = true;
                    status.Text = "正在取消…";
                    later.Enabled = false;
                    pending.Cancel();
                };

                Func<Task> run = async () => {
                    if (pending != null) return;
                    bool downloading = offer != null;
                    update.Visible = link.Visible = false;
                    later.Text = "取消";
                    bar.Visible = true;
                    bar.Style = ProgressBarStyle.Marquee;
                    label.Text = downloading ? "正在更新到 v" + offer.Version : "正在检查更新";
                    info.Text = "当前版本 v" + version + "    ·    GitHub 正式版";
                    status.Text = downloading ? "正在下载发布签名…" : "正在读取最新正式版…";
                    if (!downloading) notes.Text = "连续 5 分钟未收到响应或更新失败时，将显示备用下载方式。";
                    var cancel = new CancellationTokenSource();
                    pending = cancel;
                    bool done = false;
                    try
                    {
                        if (!downloading)
                        {
                            cancel.CancelAfter(Updates.IdleTimeoutMs);
                            var check = Task.Run(() => Updates.Check(version, cancel.Token,
                                mirror => Updates.CacheMirror(cache, mirror)));
                            if (await Task.WhenAny(check, Task.Delay(Timeout.Infinite, cancel.Token)) != check)
                                throw new OperationCanceledException();
                            offer = await check;
                            cancel.Token.ThrowIfCancellationRequested();
                            if (offer == null)
                            {
                                label.Text = "暂无新版本";
                                notes.Text = "当前版本 v" + version + " 已是最新版本，或高于公开正式版。";
                                status.Text = "检查完成。";
                                return;
                            }
                            label.Text = "发现新版本  v" + offer.Version;
                            notes.Text = offer.Notes.Replace("\r","").Replace("\n", Environment.NewLine);
                            if (!offer.Signed) throw new InvalidDataException("正式版缺少完整的安装包或签名，已停止安装。");
                            info.Text += "    ·    " + (offer.Size / 1048576.0).ToString("0.0") + " MB";
                            if (!install)
                            {
                                status.Text = "独立测试目录仅检查版本，请用正式启动器更新。";
                                return;
                            }
                            update.Text = "更新并启动";
                            update.Visible = true;
                            if (GameRunning(project))
                            {
                                update.Enabled = false;
                                status.Text = "请保留此窗口并正常退出游戏，再点击「更新并启动」。";
                                waitForGame.Start();
                            }
                            else ready();
                        }
                        else
                        {
                            int last = -1;
                            var exe = await Task.Run(() => Install(offer, home, project, n => {
                                int percent = (int)(n * 100 / offer.Size);
                                if (percent == last) return;
                                last = percent;
                                dialog.BeginInvoke(new Action(() => {
                                    if (pending != cancel || closing) return;
                                    bar.Style = ProgressBarStyle.Continuous;
                                    bar.Value = percent;
                                    status.Text = percent == 100 ? "正在验证签名和安装文件…" : "正在下载安装包　" + percent + "%";
                                }));
                            }, cancel.Token));
                            if (!Start(exe, "--no-update")) throw new IOException();
                            done = true;
                        }
                    }
                    catch (Exception error)
                    {
                        if (closing) return;
                        waitForGame.Stop();
                        var cause = error is WebException ? error : error.GetBaseException();
                        var web = cause as WebException;
                        var timeout = cancel.IsCancellationRequested || (web != null && web.Status == WebExceptionStatus.Timeout);
                        var live = offer == null ? null : offer.Mirror;
                        url = live ?? Updates.CachedMirror(cache);
                        bool quark = url != null;
                        if (!quark) url = Updates.Releases + "/latest";
                        label.Text = timeout ? "GitHub 响应超时" : "更新未完成";
                        string reason = timeout ? "已等待 5 分钟，未收到响应。" : Failure(cause);
                        notes.Text = reason + "\r\n\r\n" + (quark ?
                            (live != null ? "本次发布的夸克网盘链接" : "缓存的夸克网盘链接，请核对文件版本") :
                            "暂无可用的夸克链接，请重试或查看 GitHub 发布页") + "\r\n" + url;
                        status.Text = "原版本和存档仍保留。备用链接仅供手动下载。";
                        link.Text = quark ? "打开夸克网盘" : "打开 GitHub 发布页";
                        link.Visible = true;
                        offer = null;
                        update.Text = "重试";
                        update.Enabled = update.Visible = true;
                    }
                    finally
                    {
                        pending = null;
                        cancel.Dispose();
                        bar.Visible = false;
                        later.Text = "关闭";
                        if (done || closing) dialog.Close();
                    }
                };
                dialog.Shown += async (sender,e) => {
                    dialog.TopMost = true;
                    dialog.Activate();
                    dialog.TopMost = false;
                    await run();
                };
                update.Click += async (sender,e) => await run();
                dialog.ShowDialog();
            }
        }
    }
}
