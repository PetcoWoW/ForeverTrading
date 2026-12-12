// Wolf prices: by the clock. A wolf in the tray, a check every 15 minutes, and nothing else: no notifications, no
// sounds, no pop-ups (streams stay clean). (1.2) Its dot says how it's going - green all good, gold /reload in game,
// red it needs you. (1.3) A click, left or right: a small menu by the clock - two lines (your Wolf, your prices),
// Update now, Start with Windows, Open the addon folder, Details (the status window), Quit. No window unless asked.
// It updates itself quietly when a new version is out.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;

namespace WolfPrices
{
    class Tray : ApplicationContext
    {
        readonly NotifyIcon icon;
        readonly ToolStripMenuItem wolfLine, pricesLine, startup;
        readonly System.Windows.Forms.Timer every, selfCheck, waitGame, seen;
        readonly Control ui; // for coming back to the window thread
        readonly Settings settings = Settings.Load();
        Found found;
        int busy;
        // (1.2) the last check, for the status window and the line
        CheckResult last;
        long lastAt;
        WolfWindow window;
        FileSystemWatcher watcher;
        string watching;

        Tray()
        {
            ui = new Control();
            ui.CreateControl();

            // (1.2) one line that says how it's going, one button that does everything (prices and Wolf)
            var menu = new ContextMenuStrip { Renderer = new DarkRenderer(), ShowImageMargin = false, Font = Theme.Body(9.5f) };
            var head = new ToolStripMenuItem(App.Name + " " + App.Version) { Enabled = false, Font = Theme.Semi(9.5f) };
            // (1.3) the two things it keeps track of: your Wolf, your prices
            wolfLine = new ToolStripMenuItem("Wolf: checking...") { Font = Theme.Semi(9.5f), Tag = Theme.Muted };
            pricesLine = new ToolStripMenuItem("Prices: checking...") { Font = Theme.Semi(9.5f), Tag = Theme.Muted };
            menu.Items.Add(head);
            menu.Items.Add(wolfLine);
            menu.Items.Add(pricesLine);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Update now", null, (s, e) => Check());
            menu.Items.Add(new ToolStripSeparator());
            startup = new ToolStripMenuItem("Start with Windows") { CheckOnClick = true };
            try { startup.Checked = Installer.StartsWithWindows; } catch { }
            startup.Click += (s, e) => { try { Installer.StartsWithWindows = startup.Checked; } catch (Exception x) { Log.Write("startup: " + x.Message); } };
            menu.Items.Add(startup);
            menu.Items.Add("Open the addon folder", null, (s, e) => { if (found != null) Process.Start("explorer.exe", "\"" + found.Addon + "\""); });
            menu.Items.Add("Details...", null, (s, e) => ShowWindow());
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Quit", null, (s, e) => Quit());

            icon = new NotifyIcon { Icon = Status.IconOf(Level.Busy, SystemInformation.SmallIconSize.Width), Text = App.Name + ": starting", ContextMenuStrip = menu, Visible = true };
            // (1.3) a left click too: the small menu (the full window is under Details)
            icon.MouseClick += (s, e) =>
            {
                if (e.Button != MouseButtons.Left) return;
                try
                {
                    var m = typeof(NotifyIcon).GetMethod("ShowContextMenu", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic);
                    if (m != null) m.Invoke(icon, null);
                }
                catch (Exception x) { Log.Write("menu: " + x.Message); }
            };

            every = new System.Windows.Forms.Timer { Interval = App.EveryMinutes * 60 * 1000 };
            every.Tick += (s, e) => Check();
            every.Start();
            var first = new System.Windows.Forms.Timer { Interval = 3000 };
            first.Tick += (s, e) => { first.Stop(); first.Dispose(); Check(); };
            first.Start();

            // (1.1.2) a Wolf waiting for the game to close: put in once it's closed. (1.3.1) looked at every 5 seconds,
            // not every minute: closing the game and opening it again within the minute missed the window, so a new Wolf
            // with new files could wait for ever (Jay, Update 74)
            waitGame = new System.Windows.Forms.Timer { Interval = 5 * 1000 };
            waitGame.Tick += (s, e) =>
            {
                if (AddonUpdate.Last.Pending == null || found == null || busy == 1) return;
                ThreadPool.QueueUserWorkItem(_ => { if (!AddonUpdate.GameRunning(found)) Back(Check); });
            };
            waitGame.Start();

            // (1.2) after a /reload (the game writes its saved data), the line catches up at once: no network
            seen = new System.Windows.Forms.Timer { Interval = 3000 };
            seen.Tick += (s, e) =>
            {
                seen.Stop();
                if (last == null || found == null || busy == 1) return;
                last.InGame = Prices.InGame(found);
                // (1.3) a new Wolf put in before this /reload: loaded with it
                var at = AddonUpdate.Last.UpdatedAt;
                if (last.Updated != null && at > 0 && Prices.LoadedSince(found, DateTimeOffset.FromUnixTimeSeconds(at).UtcDateTime)) last.Updated = null;
                Show();
            };

            // its own updates: a minute after starting, then every 6 hours
            selfCheck = new System.Windows.Forms.Timer { Interval = 60 * 1000 };
            selfCheck.Tick += (s, e) => { selfCheck.Interval = 6 * 3600 * 1000; SelfUpdate(); };
            selfCheck.Start();
        }

