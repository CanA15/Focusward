import Foundation

/// Runs each browser scan independently and skips in-flight browsers so a slow reply or prompt never stalls the rest.
actor BrowserScanCoordinator {
    typealias SingleBrowserScan = @Sendable () async throws -> [BrowserTabSnapshot]
    private typealias Outcome = (tabs: [BrowserTabSnapshot], error: String?)

    private struct Waiter {
        var remaining: Set<SupportedBrowser>
        let continuation: CheckedContinuation<Void, Never>
        let timer: Task<Void, Never>
    }

    private let scanners: [SupportedBrowser: SingleBrowserScan]
    private let waitForBudget: @Sendable () async -> Void
    private var inFlight: Set<SupportedBrowser> = []
    private var completed: [SupportedBrowser: Outcome] = [:]
    private var lastErrors: [SupportedBrowser: String] = [:]
    private var waiters: [Int: Waiter] = [:]
    private var nextWaiterID = 0

    init(
        waitForBudget: @escaping @Sendable () async -> Void = { try? await Task.sleep(for: .milliseconds(250)) },
        scanners: [SupportedBrowser: SingleBrowserScan]
    ) {
        self.waitForBudget = waitForBudget
        self.scanners = scanners
    }

    func isBusy(_ browser: SupportedBrowser) -> Bool {
        inFlight.contains(browser)
    }

    func scan() async -> BrowserScanResult {
        var started: Set<SupportedBrowser> = []
        var collected: [SupportedBrowser: Outcome] = [:]

        for browser in SupportedBrowser.allCases {
            if let ready = completed.removeValue(forKey: browser) {
                collected[browser] = ready
                continue
            }
            guard !inFlight.contains(browser), let scanner = scanners[browser] else { continue }
            inFlight.insert(browser)
            started.insert(browser)
            Task { [weak self] in
                let outcome: Outcome
                do {
                    outcome = (try await scanner(), nil)
                } catch {
                    outcome = ([], error.localizedDescription)
                }
                await self?.finish(browser: browser, outcome: outcome)
            }
        }

        if !started.isEmpty {
            await waitForBrowsers(started)
            for browser in started {
                if let ready = completed.removeValue(forKey: browser) {
                    collected[browser] = ready
                }
            }
        }

        var tabs: [BrowserTabSnapshot] = []
        var errors: [String] = []
        for browser in SupportedBrowser.allCases {
            if let outcome = collected[browser] {
                tabs.append(contentsOf: outcome.tabs)
                if let error = outcome.error { errors.append(error) }
            } else if let priorError = lastErrors[browser] {
                errors.append(priorError)
            }
        }
        return BrowserScanResult(tabs: tabs, errors: errors)
    }

    private func waitForBrowsers(_ browsers: Set<SupportedBrowser>) async {
        let id = nextWaiterID
        nextWaiterID &+= 1
        let budgetWait = waitForBudget
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let remaining = browsers.filter { inFlight.contains($0) }
                if remaining.isEmpty || Task.isCancelled {
                    continuation.resume()
                    return
                }
                let timer = Task { [weak self] in
                    await budgetWait()
                    guard !Task.isCancelled else { return }
                    await self?.resumeWaiter(id: id)
                }
                waiters[id] = Waiter(remaining: remaining, continuation: continuation, timer: timer)
            }
        } onCancel: {
            Task { [weak self] in await self?.resumeWaiter(id: id) }
        }
    }

    private func resumeWaiter(id: Int) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.timer.cancel()
        waiter.continuation.resume()
    }

    private func finish(browser: SupportedBrowser, outcome: Outcome) {
        inFlight.remove(browser)
        completed[browser] = outcome
        lastErrors[browser] = outcome.error
        for id in Array(waiters.keys) {
            guard var waiter = waiters[id] else { continue }
            waiter.remaining.remove(browser)
            if waiter.remaining.isEmpty {
                waiters.removeValue(forKey: id)
                waiter.timer.cancel()
                waiter.continuation.resume()
            } else {
                waiters[id] = waiter
            }
        }
    }
}
