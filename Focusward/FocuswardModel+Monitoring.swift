import Foundation

private struct ShieldPageError: LocalizedError {
    var errorDescription: String? {
        "Couldn't load the blocked page."
    }
}

extension FocuswardModel {
    func monitorBrowsers(at date: Date) async {
        completeSessionIfExpired(at: date)
        guard sessionEnd != nil || dailyLimits.isActive else { return }
        refreshDailyLimits(at: date)

        // The session or Daily Limits can end while browsers answer. Each step reads the current state.
        let wallStart = now()
        let scan = await browserAutomation.scan()
        var errors = scan.errors
        var sessionRedirects = 0
        var dailyRedirects = 0
        var recordedDomainsThisScan: Set<String> = []

        for snapshot in scan.tabs {
            guard let hostname = DomainMatcher.hostname(from: snapshot.url) else { continue }
            do {
                guard let match = try redirectMatch(for: hostname, at: date) else { continue }
                guard try await browserAutomation.redirect(snapshot, to: match.destination) else { continue }
                if match.isSession { sessionRedirects += 1 } else { dailyRedirects += 1 }
                recordBlockedAttemptIfNew(
                    for: snapshot,
                    domain: match.domain,
                    scanDate: date,
                    finishedAt: observedDate(from: date, wallStart: wallStart),
                    recordedDomainsThisScan: &recordedDomainsThisScan
                )
            } catch {
                errors.append(error.localizedDescription)
            }
        }

        if sessionEnd == nil && !dailyLimits.isActive {
            recentRedirects.removeAll()
        } else {
            pruneRecentRedirects(asOf: observedDate(from: date, wallStart: wallStart))
        }

        applyMonitoringOutcome(
            sessionRedirects: sessionRedirects,
            dailyRedirects: dailyRedirects,
            errors: errors,
            didRecordBlockedAttempt: !recordedDomainsThisScan.isEmpty
        )
    }

    func updateMonitor() {
        updateSessionExpiryTimer()
        guard sessionEnd != nil || dailyLimits.isActive else {
            monitorTask?.cancel()
            monitorTask = nil
            recentRedirects.removeAll()
            return
        }
        guard monitorsBrowsersAutomatically, monitorTask == nil else { return }

        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.monitorBrowsers(at: self.now())
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func observedDate(from date: Date, wallStart: Date) -> Date {
        date.addingTimeInterval(max(0, now().timeIntervalSince(wallStart)))
    }

    private func redirectMatch(
        for hostname: String,
        at date: Date
    ) throws -> (domain: String, destination: URL, isSession: Bool)? {
        if let sessionEnd, sessionEnd > date,
            let matchedRule =
                domains
                .filter({ DomainMatcher.isBlocked(hostname: hostname, by: [$0]) })
                .min(by: { $0.count != $1.count ? $0.count < $1.count : $0 < $1 })
        {
            let destination = try shieldURL(blockEnd: sessionEnd, hostname: hostname, mode: "session")
            return (matchedRule, destination, true)
        }
        if let site = dailyLimits.blockingSite(for: hostname), let reset = dailyLimits.nextReset() {
            let destination = try shieldURL(
                blockEnd: reset,
                hostname: hostname,
                mode: "daily",
                breakMinutesLeft: site.remainingMinutes,
                isBreakBlockedBySession: isBlockedBySession(site.domain, at: date)
            )
            return (site.domain, destination, false)
        }
        return nil
    }

    private func updateSessionExpiryTimer() {
        sessionExpiryTask?.cancel()
        sessionExpiryTask = nil
        guard monitorsBrowsersAutomatically, let end = sessionEnd else { return }

        sessionExpiryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let current = self.now()
                let remaining = end.timeIntervalSince(current)
                if remaining <= 0 {
                    self.completeSessionIfExpired(at: current)
                    return
                }
                try? await Task.sleep(for: .seconds(min(remaining, 1.0)))
            }
        }
    }

    private func shieldURL(
        blockEnd: Date,
        hostname: String,
        mode: String,
        breakMinutesLeft: Int? = nil,
        isBreakBlockedBySession: Bool = false
    ) throws -> URL {
        guard
            let resource = Bundle.main.url(forResource: "blocked", withExtension: "html"),
            var components = URLComponents(url: resource, resolvingAgainstBaseURL: false)
        else {
            throw ShieldPageError()
        }

        let rawEndSeconds = blockEnd.timeIntervalSince1970
        let endSeconds =
            rawEndSeconds.isFinite && rawEndSeconds > 0
            ? (rawEndSeconds < Double(Int.max) ? Int(rawEndSeconds) : Int.max)
            : 0

        var queryItems = [
            URLQueryItem(name: "end", value: String(endSeconds)),
            URLQueryItem(name: "host", value: hostname),
            URLQueryItem(name: "mode", value: mode),
        ]
        if let breakMinutesLeft { queryItems.append(URLQueryItem(name: "left", value: String(breakMinutesLeft))) }
        if isBreakBlockedBySession { queryItems.append(URLQueryItem(name: "session", value: "1")) }

        var fragmentEncoder = URLComponents()
        fragmentEncoder.queryItems = queryItems
        components.percentEncodedFragment = fragmentEncoder.percentEncodedQuery
        guard let url = components.url else { throw ShieldPageError() }
        return url
    }

    private func recordBlockedAttemptIfNew(
        for snapshot: BrowserTabSnapshot,
        domain: String,
        scanDate: Date,
        finishedAt: Date,
        recordedDomainsThisScan: inout Set<String>
    ) {
        let key = RedirectTabKey(browser: snapshot.browser, target: snapshot.target)
        let previous = recentRedirects[key]
        recentRedirects[key] = RecentRedirect(domain: domain, lastSeenAt: finishedAt)

        if let previous, previous.domain == domain {
            let gap = scanDate.timeIntervalSince(previous.lastSeenAt)
            if gap >= 0 && gap <= Self.redirectDeduplicationWindow {
                return
            }
        }
        if recordedDomainsThisScan.insert(domain).inserted {
            recordBlockedAttempt(domain: domain, at: finishedAt)
        }
    }

    private func pruneRecentRedirects(asOf date: Date) {
        guard !recentRedirects.isEmpty else { return }
        recentRedirects = recentRedirects.filter { _, entry in
            let age = date.timeIntervalSince(entry.lastSeenAt)
            return age >= 0 && age <= Self.redirectDeduplicationWindow
        }
    }
}
