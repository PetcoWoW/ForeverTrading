// Wolf prices: setup. One window: what it does in a line, ticks for World of Warcraft and the addon, "Start with
// Windows" already ticked, Install. Then a last page: done, where the wolf is, and that chat says when to /reload.
// Started again once it's installed (the Start menu): a small status window instead.
using System;
using System.Windows.Forms;

namespace WolfPrices
{
    static class Setup
    {
        const string Pitch = "Keeps your auction house prices fresh, and Wolf itself up to date. Every 15 minutes it quietly brings Blizzard's newest prices (and any new Wolf) into your addon: no pop-ups, no sounds, nothing on stream. In game, chat says when there's something to load.";
        const string Small = "Installs for you only, no admin rights. Remove it any time: Settings > Apps.";

        public static Page Welcome(WolfWindow w, Settings s, Found found, Action<Found> retry)
        {
            var p = new Page
            {
                Title = App.Name,
                Subtitle = "fresh prices for the Wolf addon - version " + App.Version,
                Body = Pitch,
                CheckText = "Start with Windows",
                Checked = true,
                Footer = Small,
            };
            Action pick = () =>
            {
                using (var dlg = new FolderBrowserDialog())
                {
                    dlg.Description = "Where is World of Warcraft? Pick the \"World of Warcraft\" folder (the one with _forever_ in it).";
                    dlg.ShowNewFolderButton = false;
                    if (dlg.ShowDialog(w) == DialogResult.OK)
                    {
                        var f = Wow.FromPicked(dlg.SelectedPath);
                        if (f != null) { s.WowRoot = f.Root; s.Flavor = f.Flavor; s.Save(); }
                        retry(f);
                    }
                }
            };
            var root = found != null ? found.Root : Wow.AnyRoot(s);
            if (root != null)
                p.Rows.Add(new Row { Ok = true, Label = "World of Warcraft", Detail = found != null ? found.Dir : root,
                    Link = found == null ? null : new Button_ { Text = "Change", Click = pick } });
            else
                p.Rows.Add(new Row { Ok = false, Label = "World of Warcraft", Detail = "not found", Link = new Button_ { Text = "Pick folder...", Click = pick } });
            if (found != null)
                p.Rows.Add(new Row { Ok = true, Label = "Wolf addon", Detail = "installed" + (AddonUpdate.InstalledWolf(found) != null ? ", version " + AddonUpdate.InstalledWolf(found) : "") });
            else
                p.Rows.Add(new Row { Ok = false, Label = "Wolf addon", Detail = "get it from CurseForge first",
                    Link = new Button_ { Text = "Look again", Click = () => retry(Wow.Resolve(s)) } });
            // (1.1.2) what's there now and what this is
            var have = Installer.IsInstalled ? Installer.InstalledVersion : null;
            if (Installer.IsInstalled)
                p.Rows.Add(new Row { Ok = true, Label = "Wolf prices", Detail = (have ?? "an older version") + " installed" + (have == App.Version ? " (this one)" : ", this is " + App.Version) });
            p.Buttons.Add(new Button_ { Text = "Cancel", Click = () => w.Close() });
            p.Buttons.Add(new Button_ { Text = Installer.IsInstalled ? (have == App.Version ? "Install again" : "Update") : "Install", Primary = true, Enabled = found != null });
            return p;
        }

        public static Page Done(WolfWindow w, bool startup)
        {
            var p = new Page
            {
                Title = "All set",
                Subtitle = "version " + App.Version + " is by your clock",
                Body = "Your prices and Wolf stay fresh from now on" + (startup ? ", every time Windows starts." : " (start it from the Start menu after a restart).") +
                       " When newer prices or a new Wolf are in, chat says so: click Load them (or /reload), done.\n\n" +
                       "The wolf by the clock has a dot: green, all good; gold, /reload in game; red, click it. Windows may tuck it under the ^ arrow.",
            };
            p.Buttons.Add(new Button_ { Text = "Finish", Primary = true, Click = () => w.Close() });
            return p;
        }

