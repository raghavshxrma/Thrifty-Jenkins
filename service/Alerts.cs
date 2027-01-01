// Beta: tells your phone when a listing sells. The addon saves the numbers of your auctions, see Alerts.lua. Blizzard publishes
// the auctions of every house about once an hour. A number that was there and is gone before its time ran out was sold.
// Off until it is turned on in the addon's settings. Targets C# 5, like the rest of the service.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace ThriftyJenkins
{
    public sealed class Alerts
    {
        public static string Blizzard;                 // set by the tests, in place of the two addresses of Blizzard
        public static string Push = "https://ntfy.sh"; // passes messages on to the ntfy app
        const int Poll = 300;     // seconds between two looks for a new list, most of which find none
        const int Margin = 120;   // an auction that had less than this left may have run out
        const int Lines = 15;     // the most sales in one message

        // One auction of yours, as the addon saved it. Profit is null when the purchase is not known.
        sealed class Listing { public long Id, Till, Price; public long? Profit; public int Qty; public string Name; }
        // What one game account has set.
        sealed class Account
        {
            public bool On, Open;
            public string Topic = "", Client = "", Secret = "";
            public List<Listing> List = new List<Listing>();
            public string Mark { get { return Hash(Topic + "|" + Client + "|" + Secret); } }
        }
        sealed class Saved { public DateTime At; public long Size; public Account Account; }
        // One list of auctions. A house has two: single items, and stacks of goods.
        sealed class Source
        {
            public string Key;
            public HashSet<long> Ids = new HashSet<long>();
            public DateTime Modified; // the date of the last download, also of an ignored one
            public long Stamp;        // when Blizzard made the list in use, 0 before the first one
            public bool Suspect;      // the last download was much shorter than the one before, and ignored
        }
        // An auction of yours that was on a list. Gone is the time of the first list without it, or Done.
        sealed class Track { public string Source; public long Gone; }
        const long Done = -1;
        sealed class RefusedException : Exception { public RefusedException() : base("Blizzard did not accept the client ID and secret.") { } }

        readonly string home;
        readonly Action<string> log;
        readonly Dictionary<string, Saved> files = new Dictionary<string, Saved>();
        readonly Dictionary<string, Source> sources = new Dictionary<string, Source>();
        // Kept in alerts.txt, so that a restart neither forgets a sale nor announces one twice.
        readonly Dictionary<long, Track> tracks = new Dictionary<long, Track>();
        readonly Dictionary<string, int> counts = new Dictionary<string, int>();
        readonly HashSet<string> told = new HashSet<string>();
        bool changed;
        string lastNote, login, token;
        DateTime tokenEnds, nextPoll = DateTime.MinValue, nextPush = DateTime.MinValue;
        int pollFailures, pushFailures;
        bool refused;

        public bool Healthy { get; private set; }

        public Alerts(string home, Action<string> log)
        {
            this.home = home;
            this.log = log;
            if (File.Exists(StateFile))
                foreach (string line in File.ReadAllLines(StateFile, Encoding.UTF8))
                {
                    string[] p = line.Split('\t');
                    long id, gone;
                    int n;
                    if (p[0] == "told" && p.Length == 2) told.Add(p[1]);
                    else if (p[0] == "count" && p.Length == 3 && int.TryParse(p[2], out n)) counts[p[1]] = n;
                    else if (p[0] == "auction" && p.Length == 4 && long.TryParse(p[1], out id) && long.TryParse(p[3], out gone)) tracks[id] = new Track { Source = p[2], Gone = gone };
                }
        }

        string StateFile { get { return Path.Combine(home, "alerts.txt"); } }

        void Save()
        {
            if (!changed) return;
            StringBuilder b = new StringBuilder();
            foreach (string t in told) b.Append("told\t").Append(t).Append('\n');
            foreach (KeyValuePair<string, int> c in counts) b.Append("count\t").Append(c.Key).Append('\t').Append(c.Value).Append('\n');
            foreach (KeyValuePair<long, Track> t in tracks) b.Append("auction\t").Append(t.Key).Append('\t').Append(t.Value.Source).Append('\t').Append(t.Value.Gone).Append('\n');
            Feed.WriteAtomic(StateFile, b.ToString());
            changed = false;
        }

        // The same news is logged once.
        void Note(string text)
        {
            if (text != lastNote) log("Alerts: " + text);
            lastNote = text;
        }

        // Called every few seconds. Without alerts turned on it only looks whether WoW saved the settings again.
        public void Check(string config)
        {
            Healthy = true;
            Config c;
            try { c = Config.Load(config); }
            catch (Exception) { return; } // Worker.Pass logs what is wrong with it
            string addon = Path.GetDirectoryName(c.DataDir.TrimEnd('\\', '/'));
            if (Read(addon).Count == 0) return;
            // In this order: WoW saves before it closes, so what is read after it closed is complete.
            bool playing = Updater.GameRunning(addon);
            List<Account> accounts = Read(addon);

            Account key = accounts.Find(delegate(Account a) { return a.Client != "" && a.Secret != ""; });
            if (key == null) { Healthy = false; Note("turned on, but the Blizzard client ID or secret is missing in the addon's settings"); return; }
            string now = Hash(key.Client + "|" + key.Secret);
            if (now != login) { login = now; token = null; refused = false; pollFailures = 0; nextPoll = DateTime.MinValue; }

            bool wanted = false;
            foreach (Account a in accounts) if (a.List.Count > 0 || !told.Contains(a.Mark)) wanted = true;
            if (wanted && DateTime.UtcNow >= nextPoll) Load(c, key);
            Follow(accounts);
            if (DateTime.UtcNow >= nextPush)
                try
                {
                    foreach (Account a in accounts) { Greet(a); Announce(a, playing); }
                    pushFailures = 0;
                }
                catch (WebException e)
                {
                    Healthy = false;
                    nextPush = DateTime.UtcNow.AddMinutes(Math.Min(30, 1 << Math.Min(5, pushFailures++)));
                    Note("could not send a message, trying again later. " + e.Message);
                }
            Save();
        }

        // What the addon saved ------------------------------------------------------

        // The accounts that have alerts turned on.
        List<Account> Read(string addon)
        {
            List<Account> on = new List<Account>();
            string accounts = Path.GetFullPath(Path.Combine(addon, "..", "..", "..", "WTF", "Account"));
            if (!Directory.Exists(accounts)) return on;
            foreach (string folder in Directory.GetDirectories(accounts))
            {
                FileInfo f = new FileInfo(Path.Combine(folder, "SavedVariables", "ThriftyJenkins.lua"));
                if (!f.Exists) continue;
                Saved s;
                if (!files.TryGetValue(f.FullName, out s) || s.At != f.LastWriteTimeUtc || s.Size != f.Length)
                {
                    s = new Saved { At = f.LastWriteTimeUtc, Size = f.Length };
                    using (FileStream stream = new FileStream(f.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (StreamReader r = new StreamReader(stream, Encoding.UTF8)) s.Account = Parse(r);
                    files[f.FullName] = s;
                }
                if (s.Account.On) on.Add(s.Account);
            }
            return on;
        }

        // Reads the table "alerts". WoW writes one value per line and escapes quotes inside texts, so a chat cannot look like it.
        static Account Parse(TextReader r)
        {
            Account a = new Account();
            string line;
            while ((line = r.ReadLine()) != null && !Regex.IsMatch(line, @"^\s*\[""alerts""\]\s*=\s*\{\s*$")) { }
            for (int depth = 1; depth > 0 && (line = r.ReadLine()) != null; )
            {
                line = line.Trim();
                if (line.EndsWith("{")) { depth++; continue; }
                if (line.StartsWith("}")) { depth--; continue; }
                Match m = Regex.Match(line, @"^\[""(\w+)""\]\s*=\s*(true|false|""((?:[^""\\]|\\.)*)""),?$");
                if (m.Success && depth == 1)
                {
                    bool yes = m.Groups[2].Value == "true";
                    string text = Plain(m.Groups[3].Value);
                    switch (m.Groups[1].Value)
                    {
                        case "on": a.On = yes; break;
                        case "open": a.Open = yes; break;
                        case "topic": a.Topic = text; break;
                        case "client": a.Client = text; break;
                        case "secret": a.Secret = text; break;
                    }
                }
                m = Regex.Match(line, @"^""((?:[^""\\]|\\.)*)"",?(\s*--.*)?$");
                if (!m.Success || depth != 2) continue;
                string[] p = Plain(m.Groups[1].Value).Split(new[] { '|' }, 6);
                Listing l = new Listing();
                long profit;
                if (p.Length != 6 || !long.TryParse(p[0], out l.Id) || !long.TryParse(p[1], out l.Till) || !int.TryParse(p[2], out l.Qty)) continue;
                long.TryParse(p[3], out l.Price);
                if (long.TryParse(p[4], NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out profit)) l.Profit = profit;
                l.Name = p[5];
                a.List.Add(l);
            }
            if (!Regex.IsMatch(a.Topic, "^[A-Za-z0-9_-]{8,64}$")) a.On = false;
            return a;
        }

        static string Plain(string s) { return Regex.Replace(s, @"\\(.)", "$1"); }

        // Blizzard's lists ----------------------------------------------------------

        void Load(Config c, Account key)
        {
            nextPoll = DateTime.UtcNow.AddSeconds(Poll);
            try
            {
                foreach (string market in c.Markets)
                {
                    string[] p = market.Split('-');
                    string path = "/data/wow/ruleset/" + p[1] + "/auctions/" + p[2];
                    Fetch(market, p[0], path, key);
                    // A house without stacks of goods may not have this list.
                    try { Fetch(market + "/commodities", p[0], path + "/commodities", key); }
                    catch (WebException e) { if (Status(e) != 404) throw; }
                }
                pollFailures = 0;
            }
            catch (RefusedException e)
            {
                refused = true;
                Healthy = false;
                nextPoll = DateTime.UtcNow.AddHours(1);
                Note(e.Message);
            }
            catch (Exception e)
            {
                Healthy = false;
                nextPoll = DateTime.UtcNow.AddSeconds(Math.Min(3600, Poll * (1 << Math.Min(4, pollFailures++))));
                Note("could not load Blizzard's auction list. " + e.Message);
            }
        }

        void Fetch(string name, string region, string path, Account key)
        {
            Source s;
            if (!sources.TryGetValue(name, out s)) sources[name] = s = new Source { Key = name };
            string url = (Blizzard ?? "https://" + region + ".api.blizzard.com") + path + "?namespace=dynamic-forever-" + region + "&locale=en_US";
            for (int attempt = 1; ; attempt++)
            {
                HttpWebRequest r = Request(url);
                r.Headers[HttpRequestHeader.Authorization] = "Bearer " + Token(key);
                if (s.Modified != DateTime.MinValue) r.IfModifiedSince = s.Modified;
                try
                {
                    using (HttpWebResponse a = (HttpWebResponse)r.GetResponse())
                    using (StreamReader t = new StreamReader(a.GetResponseStream(), Encoding.UTF8))
                    {
                        // Without a date this is the present time.
                        DateTime modified = a.LastModified;
                        Accept(s, Numbers(t), modified);
                    }
                    return;
                }
                catch (WebException e)
                {
                    int code = Status(e);
                    if (code == 304) return;
                    if (code != 401 || attempt > 1) throw;
                    token = null; // it ran out early
                }
            }
        }

        void Accept(Source s, HashSet<long> ids, DateTime modified)
        {
            // Half a list would look like many sales. A house that really shrank is still that small in the next one.
            s.Modified = modified;
            int before;
            counts.TryGetValue(s.Key, out before);
            if (ids.Count == 0 || !s.Suspect && ids.Count < before / 2)
            {
                s.Suspect = true;
                Note(s.Key + ": ignored a list of " + ids.Count + " auctions, the one before had " + before);
                return;
            }
            s.Suspect = false;
            s.Ids = ids;
            s.Stamp = (long)(modified.ToUniversalTime() - Feed.Epoch).TotalSeconds;
            counts[s.Key] = ids.Count;
            changed = true;
        }

        // The numbers of all auctions in {"auctions":[{"id":1,...},...],...}. Lists are tens of megabytes, so they are read
        // character by character and not kept.
        static HashSet<long> Numbers(TextReader r)
        {
            HashSet<long> ids = new HashSet<long>();
            StringBuilder text = new StringBuilder();
            char[] part = new char[65536];
            int depth = 0;
            bool quoted = false, escaped = false, started = false, inside = false, reading = false;
            string last = null, name = null; // the last text, and the name of the value being read
            long number = 0;
            for (int n; (n = r.Read(part, 0, part.Length)) > 0; )
                for (int i = 0; i < n; i++)
                {
                    char ch = part[i];
                    if (quoted)
                    {
                        if (escaped) escaped = false;
                        else if (ch == '\\') escaped = true;
                        else if (ch == '"') { quoted = false; last = text.ToString(); }
                        else if (text.Length < 16) text.Append(ch);
                        continue;
                    }
                    if (reading)
                    {
                        if (ch >= '0' && ch <= '9') { number = number * 10 + (ch - '0'); continue; }
                        ids.Add(number);
                        reading = false;
                        name = null;
                    }
                    if (ch == '"') { quoted = true; text.Length = 0; }
                    else if (ch == ':') name = last;
                    else if (ch == ',') name = null;
                    else if (ch == '{' || ch == '[')
                    {
                        if (depth == 1) inside = ch == '[' && name == "auctions";
                        started = true;
                        name = null;
                        depth++;
                    }
                    else if (ch == '}' || ch == ']') { name = null; depth--; }
                    else if (inside && depth == 3 && name == "id" && ch >= '0' && ch <= '9') { reading = true; number = ch - '0'; }
                }
            if (!started || depth != 0) throw new Exception("The list is incomplete.");
            return ids;
        }

        string Token(Account key)
        {
            if (token != null && DateTime.UtcNow < tokenEnds) return token;
            HttpWebRequest r = Request((Blizzard ?? "https://oauth.battle.net") + "/token");
            r.Headers[HttpRequestHeader.Authorization] = "Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes(key.Client + ":" + key.Secret));
            IDictionary<string, object> d;
            try { d = Feed.Parse(Post(r, "application/x-www-form-urlencoded", "grant_type=client_credentials")); }
            catch (WebException e)
            {
                int code = Status(e);
                if (code == 400 || code == 401 || code == 403) throw new RefusedException();
                throw;
            }
            object value, seconds;
            if (!d.TryGetValue("access_token", out value) || !(value is string)) throw new Exception("Blizzard sent no access token.");
            tokenEnds = DateTime.UtcNow.AddSeconds((d.TryGetValue("expires_in", out seconds) ? Convert.ToDouble(seconds, CultureInfo.InvariantCulture) : 3600) - 300);
            return token = (string)value;
        }

        static HttpWebRequest Request(string url)
        {
            HttpWebRequest r = (HttpWebRequest)WebRequest.Create(url);
            r.UserAgent = "ThriftyJenkins/" + Updater.Current;
            r.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            r.Timeout = r.ReadWriteTimeout = 60000;
            return r;
        }

        static string Post(HttpWebRequest r, string type, string text)
        {
            byte[] body = Encoding.UTF8.GetBytes(text);
            r.Method = "POST";
            r.ContentType = type;
            r.ContentLength = body.Length;
            using (Stream s = r.GetRequestStream()) s.Write(body, 0, body.Length);
            using (WebResponse a = r.GetResponse())
            using (StreamReader s = new StreamReader(a.GetResponseStream(), Encoding.UTF8)) return s.ReadToEnd();
        }

        static int Status(WebException e)
        {
            HttpWebResponse a = e.Response as HttpWebResponse;
            return a == null ? 0 : (int)a.StatusCode;
        }

        // Finding sales -------------------------------------------------------------

        bool IsListed(long id, out string source)
        {
            source = null;
            foreach (Source s in sources.Values) if (s.Ids.Contains(id)) { source = s.Key; return true; }
            return false;
        }

        // An auction counts only once it was on a list. New ones are not there yet, and other houses are never looked at.
        void Follow(List<Account> accounts)
        {
            HashSet<long> mine = new HashSet<long>();
            foreach (Account a in accounts)
                foreach (Listing l in a.List)
                {
                    mine.Add(l.Id);
                    string at;
                    Track t;
                    tracks.TryGetValue(l.Id, out t);
                    if (IsListed(l.Id, out at))
                    {
                        if (t == null || t.Gone != 0 || t.Source != at) { tracks[l.Id] = new Track { Source = at }; changed = true; }
                        continue;
                    }
                    Source s;
                    if (t == null || t.Gone != 0 || !sources.TryGetValue(t.Source, out s) || s.Stamp == 0) continue;
                    changed = true;
                    if (l.Till > s.Stamp + Margin) { t.Gone = s.Stamp; continue; }
                    t.Gone = Done;
                    log("Alerts: " + l.Name + " ran out, or sold shortly before. No message sent.");
                }
            // The addon no longer lists these: their sale is known, or they were cancelled.
            foreach (long id in new List<long>(tracks.Keys)) if (!mine.Contains(id)) { tracks.Remove(id); changed = true; }
        }

        // Messages ------------------------------------------------------------------

        // The first message shows that everything works, or says what does not.
        void Greet(Account a)
        {
            if (told.Contains(a.Mark)) return;
            bool loaded = false;
            foreach (Source s in sources.Values) if (s.Stamp > 0) loaded = true;
            string trouble = refused ? "refused" : !loaded && pollFailures > 0 ? "failed" : null;
            if (trouble != null)
            {
                if (told.Contains(a.Mark + trouble)) return;
                Send(a, "Alerts are not working yet", refused ? "Blizzard did not accept the client ID and secret. Paste both again in Settings, Beta."
                    : "This phone is connected, but Blizzard's auction list could not be loaded. Trying again.");
                told.Add(a.Mark + trouble);
                changed = true;
                return;
            }
            if (!loaded) return;
            int found = 0;
            string at;
            foreach (Listing l in a.List) if (IsListed(l.Id, out at)) found++;
            Send(a, "Alerts are on", a.List.Count == 0 ? "You have nothing listed right now."
                : "Found " + found + " of your " + a.List.Count + (a.List.Count == 1 ? " listing" : " listings") + " in Blizzard's list."
                    + (found < a.List.Count ? " New ones can take an hour to appear." : ""));
            log("Alerts: turned on, found " + found + " of " + a.List.Count + " listings in Blizzard's list");
            told.Add(a.Mark);
            changed = true;
        }

        void Announce(Account a, bool playing)
        {
            // While WoW is open the addon cannot tell that you cancelled something, and that looks the same as a sale.
            if (playing && !a.Open) return;
            List<Listing> sold = a.List.FindAll(delegate(Listing l) { Track t; return tracks.TryGetValue(l.Id, out t) && t.Gone > 0; });
            if (sold.Count == 0) return;
            string title = sold.Count == 1 ? "Sold: " + Title(sold[0]) : sold.Count + " auctions sold", text = "";
            for (int i = 0; i < sold.Count && i < Lines; i++)
                text += (i > 0 ? "\n" : "") + (sold.Count > 1 ? Title(sold[i]) + ": " : "") + Worth(sold[i]);
            if (sold.Count > Lines) text += "\nand " + (sold.Count - Lines) + " more";
            Send(a, title, text);
            foreach (Listing l in sold) tracks[l.Id].Gone = Done;
            changed = true;
            Save(); // at once, or a restart would send it again
            log("Alerts: sent a message about " + sold.Count + (sold.Count == 1 ? " sale" : " sales"));
        }

        static string Title(Listing l) { return l.Name + (l.Qty > 1 ? " x" + l.Qty : ""); }
        static string Worth(Listing l)
        {
            string price = l.Price > 0 ? Money(l.Price) : "price unknown";
            return l.Profit == null ? price : price + (l.Profit < 0 ? ", loss " : ", profit ") + Money(Math.Abs(l.Profit.Value));
        }
        static string Money(long copper)
        {
            string t = "";
            if (copper >= 10000) t += (copper / 10000).ToString("N0", CultureInfo.InvariantCulture) + "g ";
            if (copper / 100 % 100 > 0) t += copper / 100 % 100 + "s ";
            if (copper % 100 > 0 || t == "") t += copper % 100 + "c";
            return t.Trim();
        }

        static void Send(Account a, string title, string text)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["topic"] = a.Topic;
            d["title"] = title;
            d["message"] = text;
            d["tags"] = new[] { "moneybag" };
            Post(Request(Push + "/"), "application/json", new JavaScriptSerializer().Serialize(d));
        }

        static string Hash(string text)
        {
            using (SHA256 sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(text))).Replace("-", "").Substring(0, 32);
        }
    }
}
