using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public sealed class LoadedSnapshot
    {
        public List<RawConferenceVenue> Conferences { get; init; } = new List<RawConferenceVenue>();
        public Dictionary<string, List<AcceptanceYearPoint>> AcceptanceMap { get; init; } = new Dictionary<string, List<AcceptanceYearPoint>>();
        public List<JournalVenue> Journals { get; init; } = new List<JournalVenue>();
        public List<SpecialIssueNotice> SpecialIssues { get; init; } = new List<SpecialIssueNotice>();
    }

    public sealed class PaperPulseDataService
    {
        private static readonly HttpClient SharedHttp = CreateHttpClient();
        private static readonly JsonSerializerOptions JsonOpts = new JsonSerializerOptions
        {
            WriteIndented = true,
            PropertyNameCaseInsensitive = true
        };

        public string StorageDirectory { get; }

        public PaperPulseDataService(string? storageDirectory = null)
        {
            if (!string.IsNullOrWhiteSpace(storageDirectory))
            {
                StorageDirectory = storageDirectory!;
            }
            else
            {
                var baseDir = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                if (string.IsNullOrWhiteSpace(baseDir))
                {
                    baseDir = AppContext.BaseDirectory;
                }
                StorageDirectory = Path.Combine(baseDir, "PaperPulse");
            }
            Directory.CreateDirectory(StorageDirectory);
        }

        private static HttpClient CreateHttpClient()
        {
            var client = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };
            client.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64; PaperPulse/2.2)");
            return client;
        }

        public LoadedSnapshot LoadInitialSnapshot()
        {
            var confs = LoadCachedOrBundled<List<RawConferenceVenue>>("allconf_cache.json", "allconf_seed.json")
                        ?? new List<RawConferenceVenue>();
            var rawAcc = LoadCachedOrBundled<List<RawAcceptanceVenue>>("allacc_cache.json", "allacc_seed.json")
                         ?? new List<RawAcceptanceVenue>();
            var journals = LoadBundledJson<List<JournalVenue>>("ccf_journals_all10.json")
                           ?? new List<JournalVenue>();
            var bundledSi = LoadBundledJson<List<SpecialIssueNotice>>("special_issues_seed.json")
                            ?? new List<SpecialIssueNotice>();

            var cachedSi = LoadUserFile<List<SpecialIssueNotice>>("special_issues_cache.json");
            var specialIssues = cachedSi != null
                ? MergeSpecialIssues(bundledSi, cachedSi)
                : bundledSi;

            return new LoadedSnapshot
            {
                Conferences = confs,
                AcceptanceMap = BuildAcceptanceMap(rawAcc),
                Journals = journals,
                SpecialIssues = specialIssues
            };
        }

        private static List<SpecialIssueNotice> MergeSpecialIssues(
            List<SpecialIssueNotice> bundled,
            List<SpecialIssueNotice> cached)
        {
            var result = new List<SpecialIssueNotice>();
            var seenIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            foreach (var b in bundled.Where(x => x.Source != "EMSE Official CFP"))
            {
                if (seenIds.Add(b.Id)) result.Add(b);
            }

            var validCachedEmse = cached.Where(item =>
            {
                if (item.Source != "EMSE Official CFP") return false;
                var suffix = item.Id.Replace("si-emse-", "", StringComparison.OrdinalIgnoreCase);
                return !suffix.All(c => char.IsDigit(c) || c == '-');
            }).ToList();

            if (validCachedEmse.Count > 0)
            {
                foreach (var c in validCachedEmse)
                {
                    if (seenIds.Add(c.Id)) result.Add(c);
                }
            }
            else
            {
                foreach (var b in bundled.Where(x => x.Source == "EMSE Official CFP"))
                {
                    if (seenIds.Add(b.Id)) result.Add(b);
                }
            }

            foreach (var c in cached.Where(x => x.Source != "EMSE Official CFP"))
            {
                if (seenIds.Add(c.Id)) result.Add(c);
            }

            return result;
        }

        public static Dictionary<string, List<AcceptanceYearPoint>> BuildAcceptanceMap(IEnumerable<RawAcceptanceVenue> rawList)
        {
            var list = rawList.ToList();
            var map = new Dictionary<string, List<AcceptanceYearPoint>>(StringComparer.OrdinalIgnoreCase);
            var titleCounts = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

            foreach (var entry in list)
            {
                var upper = entry.Title.ToUpperInvariant();
                titleCounts[upper] = titleCounts.TryGetValue(upper, out var c) ? c + 1 : 1;
            }

            foreach (var entry in list)
            {
                var byYear = new Dictionary<int, AcceptanceYearPoint>();
                foreach (var yr in entry.AcceptRates)
                {
                    var sub = yr.Submitted ?? 0;
                    var acc = yr.Accepted ?? 0;
                    double rate;
                    if (yr.Rate is > 0)
                    {
                        rate = yr.Rate.Value > 1.0 ? yr.Rate.Value / 100.0 : yr.Rate.Value;
                    }
                    else if (sub > 0)
                    {
                        rate = (double)acc / sub;
                    }
                    else
                    {
                        continue;
                    }
                    byYear[yr.Year] = new AcceptanceYearPoint
                    {
                        Year = yr.Year,
                        Submitted = sub,
                        Accepted = acc,
                        Rate = rate
                    };
                }

                if (byYear.Count == 0) continue;
                var recent = byYear.Values
                    .OrderBy(p => p.Year)
                    .TakeLast(6)
                    .ToList();

                map[entry.NormalizedAcceptanceKey] = recent;
                var upperTitle = entry.Title.ToUpperInvariant();
                if (titleCounts.TryGetValue(upperTitle, out var cnt) && cnt == 1)
                {
                    map[upperTitle] = recent;
                }
            }

            return map;
        }

        public async Task<(LoadedSnapshot Snapshot, List<FeedDiffNotice> DiffNotices, bool IsFirstCacheHydration)> FetchRemoteUpdatesAsync(
            LoadedSnapshot previousSnapshot,
            IReadOnlySet<string> watchedKeys,
            IReadOnlySet<CCFDomain> enabledDomains)
        {
            var hadConfCacheBefore = File.Exists(Path.Combine(StorageDirectory, "allconf_cache.json"));

            var confTask = FetchJsonAsync<List<RawConferenceVenue>>("https://ccfddl.com/conference/allconf.json");
            var accTask = FetchJsonAsync<List<RawAcceptanceVenue>>("https://ccfddl.com/conference/allacc.json");
            var emseTask = FetchLiveEmseSpecialIssuesAsync();

            await Task.WhenAll(confTask, accTask, emseTask).ConfigureAwait(false);

            var newConfsOpt = confTask.Result;
            var newAccOpt = accTask.Result;
            var liveEmse = emseTask.Result;

            var finalConfs = newConfsOpt ?? previousSnapshot.Conferences;
            if (newConfsOpt != null)
            {
                SaveJson(newConfsOpt, "allconf_cache.json");
            }

            Dictionary<string, List<AcceptanceYearPoint>> finalAccMap;
            if (newAccOpt != null)
            {
                SaveJson(newAccOpt, "allacc_cache.json");
                finalAccMap = BuildAcceptanceMap(newAccOpt);
            }
            else
            {
                finalAccMap = previousSnapshot.AcceptanceMap;
            }

            var mergedSi = previousSnapshot.SpecialIssues.ToList();
            if (liveEmse.Count > 0)
            {
                mergedSi.RemoveAll(s => s.Source == "EMSE Official CFP");
                mergedSi.AddRange(liveEmse);
                SaveJson(mergedSi, "special_issues_cache.json");
            }

            var diffs = DetectFeedChanges(
                previousSnapshot.Conferences,
                finalConfs,
                previousSnapshot.SpecialIssues,
                mergedSi,
                watchedKeys,
                enabledDomains);

            var updated = new LoadedSnapshot
            {
                Conferences = finalConfs,
                AcceptanceMap = finalAccMap,
                Journals = previousSnapshot.Journals,
                SpecialIssues = mergedSi
            };

            return (updated, diffs, !hadConfCacheBefore);
        }

        public static List<FeedDiffNotice> DetectFeedChanges(
            IReadOnlyList<RawConferenceVenue> oldConfs,
            IReadOnlyList<RawConferenceVenue> newConfs,
            IReadOnlyList<SpecialIssueNotice> oldSi,
            IReadOnlyList<SpecialIssueNotice> newSi,
            IReadOnlySet<string> watchedKeys,
            IReadOnlySet<CCFDomain> enabledDomains)
        {
            var notices = new List<FeedDiffNotice>();
            var oldMap = new Dictionary<string, RawConferenceVenue>(StringComparer.OrdinalIgnoreCase);
            foreach (var c in oldConfs)
            {
                oldMap[$"{c.Sub}:{c.Title}"] = c;
            }

            foreach (var venue in newConfs)
            {
                var domainKey = $"{venue.Sub}:{venue.Title}";
                var watchKey = $"conf:{domainKey}";
                var legacyWatchKey = $"conf:{venue.Title}";
                var inEnabledDomain = DomainAndRankExtensions.TryParseDomain(venue.Sub, out var dom) && enabledDomains.Contains(dom);

                var isRelevant = watchedKeys.Contains(watchKey) ||
                                 watchedKeys.Contains(legacyWatchKey) ||
                                 (inEnabledDomain && string.Equals(venue.Rank?.Ccf, "A", StringComparison.OrdinalIgnoreCase));
                if (!isRelevant || venue.Confs.Count == 0) continue;

                var latestNew = venue.Confs.OrderBy(c => c.Year).Last();
                if (oldMap.TryGetValue(domainKey, out var oldVenue) && oldVenue.Confs.Count > 0)
                {
                    var latestOld = oldVenue.Confs.OrderBy(c => c.Year).Last();
                    if (latestNew.Year > latestOld.Year)
                    {
                        notices.Add(new FeedDiffNotice
                        {
                            VenueTitle = $"{venue.Title} {latestNew.Year}",
                            Summary = $"新发布 {latestNew.Year} 年度征稿日程（CCF {venue.Rank?.Ccf}）",
                            RelatedLink = latestNew.Link
                        });
                    }
                    else if (latestNew.Year == latestOld.Year)
                    {
                        var oldTls = latestOld.Timeline ?? new List<RawTimelineNode>();
                        var newTls = latestNew.Timeline ?? new List<RawTimelineNode>();
                        var count = Math.Min(oldTls.Count, newTls.Count);
                        for (var i = 0; i < count; i++)
                        {
                            if (!string.IsNullOrWhiteSpace(oldTls[i].Deadline) &&
                                !string.IsNullOrWhiteSpace(newTls[i].Deadline) &&
                                oldTls[i].Deadline != newTls[i].Deadline)
                            {
                                notices.Add(new FeedDiffNotice
                                {
                                    VenueTitle = $"{venue.Title} {latestNew.Year}",
                                    Summary = $"截稿时间更新：{oldTls[i].Deadline} → {newTls[i].Deadline}",
                                    RelatedLink = latestNew.Link
                                });
                            }
                            if (string.IsNullOrWhiteSpace(oldTls[i].DecisionDeadline) &&
                                !string.IsNullOrWhiteSpace(newTls[i].DecisionDeadline))
                            {
                                notices.Add(new FeedDiffNotice
                                {
                                    VenueTitle = $"{venue.Title} {latestNew.Year}",
                                    Summary = $"新增录用放榜日期：{newTls[i].DecisionDeadline}",
                                    RelatedLink = latestNew.Link
                                });
                            }
                        }
                    }
                }
            }

            var oldSiIds = new HashSet<string>(oldSi.Select(s => s.Id), StringComparer.OrdinalIgnoreCase);
            var oldSiUrls = new HashSet<string>(oldSi.Select(s => s.Url), StringComparer.OrdinalIgnoreCase);
            foreach (var si in newSi)
            {
                if (oldSiIds.Contains(si.Id) || oldSiUrls.Contains(si.Url)) continue;
                var isRelevantSi = watchedKeys.Contains($"si:{si.Id}") ||
                                   watchedKeys.Contains($"journal:{si.JournalAbbr}") ||
                                   enabledDomains.Contains(si.Domain);
                if (!isRelevantSi) continue;
                notices.Add(new FeedDiffNotice
                {
                    VenueTitle = si.JournalAbbr,
                    Summary = $"新特刊征稿：{si.Title}",
                    RelatedLink = si.Url
                });
            }

            return notices;
        }

        public async Task<List<SpecialIssueNotice>> FetchLiveEmseSpecialIssuesAsync()
        {
            try
            {
                var html = await SharedHttp.GetStringAsync("https://emsejournal.github.io/special_issues").ConfigureAwait(false);
                return ParseEmseSpecialIssuesHtml(html);
            }
            catch
            {
                return new List<SpecialIssueNotice>();
            }
        }

        public static string MakeEmseSlugId(string href, string fallbackTitle)
        {
            var stem = string.Empty;
            if (Uri.TryCreate(href, UriKind.RelativeOrAbsolute, out var uri))
            {
                var path = uri.IsAbsoluteUri ? uri.AbsolutePath : href;
                stem = Path.GetFileNameWithoutExtension(path).ToLowerInvariant();
            }
            var raw = string.IsNullOrWhiteSpace(stem) ? fallbackTitle.ToLowerInvariant() : stem;
            var slug = Regex.Replace(raw, @"[^a-z0-9]+", "-").Trim('-');
            if (slug.Length > 48) slug = slug.Substring(0, 48);
            return string.IsNullOrEmpty(slug) ? "si-emse-open" : $"si-emse-{slug}";
        }

        public static List<SpecialIssueNotice> ParseEmseSpecialIssuesHtml(string html)
        {
            var results = new List<SpecialIssueNotice>();
            var headerIdx = html.IndexOf("<h2 id=\"open-calls-for-papers\">", StringComparison.OrdinalIgnoreCase);
            if (headerIdx < 0) return results;

            var ulStart = html.IndexOf("<ul>", headerIdx, StringComparison.OrdinalIgnoreCase);
            if (ulStart < 0) return results;
            var ulEnd = html.IndexOf("</ul>", ulStart, StringComparison.OrdinalIgnoreCase);
            if (ulEnd < 0) return results;

            var ulBody = html.Substring(ulStart, ulEnd - ulStart);
            var liMatches = Regex.Matches(ulBody, @"<li>(.*?)</li>", RegexOptions.Singleline | RegexOptions.IgnoreCase);
            var seenIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            foreach (Match m in liMatches)
            {
                var rawLi = m.Groups[1].Value;
                var isExtended = rawLi.Contains("<del>", StringComparison.OrdinalIgnoreCase);
                var cleanedLi = Regex.Replace(rawLi, @"<del>.*?</del>", " ", RegexOptions.Singleline | RegexOptions.IgnoreCase);

                var linkMatch = Regex.Match(cleanedLi, "<a href=\"([^\"]+)\">([^<]+)</a>", RegexOptions.IgnoreCase);
                var dateMatch = Regex.Match(cleanedLi, @"submit by\s+([A-Za-z]+\s+\d{1,2},\s+\d{4})", RegexOptions.IgnoreCase);
                if (!linkMatch.Success || !dateMatch.Success) continue;

                var href = linkMatch.Groups[1].Value.Trim();
                var title = linkMatch.Groups[2].Value.Trim();
                var dateText = dateMatch.Groups[1].Value.Trim();
                if (href.StartsWith("/", StringComparison.Ordinal))
                {
                    href = "https://emsejournal.github.io" + href;
                }

                if (!DateTime.TryParseExact(dateText, "MMMM d, yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedDate))
                {
                    continue;
                }

                var detId = MakeEmseSlugId(href, title);
                if (!seenIds.Add(detId)) continue;

                results.Add(new SpecialIssueNotice
                {
                    Id = detId,
                    JournalAbbr = "ESE (EMSE)",
                    Sub = "SE",
                    Rank = "B",
                    Kind = "specialIssue",
                    Title = title,
                    Deadline = $"{parsedDate:yyyy-MM-dd} 23:59:59",
                    Timezone = "AoE",
                    Url = href,
                    IsExtended = isExtended,
                    Source = "EMSE Official CFP"
                });
            }

            return results;
        }

        public T? LoadUserFile<T>(string fileName)
        {
            var path = Path.Combine(StorageDirectory, fileName);
            if (!File.Exists(path)) return default;
            try
            {
                var json = File.ReadAllText(path, Encoding.UTF8);
                return JsonSerializer.Deserialize<T>(json, JsonOpts);
            }
            catch
            {
                return default;
            }
        }

        public void SaveJson<T>(T value, string fileName)
        {
            var path = Path.Combine(StorageDirectory, fileName);
            var tmpPath = path + ".tmp";
            try
            {
                var json = JsonSerializer.Serialize(value, JsonOpts);
                File.WriteAllText(tmpPath, json, Encoding.UTF8);
                File.Move(tmpPath, path, overwrite: true);
            }
            catch
            {
                try { if (File.Exists(tmpPath)) File.Delete(tmpPath); } catch { }
            }
        }

        public void DeleteUserFile(string fileName)
        {
            var path = Path.Combine(StorageDirectory, fileName);
            try { if (File.Exists(path)) File.Delete(path); } catch { }
        }

        private T? LoadCachedOrBundled<T>(string cacheFileName, string bundleFileName)
        {
            var cached = LoadUserFile<T>(cacheFileName);
            return cached != null ? cached : LoadBundledJson<T>(bundleFileName);
        }

        private static T? LoadBundledJson<T>(string resourceFileName)
        {
            var asm = typeof(PaperPulseDataService).Assembly;
            var resName = $"PaperPulse.Core.Resources.{resourceFileName}";
            using var stream = asm.GetManifestResourceStream(resName);
            if (stream == null) return default;
            try
            {
                return JsonSerializer.Deserialize<T>(stream, JsonOpts);
            }
            catch
            {
                return default;
            }
        }

        private static async Task<T?> FetchJsonAsync<T>(string url)
        {
            try
            {
                using var resp = await SharedHttp.GetAsync(url).ConfigureAwait(false);
                if (!resp.IsSuccessStatusCode) return default;
                await using var stream = await resp.Content.ReadAsStreamAsync().ConfigureAwait(false);
                return await JsonSerializer.DeserializeAsync<T>(stream, JsonOpts).ConfigureAwait(false);
            }
            catch
            {
                return default;
            }
        }
    }
}
