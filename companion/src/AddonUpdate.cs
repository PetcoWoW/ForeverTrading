// Wolf prices: keeping Wolf itself up to date (companion 1.1). The price robot's note (latest.json) names the commit
// the newest Wolf is built from, its zip and the zip's fingerprint. When that's another commit than the one in the
// addon folder (its TOC's "## X-Commit"), the zip is downloaded, checked against its fingerprint and unpacked, and
// the files are swapped in - while you play: a /reload loads new code (the same reload that loads new prices).
// The game reads the TOC only at launch, though, so a Wolf whose TOC changed (a new file) waits until the game is
// closed: a reload would run new code without its new files. Kept as they are: the prices (whichever are newer) and
// the companion's note. Never touched: a copy made with git (a developer's), or when "Keep Wolf updated" is off.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

namespace WolfPrices
{
    class UpdateState
    {
        public string Updated;   // the version this check put in
        public long UpdatedAt;
        public string Pending;   // a newer one waiting for the game to close
        public string Error;
    }

    static class AddonUpdate
    {
        static UpdateState last = new UpdateState();
        public static UpdateState Last { get { return last; } }

        static string Toc(Found f) { return Path.Combine(f.Addon, "WolfOfBootyBay.toc"); }

        public static string TocField(string tocFile, string key)
        {
            if (!File.Exists(tocFile)) return null;
            foreach (var line in File.ReadAllLines(tocFile, Encoding.UTF8))
            {
                var t = line.Trim();
                if (t.StartsWith("## " + key + ":", StringComparison.OrdinalIgnoreCase)) return t.Substring(key.Length + 4).Trim();
            }
            return null;
        }

        // what a /reload can't take from a new TOC (the game reads it at launch): its files and its saved data. (1.1.1:
        // a new title, notes or version needs no restart - they only show in the AddOns list)
        public static string TocShape(string tocFile)
        {
            var keep = new List<string>();
            foreach (var line in File.ReadAllLines(tocFile, Encoding.UTF8))
            {
                var t = line.Trim().Replace('/', '\\');
                if (t.Length == 0) continue;
                if (t.StartsWith("#"))
                {
                    if (!t.StartsWith("## SavedVariables", StringComparison.OrdinalIgnoreCase)) continue;
                    t = System.Text.RegularExpressions.Regex.Replace(t, @"\s+", "");
                }
                keep.Add(t.ToLowerInvariant());
            }
            return string.Join("\n", keep);
        }