        // prices and Wolf, together: by the clock, and on Update now
        void Check()
        {
            if (Interlocked.Exchange(ref busy, 1) == 1) return;
            Show();
            ThreadPool.QueueUserWorkItem(_ =>
            {
                CheckResult r = null;
                try
                {
                    if (found == null || !File.Exists(Path.Combine(found.Addon, "WolfOfBootyBay.toc"))) found = Wow.Resolve(settings);
                    if (found != null) r = Prices.Check(found, settings);
                }
                catch (Exception e) { r = new CheckResult { Error = e.Message }; Log.Write("check: " + e); }
                Back(() =>
                {
                    last = r;
                    lastAt = Fmt.Now();
                    Interlocked.Exchange(ref busy, 0);
                    Watch();
                    Show();
                });
            });
        }

        // the line, the dot and the window, from the last check
        void Show()
        {
            string line;
            var real = Status.Of(found, last, out line);
            var lvl = busy == 1 ? Level.Busy : real;
            if (busy == 1) line = "checking...";
            // (1.3) the two lines
            string w, p;
            Level wl, pl;
            Status.Lines(found, last, out w, out wl, out p, out pl);
            wolfLine.Text = Cap(w, 60);
            wolfLine.Tag = Status.ColorOf(busy == 1 ? Level.Busy : wl);
            pricesLine.Text = Cap(p, 60);
            pricesLine.Tag = Status.ColorOf(busy == 1 ? Level.Busy : pl);
            icon.Text = Cap(App.Name + ": " + line, 63); // the tray's hover takes 63 letters
            // (while checking, the dot keeps what it knew)
            icon.Icon = Status.IconOf(busy == 1 && last != null ? real : lvl, SystemInformation.SmallIconSize.Width);
            if (window != null && !window.IsDisposed) window.SetPage(PageNow());
        }

        Page PageNow()
        {
            return Status.PageOf(found, last, lastAt, busy == 1, Check, Pick, () => { if (window != null) window.Close(); });
        }

        void ShowWindow()
        {
            if (window != null && !window.IsDisposed) { window.Activate(); return; }
            window = new WolfWindow();
            window.FormClosed += (s, e) => { window.Dispose(); window = null; };
            window.SetPage(PageNow());
            window.Show();
            window.Activate();
        }

        void Pick()
        {
            using (var dlg = new FolderBrowserDialog())
            {
                dlg.Description = "Where is World of Warcraft? Pick the \"World of Warcraft\" folder (the one with _forever_ in it).";
                dlg.ShowNewFolderButton = false;
                if (dlg.ShowDialog(window) != DialogResult.OK) return;
                var f = Wow.FromPicked(dlg.SelectedPath);
                if (f == null) { Ui.Tell("Wolf isn't there", "That folder has no Wolf addon in it. Pick the \"World of Warcraft\" folder."); return; }
                settings.WowRoot = f.Root; settings.Flavor = f.Flavor; settings.Save();
                found = f;
                Check();
            }
        }

        // the game's saved data, watched: a /reload or a logout writes it
        void Watch()
        {
            if (found == null) return;
            var dir = Path.Combine(found.Dir, "WTF", "Account");
            if (dir == watching || !Directory.Exists(dir)) return;
            try
            {
                if (watcher != null) watcher.Dispose();
                watcher = new FileSystemWatcher(dir, "WolfOfBootyBay.lua") { IncludeSubdirectories = true, NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.FileName };
                FileSystemEventHandler h = (s, e) => Back(() => { seen.Stop(); seen.Start(); });
                watcher.Changed += h;
                watcher.Created += h;
                watcher.Renamed += (s, e) => Back(() => { seen.Stop(); seen.Start(); });
                watcher.EnableRaisingEvents = true;
                watching = dir;
            }
            catch (Exception e) { Log.Write("watch: " + e.Message); }
        }

        // (1.2) started from the Start menu while it runs: this one opens its window
        public void ShowFromOutside() { ShowWindow(); }

        void SelfUpdate()
        {
            ThreadPool.QueueUserWorkItem(_ =>
            {
                try
                {
                    if (Installer.UpdateReady()) Back(Restart);
                }
                catch (Exception e) { Log.Write("update check: " + e.Message); }
            });
        }

