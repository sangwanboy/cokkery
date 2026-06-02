import Testing
import Foundation
@testable import coockery_app

@MainActor
struct TimerServiceTests {

    @Test func startBeginsCountdown() async {
        let svc = TimerService()
        svc.start(seconds: 10)
        #expect(svc.state == .running)
        #expect(svc.totalSeconds == 10)
        #expect(svc.remaining > 9.5 && svc.remaining <= 10)
        svc.stop()
    }

    @Test func pauseHoldsRemaining() async throws {
        let svc = TimerService()
        svc.start(seconds: 5)
        try await Task.sleep(for: .milliseconds(300))
        svc.pause()
        let snapshot = svc.remaining
        #expect(svc.state == .paused)
        try await Task.sleep(for: .milliseconds(500))
        #expect(abs(svc.remaining - snapshot) < 0.05)
        svc.stop()
    }

    @Test func resumeContinuesFromPaused() async throws {
        let svc = TimerService()
        svc.start(seconds: 5)
        try await Task.sleep(for: .milliseconds(300))
        svc.pause()
        let paused = svc.remaining
        try await Task.sleep(for: .milliseconds(400))
        svc.resume()
        // Wait long enough for the 200ms display-timer tick to fire and update remaining.
        try await Task.sleep(for: .milliseconds(500))
        #expect(svc.state == .running)
        #expect(svc.remaining < paused - 0.2)
        svc.stop()
    }

    @Test func extendIncreasesRemaining() {
        let svc = TimerService()
        svc.start(seconds: 5)
        let before = svc.remaining
        svc.extendBy(seconds: 10)
        #expect(svc.remaining > before + 9)
        svc.stop()
    }

    @Test func resetReturnsToTotal() {
        let svc = TimerService()
        svc.start(seconds: 5)
        svc.pause()
        svc.reset()
        #expect(svc.state == .idle)
        #expect(svc.remaining == 5)
    }

    @Test func onFinishFiresOnce() async throws {
        let svc = TimerService()
        var count = 0
        svc.onFinish = { count += 1 }
        svc.start(seconds: 0)
        // Allow tick to detect finish.
        try await Task.sleep(for: .milliseconds(400))
        #expect(svc.state == .finished)
        #expect(count == 1)
    }

    @Test func formatProducesMSS() {
        #expect(TimerService.format(0) == "0:00")
        #expect(TimerService.format(59) == "0:59")
        #expect(TimerService.format(60) == "1:00")
        #expect(TimerService.format(125) == "2:05")
        #expect(TimerService.format(599) == "9:59")
    }
}
