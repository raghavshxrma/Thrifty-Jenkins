// Thrifty Jenkins market service. Downloads the selected auction houses on a loop
// and writes them into the addon's Data folder. Private modified copy, see LICENSE.txt.
// Targets C# 5 so the compiler that ships with Windows can build it.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace ThriftyJenkins
{
    public sealed class Config
    {
        public string DataDir;
        public List<string> Markets = new List<string>();
        public int PollSeconds = 600;
        public int Backfill = 200; // item histories fetched between two checks for new prices, 0 turns it off
        public bool Updates = true; // install new releases

        static readonly Regex Key = new Regex("^(us|eu)-2-(110|111|113|114|116|117|119|120|121|123|124|125)$");

        public static Config Load(string path)
        {
            Config c = new Config();
            foreach (string line in File.ReadAllLines(path, Encoding.UTF8))
            {
                int eq = line.IndexOf('=');
                if (eq < 1 || line[0] == '#') continue;
                string name = line.Substring(0, eq).Trim(), value = line.Substring(eq + 1).Trim();
                if (name == "data") c.DataDir = value;
                else if (name == "poll")
                {
                    int n;
                    if (int.TryParse(value, out n)) c.PollSeconds = Math.Max(120, Math.Min(3600, n));
                }
                else if (name == "backfill")
                {
                    int n;
                    if (int.TryParse(value, out n)) c.Backfill = Math.Max(0, Math.Min(500, n));
                }
                else if (name == "updates") c.Updates = !Regex.IsMatch(value, "^(0|off|no|false)$", RegexOptions.IgnoreCase);
                else if (name == "markets")
                    foreach (string k in value.Split(','))
                    {
                        string key = k.Trim().ToLowerInvariant();
                        if (Key.IsMatch(key) && !c.Markets.Contains(key)) c.Markets.Add(key);
                    }
            }
            if (string.IsNullOrEmpty(c.DataDir) || !Directory.Exists(c.DataDir)) throw new Exception("Addon Data folder not found: " + c.DataDir);
            if (c.Markets.Count == 0) throw new Exception("No markets selected in " + path);
            return c;
        }
    }

    // Seven days of typical asks per item, so one spiky day cannot set the resale price.
    public sealed class History
    {
        readonly string path;
        readonly Dictionary<int, SortedDictionary<int, long>> items = new Dictionary<int, SortedDictionary<int, long>>();

        public History(string file)
        {
            path = file;
            if (!File.Exists(path)) return;
            foreach (string line in File.ReadAllLines(path))
            {
                string[] p = line.Split('|');
                int id;
                if (p.Length != 2 || !int.TryParse(p[0], out id)) continue;
                SortedDictionary<int, long> days = new SortedDictionary<int, long>();
                foreach (string pair in p[1].Split(';'))
                {
                    string[] v = pair.Split(',');
                    int day; long price;
                    if (v.Length == 2 && int.TryParse(v[0], out day) && long.TryParse(v[1], out price)) days[day] = price;
                }
                items[id] = days;
            }
        }

        public void Add(int id, int day, long price)
        {
            SortedDictionary<int, long> days;
            if (!items.TryGetValue(id, out days)) items[id] = days = new SortedDictionary<int, long>();
            if (price > 0) days[day] = price;
            List<int> old = new List<int>();
            foreach (int d in days.Keys) if (d <= day - 7) old.Add(d);
            foreach (int d in old) days.Remove(d);
        }

        // A day the service was off for. A day it did see is left alone.
        public void Fill(int id, int day, long price)
        {
            SortedDictionary<int, long> days;
            if (price > 0 && items.TryGetValue(id, out days) && !days.ContainsKey(day)) days[day] = price;
        }

        public long Median(int id, out int count)
        {
            SortedDictionary<int, long> days;
            count = 0;
            if (!items.TryGetValue(id, out days) || days.Count == 0) return 0;
            count = days.Count;
            return Feed.Median(new List<long>(days.Values));
        }

        public void Save()
        {
            StringBuilder b = new StringBuilder();
            foreach (KeyValuePair<int, SortedDictionary<int, long>> item in items)
            {
                if (item.Value.Count == 0) continue;
                b.Append(item.Key).Append('|');
                bool first = true;
                foreach (KeyValuePair<int, long> d in item.Value)
                {
                    if (!first) b.Append(';');
                    first = false;
                    b.Append(d.Key).Append(',').Append(d.Value);
                }
                b.Append('\n');
            }
            Feed.WriteAtomic(path, b.ToString());
        }
    }

    // Lowest ask, units sold, units listed and sales value per item for each of the last 168 hours. The feed sends
    // 24 hours of asks and sales at a time but only the newest listed count and sale price, so older hours come
    // from earlier snapshots or from a download per item.
    public sealed class Hours
    {
        public const int Week = 168;
        // Sold and Listed hold units + 1, so 0 means the hour is unknown. Value is copper, 0 when unknown or nothing sold.
        sealed class Track
        {
            public long Full, SoldFull, DetailFull;
            public readonly long[] Ask = new long[Week], Sold = new long[Week], Listed = new long[Week], Value = new long[Week];
        }
        readonly string path;
        readonly Dictionary<int, Track> items = new Dictionary<int, Track>();
        long start, last; // every hour from start to last was observed
        long soldStart;   // the same for units sold, which older versions did not keep
        long detailStart; // the same for units listed and sales value

        public Hours(string file)
        {
            path = file;
            if (!File.Exists(path)) return;
            foreach (string line in File.ReadAllLines(path))
            {
                string[] p = line.Split('|');
                if (p[0] == "#" && p.Length >= 3)
                {
                    long.TryParse(p[1], out start); long.TryParse(p[2], out last);
                    if (p.Length > 3) long.TryParse(p[3], out soldStart);
                    if (p.Length > 4) long.TryParse(p[4], out detailStart);
                    continue;
                }
                int id; long full, hour;
                if (p.Length != 4 && p.Length != 6 && p.Length != 9 || last <= 0 || !int.TryParse(p[0], out id) || !long.TryParse(p[1], out full) || !long.TryParse(p[2], out hour)) continue;
                Track t = new Track();
                t.Full = full;
                Read(p[3], hour, t.Ask, 0);
                if (p.Length >= 6) { long.TryParse(p[4], out t.SoldFull); Read(p[5], hour, t.Sold, 1); }
                if (p.Length == 9) { long.TryParse(p[6], out t.DetailFull); Read(p[7], hour, t.Listed, 1); Read(p[8], hour, t.Value, 0); }
                items[id] = t;
            }
        }

        void Read(string list, long hour, long[] into, int add)
        {
            foreach (string v in list.Split(','))
            {
                long n;
                if (hour > last - Week && hour <= last && long.TryParse(v, out n)) into[hour % Week] = n + add;
                hour++;
            }
        }

        // False for a file from a version that did not keep units listed and sales value.
        public static bool IsCurrent(string file)
        {
            if (!File.Exists(file)) return false;
            using (StreamReader r = new StreamReader(file)) return (r.ReadLine() ?? "").Split('|').Length == 5;
        }

        // Moves the window forward. Call once per snapshot, before Merge.
        // watched: the service was checking all along, so an hour it did not get is one the feed skipped.
        public void Advance(long hour, bool watched)
        {
            if (soldStart == 0) soldStart = Math.Max(hour, last) - 23;
            if (detailStart == 0) detailStart = Math.Max(hour, last);
            if (hour <= last) return;
            // The feed itself skips an hour now and then, and has nothing to download for it.
            if (last < hour - (watched ? 3 : 1))
            {
                detailStart = hour;
                foreach (Track t in items.Values) t.DetailFull = 0;
            }
            if (last < hour - 24)
            {
                // The service was off for longer than one snapshot covers, so there is a hole.
                start = soldStart = hour - 23;
                foreach (Track t in items.Values) t.Full = t.SoldFull = 0;
            }
            for (long h = Math.Max(last + 1, hour - Week + 1); h <= hour; h++)
                foreach (Track t in items.Values) t.Ask[h % Week] = t.Sold[h % Week] = t.Listed[h % Week] = t.Value[h % Week] = 0;
            last = hour;
        }

        public void Merge(int id, long hour, long ask)
        {
            if (ask <= 0 || hour > last || hour <= last - Week) return;
            Track t;
            if (!items.TryGetValue(id, out t)) items[id] = t = new Track();
            t.Ask[hour % Week] = ask;
        }

        public void MergeSold(int id, long hour, long units)
        {
            if (units < 0 || hour > last || hour <= last - Week) return;
            Track t;
            if (!items.TryGetValue(id, out t)) items[id] = t = new Track();
            t.Sold[hour % Week] = units + 1;
        }

        public void MergeListed(int id, long hour, long units)
        {
            if (units < 0 || hour > last || hour <= last - Week) return;
            Track t;
            if (!items.TryGetValue(id, out t)) items[id] = t = new Track();
            t.Listed[hour % Week] = units + 1;
        }

        // What all units sold in that hour cost together.
        public void MergeValue(int id, long hour, long value)
        {
            Track t;
            if (value <= 0 || hour > last || hour <= last - Week || !items.TryGetValue(id, out t)) return;
            t.Value[hour % Week] = value;
        }

        // The newest sale price is the average of its hour, so it gives that hour's value.
        public void MergeLastSale(int id, long hour, long price)
        {
            Track t;
            if (price <= 0 || hour > last || hour <= last - Week || !items.TryGetValue(id, out t)) return;
            if (t.Value[hour % Week] == 0 && t.Sold[hour % Week] > 1) t.Value[hour % Week] = price * (t.Sold[hour % Week] - 1);
        }

        public void MarkFull(int id)
        {
            Track t;
            if (items.TryGetValue(id, out t)) t.Full = t.SoldFull = t.DetailFull = last - Week + 1;
        }

        // How many of the last 168 hours are known for this item.
        public int Covered(int id)
        {
            Track t;
            long from = start;
            if (items.TryGetValue(id, out t) && t.Full > 0) from = Math.Min(from, t.Full);
            return (int)Math.Min(Week, last - from + 1);
        }

        public int SoldCovered(int id)
        {
            Track t;
            long from = soldStart;
            if (items.TryGetValue(id, out t) && t.SoldFull > 0) from = Math.Min(from, t.SoldFull);
            return (int)Math.Min(Week, last - from + 1);
        }

        public int DetailCovered(int id)
        {
            Track t;
            long from = detailStart;
            if (items.TryGetValue(id, out t) && t.DetailFull > 0) from = Math.Min(from, t.DetailFull);
            return (int)Math.Min(Week, last - from + 1);
        }

        // Hours with a known number of listings, whether or not there are holes between them.
        public int DetailKnown(int id)
        {
            Track t;
            int n = 0;
            if (items.TryGetValue(id, out t)) foreach (long v in t.Listed) if (v > 0) n++;
            return n;
        }

        // Typical ask of a whole UTC day, 0 when part of the day was not observed or it has too few asks.
        public long Typical(int id, int day)
        {
            Track t;
            long first = day * 24L;
            if (first <= last - Covered(id) || first + 23 > last || !items.TryGetValue(id, out t)) return 0;
            List<long> asks = new List<long>();
            for (long h = first; h < first + 24; h++) if (t.Ask[h % Week] > 0) asks.Add(t.Ask[h % Week]);
            return asks.Count >= 6 ? Feed.Median(asks) : 0;
        }

        public void Stats(int id, out long low3, out long low7, out long avg7)
        {
            low3 = low7 = avg7 = 0;
            Track t;
            if (!items.TryGetValue(id, out t)) return;
            long sum = 0; int n = 0;
            for (long h = Math.Max(0, last - Week + 1); h <= last; h++)
            {
                long ask = t.Ask[h % Week];
                if (ask <= 0) continue;
                sum += ask; n++;
                if (low7 == 0 || ask < low7) low7 = ask;
                if (h > last - 72 && (low3 == 0 || ask < low3)) low3 = ask;
            }
            if (n > 0) avg7 = sum / n;
        }

        public void Save()
        {
            StringBuilder b = new StringBuilder();
            b.Append("#|").Append(start).Append('|').Append(last).Append('|').Append(soldStart).Append('|').Append(detailStart).Append('\n');
            foreach (KeyValuePair<int, Track> item in items)
            {
                long first = 0;
                Track t = item.Value;
                for (long h = last - Week + 1; h <= last && first == 0; h++) if (t.Ask[h % Week] > 0 || t.Sold[h % Week] > 0 || t.Listed[h % Week] > 0) first = h;
                if (first == 0) continue;
                b.Append(item.Key).Append('|').Append(t.Full).Append('|').Append(first).Append('|');
                Write(b, t.Ask, first, 0);
                b.Append('|').Append(t.SoldFull).Append('|');
                Write(b, t.Sold, first, 1);
                b.Append('|').Append(t.DetailFull).Append('|');
                Write(b, t.Listed, first, 1);
                b.Append('|');
                Write(b, t.Value, first, 0);
                b.Append('\n');
            }
            Feed.WriteAtomic(path, b.ToString());
        }

        void Write(StringBuilder b, long[] from, long first, int add)
        {
            for (long h = first; h <= last; h++)
            {
                if (h > first) b.Append(',');
                if (from[h % Week] > 0) b.Append(from[h % Week] - add);
            }
        }

        // One row per item for the hover graph: id|asks|units sold|units listed|sales value, oldest of the 168 hours first.
        // A value that repeats is written once as 2500x7. An empty value is an unknown hour.
        public void Chart(StringBuilder b)
        {
            foreach (KeyValuePair<int, Track> item in items)
            {
                bool any = false;
                foreach (long ask in item.Value.Ask) if (ask > 0) { any = true; break; }
                if (!any) continue;
                b.Append(item.Key).Append('|');
                Runs(b, item.Value.Ask, 0);
                b.Append('|');
                Runs(b, item.Value.Sold, 1);
                b.Append('|');
                Runs(b, item.Value.Listed, 1);
                b.Append('|');
                Runs(b, item.Value.Value, 0);
                b.Append('\n');
            }
        }

        void Runs(StringBuilder b, long[] from, int add)
        {
            for (long h = last - Week + 1; h <= last; )
            {
                long v = from[h % Week], n = 1;
                while (h + n <= last && from[(h + n) % Week] == v) n++;
                if (h > last - Week + 1) b.Append(',');
                if (v > 0) b.Append(v - add);
                if (n > 1) b.Append('x').Append(n);
                h += n;
            }
        }
    }

    // Current listings and the week's sales by price, from the same page per item that fills in Hours.
    // Kept as the text the addon reads: id|listings time|higher prices left out|price,units,...|sale time,price,units,...
    public sealed class Books
    {
        const long Refresh = 6 * 3600, Keep = 7 * 86400;
        sealed class Entry { public long Fetched; public string Text; }
        readonly string path;
        readonly Dictionary<int, Entry> items = new Dictionary<int, Entry>();

        public Books(string file)
        {
            path = file;
            if (!File.Exists(path)) return;
            foreach (string line in File.ReadAllLines(path))
            {
                string[] p = line.Split(new[] { '|' }, 3);
                int id; long fetched;
                if (p.Length == 3 && long.TryParse(p[0], out fetched) && int.TryParse(p[1], out id)) items[id] = new Entry { Fetched = fetched, Text = p[2] };
            }
        }

        public void Set(int id, string text) { items[id] = new Entry { Fetched = Feed.Now(), Text = text }; }
        public long Fetched(int id) { Entry e; return items.TryGetValue(id, out e) ? e.Fetched : 0; }
        public bool IsOld(int id) { return Fetched(id) < Feed.Now() - Refresh; }

        void Write(StringBuilder b, bool fetched)
        {
            long from = Feed.Now() - Keep;
            foreach (KeyValuePair<int, Entry> e in items)
            {
                if (e.Value.Fetched < from) continue;
                if (fetched) b.Append(e.Value.Fetched).Append('|');
                b.Append(e.Key).Append('|').Append(e.Value.Text).Append('\n');
            }
        }
        public void Chart(StringBuilder b) { Write(b, false); }
        public void Save()
        {
            StringBuilder b = new StringBuilder();
            Write(b, true);
            Feed.WriteAtomic(path, b.ToString());
        }
    }

    public static class Feed
    {
        public static string Base = "https://auctionhouse.tk.gg/api";
        static readonly string[] Qualities = { "POOR", "COMMON", "UNCOMMON", "RARE", "EPIC", "LEGENDARY" };
        public static readonly DateTime Epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        public static long Now() { return (long)(DateTime.UtcNow - Epoch).TotalSeconds; }

        public static IDictionary<string, object> Get(string path)
        {
            HttpWebRequest r = (HttpWebRequest)WebRequest.Create(Base + path);
            r.UserAgent = "ThriftyJenkins/1.0";
            r.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            r.Timeout = 60000;
            r.ReadWriteTimeout = 60000;
            using (WebResponse a = r.GetResponse())
            using (StreamReader s = new StreamReader(a.GetResponseStream(), Encoding.UTF8))
                return Parse(s.ReadToEnd());
        }

        public static IDictionary<string, object> Parse(string json)
        {
            JavaScriptSerializer j = new JavaScriptSerializer();
            j.MaxJsonLength = 64 * 1024 * 1024;
            IDictionary<string, object> d = j.DeserializeObject(json) as IDictionary<string, object>;
            if (d == null) throw new Exception("Unexpected response from the price feed");
            return d;
        }

        static long Num(object o)
        {
            return o == null ? 0 : (long)Convert.ToDouble(o, CultureInfo.InvariantCulture);
        }

        static object Field(IDictionary<string, object> d, string k)
        {
            object v;
            return d.TryGetValue(k, out v) ? v : null;
        }

        public static long Median(List<long> v)
        {
            if (v.Count == 0) return 0;
            v.Sort();
            return (v[(v.Count - 1) / 2] + v[v.Count / 2]) / 2;
        }

        // Returns market key -> snapshot time in seconds.
        public static Dictionary<string, long> Snapshots(IDictionary<string, object> catalog)
        {
            Dictionary<string, long> result = new Dictionary<string, long>();
            foreach (object h in (IEnumerable)Field(catalog, "houses"))
            {
                IDictionary<string, object> house = (IDictionary<string, object>)h;
                long stamp = Num(Field(house, "snapshot")) / 1000;
                if (stamp > 0) result[Convert.ToString(Field(house, "key"))] = stamp;
            }
            return result;
        }

        public static string CleanName(string name, int id)
        {
            name = Regex.Replace(name ?? "", @"[\x00-\x1f|\[\]]", " ").Trim();
            return name.Length == 0 ? "Item " + id : name;
        }

        // One row per non-stackable item that is currently listed:
        // id|name|quality|ask|ask2|listed|sold24|avgSale24|typical24|median7|days|low24|high24|low3d|low7d|avg7d|hoursCovered|lastSalePrice|lastSaleTime
        // wanted receives likely deals whose week is incomplete, busiest first. Those that only miss a few hours
        // of listed counts and sale prices come after those, then all other items with an incomplete week.
        // Those are the first missing entries. After them come listings that are over 6 hours old, oldest first.
        public static string Convert_(IDictionary<string, object> data, string key, History history, Hours hours, Books books, bool watched, List<int> wanted, out int missing, out int count)
        {
            IDictionary<string, object> house = (IDictionary<string, object>)Field(data, "house");
            if (house == null || Convert.ToString(Field(house, "key")) != key) throw new Exception("Feed returned the wrong market");
            long stamp = Num(Field(data, "t")) / 1000, now = Now();
            if (stamp > now + 300) throw new Exception("Snapshot is in the future. Check the PC clock.");
            if (stamp < now - 86400) throw new Exception("Snapshot is over 24 hours old");
            Dictionary<string, int> at = new Dictionary<string, int>();
            foreach (object f in (IEnumerable)Field(data, "f")) at[Convert.ToString(f)] = at.Count;
            foreach (string f in new[] { "ask", "ask2", "listed", "vol24", "value24", "lo24", "hi24", "flowHours" })
                if (!at.ContainsKey(f)) throw new Exception("Feed is missing field " + f);

            int day = (int)(stamp / 86400);
            long hour = stamp / 3600;
            hours.Advance(hour, watched);
            List<KeyValuePair<long, int>> thin = new List<KeyValuePair<long, int>>(), holes = new List<KeyValuePair<long, int>>(), rest = new List<KeyValuePair<long, int>>(), old = new List<KeyValuePair<long, int>>();
            StringBuilder b = new StringBuilder();
            b.Append("-- ").Append(stamp).Append('\n');
            b.Append("local _,S=...; S.data[\"").Append(key).Append("\"]={stamp=").Append(stamp).Append(",raw=[==[\n");
            count = 0;
            foreach (object o in (IEnumerable)Field(data, "items"))
            {
                IDictionary<string, object> item = (IDictionary<string, object>)o;
                // nc marks items sold one at a time. Only those show seller names.
                if (Num(Field(item, "nc")) != 1) continue;
                IList v = (IList)Field(item, "o");
                int id = (int)Num(Field(item, "id"));
                long ask = Num(v[at["ask"]]);
                if (id <= 0) continue;
                // One lowest ask per hour, ending at the snapshot.
                List<long> asks = new List<long>();
                IList series = Field(item, "s") as IList;
                if (series != null)
                    for (int i = 0; i < series.Count; i++)
                    {
                        long price = Num(series[i]);
                        if (price <= 0) continue;
                        asks.Add(price);
                        hours.Merge(id, hour - series.Count + 1 + i, price);
                    }
                IList units = Field(item, "v") as IList;
                if (units != null)
                    for (int i = 0; i < units.Count; i++)
                        if (units[i] != null) hours.MergeSold(id, hour - units.Count + 1 + i, Num(units[i]));
                hours.MergeListed(id, hour, Num(v[at["listed"]]));
                long lastPrice = at.ContainsKey("lastSoldP") ? Num(v[at["lastSoldP"]]) : 0, lastTime = at.ContainsKey("lastSoldT") ? Num(v[at["lastSoldT"]]) / 1000 : 0;
                hours.MergeLastSale(id, lastTime / 3600, lastPrice);
                if (ask <= 0) continue;
                hours.Merge(id, hour, ask);
                long typical = asks.Count >= 6 ? Median(asks) : 0;
                history.Add(id, day, typical);
                for (int d = day - 6; d < day; d++) history.Fill(id, d, hours.Typical(id, d));
                int days;
                long week = history.Median(id, out days);
                // Sales are only trusted when most of the day was observed.
                long sold = Num(v[at["flowHours"]]) >= 18 ? Num(v[at["vol24"]]) : 0;
                long average = sold > 0 ? Num(v[at["value24"]]) / sold : 0;
                long low3, low7, avg7;
                hours.Stats(id, out low3, out low7, out avg7);
                int covered = hours.Covered(id);
                bool week7 = Math.Min(covered, hours.SoldCovered(id)) >= Hours.Week - 1, detail7 = hours.DetailCovered(id) >= Hours.Week - 1;
                if (ask >= 10000 && sold >= 2 && Num(v[at["listed"]]) <= sold * 14)
                {
                    long value = Num(v[at["value24"]]), fetched = books.Fetched(id);
                    if (!week7 || fetched == 0 || hours.DetailKnown(id) < 96 && !detail7) thin.Add(new KeyValuePair<long, int>(value, id));
                    else if (!detail7) holes.Add(new KeyValuePair<long, int>(value, id));
                    else if (books.IsOld(id)) old.Add(new KeyValuePair<long, int>(-fetched, id));
                }
                else if (!week7 || !detail7) rest.Add(new KeyValuePair<long, int>(Num(v[at["value24"]]), id));
                int quality = Math.Max(0, Array.IndexOf(Qualities, Convert.ToString(Field(item, "q"))));
                b.Append(id).Append('|').Append(CleanName(Convert.ToString(Field(item, "name")), id));
                foreach (long n in new long[] { quality, ask, Num(v[at["ask2"]]), Num(v[at["listed"]]), sold, average, typical, week, days, Num(v[at["lo24"]]), Num(v[at["hi24"]]), low3, low7, avg7, covered, lastPrice, lastTime })
                    b.Append('|').Append(Math.Max(0, n));
                b.Append('\n');
                count++;
            }
            if (count < 50) throw new Exception("Only " + count + " items in the snapshot. Keeping the previous prices.");
            // Lua drops the first line break, and the addon looks for one before every id.
            b.Append("]==],chart=[==[\n\n");
            hours.Chart(b);
            b.Append("]==],book=[==[\n\n");
            books.Chart(b);
            b.Append("]==]}\n");
            wanted.Clear();
            missing = thin.Count + holes.Count + rest.Count;
            foreach (List<KeyValuePair<long, int>> list in new[] { thin, holes, rest, old })
            {
                list.Sort(delegate(KeyValuePair<long, int> x, KeyValuePair<long, int> y) { return y.Key.CompareTo(x.Key); });
                foreach (KeyValuePair<long, int> t in list) wanted.Add(t.Value);
            }
            return b.ToString();
        }

        // Adds the seven days of hourly asks, sales and listed counts from an item's own page.
        public static void ItemWeek(IDictionary<string, object> page, string key, int id, Hours hours, Books books)
        {
            IDictionary<string, object> house = Field(page, "house") as IDictionary<string, object>;
            IDictionary<string, object> item = Field(page, "item") as IDictionary<string, object>;
            if (house == null || item == null || Convert.ToString(Field(house, "key")) != key || Num(Field(item, "id")) != id) throw new Exception("Feed returned the wrong item");
            IDictionary<string, object> series = Field(page, "series") as IDictionary<string, object>;
            IList t = series == null ? null : Field(series, "t") as IList, ask = series == null ? null : Field(series, "ask") as IList;
            if (t == null || ask == null || t.Count != ask.Count) throw new Exception("Item history is incomplete");
            for (int i = 0; i < t.Count; i++) hours.Merge(id, Num(t[i]) / 3600000, Num(ask[i]));
            IList sold = Field(series, "sold") as IList;
            if (sold != null && sold.Count == t.Count)
                for (int i = 0; i < t.Count; i++)
                    if (sold[i] != null) hours.MergeSold(id, Num(t[i]) / 3600000, Num(sold[i]));
            IList listed = Field(series, "listed") as IList, value = Field(series, "value") as IList;
            for (int i = 0; i < t.Count; i++)
            {
                if (listed != null && listed.Count == t.Count && listed[i] != null) hours.MergeListed(id, Num(t[i]) / 3600000, Num(listed[i]));
                if (value != null && value.Count == t.Count) hours.MergeValue(id, Num(t[i]) / 3600000, Num(value[i]));
            }
            hours.MarkFull(id);
            StringBuilder b = new StringBuilder();
            b.Append(Num(Field(page, "bookT")) / 1000).Append('|').Append(Math.Max(0, Num(Field(page, "bookMore")))).Append('|');
            Rows(b, Field(page, "book") as IList, 2, false);
            b.Append('|');
            Rows(b, Field(page, "trades") as IList, 3, true);
            books.Set(id, b.ToString());
        }

        // Writes the first columns of every complete row. A sale starts with its time in milliseconds.
        static void Rows(StringBuilder b, IList rows, int columns, bool timed)
        {
            bool first = true;
            if (rows == null) return;
            foreach (object o in rows)
            {
                IList row = o as IList;
                bool good = row != null && row.Count >= columns;
                for (int i = 0; good && i < columns; i++) good = Num(row[i]) > 0;
                if (!good) continue;
                for (int i = 0; i < columns; i++)
                {
                    if (!first) b.Append(',');
                    first = false;
                    b.Append(timed && i == 0 ? Num(row[i]) / 1000 : Num(row[i]));
                }
            }
        }

        public static void WriteAtomic(string path, string text)
        {
            string tmp = path + ".tmp";
            File.WriteAllText(tmp, text, new UTF8Encoding(false));
            if (File.Exists(path)) File.Replace(tmp, path, null);
            else File.Move(tmp, path);
        }
    }

    public sealed class Worker
    {
        readonly string home;
        readonly Dictionary<string, long> written = new Dictionary<string, long>();
        // Set when the PC wakes up, which ends any waiting and downloading of older history.
        public readonly ManualResetEvent Woke = new ManualResetEvent(false);
        // The network can take a moment after the PC starts or wakes up. Until this time it is tried again quickly.
        DateTime connecting = DateTime.UtcNow.AddMinutes(5);
        int failures;
        DateTime backfillAfter = DateTime.MinValue;

        DateTime lastCheck = DateTime.MinValue;
        // Markets that may have had snapshots nobody fetched: the PC was off or asleep, or the download failed.
        readonly HashSet<string> unseen = new HashSet<string>();
        // Markets with item histories still to download. Kept between passes, so catching up does not wait for the next snapshot.
        readonly Dictionary<string, Job> unfinished = new Dictionary<string, Job>();
        // Items the feed has no usable page for, and when to ask again.
        readonly Dictionary<string, DateTime> retry = new Dictionary<string, DateTime>();

        sealed class Job { public string Key, File; public IDictionary<string, object> Data; public History History; public Hours Hours; public Books Books; public List<int> Wanted = new List<int>(); public int Missing; }

        // Downloads the next items, slowly, and writes the prices again. Incomplete weeks come first and continue on
        // the next pass until none are left. Old listings are refreshed only once per snapshot.
        void Backfill(Job j, int limit, bool refresh, WaitHandle stop)
        {
            int done = 0, errors = 0, from = 0;
            bool stopped = false, woke = false;
            WaitHandle[] either = { stop, Woke };
            foreach (int id in j.Wanted.GetRange(0, refresh ? j.Wanted.Count : j.Missing))
            {
                DateTime again;
                if (retry.TryGetValue(j.Key + "/" + id, out again) && DateTime.UtcNow < again) { from++; continue; }
                if (done >= limit || DateTime.UtcNow < backfillAfter) { stopped = true; break; }
                int signal = WaitHandle.WaitAny(either, 1000);
                if (signal != WaitHandle.WaitTimeout) { stopped = true; woke = signal == 1; break; }
                from++;
                try { Feed.ItemWeek(Feed.Get("/m/" + j.Key + "/item/" + id), j.Key, id, j.Hours, j.Books); done++; errors = 0; }
                catch (Exception e)
                {
                    WebException w = e as WebException;
                    HttpWebResponse a = w == null ? null : w.Response as HttpWebResponse;
                    int code = a == null ? 0 : (int)a.StatusCode;
                    // One bad page must not hold up the others. Several in a row mean the feed has a problem.
                    if (w == null || code == 400 || code == 404) retry[j.Key + "/" + id] = DateTime.UtcNow.AddHours(6);
                    if (code == 401 || code == 403 || code == 429) backfillAfter = DateTime.UtcNow.AddHours(6);
                    else if (++errors >= 3) backfillAfter = DateTime.UtcNow.AddMinutes(10);
                    Log(j.Key + ": no 7 day history for item " + id + ". " + e.Message);
                }
            }
            if (done > 0)
            {
                j.Hours.Save();
                j.Books.Save();
                // These prices are from before the PC slept. The next pass starts at once and uses what was saved here.
                if (woke) return;
                int count;
                string text = Feed.Convert_(j.Data, j.Key, j.History, j.Hours, j.Books, true, j.Wanted, out j.Missing, out count);
                j.History.Save();
                Feed.WriteAtomic(j.File, text);
                Log(j.Key + ": downloaded history and listings for " + done + " items, " + j.Missing + " with missing hours to go");
            }
            // Nothing left but pages that failed. A later snapshot tries those again.
            if (j.Missing == 0 || !stopped && from >= j.Missing && done == 0) unfinished.Remove(j.Key);
        }

        public Worker(string homeDir) { home = homeDir; }

        static readonly object writing = new object(); // prices and alerts share the log
        public void Log(string text) { lock (writing) Write(text); }
        void Write(string text)
        {
            string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + "  " + text;
            if (Environment.UserInteractive) Console.WriteLine(line);
            try
            {
                string path = Path.Combine(home, "service.log");
                if (File.Exists(path) && new FileInfo(path).Length > 512 * 1024)
                {
                    File.Delete(path + ".old");
                    File.Move(path, path + ".old");
                }
                File.AppendAllText(path, line + Environment.NewLine);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        static long StampOf(string file)
        {
            if (!File.Exists(file)) return 0;
            using (StreamReader r = new StreamReader(file))
            {
                Match m = Regex.Match(r.ReadLine() ?? "", @"^-- (\d+)$");
                return m.Success ? long.Parse(m.Groups[1].Value) : 0;
            }
        }

        // Returns the number of seconds to wait before the next pass.
        public int Pass(WaitHandle stop)
        {
            Healthy = false;
            if (Woke.WaitOne(0))
            {
                Woke.Reset();
                Log("The PC woke up, checking for new prices");
                connecting = DateTime.UtcNow.AddMinutes(5);
                // Load everything again. Prices from before may be too old to go on with.
                unfinished.Clear();
                written.Clear();
            }
            Config c;
            try { c = Config.Load(Path.Combine(home, "config.ini")); }
            catch (Exception e) { failures++; Log("Configuration: " + e.Message); return 300; }
            bool failed = false, offline = false;
            try
            {
                Dictionary<string, long> latest = Feed.Snapshots(Feed.Get("/markets"));
                // Snapshots are hourly, so a longer pause than this may have missed one.
                if (DateTime.UtcNow - lastCheck > TimeSpan.FromMinutes(50)) foreach (string key in c.Markets) unseen.Add(key);
                lastCheck = DateTime.UtcNow;
                Directory.CreateDirectory(Path.Combine(home, "history"));
                List<Job> jobs = new List<Job>();
                HashSet<string> fresh = new HashSet<string>();
                foreach (string key in new List<string>(unfinished.Keys)) if (!c.Markets.Contains(key) || c.Backfill == 0) unfinished.Remove(key);
                foreach (string key in c.Markets)
                {
                    if (stop.WaitOne(0)) return 0;
                    string file = Path.Combine(c.DataDir, key + ".lua");
                    long stamp, have;
                    if (!latest.TryGetValue(key, out stamp)) { Log(key + ": not offered by the feed right now"); continue; }
                    // The first pass always loads the prices, to find out what an earlier run left unfinished.
                    if (!written.TryGetValue(key, out have)) have = 0;
                    // An addon update can put back an empty file, so check the disk too.
                    string week = Path.Combine(home, "history", key + ".hours.txt"), book = Path.Combine(home, "history", key + ".book.txt");
                    if (have >= stamp && StampOf(file) >= stamp && Hours.IsCurrent(week) && File.Exists(book))
                    {
                        Job rest;
                        if (unfinished.TryGetValue(key, out rest)) { jobs.Add(rest); continue; }
                        // Say so, or a healthy service looks dead between hourly snapshots.
                        Log(key + ": checked, no new prices since the " + Feed.Epoch.AddSeconds(stamp).ToLocalTime().ToString("HH:mm", CultureInfo.InvariantCulture) + " snapshot");
                        continue;
                    }
                    bool watched = !unseen.Contains(key);
                    unseen.Add(key); // until these prices are saved
                    unfinished.Remove(key);
                    try
                    {
                        Job j = new Job();
                        j.Key = key; j.File = file;
                        History history = j.History = new History(Path.Combine(home, "history", key + ".txt"));
                        int count;
                        j.Hours = new Hours(week);
                        j.Books = new Books(book);
                        j.Data = Feed.Get("/m/" + key);
                        string text = Feed.Convert_(j.Data, key, history, j.Hours, j.Books, watched, j.Wanted, out j.Missing, out count);
                        Feed.WriteAtomic(file, text);
                        history.Save();
                        j.Hours.Save();
                        j.Books.Save();
                        jobs.Add(j);
                        fresh.Add(key);
                        unseen.Remove(key);
                        if (j.Missing > 0 && c.Backfill > 0) unfinished[key] = j;
                        written[key] = StampOf(file);
                        Log(key + ": saved " + count + " items");
                    }
                    catch (WebException) { throw; }
                    catch (Exception e) { failed = true; Log(key + ": kept previous prices. " + e.Message); }
                    if (stop.WaitOne(1500)) return 0;
                }
                // Current prices for every market come first. Older history can wait.
                foreach (Job j in jobs)
                {
                    if (Woke.WaitOne(0)) break;
                    try { Backfill(j, c.Backfill == 0 ? 0 : Math.Max(1, c.Backfill / jobs.Count), fresh.Contains(j.Key), stop); }
                    catch (Exception e) { unfinished.Remove(j.Key); Log(j.Key + ": history not saved. " + e.Message); }
                }
            }
            catch (Exception e)
            {
                failed = true;
                WebException w = e as WebException;
                offline = w != null && w.Response == null;
                Log("Feed unavailable: " + e.Message);
            }
            Healthy = !failed;
            if (offline && DateTime.UtcNow < connecting) return 15;
            failures = failed ? failures + 1 : 0;
            // Back off up to an hour while the feed is failing or refusing requests.
            // While catching up, only look for new prices in between.
            if (!failed && unfinished.Count > 0 && DateTime.UtcNow >= backfillAfter) return 1;
            return failed ? Math.Min(3600, c.PollSeconds * (1 << Math.Min(failures, 4))) : c.PollSeconds;
        }

        public bool Healthy { get; private set; }
    }

    public sealed class MarketService : ServiceBase
    {
        readonly ManualResetEvent stop = new ManualResetEvent(false);
        readonly string home;
        readonly Worker worker;
        Thread thread, watcher;

        public MarketService(string homeDir) { home = homeDir; worker = new Worker(home); ServiceName = "ThriftyJenkins"; CanShutdown = true; CanHandlePowerEvent = true; }

        protected override bool OnPowerEvent(PowerBroadcastStatus status)
        {
            // Windows sends this one every time the PC wakes up, also when nobody is there.
            if (status == PowerBroadcastStatus.ResumeAutomatic) worker.Woke.Set();
            return true;
        }

        protected override void OnStart(string[] args)
        {
            stop.Reset();
            thread = new Thread(Run);
            thread.IsBackground = true;
            thread.Start();
            // On its own, because a pass over the prices can take minutes.
            watcher = new Thread(Watch);
            watcher.IsBackground = true;
            watcher.Start();
        }

        void Watch()
        {
            Worker w = new Worker(home);
            string last = null;
            Alerts a = null;
            do
            {
                try
                {
                    if (a == null) a = new Alerts(home, w.Log);
                    a.Check(Path.Combine(home, "config.ini"));
                    last = null;
                }
                catch (Exception e)
                {
                    if (e.Message != last) w.Log("Alerts: " + e.Message);
                    last = e.Message;
                }
            }
            while (!stop.WaitOne(20000));
        }

        void Run()
        {
            Worker w = worker;
            Updater u = new Updater(w.Log);
            WaitHandle[] either = { stop, w.Woke };
            w.Log("Service " + Updater.Current + " started");
            while (true)
            {
                int wait = 300;
                try { wait = w.Pass(stop); }
                catch (Exception e) { w.Log("Unexpected: " + e.Message); }
                DateTime until = DateTime.UtcNow.AddSeconds(wait);
                // New prices come first, because an update restarts the service.
                if (!stop.WaitOne(0) && !w.Woke.WaitOne(0)) Update(w, u);
                int signal;
                // A downloaded update goes in soon after WoW closes, not at the next pass.
                while ((signal = WaitHandle.WaitAny(either, TimeSpan.FromSeconds(u.Waiting ? Math.Min(15, wait) : wait))) == WaitHandle.WaitTimeout
                    && u.Waiting && DateTime.UtcNow < until) Update(w, u);
                if (signal == 0) break;
            }
            w.Log("Service stopped");
        }

        void Update(Worker w, Updater u)
        {
            try { if (!u.Check(Path.Combine(home, "config.ini"))) return; }
            catch (Exception e) { w.Log("Updates: " + e.Message); return; }
            // LocalService may not start services. Ending without a word to Windows counts as a failure,
            // and the recovery actions set by Install.ps1 then start the new program within a minute.
            w.Log("Restarting to use the new version");
            Environment.Exit(1);
        }

        protected override void OnStop() { stop.Set(); if (thread != null) thread.Join(20000); if (watcher != null) watcher.Join(5000); }
        protected override void OnShutdown() { OnStop(); }

        public static int Main(string[] args)
        {
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; // TLS 1.2
            string home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "ThriftyJenkins");
            for (int i = 0; i + 1 < args.Length; i++)
            {
                if (args[i] == "--home") home = args[i + 1];
                if (args[i] == "--releases") Updater.Base = args[i + 1];
                if (args[i] == "--blizzard") Alerts.Blizzard = args[i + 1];
                if (args[i] == "--push") Alerts.Push = args[i + 1];
            }
            if (Array.IndexOf(args, "--version") >= 0) { Console.WriteLine(Updater.Current); return 0; }
            if (Array.IndexOf(args, "--update") >= 0)
            {
                Updater u = new Updater(new Worker(home).Log);
                u.Check(Path.Combine(home, "config.ini"));
                return u.Healthy ? 0 : 1;
            }
            if (Array.IndexOf(args, "--alerts") >= 0)
            {
                Alerts a = new Alerts(home, new Worker(home).Log);
                a.Check(Path.Combine(home, "config.ini"));
                return a.Healthy ? 0 : 1;
            }
            if (Array.IndexOf(args, "--once") >= 0)
            {
                Worker w = new Worker(home);
                w.Pass(new ManualResetEvent(false));
                return w.Healthy ? 0 : 1;
            }
            Run(new MarketService(home));
            return 0;
        }
    }
}