        void Restart()
        {
            Close();
            try
            {
                Process.Start(new ProcessStartInfo(App.InstalledExe, "--tray --updated") { UseShellExecute = false, WorkingDirectory = App.InstallDir });
            }
            catch (Exception e) { Log.Write("restart after update: " + e.Message); }
            ExitThread();
        }

        static string Cap(string s, int n) { return s.Length > n ? s.Substring(0, n) : s; }

        void Back(Action a)
        {
            try { if (!ui.IsDisposed) ui.BeginInvoke(a); } catch { }
        }

        void Close()
        {
            every.Stop();
            selfCheck.Stop();
            waitGame.Stop();
            seen.Stop();
            if (watcher != null) watcher.Dispose();
            if (window != null && !window.IsDisposed) window.Close();
            icon.Visible = false;
            icon.Dispose();
            if (mutex != null) { try { mutex.ReleaseMutex(); } catch { } mutex.Dispose(); mutex = null; }
        }

        void Quit()
        {
            Close();
            ExitThread();
        }

        static Mutex mutex;
        public const string ShowName = @"Local\WolfPricesShow";

        public static int Run(bool updated, bool showWindow = false)
        {
            bool created = false;
            for (int i = 0; i < (updated ? 40 : 1); i++)
            {
                mutex = new Mutex(true, Installer.MutexName, out created);
                if (created) break;
                mutex.Dispose();
                mutex = null;
                Thread.Sleep(250);
            }
            if (!created) return Setup.Status(); // already by the clock: how things stand
            if (App.IsInstalledCopy) Installer.CleanUpOld();
            Log.Write("started " + App.Version + (updated ? " (updated)" : ""));
            var tray = new Tray();
            if (showWindow) tray.ShowWindow();
            // setup or an uninstall asks it to quit
            var quit = new EventWaitHandle(false, EventResetMode.AutoReset, Installer.QuitName);
            ThreadPool.RegisterWaitForSingleObject(quit, (s, timedOut) => tray.Back(tray.Quit), null, -1, true);
            // (1.2) the Start menu while it runs: its window
            var show = new EventWaitHandle(false, EventResetMode.AutoReset, ShowName);
            ThreadPool.RegisterWaitForSingleObject(show, (s, timedOut) => tray.Back(tray.ShowFromOutside), null, -1, false);
            Application.Run(tray);
            quit.Dispose();
            show.Dispose();
            return 0;
        }
    }

    // the menu in the window's colours
    class DarkRenderer : ToolStripProfessionalRenderer
    {
        public DarkRenderer() : base(new DarkColors()) { RoundedEdges = false; }
        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            if (e.Item.Tag is Color) { e.TextColor = (Color)e.Item.Tag; base.OnRenderItemText(e); return; } // (1.2) the status line
            e.TextColor = !e.Item.Enabled ? (e.Item.Font.Bold || e.Item.Font.Name.Contains("Semibold") ? Theme.Gold : Theme.Muted) : Theme.Text;
            base.OnRenderItemText(e);
        }
        protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e)
        {
            var r = new Rectangle(e.ImageRectangle.X, e.ImageRectangle.Y, e.ImageRectangle.Width, e.ImageRectangle.Height);
            using (var pen = new Pen(Theme.Gold, 2)) e.Graphics.DrawLines(pen, new[] { new Point(r.X + 3, r.Y + r.Height / 2), new Point(r.X + r.Width / 2 - 1, r.Bottom - 4), new Point(r.Right - 3, r.Y + 4) });
        }
    }

    class DarkColors : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground { get { return Theme.Bg; } }
        public override Color MenuBorder { get { return Theme.Edge; } }
        public override Color MenuItemBorder { get { return Theme.GoldDim; } }
        public override Color MenuItemSelected { get { return Color.FromArgb(48, 38, 22); } }
        public override Color MenuItemSelectedGradientBegin { get { return Color.FromArgb(48, 38, 22); } }
        public override Color MenuItemSelectedGradientEnd { get { return Color.FromArgb(48, 38, 22); } }
        public override Color SeparatorDark { get { return Theme.Edge; } }
        public override Color SeparatorLight { get { return Theme.Bg; } }
        public override Color ImageMarginGradientBegin { get { return Theme.Bg; } }
        public override Color ImageMarginGradientMiddle { get { return Theme.Bg; } }
        public override Color ImageMarginGradientEnd { get { return Theme.Bg; } }
        public override Color CheckBackground { get { return Theme.Bg; } }
        public override Color CheckSelectedBackground { get { return Color.FromArgb(48, 38, 22); } }
        public override Color CheckPressedBackground { get { return Color.FromArgb(48, 38, 22); } }
    }
}
