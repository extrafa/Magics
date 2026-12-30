//
//  TimeControlViewModelTests.swift
//  MagicTricksTests
//

import CoreMotion
import XCTest
@testable import MagicTricks

@MainActor
final class TimeControlViewModelTests: XCTestCase {

    func test_formattedTime_beforeAnyRun_isZero() {
        let viewModel = makeViewModel().viewModel

        XCTAssertEqual(viewModel.formattedTime, "00:00.00")
    }

    func test_stop_afterElapsedTime_formatsSecondsAndHundredths() {
        let (viewModel, clock, _) = makeViewModel()

        viewModel.handlePrimaryAction()
        clock.advance(by: 45.435)
        viewModel.handlePrimaryAction()

        XCTAssertEqual(viewModel.formattedTime, "00:45.43")
        XCTAssertFalse(viewModel.isRunning)
    }

    func test_stop_transmitsSecondsAndHundredthsOfTheStoppedTime() async {
        let (viewModel, clock, transmitter) = makeViewModel()

        viewModel.handlePrimaryAction()
        clock.advance(by: 5.435)
        viewModel.handlePrimaryAction()
        await waitUntil { transmitter.transmitted != nil }

        XCTAssertEqual(transmitter.transmitted?.second, 5)
        XCTAssertEqual(transmitter.transmitted?.hundredths, 43)
    }

    func test_runningPastAMinute_stopsItselfAtFiftyNineNinetyNineAndTransmitsIt() async {
        let (viewModel, clock, transmitter) = makeViewModel()

        viewModel.handlePrimaryAction()
        clock.advance(by: 75)
        await waitUntil { !viewModel.isRunning }
        await waitUntil { transmitter.transmitted != nil }

        XCTAssertEqual(viewModel.formattedTime, "00:59.99")
        XCTAssertEqual(transmitter.transmitted?.second, 59)
        XCTAssertEqual(transmitter.transmitted?.hundredths, 99)
    }

    func test_afterTheLimit_startStaysOffUntilReset() async {
        let (viewModel, clock, _) = makeViewModel()
        viewModel.handlePrimaryAction()
        clock.advance(by: 75)
        await waitUntil { !viewModel.isRunning }
        await waitUntil { !viewModel.isTransmitting }

        XCTAssertTrue(viewModel.hasReachedLimit)
        XCTAssertFalse(viewModel.canUsePrimaryAction)
        viewModel.handlePrimaryAction()
        XCTAssertFalse(viewModel.isRunning)

        viewModel.reset()

        XCTAssertFalse(viewModel.hasReachedLimit)
        XCTAssertTrue(viewModel.canUsePrimaryAction)
    }

    func test_stoppingBeforeTheLimit_keepsStartAvailable() {
        let (viewModel, clock, _) = makeViewModel()
        viewModel.handlePrimaryAction()
        clock.advance(by: 59.5)
        viewModel.handlePrimaryAction()

        XCTAssertFalse(viewModel.hasReachedLimit)
    }

    func test_reset_afterStop_clearsTheTimeAndDisablesReset() {
        let (viewModel, clock, _) = makeViewModel()
        viewModel.handlePrimaryAction()
        clock.advance(by: 3.215)
        viewModel.handlePrimaryAction()
        XCTAssertTrue(viewModel.canReset)

        viewModel.reset()

        XCTAssertEqual(viewModel.formattedTime, "00:00.00")
        XCTAssertFalse(viewModel.canReset)
    }

    func test_handleSceneBecameActive_restartsHapticEngine() {
        let engine = MockHapticEngine()
        let viewModel = TimeControlViewModel(signalTransmitter: MockSignalTransmitter(), hapticEngineManager: engine)

        viewModel.handleSceneBecameActive()

        XCTAssertEqual(engine.restartCount, 1)
    }

    // MARK: - Transmission phases

    func test_canUsePrimaryAction_whileSignalIsPlaying_isFalseAndIgnoresTaps() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount

        transmitter.emit(.playingSeconds)