        public static int Run()
        {
            // (1.2) already installed: no setup screens again. The download run again puts itself in quietly when it's
            // newer (keeping Start with Windows as it was), and either way the status window opens
            if (Installer.IsInstalled)
            {
                System.Version have, mine;
                bool newer = !System.Version.TryParse(Installer.InstalledVersion ?? "", out have) || (System.Version.TryParse(App.Version, out mine) && mine > have);
                if (newer)
                {
                    bool startup = true;
                    try { startup = Installer.StartsWithWindows; } catch { }
                    var was = Installer.InstalledVersion;
                    Installer.Install(startup);
                    Installer.Launch();
                    // (1.3) say so: which one you're on now, and that the old one is gone
                    Ui.Tell("Wolf prices updated", "Version " + App.Version + " is installed and running by your clock." +
                        (string.IsNullOrEmpty(was) ? " The old one is removed." : " The old one (" + was + ") is removed.") +
                        " Nothing else to do.");
                    return 0;
                }
                // (1.3) the same one again: no window, a line, and it keeps running
                if (!System.Threading.EventWaitHandle.TryOpenExisting(Tray.ShowName, out var running)) Installer.Launch();
                else running.Dispose();
                Ui.Tell("Already installed", "Wolf prices " + App.Version + " is installed and running by your clock. Click the wolf there for how it's doing.");
                return 0;
            }
            var s = Settings.Load();
            using (var w = new WolfWindow())
            {
                bool installed = false, startup = true;
                Action<Found> show = null;
                show = f =>
                {
                    var page = Welcome(w, s, f, show);
                    var install = page.Buttons[page.Buttons.Count - 1];
                    install.Click = () =>
                    {
                        if (f == null) return;
                        try
                        {
                            startup = w.CheckValue;
                            w.Cursor = Cursors.WaitCursor;
                            s.WowRoot = f.Root; s.Flavor = f.Flavor; s.Save();
                            Installer.Install(startup);
                            installed = true;
                            w.Cursor = Cursors.Default;
                            w.SetPage(Done(w, startup));
                        }
                        catch (Exception e)
                        {
                            w.Cursor = Cursors.Default;
                            Log.Write("install failed: " + e);
                            Ui.Tell("Couldn't install", e.Message);
                        }
                    };
                    w.SetPage(page);
                };
                show(Wow.Resolve(s));
                Application.Run(w);
                if (installed)
                {
                    try { Installer.Launch(); } catch (Exception e) { Log.Write("start after install: " + e.Message); }
                }
            }
            return 0;
        }

        // started from the Start menu while it already runs: how things stand, and Check now
        public static int Status()
        {
            // (1.2) the running one opens its window (the same one a click on the wolf opens)
            try
            {
                System.Threading.EventWaitHandle show;
                if (System.Threading.EventWaitHandle.TryOpenExisting(Tray.ShowName, out show)) { show.Set(); show.Dispose(); return 0; }
            }
            catch (Exception e) { Log.Write("show: " + e.Message); }
            var s = Settings.Load();
            var f = Wow.Resolve(s);
            using (var w = new WolfWindow())
            {
                Func<Page> make = null;
                make = () =>
                {
                    var p = new Page { Title = App.Name, Subtitle = "running by your clock - version " + App.Version };
                    if (f == null)
                    {
                        p.Body = "It can't find Wolf in World of Warcraft's folder. Install the addon, then start Wolf prices again.";
                    }
                    else
                    {
                        long ready = Prices.Times(f.FeedFile).T, inGame = Prices.InGame(f);
                        p.Body = "It checks for new prices every 15 minutes, quietly.";
                        p.Rows.Add(new Row { Ok = true, Label = "In your addon folder", Detail = "Blizzard's prices of " + Fmt.Time(ready) });
                        var wolf = AddonUpdate.InstalledWolf(f);
                        if (wolf != null) p.Rows.Add(new Row { Ok = true, Label = "Wolf addon", Detail = "version " + wolf + ", kept up to date" });
                        p.Rows.Add(new Row { Ok = inGame >= ready || inGame == 0, Label = "In game",
                            Detail = inGame == 0 ? "not seen yet (log in once)" : (inGame >= ready ? Fmt.Time(inGame) + ", up to date" : Fmt.Time(inGame) + " - /reload loads the newer ones") });
                        p.Buttons.Add(new Button_ { Text = "Update now", Click = () =>
                        {
                            w.Cursor = Cursors.WaitCursor;
                            var r = Prices.Check(f);
                            w.Cursor = Cursors.Default;
                            var np = make();
                            np.Footer = r.Ok ? (r.Downloaded ? "New prices downloaded." : "Checked: nothing newer yet.") : "Couldn't check (offline?).";
                            w.SetPage(np);
                        } });
                    }
                    p.Buttons.Add(new Button_ { Text = "Close", Primary = true, Click = () => w.Close() });
                    return p;
                };
                w.SetPage(make());
                Application.Run(w);
            }
            return 0;
        }
    }
}
