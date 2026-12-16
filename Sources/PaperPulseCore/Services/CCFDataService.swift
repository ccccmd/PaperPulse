import Foundation

public struct CCFLoadedSnapshot: Sendable {
    public let conferences: [RawConferenceVenue]
    public let acceptanceMap: [String: [AcceptanceYearPoint]]
    public let journals: [JournalVenue]
    public let specialIssues: [SpecialIssueNotice]

    public init(
        conferences: [RawConferenceVenue],
        acceptanceMap: [String: [AcceptanceYearPoint]],
        journals: [JournalVenue],
        specialIssues: [SpecialIssueNotice]
    ) {
        self.conferences = conferences
        self.acceptanceMap = acceptanceMap
        self.journals = journals
        self.specialIssues = specialIssues
    }
}

public final class CCFDataService: Sendable {
    public let storageDirectory: URL

    public init(storageDirectory: URL? = nil) {
        if let storageDirectory {
            self.storageDirectory = storageDirectory
            try? FileManager.default.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let targetDir = base.appendingPathComponent("PaperPulse", isDirectory: true)
            let legacyDir = base.appendingPathComponent("CCFGlass", isDirectory: true)
            let fm = FileManager.default
            let isFirstPaperPulseInit = !fm.fileExists(atPath: targetDir.path)
            try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            if isFirstPaperPulseInit && fm.fileExists(atPath: legacyDir.path) {
                if let files = try? fm.contentsOfDirectory(at: legacyDir, includingPropertiesForKeys: nil) {
                    for src in files where src.pathExtension == "json" {
                        let dst = targetDir.appendingPathComponent(src.lastPathComponent)
                        if !fm.fileExists(atPath: dst.path) {
                            try? fm.copyItem(at: src, to: dst)
                        }
                    }
                }
            }
            self.storageDirectory = targetDir
        }
    }

    // MARK: - Seed & Local Cache Loading

    public func loadInitialSnapshot() -> CCFLoadedSnapshot {
        let confs: [RawConferenceVenue] = loadCachedOrBundled(
            cacheFileName: "allconf_cache.json",
            bundleResource: "allconf_seed"
        ) ?? []

        let rawAcc: [RawAcceptanceVenue] = loadCachedOrBundled(
            cacheFileName: "allacc_cache.json",
            bundleResource: "allacc_seed"
        ) ?? []

        let journals: [JournalVenue] = loadBundledJSON(resource: "ccf_journals_all10") ?? []

        let bundledSI: [SpecialIssueNotice] = loadBundledJSON(resource: "special_issues_seed") ?? []
        let specialIssues: [SpecialIssueNotice]
        if let cachedSI = loadUserFile([SpecialIssueNotice].self, fileName: "special_issues_cache.json") {
            specialIssues = Self.mergeSpecialIssues(bundled: bundledSI, cached: cachedSI)
        } else {
            specialIssues = bundledSI
        }

        return CCFLoadedSnapshot(
            conferences: confs,
            acceptanceMap: Self.buildAcceptanceMap(from: rawAcc),
            journals: journals,
            specialIssues: specialIssues
        )
    }

    /// 合并内置 10 大学科特刊种子与本地缓存（确保版本升级新增的跨学科特刊不被旧缓存遮蔽，同时清理已失效的旧版非 slug ID）
    private static func mergeSpecialIssues(
        bundled: [SpecialIssueNotice],
        cached: [SpecialIssueNotice]
    ) -> [SpecialIssueNotice] {
        var result: [SpecialIssueNotice] = []
        var seenIDs = Set<String>()

        // 1. Keep bundled curated non-EMSE 10-domain entries up to date
        for b in bundled where b.source != "EMSE Official CFP" {
            if seenIDs.insert(b.id).inserted {
                result.append(b)
            }
        }
        // 2. Keep live cached EMSE entries (only valid slug-based IDs, dropping legacy index-based si-emse-1..9)
        let cachedEMSE = cached.filter { item in
            guard item.source == "EMSE Official CFP" else { return false }
            let suffix = item.id.replacingOccurrences(of: "si-emse-", with: "")
            let isLegacyNumericOnly = suffix.allSatisfy { $0.isNumber || $0 == "-" }
            return !isLegacyNumericOnly
        }
        if !cachedEMSE.isEmpty {
            for c in cachedEMSE where seenIDs.insert(c.id).inserted {
                result.append(c)
            }
        } else {
            for b in bundled where b.source == "EMSE Official CFP" && seenIDs.insert(b.id).inserted {
                result.append(b)
            }
        }
        // 3. Keep any other custom/cached non-EMSE entries not already in bundled
        for c in cached where c.source != "EMSE Official CFP" && seenIDs.insert(c.id).inserted {
            result.append(c)
        }
        return result
    }

