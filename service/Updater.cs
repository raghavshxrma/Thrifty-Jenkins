// Installs new releases from GitHub: the addon's files and this program. Nothing changes while WoW is open,
// because WoW reads the list of addon files only when it starts.
// Runs as LocalService, so Install.ps1 lets that account write to both folders.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace ThriftyJenkins
{
    public sealed class Updater
    {
        // latest/download/update.txt has the version and the SHA-256 of download/v<version>/ThriftyJenkins-<version>.zip.
        // These are plain downloads, so GitHub's limit on API requests does not apply.
        public static string Base = "https://github.com/raghavshxrma/Thrifty-Jenkins/releases";
        const int Largest = 64 * 1024 * 1024;
        const string AddonFolder = "addon/ThriftyJenkins/", Toc = "ThriftyJenkins.toc", Program = "service/ThriftyJenkinsService.exe";

        readonly Action<string> log;
        DateTime next = DateTime.MinValue;
        Version ready;                    // the downloaded release
        Dictionary<string, byte[]> files; // and its files, until they are installed
        bool told;                        // the log already says that it waits for WoW
        string lastNote;

        public Updater(Action<string> log)
        {
            this.log = log;
            Clean(Exe + ".old");
        }

        public static Version Current
        {
            get { Version v = Assembly.GetExecutingAssembly().GetName().Version; return new Version(v.Major, v.Minor, v.Build); }
        }
        static string Exe { get { return Assembly.GetExecutingAssembly().Location; } }

        // A release is downloaded and only waits for WoW to close.
        public bool Waiting { get { return files != null; } }
        public bool Healthy { get; private set; }

        // Looks for a release every 10 minutes and installs it when WoW is closed.
        // True when this program was replaced and has to start again.
        public bool Check(string config)
        {
            Config c;
            try { c = Config.Load(config); }
            catch (Exception) { return false; } // Worker.Pass logs what is wrong with it
            if (!c.Updates) { files = null; return false; }
            Healthy = true;
            string addon = Path.GetDirectoryName(c.DataDir.TrimEnd('\\', '/'));
            if (!Allowed(addon)) return false;
            if (DateTime.UtcNow >= next)
            {
                next = DateTime.UtcNow.AddMinutes(10);
                try { Find(addon); }
                catch (Exception e) { Healthy = false; Note("Updates: could not check. " + e.Message); }
            }
            if (files == null) return false;
            try { return Install(addon); }
            catch (Exception e)
            {
                Healthy = false;
                files = null;
                next = DateTime.UtcNow.AddHours(1);
                log("Updates: could not install " + ready + ". " + e.Message);
                return false;
            }
        }

        // False when "Enable Auto-Update" is off in the addon, or when that cannot be found out.
        bool Allowed(string addon)
        {
            try
            {
                if (!TurnedOff(addon)) return true;
                files = null;
                Note("Updates: turned off in the addon's settings");
            }
            catch (Exception e)
            {
                Healthy = false;
                Note("Updates: could not read the addon's settings, so nothing is installed. Running Install.cmd again may help. " + e.Message);
            }
            return false;
        }

        // An addon cannot write files, but WoW saves its settings for each game account at logout and reload.
        // This installation serves all accounts, so one that turned updates off is enough.
        static bool TurnedOff(string addon)
        {
            string accounts = Path.GetFullPath(Path.Combine(addon, "..", "..", "..", "WTF", "Account"));
            string[] folders;
            try { folders = Directory.GetDirectories(accounts); }
            catch (DirectoryNotFoundException) { return false; } // nobody has played yet
            foreach (string folder in folders)
            {
                try
                {
                    using (FileStream f = new FileStream(Path.Combine(folder, "SavedVariables", "ThriftyJenkins.lua"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (StreamReader r = new StreamReader(f))
                        // WoW writes one value per line and escapes quotes inside texts, so a chat message cannot look like this.
                        for (string line; (line = r.ReadLine()) != null; )
                            if (Regex.IsMatch(line, @"^\s*\[""autoUpdate""\]\s*=\s*false\b")) return true;
                }
                catch (FileNotFoundException) { }
                catch (DirectoryNotFoundException) { }
            }
            return false;
        }

        // The same news every 10 minutes is logged once.
        void Note(string text)
        {
            if (text != lastNote) log(text);
            lastNote = text;
        }

        void Find(string addon)
        {
            string text;
            try { text = Encoding.UTF8.GetString(Download(Base + "/latest/download/update.txt")); }
            catch (WebException e)
            {
                HttpWebResponse r = e.Response as HttpWebResponse;
                if (r == null || r.StatusCode != HttpStatusCode.NotFound) throw;
                Note("Updates: nothing has been released yet");
                return;
            }
            Match version = Regex.Match(text, @"^version=(\d+\.\d+\.\d+)\s*$", RegexOptions.Multiline);
            Match hash = Regex.Match(text, @"^sha256=([0-9a-fA-F]{64})\s*$", RegexOptions.Multiline);
            if (!version.Success || !hash.Success) throw new Exception("The release has no valid update.txt.");
            Version latest = new Version(version.Groups[1].Value);
            if (latest <= Current && latest <= AddonVersion(addon))
            {
                files = null;
                Note("Updates: " + latest + " is the latest release and is installed");
                return;
            }
            if (files != null && ready == latest) return;
            files = null;
            byte[] zip = Download(Base + "/download/v" + latest + "/ThriftyJenkins-" + latest + ".zip");
            string got;
            using (SHA256 sha = SHA256.Create()) got = BitConverter.ToString(sha.ComputeHash(zip)).Replace("-", "");
            if (!got.Equals(hash.Groups[1].Value, StringComparison.OrdinalIgnoreCase)) throw new Exception("The download of " + latest + " is damaged.");
            Dictionary<string, byte[]> all = Unpack(zip);
            if (!all.ContainsKey(AddonFolder + Toc) || !all.ContainsKey(Program)) throw new Exception("The download of " + latest + " is incomplete.");
            ready = latest;
            files = all;
            told = false;
            Note("Updates: downloaded " + latest);
        }

        static byte[] Download(string url)
        {
            WebRequest r = WebRequest.Create(url);
            r.Timeout = 60000;
            HttpWebRequest web = r as HttpWebRequest; // the tests use file: addresses
            if (web != null) { web.UserAgent = "ThriftyJenkins/" + Current; web.ReadWriteTimeout = 60000; }
            using (WebResponse a = r.GetResponse())
            using (Stream s = a.GetResponseStream())
                return ReadAll(s);
        }

        static byte[] ReadAll(Stream s)
        {
            using (MemoryStream m = new MemoryStream())
            {
                byte[] part = new byte[81920];
                for (int n; (n = s.Read(part, 0, part.Length)) > 0; )
                {
                    if (m.Length + n > Largest) throw new Exception("The download is too large.");
                    m.Write(part, 0, n);
                }
                return m.ToArray();
            }
        }

        static Dictionary<string, byte[]> Unpack(byte[] zip)
        {
            Dictionary<string, byte[]> all = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
            long total = 0;
            using (ZipArchive z = new ZipArchive(new MemoryStream(zip), ZipArchiveMode.Read))
                foreach (ZipArchiveEntry e in z.Entries)
                {
                    string name = e.FullName.Replace('\\', '/');
                    if (name.EndsWith("/")) continue;
                    // Names become paths, so nothing may lead out of the addon's folder.
                    if (name.StartsWith("/") || name.IndexOf(':') >= 0 || Array.IndexOf(name.Split('/'), "..") >= 0) throw new Exception("The download has an unsafe file name.");
                    using (Stream s = e.Open()) all[name] = ReadAll(s);
                    total += all[name].Length;
                    if (total > Largest) throw new Exception("The download is too large.");
                }
            return all;
        }

        static Version AddonVersion(string addon)
        {
            string toc = Path.Combine(addon, Toc);
            Match m = Regex.Match(File.Exists(toc) ? File.ReadAllText(toc) : "", @"^## Version:\s*(\d+\.\d+\.\d+)\s*$", RegexOptions.Multiline);
            return m.Success ? new Version(m.Groups[1].Value) : new Version(0, 0, 0);
        }

        // WoW runs when a program from its own folder does. Other names that start with Wow are tools like WowUp.
        internal static bool GameRunning(string addon)
        {
            string client = Path.GetFullPath(Path.Combine(addon, "..", "..", ".."));
            HashSet<string> names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string f in Directory.GetFiles(client, "*.exe")) names.Add(Path.GetFileNameWithoutExtension(f));
            names.Add("Wow");
            bool running = false;
            foreach (Process p in Process.GetProcesses())
                using (p)
                    try { if (names.Contains(p.ProcessName)) running = true; }
                    catch (InvalidOperationException) { } // it closed just now
            return running;
        }

        bool Install(string addon)
        {
            if (GameRunning(addon))
            {
                if (!told) log("Updates: " + ready + " will be installed when WoW is closed");
                told = true;
                return false;
            }
            // WoW saves the settings while it closes, which may have been after Check read them.
            if (!Allowed(addon)) return false;
            if (ready > AddonVersion(addon))
            {
                foreach (KeyValuePair<string, byte[]> f in files)
                {
                    if (!f.Key.StartsWith(AddonFolder, StringComparison.OrdinalIgnoreCase)) continue;
                    string name = f.Key.Substring(AddonFolder.Length), to = Path.Combine(addon, name.Replace('/', '\\'));
                    if (name.Equals(Toc, StringComparison.OrdinalIgnoreCase)) continue;
                    // The release has empty price files. Only the ones for new auction houses are needed.
                    if (name.StartsWith("Data/", StringComparison.OrdinalIgnoreCase) && File.Exists(to)) continue;
                    Directory.CreateDirectory(Path.GetDirectoryName(to));
                    Write(to, f.Value);
                }
                // Last, because it has the version. An update that was cut short is then done again.
                Write(Path.Combine(addon, Toc), files[AddonFolder + Toc]);
                log("Updates: addon updated to " + ready);
            }
            bool restart = ready > Current;
            if (restart)
            {
                ReplaceProgram();
                log("Updates: service updated from " + Current + " to " + ready);
            }
            files = null;
            return restart;
        }

        static void Write(string path, byte[] content)
        {
            string tmp = path + ".tmp";
            File.WriteAllBytes(tmp, content);
            if (File.Exists(path)) File.Replace(tmp, path, null);
            else File.Move(tmp, path);
        }

        // Windows lets a running program be renamed, but not overwritten.
        void ReplaceProgram()
        {
            string fresh = Path.Combine(Path.GetDirectoryName(Exe), "ThriftyJenkinsService.new.exe"), old = Exe + ".old";
            File.WriteAllBytes(fresh, files[Program]);
            try
            {
                // A program that does not start here could never update itself again.
                string says = Ask(fresh);
                if (says != ready.ToString()) throw new Exception("The new service does not start.");
                if (File.Exists(old)) File.Delete(old);
                File.Move(Exe, old);
                try { File.Move(fresh, Exe); }
                catch (Exception) { File.Move(old, Exe); throw; }
            }
            finally { Clean(fresh); }
        }

        static string Ask(string exe)
        {
            ProcessStartInfo i = new ProcessStartInfo(exe, "--version");
            i.UseShellExecute = false;
            i.CreateNoWindow = true;
            i.RedirectStandardOutput = true;
            using (Process p = Process.Start(i))
            {
                if (!p.WaitForExit(15000)) { p.Kill(); return ""; }
                return p.StandardOutput.ReadToEnd().Trim();
            }
        }

        static void Clean(string file)
        {
            try { File.Delete(file); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