        // (1.1.2) the game is open: a program running from inside its game version's folder (...\_forever_\). By
        // where it runs from, not its name: WowUp, Battle.net and the like aren't the game (1.1.0 took anything
        // called "Wow..." for it, WowUp too, and waited for ever)
        // (1.3) when the game running from this folder started (UTC; null: it isn't running, or it can't be told)
        public static DateTime? GameStartedAt(Found f)
        {
            if (f == null || string.IsNullOrEmpty(f.Dir)) return null;
            var dir = Path.GetFullPath(f.Dir).TrimEnd('\\') + "\\";
            try
            {
                using (var q = new System.Management.ManagementObjectSearcher("SELECT ExecutablePath, CreationDate FROM Win32_Process"))
                {
                    foreach (System.Management.ManagementObject p in q.Get())
                    {
                        var exe = p["ExecutablePath"] as string;
                        var made = p["CreationDate"] as string;
                        if (!string.IsNullOrEmpty(exe) && exe.StartsWith(dir, StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(made))
                            return System.Management.ManagementDateTimeConverter.ToDateTime(made).ToUniversalTime();
                    }
                }
            }
            catch { }
            return null;
        }

        public static bool GameRunning(Found f)
        {
            if (f == null || string.IsNullOrEmpty(f.Dir)) return false;
            var dir = Path.GetFullPath(f.Dir).TrimEnd('\\') + "\\";
            try
            {
                using (var q = new System.Management.ManagementObjectSearcher("SELECT ExecutablePath FROM Win32_Process"))
                {
                    foreach (System.Management.ManagementObject p in q.Get())
                    {
                        var exe = p["ExecutablePath"] as string;
                        if (!string.IsNullOrEmpty(exe) && exe.StartsWith(dir, StringComparison.OrdinalIgnoreCase)) return true;
                    }
                }
                return false;
            }
            catch (Exception e)
            {
                Log.Write("is the game open? " + e.Message);
                // without WMI: the game's own program names
                var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Wow", "WowClassic", "WowClassicT", "WowClassicB", "WowT", "WowB", "Wow-64" };
                try { return Process.GetProcesses().Any(p => { try { return names.Contains(p.ProcessName); } catch { return false; } }); }
                catch { return false; }
            }
        }

        // the Wolf in the addon folder: its version (the TOC's)
        public static string InstalledWolf(Found f)
        {
            return f == null ? null : TocField(Toc(f), "Version");
        }

        static string Sha256(string file)
        {
            using (var s = File.OpenRead(file))
            using (var h = SHA256.Create())
                return BitConverter.ToString(h.ComputeHash(s)).Replace("-", "").ToLowerInvariant();
        }

        // the Wolf (its commit) whose zip was opened for Wolf Data alone this run of the companion
        static string dataTriedFor;

        // one look, after the price check (info: the robot's latest.json)
        public static UpdateState Run(Found f, string info, Settings s, bool gameRunning)
        {
            last.Updated = null;
            last.Pending = null;
            last.Error = null;
            try
            {
                if (!s.AutoUpdate) return last;
                if (Directory.Exists(Path.Combine(f.Addon, ".git"))) return last; // a developer's copy
                var commit = Prices.JsonString(info, "addonCommit");
                var zipUrl = Prices.JsonString(info, "addonZip");
                var sha = (Prices.JsonString(info, "addonSha256") ?? "").ToLowerInvariant();
                var version = Prices.JsonString(info, "addonVersion");
                if (string.IsNullOrEmpty(commit) || string.IsNullOrEmpty(zipUrl) || sha.Length != 64 || string.IsNullOrEmpty(version)) return last;
                var have = TocField(Toc(f), "X-Commit");
                var wolfCurrent = string.Equals(have, commit, StringComparison.OrdinalIgnoreCase);
                // (1.4.1) Wolf current but Wolf Data not there - Wolf came by an older companion, which put in Wolf's
                // folder only: the zip again, for Wolf Data alone (once a Wolf: a zip without it isn't asked twice)
                var dataToc = Path.GetFullPath(Path.Combine(f.Addon, "..", "WolfData", "WolfData.toc"));
                // (1.5) and the same for Wolf's Den
                var denToc = Path.GetFullPath(Path.Combine(f.Addon, "..", "WolfDen", "WolfDen.toc"));
                if (wolfCurrent && ((File.Exists(dataToc) && File.Exists(denToc)) || dataTriedFor == commit)) return last;

                var work = Path.Combine(Path.GetTempPath(), "WolfPrices-update");
                if (Directory.Exists(work)) Directory.Delete(work, true);
                Directory.CreateDirectory(work);
                var zip = Path.Combine(work, "wolf.zip");
                Prices.Download(zipUrl, zip, 180);
                if (Sha256(zip) != sha) throw new Exception("the download didn't match its fingerprint (kept the one there)");
                var unpacked = Path.Combine(work, "x");
                ZipFile.ExtractToDirectory(zip, unpacked);
                var src = Path.Combine(unpacked, "WolfOfBootyBay");
                var newToc = Path.Combine(src, "WolfOfBootyBay.toc");
                if (!File.Exists(newToc) || !File.Exists(Path.Combine(src, "Core.lua")) || !string.Equals(TocField(newToc, "X-Commit"), commit, StringComparison.OrdinalIgnoreCase))
                    throw new Exception("the download didn't look like Wolf (kept the one there)");

                var data = Path.Combine(unpacked, "WolfData");
                var den = Path.Combine(unpacked, "WolfDen");
                if (wolfCurrent)
                {
                    dataTriedFor = commit;
                    if (Directory.Exists(data))
                    {
                        Beside(f, data, "WolfData");
                        Log.Write("put in Wolf Data beside Wolf (a game restart loads it)");
                    }
                    DenIfMissing(f, den);
                    try { Directory.Delete(work, true); } catch { }
                    return last;
                }

                // a changed TOC (a new file) only loads at the game's launch: wait for it to be closed
                if (gameRunning && File.Exists(Toc(f)) && TocShape(Toc(f)) != TocShape(newToc))
                {
                    last.Pending = version;
                    Log.Write("Wolf " + version + " waits for the game to close (it has new files)");
                    return last;
                }

                Swap(f, src);
                // (the standalone Wolf) Wolf Data, its own addon beside Wolf's folder (the item-source tables, under their
                // own licence): put in or updated with it; a new folder loads at the game's next launch, and Wolf works
                // without it until then
                if (Directory.Exists(data)) Beside(f, data, "WolfData");
                DenIfMissing(f, den);
                last.Updated = version;
                last.UpdatedAt = Fmt.Now();
                Log.Write("updated Wolf to " + version + (gameRunning ? " (a /reload loads it)" : ""));
                try { Directory.Delete(work, true); } catch { }
            }
            catch (Exception e)
            {
                last.Error = e.Message;
                Log.Write("Wolf update: " + e.Message);
            }
            return last;
        }

        // the new files over the old ones, each swapped whole; the TOC last
        static void Swap(Found f, string src)
        {
            var skip = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { Path.Combine("Data", "Companion.lua"), "WolfOfBootyBay.toc" };
            var feedRel = Path.Combine("Data", "Feed.lua");
            // the prices: whichever are newer stay
            var diskFeed = Prices.Times(f.FeedFile);
            var zipFeed = Prices.Times(Path.Combine(src, feedRel));
            if (zipFeed.Built <= diskFeed.Built) skip.Add(feedRel);
            foreach (var file in Directory.GetFiles(src, "*", SearchOption.AllDirectories))
            {
                var rel = file.Substring(src.Length).TrimStart('\\', '/');
                if (skip.Contains(rel)) continue;
                Put(file, Path.Combine(f.Addon, rel));
            }
            Put(Path.Combine(src, "WolfOfBootyBay.toc"), Toc(f));
        }

        // (companion 1.5, Update 132, Jay: "can the Den be pushed to everyone with the next companion update, for my
        // people that don't use CurseForge?") Wolf's Den, put in beside Wolf when it isn't there yet. One that is there
        // is CurseForge's (its hourly prices): never written over
        static void DenIfMissing(Found f, string den)
        {
            if (!Directory.Exists(den)) return;
            var to = Path.GetFullPath(Path.Combine(f.Addon, "..", "WolfDen"));
            if (File.Exists(Path.Combine(to, "WolfDen.toc"))) return;
            Beside(f, den, "WolfDen");
            Log.Write("put in Wolf's Den beside Wolf (a game restart loads it)");
        }

        // another addon of the zip, into its own folder beside Wolf's, each file swapped whole
        static void Beside(Found f, string src, string name)
        {
            var to = Path.GetFullPath(Path.Combine(f.Addon, "..", name));
            foreach (var file in Directory.GetFiles(src, "*", SearchOption.AllDirectories))
            {
                var rel = file.Substring(src.Length).TrimStart('\\', '/');
                Put(file, Path.Combine(to, rel));
            }
        }

        static void Put(string from, string to)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            var tmp = to + ".new";
            File.Copy(from, tmp, true);
            if (File.Exists(to)) File.Replace(tmp, to, null);
            else File.Move(tmp, to);
        }
    }
}