    public static func buildAcceptanceMap(from rawList: [RawAcceptanceVenue]) -> [String: [AcceptanceYearPoint]] {
        var map: [String: [AcceptanceYearPoint]] = [:]
        var titleCollisionCounts: [String: Int] = [:]
        for entry in rawList {
            titleCollisionCounts[entry.title.uppercased(), default: 0] += 1
        }

        for entry in rawList {
            var byYear: [Int: AcceptanceYearPoint] = [:]
            for yr in entry.accept_rates {
                let sub = yr.submitted ?? 0
                let acc = yr.accepted ?? 0
                let rate: Double
                if let r = yr.rate, r > 0 {
                    rate = r > 1.0 ? r / 100.0 : r
                } else if sub > 0 {
                    rate = Double(acc) / Double(sub)
                } else {
                    continue
                }
                byYear[yr.year] = AcceptanceYearPoint(year: yr.year, submitted: sub, accepted: acc, rate: rate)
            }
            let pts = byYear.values.sorted { $0.year < $1.year }
            guard !pts.isEmpty else { continue }
            let recent = Array(pts.suffix(6))

            // Primary collision-free key: conference_key (e.g. "sc/fse" vs "se/fse", "ds/sec" vs "sc/sec")
            map[entry.normalizedAcceptanceKey] = recent

            // Secondary title fallback ONLY when acronym is globally unique across all 10 domains
            let upperTitle = entry.title.uppercased()
            if titleCollisionCounts[upperTitle] == 1 {
                map[upperTitle] = recent
            }
        }
        return map
    }

    // MARK: - Remote Live Refresh

    public func fetchRemoteUpdates(
        previousSnapshot: CCFLoadedSnapshot,
        watchedKeys: Set<String>,
        enabledDomains: Set<CCFDomain> = Set(CCFDomain.allCases)
    ) async -> (snapshot: CCFLoadedSnapshot, diffNotices: [FeedDiffNotice], isFirstCacheHydration: Bool) {
        let hadConfCacheBefore = FileManager.default.fileExists(
            atPath: storageDirectory.appendingPathComponent("allconf_cache.json").path
        )

        async let fetchedConfs = fetchJSON([RawConferenceVenue].self, from: "https://ccfddl.com/conference/allconf.json")
        async let fetchedAcc = fetchJSON([RawAcceptanceVenue].self, from: "https://ccfddl.com/conference/allacc.json")
        async let fetchedEMSE = fetchLiveEMSESpecialIssues()

        let newConfsOpt = await fetchedConfs
        let newAccOpt = await fetchedAcc
        let liveEMSE = await fetchedEMSE

        let finalConfs = newConfsOpt ?? previousSnapshot.conferences
        if let newConfsOpt {
            saveJSON(newConfsOpt, fileName: "allconf_cache.json")
        }

        let finalAccMap: [String: [AcceptanceYearPoint]]
        if let newAccOpt {
            saveJSON(newAccOpt, fileName: "allacc_cache.json")
            finalAccMap = Self.buildAcceptanceMap(from: newAccOpt)
        } else {
            finalAccMap = previousSnapshot.acceptanceMap
        }

        var mergedSI = previousSnapshot.specialIssues
        if !liveEMSE.isEmpty {
            mergedSI.removeAll { $0.source == "EMSE Official CFP" }
            mergedSI.append(contentsOf: liveEMSE)
            saveJSON(mergedSI, fileName: "special_issues_cache.json")
        }

        let diffs = Self.detectFeedChanges(
            oldConfs: previousSnapshot.conferences,
            newConfs: finalConfs,
            oldSI: previousSnapshot.specialIssues,
            newSI: mergedSI,
            watchedKeys: watchedKeys,
            enabledDomains: enabledDomains
        )

        let updated = CCFLoadedSnapshot(
            conferences: finalConfs,
            acceptanceMap: finalAccMap,
            journals: previousSnapshot.journals,
            specialIssues: mergedSI
        )
        return (updated, diffs, !hadConfCacheBefore)
    }

    // MARK: - Diff Detection (Extensions / New Editions / New Special Issues — 100% Domain-Neutral)