        XCTAssertFalse(viewModel.canUsePrimaryAction)
        viewModel.handlePrimaryAction()
        XCTAssertFalse(viewModel.isRunning)
        XCTAssertEqual(transmitter.cancelCount, cancelsBefore)
    }

    func test_canUsePrimaryAction_whileWaitingForStartTrigger_isTrue() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()

        transmitter.emit(.waitingForStartTrigger)

        XCTAssertTrue(viewModel.canUsePrimaryAction)
    }

    func test_primaryAction_whileWaitingForStartTrigger_cancelsTransmissionAndRestartsTimer() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount
        transmitter.emit(.waitingForStartTrigger)

        viewModel.handlePrimaryAction()

        XCTAssertEqual(transmitter.cancelCount, cancelsBefore + 1)
        XCTAssertFalse(viewModel.isTransmitting)
        XCTAssertTrue(viewModel.isRunning)
    }

    func test_primaryAction_whileWaitingForHundredthsTrigger_cancelsTransmissionAndRestartsTimer() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount
        transmitter.emit(.waitingForHundredthsTrigger)

        XCTAssertTrue(viewModel.canUsePrimaryAction)
        viewModel.handlePrimaryAction()

        XCTAssertEqual(transmitter.cancelCount, cancelsBefore + 1)
        XCTAssertFalse(viewModel.isTransmitting)
        XCTAssertTrue(viewModel.isRunning)
    }

    func test_reset_whileWaitingForFaceDown_cancelsThePendingSignalAndClearsTheTime() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount
        transmitter.emit(.waitingForStartTrigger)

        XCTAssertTrue(viewModel.canReset)
        viewModel.reset()

        XCTAssertEqual(transmitter.cancelCount, cancelsBefore + 1)
        XCTAssertFalse(viewModel.isTransmitting)
        XCTAssertEqual(viewModel.formattedTime, "00:00.00")
    }

    func test_reset_whileSignalIsPlaying_clearsTheTimeButKeepsTheSignal() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount
        transmitter.emit(.playingSeconds)

        viewModel.reset()

        XCTAssertEqual(transmitter.cancelCount, cancelsBefore)
        XCTAssertTrue(viewModel.isTransmitting)
        XCTAssertEqual(viewModel.formattedTime, "00:00.00")
    }

    func test_canUsePrimaryAction_whileWaitingBetweenValues_isFalse() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()

        transmitter.emit(.waitingBetweenValues)

        XCTAssertFalse(viewModel.canUsePrimaryAction)
    }

    func test_transmissionFinishing_clearsTransmittingState() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        transmitter.emit(.playingHundredths)

        transmitter.finish()
        await waitUntil { !viewModel.isTransmitting }

        XCTAssertTrue(viewModel.canUsePrimaryAction)
    }

    func test_onDisappear_duringTransmission_cancelsItAndStopsRunning() async {
        let (viewModel, transmitter) = await makeViewModelTransmitting()
        let cancelsBefore = transmitter.cancelCount
        transmitter.emit(.playingSeconds)

        viewModel.onDisappear()

        XCTAssertEqual(transmitter.cancelCount, cancelsBefore + 1)
        XCTAssertFalse(viewModel.isTransmitting)
        XCTAssertFalse(viewModel.isRunning)
    }

    // MARK: - Helpers

    private func makeViewModel() -> (viewModel: TimeControlViewModel, clock: FakeClock, transmitter: MockSignalTransmitter) {
        let clock = FakeClock()
        let transmitter = MockSignalTransmitter()
        let viewModel = TimeControlViewModel(
            signalTransmitter: transmitter,
            hapticEngineManager: MockHapticEngine(),
            now: { clock.now }
        )
        return (viewModel, clock, transmitter)
    }

    // Runs the timer, stops it, and returns once the (suspended) transmission has actually begun.
    // transmit() cancels any previous transmission first, so cancelCount is already 1 here; assert on deltas.
    private func makeViewModelTransmitting() async -> (TimeControlViewModel, ControllableTransmitter) {
        let clock = FakeClock()
        let transmitter = ControllableTransmitter()
        let viewModel = TimeControlViewModel(
            signalTransmitter: transmitter,
            hapticEngineManager: MockHapticEngine(),
            now: { clock.now }
        )
        viewModel.handlePrimaryAction()
        clock.advance(by: 12.345)
        viewModel.handlePrimaryAction()
        await waitUntil { viewModel.isTransmitting && transmitter.isTransmitting }
        return (viewModel, transmitter)
    }

    // Waits for a state change driven by a Task inside the view model, failing on timeout.
    private func waitUntil(
        timeout: TimeInterval = 2,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out waiting for condition", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }
}

