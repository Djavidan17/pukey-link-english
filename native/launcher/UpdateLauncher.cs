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
        private const string Title = "Multiplayer Tavern  ·  Updates";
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
        private sealed class TavernDialog : Form
        {
            internal static readonly Color Mint = Color.FromArgb(31, 241, 193);
            internal static readonly Color Ivory = Color.FromArgb(247, 239, 232);

            internal TavernDialog()
            {
                DoubleBuffered = true;
                FormBorderStyle = FormBorderStyle.None;
                StartPosition = FormStartPosition.CenterScreen;
                BackColor = Color.FromArgb(29, 24, 31);
                ForeColor = Ivory;
                Text = Title;
                AutoScaleMode = AutoScaleMode.Dpi;
                AutoScaleDimensions = new SizeF(96, 96);
            }

            protected override void WndProc(ref Message m)
            {
                base.WndProc(ref m);
                // Allow dragging on the exposed frame.
                if (m.Msg == 0x84 && m.Result == (IntPtr)1) m.Result = (IntPtr)2;
            }

            internal static Point[] Edge(int w, int h, int inset)
            {
                var rng = new Random(121);
                var points = new System.Collections.Generic.List<Point>();
                for (int x = inset+6; x < w-inset-6; x+=5)
                    points.Add(new Point(x, inset+rng.Next(2)));
                points.Add(new Point(w-inset-6,inset));
                points.Add(new Point(w-inset-1,inset+6));
                points.Add(new Point(w-inset-1,h-inset-7));
                for (int x = w-inset-6; x >= inset+6; x-=4)
                    points.Add(new Point(x,h-inset-1-rng.Next(3)));
                points.Add(new Point(inset,h-inset-6));
                points.Add(new Point(inset,inset+6));
                return points.ToArray();
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                base.OnPaint(e);
                int w = ClientSize.Width, h = ClientSize.Height;
                var g = e.Graphics;
                using (var wash = new System.Drawing.Drawing2D.LinearGradientBrush(ClientRectangle,
                    Color.FromArgb(43,36,44), Color.FromArgb(22,19,25), 86f))
                    g.FillRectangle(wash, ClientRectangle);
                using (var grain = new SolidBrush(Color.FromArgb(9, 255, 236, 210)))
                {
                    var rng = new Random(7);
                    for (int i=0; i<w*h/35; i++) g.FillRectangle(grain,rng.Next(w),rng.Next(h),rng.Next(1,5),1);
                }
                g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                using (var edge = new Pen(Color.FromArgb(117,105,113),1.5f))
                {
                    g.DrawPolygon(edge,Edge(w,h,3));
                    foreach (Control c in Controls)
                        if (c is TextBox && c.Visible) g.DrawRectangle(edge,c.Left-11,c.Top-9,c.Width+21,c.Height+17);
                }
            }
        }

        private sealed class PaperButton : Button
        {
            private bool hover, down;
            internal PaperButton(string text)
            {
                Text = text;
                FlatStyle = FlatStyle.Flat;
                BackColor = Color.Transparent;
                ForeColor = Color.FromArgb(43,30,44);
                DoubleBuffered = true;
            }
            protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover=true; Invalidate(); }
            protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover=down=false; Invalidate(); }
            protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); down=true; Invalidate(); }
            protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); down=false; Invalidate(); }
            protected override void OnPaint(PaintEventArgs e)
            {
                var g=e.Graphics;
                g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                g.TranslateTransform(0,down ? 4 : 0);
                var face=TavernDialog.Edge(Width,Height-4,1);
                if (!down)
                {
                    g.TranslateTransform(0,4);
                    g.FillPolygon(Brushes.DimGray,face);
                    g.TranslateTransform(0,-4);
                }
                using (var paper=new System.Drawing.Drawing2D.LinearGradientBrush(ClientRectangle,
                    !Enabled ? Color.Gray : hover || Focused ? Color.FromArgb(202,255,236) : Color.FromArgb(231,226,225),
                    !Enabled ? Color.DimGray : hover || Focused ? Color.FromArgb(130,220,198) : Color.FromArgb(161,155,162),90f))
                    g.FillPolygon(paper,face);
                var rect=new Rectangle(0,down ? 4 : 0,Width,Height-4);
                TextRenderer.DrawText(g,Text,Font,rect,Enabled ? ForeColor : Color.FromArgb(45,40,46),
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
                if (Focused && ShowFocusCues) ControlPaint.DrawFocusRectangle(g,Rectangle.Inflate(rect,-7,-6));
            }
        }

        private sealed class UpdateLine : Control
        {
            private readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval=32 };
            private int value;
            internal int Value { set { this.value=Math.Max(0,Math.Min(100,value)); Invalidate(); } }
            internal bool Busy { set { timer.Enabled=value; Invalidate(); } }
            internal UpdateLine()
            {
                DoubleBuffered=true;
                BackColor=Color.FromArgb(71,62,73);
                timer.Tick += (s,e) => Invalidate();
            }
            protected override void OnPaint(PaintEventArgs e)
            {
                int w=timer.Enabled ? Width/4 : Width*value/100;
                int x=timer.Enabled ? (int)((Width-w)*(1+Math.Sin(Environment.TickCount/310.0))/2) : 0;
                using (var brush=new SolidBrush(TavernDialog.Mint)) e.Graphics.FillRectangle(brush,x,0,w,Height);
            }
            protected override void Dispose(bool disposing) { if (disposing) timer.Dispose(); base.Dispose(disposing); }
        }

        private static Label Caption(string text, Font font, int y, int height, Color color)
        {
            return new Label { Text=text, Font=font, ForeColor=color, BackColor=Color.Transparent,
                Left=24, Top=y, Width=552, Height=height, TextAlign=ContentAlignment.MiddleCenter, UseMnemonic=false };
        }

        private static void Alert(string text)
        {
            using (var font=new Font("Microsoft YaHei UI",11))
            using (var heading=new Font(font.FontFamily,17,FontStyle.Bold))
            using (var dialog=new TavernDialog())
            {
                dialog.Font=font;
                dialog.ClientSize=new Size(600,236);
                var ok=new PaperButton("OK") { Bounds=new Rectangle(216,158,168,46), DialogResult=DialogResult.OK };
                dialog.Controls.AddRange(new Control[]{Caption("Updates",heading,24,44,TavernDialog.Mint),
                    Caption(text,font,73,72,TavernDialog.Ivory),ok});
                dialog.AcceptButton=dialog.CancelButton=ok;
                dialog.ShowDialog();
            }
        }

        private static string Failure(Exception e)
        {
            if (e is WebException) return "Could not finish the download from GitHub. Try again later.";
            if (e is InvalidDataException) return e.Message;
            if (e is UnauthorizedAccessException) return "Could not write to the local update folder.";
            return "The update did not finish. Check your network, disk space and file permissions.";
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
            catch (IOException) { Alert("Could not receive the update request. Run \"Check for Updates.exe\" in the mod folder."); }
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
                catch { Alert("The new version failed its checks or did not start. You can still use the version in the original folder."); }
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
                throw new InvalidDataException("The update location is unavailable.");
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
                            throw new WebException("GitHub timed out", WebExceptionStatus.Timeout);
                        throw;
                    }
                }
                cancel.ThrowIfCancellationRequested();
                var exe = Updates.Validate(folder, offer.Version, true, offer.Digest, UpdateTrust.PublicKey);
                cancel.ThrowIfCancellationRequested();
                if (GameRunning(project))
                    throw new InvalidDataException("Close the game before updating.");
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
            using (var dialog = new TavernDialog())
            using (var normal = new Font("Microsoft YaHei UI", 10))
            using (var heading = new Font(normal.FontFamily, 17, FontStyle.Bold))
            using (var waitForGame = new System.Windows.Forms.Timer { Interval = 600 })
            {
                dialog.Font = normal;
                dialog.ClientSize = new Size(600, 442);
                var label = Caption("",heading,20,46,TavernDialog.Mint);
                var info = Caption("",normal,67,30,TavernDialog.Ivory);
                var notes = new TextBox { Left=46, Top=121, Width=508, Height=149, ReadOnly=true,
                    Multiline=true, ScrollBars=ScrollBars.Vertical, BackColor=Color.FromArgb(26,22,28),
                    ForeColor=TavernDialog.Ivory, BorderStyle=BorderStyle.None };
                var status = Caption("",normal,288,48,TavernDialog.Ivory);
                var bar = new UpdateLine { Bounds=new Rectangle(36,344,528,4) };
                var later = new PaperButton("Cancel") { Bounds=new Rectangle(216,368,168,46) };
                var update = new PaperButton("") { Bounds=new Rectangle(122,368,168,46), Visible=false };
                var link = new LinkLabel { Bounds=new Rectangle(35,327,530,32), TextAlign=ContentAlignment.MiddleCenter,
                    BackColor=Color.Transparent, LinkColor=TavernDialog.Mint, ActiveLinkColor=TavernDialog.Ivory,
                    VisitedLinkColor=TavernDialog.Mint, Visible=false };
                update.VisibleChanged += (s,e) => later.Left = update.Visible ?
                    dialog.ClientSize.Width-update.Right : (dialog.ClientSize.Width-later.Width)/2;

                dialog.Controls.AddRange(new Control[] {label, info, notes, status, bar, link, later, update});
                int previousOffset = 0;
                var brief = Caption("",normal,105,60,TavernDialog.Ivory);
                dialog.Controls.Add(brief);
                EventHandler fitNotes = (sender,e) => {
                    bool compact = label.Text == "Checking for Updates" || label.Text == "No New Version";
                    // Use the scaled button height as the layout unit, including at high DPI.
                    int offset = compact ? (int)Math.Round(later.Height * 116.0 / 46) : 0;
                    int delta = previousOffset;
                    previousOffset = offset;
                    dialog.SuspendLayout();
                    notes.Visible = !compact;
                    brief.Text = compact ? notes.Text : "";
                    brief.Visible = compact;
                    foreach (Control control in new Control[]{status,bar,later,update,link})
                        control.Top += delta - offset;
                    dialog.Height += delta - offset;
                    dialog.Top -= (delta - offset) / 2;
                    dialog.ResumeLayout();
                    dialog.Invalidate();
                };
                notes.TextChanged += fitNotes;
                label.TextChanged += fitNotes;
                dialog.CancelButton = later;
                string cache = install ? Root : Path.Combine(home, "UpdateCheck");
                string url = null;
                Updates.Offer offer = null;
                CancellationTokenSource pending = null;
                bool closing = false;
                Action ready = () => {
                    waitForGame.Stop();
                    status.Text = "This installs the original Chinese release, not this English translation. Your current version stays.";
                    update.Enabled = true;
                };
                waitForGame.Tick += (sender,e) => { if (!GameRunning(project)) ready(); };
                link.LinkClicked += (sender,e) => {
                    try { using (Process.Start(new ProcessStartInfo(url) { UseShellExecute = true })) { } }
                    catch { Alert("Could not open the browser. Copy the link above."); }
                };
                later.Click += (sender,e) => dialog.Close();
                dialog.FormClosing += (sender,e) => {
                    if (pending == null) return;
                    closing = true;
                    e.Cancel = true;
                    status.Text = "Cancelling…";
                    later.Enabled = false;
                    pending.Cancel();
                };

                Func<Task> run = async () => {
                    if (pending != null) return;
                    bool downloading = offer != null;
                    update.Visible = link.Visible = false;
                    later.Text = "Cancel";
                    bar.Visible = true;
                    bar.Busy = true;
                    label.Text = downloading ? "Updating to v" + offer.Version : "Checking for Updates";
                    info.Text = "Current version v" + version + "    ·    Original mod on GitHub";
                    status.Text = downloading ? "Downloading the release signature…" : "Reading the latest release…";
                    if (!downloading) notes.Text = "If there is no response for 5 minutes or the update fails, another way to download will be shown.";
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
                                label.Text = "No New Version";
                                notes.Text = "v" + version + " is the latest version, or newer than the public release.";
                                status.Text = "Check complete.";
                                return;
                            }
                            label.Text = "New Version  v" + offer.Version;
                            notes.Text = offer.Notes.Replace("\r","").Replace("\n", Environment.NewLine);
                            if (!offer.Signed) throw new InvalidDataException("The release is missing its package or signature. Installation stopped.");
                            info.Text += "    ·    " + (offer.Size / 1048576.0).ToString("0.0") + " MB";
                            if (!install)
                            {
                                status.Text = "Test folders only check the version. Use the release launcher to update.";
                                return;
                            }
                            update.Text = "Update and Start";
                            update.Visible = true;
                            if (GameRunning(project))
                            {
                                update.Enabled = false;
                                status.Text = "Installs the original Chinese release. Keep this window open, close the game, then choose Update and Start.";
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
                                    bar.Busy = false;
                                    bar.Value = percent;
                                    status.Text = percent == 100 ? "Verifying the signature and files…" : "Downloading the package  " + percent + "%";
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
                        label.Text = timeout ? "GitHub timed out" : "Update Not Finished";
                        string reason = timeout ? "No response after 5 minutes." : Failure(cause);
                        notes.Text = reason + "\r\n\r\n" + (quark ?
                            (live != null ? "Quark Drive link for this release" : "Saved Quark Drive link. Check the file version") :
                            "No Quark link is available. Try again or open the GitHub release page") + "\r\n" + url;
                        status.Text = "Your current version and saves are still in place. The link is for manual download only.";
                        link.Text = quark ? "Open Quark Drive" : "Open GitHub Releases";
                        link.Visible = true;
                        offer = null;
                        update.Text = "Retry";
                        update.Enabled = update.Visible = true;
                    }
                    finally
                    {
                        pending = null;
                        cancel.Dispose();
                        bar.Busy = bar.Visible = false;
                        later.Text = "Close";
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