    public static func detectFeedChanges(
        oldConfs: [RawConferenceVenue],
        newConfs: [RawConferenceVenue],
        oldSI: [SpecialIssueNotice],
        newSI: [SpecialIssueNotice],
        watchedKeys: Set<String>,
        enabledDomains: Set<CCFDomain> = Set(CCFDomain.allCases)
    ) -> [FeedDiffNotice] {
        var notices: [FeedDiffNotice] = []
        let oldMap = Dictionary(
            oldConfs.map { ("\($0.sub):\($0.title)", $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        for venue in newConfs {
            let domainKey = "\(venue.sub):\(venue.title)"
            let watchKey = "conf:\(domainKey)"
            let legacyWatchKey = "conf:\(venue.title)"
            let venueDomain = CCFDomain(rawValue: venue.sub)
            let inEnabledDomain = venueDomain.map { enabledDomains.contains($0) } ?? false
            // Completely neutral across all 10 CCF domains: notify on watched venues or enabled CCF-A flagships
            let isRelevant = watchedKeys.contains(watchKey)
                || watchedKeys.contains(legacyWatchKey)
                || (inEnabledDomain && venue.rank.ccf == "A")
            guard isRelevant, let latestNew = venue.confs.max(by: { $0.year < $1.year }) else { continue }

            if let oldVenue = oldMap[domainKey],
               let latestOld = oldVenue.confs.max(by: { $0.year < $1.year }) {
                if latestNew.year > latestOld.year {
                    notices.append(FeedDiffNotice(
                        venueTitle: "\(venue.title) \(latestNew.year)",
                        summary: "新发布 \(latestNew.year) 年度征稿日程（CCF \(venue.rank.ccf ?? "")）",
                        relatedLink: latestNew.link
                    ))
                } else if latestNew.year == latestOld.year {
                    let oldTimelines = latestOld.timeline ?? []
                    let newTimelines = latestNew.timeline ?? []
                    let count = min(oldTimelines.count, newTimelines.count)
                    for i in 0..<count {
                        let oldDDL = oldTimelines[i].deadline
                        let newDDL = newTimelines[i].deadline
                        if let oldDDL, let newDDL, oldDDL != newDDL {
                            notices.append(FeedDiffNotice(
                                venueTitle: "\(venue.title) \(latestNew.year)",
                                summary: "截稿时间更新：\(oldDDL) → \(newDDL)",
                                relatedLink: latestNew.link
                            ))
                        }
                        let oldDec = oldTimelines[i].decision_deadline
                        let newDec = newTimelines[i].decision_deadline
                        if oldDec == nil, let newDec {
                            notices.append(FeedDiffNotice(
                                venueTitle: "\(venue.title) \(latestNew.year)",
                                summary: "新增录用放榜日期：\(newDec)",
                                relatedLink: latestNew.link
                            ))
                        }
                    }
                }
            }
        }

        let oldSIIDs = Set(oldSI.map(\.id))
        let oldSIURLs = Set(oldSI.map(\.url))
        for si in newSI where !oldSIIDs.contains(si.id) && !oldSIURLs.contains(si.url) {
            let isRelevantSI = watchedKeys.contains("si:\(si.id)")
                || watchedKeys.contains("journal:\(si.journalAbbr)")
                || enabledDomains.contains(si.domain)
            guard isRelevantSI else { continue }
            notices.append(FeedDiffNotice(
                venueTitle: si.journalAbbr,
                summary: "新特刊征稿：\(si.title)",
                relatedLink: si.url
            ))
        }
        return notices
    }

    // MARK: - Live Open Special Issues Parser

    public func fetchLiveEMSESpecialIssues() async -> [SpecialIssueNotice] {
        guard let url = URL(string: "https://emsejournal.github.io/special_issues") else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Mozilla/5.0 (Macintosh; PaperPulse/2.2)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let html = String(data: data, encoding: .utf8) else {
                return []
            }
            return Self.parseEMSESpecialIssuesHTML(html)
        } catch {
            return []
        }
    }

    public static func makeEMSESlugID(href: String, fallbackTitle: String) -> String {
        let pathStem: String
        if let url = URL(string: href) {
            pathStem = url.deletingPathExtension().lastPathComponent.lowercased()
        } else {
            pathStem = ""
        }
        let raw = pathStem.isEmpty ? fallbackTitle.lowercased() : pathStem
        let slug = raw.replacingOccurrences(
            of: "[^a-z0-9]+",
            with: "-",
            options: .regularExpression
        ).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let clipped = String(slug.prefix(48))
        return clipped.isEmpty ? "si-emse-open" : "si-emse-\(clipped)"
    }

    public static func parseEMSESpecialIssuesHTML(_ html: String) -> [SpecialIssueNotice] {
        guard let headerRange = html.range(of: "<h2 id=\"open-calls-for-papers\">"),
              let ulStart = html.range(of: "<ul>", range: headerRange.upperBound..<html.endIndex),
              let ulEnd = html.range(of: "</ul>", range: ulStart.upperBound..<html.endIndex) else {
            return []
        }
        let ulContent = String(html[ulStart.upperBound..<ulEnd.lowerBound])
        let liPattern = try? NSRegularExpression(pattern: "<li>(.*?)</li>", options: [.dotMatchesLineSeparators])
        let delPattern = try? NSRegularExpression(pattern: "<del>.*?</del>", options: [.dotMatchesLineSeparators])
        let linkPattern = try? NSRegularExpression(pattern: "<a href=\"([^\"]+)\">([^<]+)</a>", options: [])
        let datePattern = try? NSRegularExpression(pattern: "submit by\\s+([A-Za-z]+\\s+\\d{1,2},\\s+\\d{4})", options: [.caseInsensitive])

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM d, yyyy"

        let outFormatter = DateFormatter()
        outFormatter.locale = Locale(identifier: "en_US_POSIX")
        outFormatter.dateFormat = "yyyy-MM-dd"

        let nsUL = ulContent as NSString
        let matches = liPattern?.matches(in: ulContent, range: NSRange(location: 0, length: nsUL.length)) ?? []
        var results: [SpecialIssueNotice] = []
        var seenIDs = Set<String>()

        for m in matches {
            let rawLI = nsUL.substring(with: m.range(at: 1))
            let isExtended = rawLI.contains("<del>")
            let cleanedLI = delPattern?.stringByReplacingMatches(
                in: rawLI,
                range: NSRange(location: 0, length: (rawLI as NSString).length),
                withTemplate: " "
            ) ?? rawLI
            let nsClean = cleanedLI as NSString

            guard let linkMatch = linkPattern?.firstMatch(in: cleanedLI, range: NSRange(location: 0, length: nsClean.length)),
                  let dateMatch = datePattern?.firstMatch(in: cleanedLI, range: NSRange(location: 0, length: nsClean.length)) else {
                continue
            }
            var href = nsClean.substring(with: linkMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let title = nsClean.substring(with: linkMatch.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            let dateText = nsClean.substring(with: dateMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)

            if href.hasPrefix("/") {
                href = "https://emsejournal.github.io" + href
            }
            guard let parsedDate = formatter.date(from: dateText) else { continue }
            let ddlStr = "\(outFormatter.string(from: parsedDate)) 23:59:59"
            let detID = makeEMSESlugID(href: href, fallbackTitle: title)
            guard seenIDs.insert(detID).inserted else { continue }

            results.append(SpecialIssueNotice(
                id: detID,
                journalAbbr: "ESE (EMSE)",
                sub: "SE",
                rank: "B",
                kind: "specialIssue",
                title: title,
                deadline: ddlStr,
                timezone: "AoE",
                url: href,
                isExtended: isExtended,
                source: "EMSE Official CFP"
            ))
        }
        return results
    }

    // MARK: - Persistence Helpers

    public func loadUserFile<T: Decodable>(_ type: T.Type, fileName: String) -> T? {
        let url = storageDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public func saveJSON<T: Encodable>(_ value: T, fileName: String) {
        let url = storageDirectory.appendingPathComponent(fileName)
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadCachedOrBundled<T: Decodable>(cacheFileName: String, bundleResource: String) -> T? {
        if let cached: T = loadUserFile(T.self, fileName: cacheFileName) {
            return cached
        }
        return loadBundledJSON(resource: bundleResource)
    }

    private func loadBundledJSON<T: Decodable>(resource: String) -> T? {
        if let url = Bundle.module.url(forResource: resource, withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(T.self, from: data) {
            return decoded
        }
        return nil
    }

    private func fetchJSON<T: Decodable>(_ type: T.Type, from urlString: String) async -> T? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Mozilla/5.0 (Macintosh; PaperPulse/2.2)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            return nil
        }
    }
}
