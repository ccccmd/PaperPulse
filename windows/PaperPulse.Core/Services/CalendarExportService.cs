using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public static class CalendarExportService
    {
        /// <summary>
        /// 生成严格符合 RFC 5545 规范（含 75 UTF-8 字节字符边界安全折行与 VEVENT UID 去重）的 .ics 日历内容
        /// </summary>
        public static string GenerateIcs(IEnumerable<TrackedDisplayItem> items, DateTimeOffset? generatedAt = null)
        {
            var stampTime = (generatedAt ?? DateTimeOffset.UtcNow).ToUniversalTime();
            var stamp = stampTime.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);

            var lines = new List<string>
            {
                "BEGIN:VCALENDAR",
                "VERSION:2.0",
                "PRODID:-//PaperPulse//Windows Academic Deadline & Submission Pulse//CN",
                "CALSCALE:GREGORIAN",
                "METHOD:PUBLISH",
                "X-WR-CALNAME:CCF 学术截稿与放榜日历"
            };

            var seenIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var item in items)
            {
                if (item.TargetDate == null || !seenIds.Add(item.Id))
                {
                    continue;
                }

                var targetUtc = item.TargetDate.Value.ToUniversalTime();
                var startUtc = targetUtc.AddHours(-1);
                var dtStart = startUtc.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);
                var dtEnd = targetUtc.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);

                var yearSuffix = !string.IsNullOrWhiteSpace(item.YearLabel) ? $" {item.YearLabel}" : "";
                var summary = EscapeIcs($"[{item.Rank.BadgeText()}] {item.Abbr}{yearSuffix} · {item.MilestoneKind.Label()}");
                var tzLabel = DeadlineTimeEngine.LocalTimeZoneLabel(item.TargetDate.Value);

                var descParts = new List<string>
                {
                    $"名称：{item.FullName}",
                    $"领域：{item.Domain.FullName()} ({item.Rank.BadgeText()})",
                    $"节点：{item.MilestoneKind.Label()}",
                    $"{tzLabel}：{DeadlineTimeEngine.FormatLocalDeadline(item.TargetDate.Value)}",
                    $"原始时区：{item.RawTimezone ?? "AoE"}"
                };
                if (!string.IsNullOrWhiteSpace(item.RoundComment))
                {
                    descParts.Add($"轮次备注：{item.RoundComment}");
                }
                descParts.Add($"官网链接：{item.CfpLink ?? item.Link}");

                var description = EscapeIcs(string.Join("\n", descParts));
                var uid = $"{item.Id}@paperpulse.windows.app";

                lines.Add("BEGIN:VEVENT");
                lines.Add($"UID:{uid}");
                lines.Add($"DTSTAMP:{stamp}");
                lines.Add($"DTSTART:{dtStart}");
                lines.Add($"DTEND:{dtEnd}");
                lines.Add($"SUMMARY:{summary}");
                lines.Add($"DESCRIPTION:{description}");
                if (!string.IsNullOrWhiteSpace(item.Place))
                {
                    lines.Add($"LOCATION:{EscapeIcs(item.Place!)}");
                }
                var urlStr = item.CfpLink ?? item.Link;
                if (Uri.TryCreate(urlStr, UriKind.Absolute, out var validUri))
                {
                    lines.Add($"URL:{validUri.AbsoluteUri}");
                }

                foreach (var trigger in new[] { "-P7D", "-P1D", "-PT3H" })
                {
                    lines.Add("BEGIN:VALARM");
                    lines.Add($"TRIGGER:{trigger}");
                    lines.Add("ACTION:DISPLAY");
                    lines.Add($"DESCRIPTION:{summary}");
                    lines.Add("END:VALARM");
                }

                lines.Add("END:VEVENT");
            }

            lines.Add("END:VCALENDAR");

            var sb = new StringBuilder();
            foreach (var line in lines)
            {
                sb.Append(FoldIcsLine(line));
                sb.Append("\r\n");
            }
            return sb.ToString();
        }

        public static string FoldIcsLine(string line)
        {
            if (Encoding.UTF8.GetByteCount(line) <= 75)
            {
                return line;
            }

            var segments = new List<string>();
            var current = new StringBuilder();
            var currentBytes = 0;
            var maxOctets = 75;

            foreach (var rune in line.EnumerateRunes())
            {
                var s = rune.ToString();
                var runeBytes = Encoding.UTF8.GetByteCount(s);
                if (currentBytes + runeBytes > maxOctets && current.Length > 0)
                {
                    segments.Add(current.ToString());
                    current.Clear();
                    current.Append(s);
                    currentBytes = runeBytes;
                    maxOctets = 74; // Continuation line starts with 1 space byte
                }
                else
                {
                    current.Append(s);
                    currentBytes += runeBytes;
                }
            }

            if (current.Length > 0)
            {
                segments.Add(current.ToString());
            }

            return string.Join("\r\n ", segments);
        }

        private static string EscapeIcs(string raw) => raw
            .Replace("\\", "\\\\")
            .Replace(";", "\\;")
            .Replace(",", "\\,")
            .Replace("\r\n", "\\n")
            .Replace("\n", "\\n");
    }
}