private final class FakeClock {
    private(set) var now = Date(timeIntervalSince1970: 1_000)

    func advance(by interval: TimeInterval) {
        now = now.addingTimeInterval(interval)
    }
}

@MainActor
private final class MockSignalTransmitter: TimeControlSignalTransmitting {
    var transmitted: (second: Int, hundredths: Int)?

    func transmit(
        second: Int,
        hundredths: Int,
        onPhaseChange: @escaping (TimeControlTransmissionPhase) -> Void
    ) async {
        transmitted = (second, hundredths)
    }

    func cancel() {}
}

@MainActor
private final class MockHapticEngine: HapticEngineManaging {
    var restartCount = 0

    func restartEngineIfNeeded() {
        restartCount += 1
    }
}

@MainActor
private final class ControllableTransmitter: TimeControlSignalTransmitting {
    private(set) var cancelCount = 0
    private var onPhaseChange: ((TimeControlTransmissionPhase) -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    var isTransmitting: Bool { continuation != nil }

    func transmit(
        second: Int,
        hundredths: Int,
        onPhaseChange: @escaping (TimeControlTransmissionPhase) -> Void
    ) async {
        self.onPhaseChange = onPhaseChange
        await withCheckedContinuation { continuation = $0 }
    }

    func emit(_ phase: TimeControlTransmissionPhase) {
        onPhaseChange?(phase)
    }

    func finish() {
        continuation?.resume()
        continuation = nil
    }

    func cancel() {
        cancelCount += 1
        finish()
    }
}

// A motion manager that has an accelerometer but never reports a face-down hold.
private final class SilentMotionManager: CMMotionManager {
    private(set) var stopCount = 0
    override var isAccelerometerAvailable: Bool { true }
    override func startAccelerometerUpdates(to queue: OperationQueue, withHandler handler: @escaping CMAccelerometerHandler) {}
    override func stopAccelerometerUpdates() { stopCount += 1 }
}

@MainActor
final class PhoneTiltGestureManagerTests: XCTestCase {

    func test_waitWithTimeout_whenThePhoneIsNeverTurned_givesUpAfterTheTimeout() async {
        let motion = SilentMotionManager()
        let manager = PhoneTiltGestureManager(preferences: AppPreferences(store: MockPreferenceStore()), motionManager: motion)

        let result = await manager.waitForScreenDownGesture(timeout: 0.2)

        XCTAssertEqual(result, .timedOut)
        XCTAssertGreaterThanOrEqual(motion.stopCount, 1, "the sensor is stopped when the wait ends")
    }

    func test_waitWithTimeout_whenCancelled_reportsCancelledNotTimedOut() async {
        let manager = PhoneTiltGestureManager(
            preferences: AppPreferences(store: MockPreferenceStore()),
            motionManager: SilentMotionManager()
        )

        let task = Task { await manager.waitForScreenDownGesture(timeout: 30) }
        try? await Task.sleep(seconds: 0.1)
        task.cancel()
        let result = await task.value

        XCTAssertEqual(result, .cancelled)
    }

    func test_aCancelledOldWait_doesNotStopANewerOne() async {
        let manager = PhoneTiltGestureManager(
            preferences: AppPreferences(store: MockPreferenceStore()),
            motionManager: SilentMotionManager()
        )
        let old = Task { await manager.waitForScreenDownGesture() }
        try? await Task.sleep(seconds: 0.1)
        let newer = Task { await manager.waitForScreenDownGesture(timeout: 0.4) }
        try? await Task.sleep(seconds: 0.1)

        old.cancel()
        _ = await old.value
        let result = await newer.value

        XCTAssertEqual(result, .timedOut, "the newer wait kept waiting until its own timeout")
    }
}
