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
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.storageDirectory = base.appendingPathComponent("CCFGlass", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)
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

        let specialIssues: [SpecialIssueNotice] = loadCachedOrBundled(
            cacheFileName: "special_issues_cache.json",
            bundleResource: "special_issues_seed"
        ) ?? []

        return CCFLoadedSnapshot(
            conferences: confs,
            acceptanceMap: Self.buildAcceptanceMap(from: rawAcc),
            journals: journals,
            specialIssues: specialIssues
        )
    }

    public static func buildAcceptanceMap(from rawList: [RawAcceptanceVenue]) -> [String: [AcceptanceYearPoint]] {
        var map: [String: [AcceptanceYearPoint]] = [:]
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
            if !pts.isEmpty {
                map[entry.title.uppercased()] = Array(pts.suffix(6))
            }
        }
        return map
    }

    // MARK: - Remote Live Refresh

    public func fetchRemoteUpdates(
        previousSnapshot: CCFLoadedSnapshot,
        watchedKeys: Set<String>
    ) async -> (snapshot: CCFLoadedSnapshot, diffNotices: [FeedDiffNotice]) {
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

        // Merge live EMSE Special Issues with existing curated notices
        var mergedSI = previousSnapshot.specialIssues
        if !liveEMSE.isEmpty {
            mergedSI.removeAll { $0.source == "EMSE Official CFP" }
            mergedSI.insert(contentsOf: liveEMSE, at: 0)
            saveJSON(mergedSI, fileName: "special_issues_cache.json")
        }

        let diffs = Self.detectFeedChanges(
            oldConfs: previousSnapshot.conferences,
            newConfs: finalConfs,
            oldSI: previousSnapshot.specialIssues,
            newSI: mergedSI,
            watchedKeys: watchedKeys
        )

        let updated = CCFLoadedSnapshot(
            conferences: finalConfs,
            acceptanceMap: finalAccMap,
            journals: previousSnapshot.journals,
            specialIssues: mergedSI
        )
        return (updated, diffs)
    }

    // MARK: - Diff Detection (Extensions / New Editions / New Special Issues)

    public static func detectFeedChanges(
        oldConfs: [RawConferenceVenue],
        newConfs: [RawConferenceVenue],
        oldSI: [SpecialIssueNotice],
        newSI: [SpecialIssueNotice],
        watchedKeys: Set<String>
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
            let isPriority = watchedKeys.contains(watchKey) || watchedKeys.contains(legacyWatchKey) || venue.sub == "SE" || venue.rank.ccf == "A"
            guard isPriority, let latestNew = venue.confs.max(by: { $0.year < $1.year }) else { continue }

            if let oldVenue = oldMap[domainKey],
               let latestOld = oldVenue.confs.max(by: { $0.year < $1.year }) {
                if latestNew.year > latestOld.year {
                    notices.append(FeedDiffNotice(
                        venueTitle: "\(venue.title) \(latestNew.year)",
                        summary: "新发布 \(latestNew.year) 年度征稿日程（CCF \(venue.rank.ccf ?? "")）",
                        relatedLink: latestNew.link
                    ))
                } else if latestNew.year == latestOld.year {
                    let oldDDL = latestOld.timeline?.last?.deadline
                    let newDDL = latestNew.timeline?.last?.deadline
                    if let oldDDL, let newDDL, oldDDL != newDDL {
                        notices.append(FeedDiffNotice(
                            venueTitle: "\(venue.title) \(latestNew.year)",
                            summary: "截稿时间更新：\(oldDDL) → \(newDDL)",
                            relatedLink: latestNew.link
                        ))
                    }
                    let oldDec = latestOld.timeline?.last?.decision_deadline
                    let newDec = latestNew.timeline?.last?.decision_deadline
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

        let oldSIIDs = Set(oldSI.map(\.id))
        for si in newSI where !oldSIIDs.contains(si.id) {
            notices.append(FeedDiffNotice(
                venueTitle: si.journalAbbr,
                summary: "新特刊征稿：\(si.title)",
                relatedLink: si.url
            ))
        }
        return notices
    }

    // MARK: - Live EMSE Special Issues Parser

    public func fetchLiveEMSESpecialIssues() async -> [SpecialIssueNotice] {
        guard let url = URL(string: "https://emsejournal.github.io/special_issues") else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Mozilla/5.0 (Macintosh; CCFGlass/1.0)", forHTTPHeaderField: "User-Agent")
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

        for (idx, m) in matches.enumerated() {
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

            results.append(SpecialIssueNotice(
                id: "si-emse-\(idx + 1)-\(outFormatter.string(from: parsedDate))",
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
        request.setValue("Mozilla/5.0 (Macintosh; CCFGlass/1.0)", forHTTPHeaderField: "User-Agent")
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
