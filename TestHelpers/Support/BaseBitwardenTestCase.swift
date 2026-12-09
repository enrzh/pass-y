import ObjectiveC
import XCTest

open class BaseBitwardenTestCase: XCTestCase {
    /// The window being used for testing. Defaults to a new window with the same size as `UIScreen.main.bounds`.
    public var window: UIWindow!

    /// Skips snapshot tests (test name or class name contains "snapshot") when the simulator is not the reference
    /// device the images were recorded on (`SnapshotReferenceDevice`). Everything else runs on any simulator.
    /// `SKIP_SIMULATOR_CHECK_FOR_TESTS=true` runs the snapshot tests anyway (to re-record or to look at the diffs).
    override open func setUpWithError() throws {
        try super.setUpWithError()
        let testName = invocation?.selector.description ?? name
        let isSnapshotTest = "\(Self.self) \(testName)".localizedCaseInsensitiveContains("snapshot")
        if isSnapshotTest {
            // Views with a focused field (PIN, master password, search) raise the software keyboard in the key window
            // while the snapshot is taken: if it is up by then, the page is laid out about 290 pt shorter, and
            // whether it is up depends on the order of the tests (a warm keyboard shows at once). The references
            // were recorded without it, so snapshot tests never give the keyboard a first responder.
            Self.installFirstResponderGate()
            Self.blocksFirstResponder = true
        }
        guard isSnapshotTest, !SnapshotReferenceDevice.isCurrent, !SnapshotReferenceDevice.checkIsDisabled else { return }
        throw XCTSkip(SnapshotReferenceDevice.skipMessage)
    }

    /// Executes any logic that should be applied before each test runs.
    ///
    @MainActor
    override open func setUp() {
        super.setUp()
        window = UIWindow(frame: UIScreen.main.bounds)
        window.layer.speed = 100
        Self.dismissKeyboard()
    }

    /// Whether `becomeFirstResponder` is refused (during snapshot tests, see `setUpWithError`).
    nonisolated(unsafe) static var blocksFirstResponder = false

    /// Exchanges `UIResponder.becomeFirstResponder` once for a version that honours `blocksFirstResponder`.
    static let installFirstResponderGate: () -> Void = {
        if let original = class_getInstanceMethod(UIResponder.self, #selector(UIResponder.becomeFirstResponder)),
           let gated = class_getInstanceMethod(UIResponder.self, #selector(UIResponder.passYGatedBecomeFirstResponder)) {
            method_exchangeImplementations(original, gated)
        }
        return {}
    }()

    /// Resigns the first responder of the whole app. A test that focused a text field (a PIN field, a search bar)
    /// leaves the software keyboard up in the shared key window; it hides asynchronously, and a snapshot taken
    /// meanwhile is laid out about 290 pt shorter (an empty state centered too high), but only in the orders and
    /// loads in which the next test starts before the keyboard is gone.
    @MainActor
    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.endEditing(true) }
        }
    }

    /// Executes any logic that should be applied after each test runs.
    ///
    override open func tearDown() {
        super.tearDown()
        Self.blocksFirstResponder = false
        MainActor.assumeIsolated { Self.dismissKeyboard() }
        window = nil
    }

    /// Asserts that an asynchronous block of code will throw an error. The test will fail if the
    /// block does not throw an error.
    ///
    /// - Note: This method does not rethrow the error thrown by `block`.
    ///
    /// - Parameters:
    ///     - block: The block to be executed. This block is run asynchronously.
    ///     - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///     - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    open func assertAsyncThrows(
        _ block: () async throws -> Void,
        file: StaticString = #file,
        line: UInt = #line,
    ) async {
        do {
            try await block()
            XCTFail("The block did not throw an error.", file: file, line: line)
        } catch {}
    }

    /// Asserts that an asynchronous block of code will throw a specific error. The test will fail
    /// if the block does not throw an error or if the error thrown does not equal the provided error.
    ///
    /// - Note: This method does not rethrow the error thrown by `block`.
    ///
    /// - Parameters:
    ///    - error: The specific error that must be thrown by `block`.
    ///    - block: The block to be executed. This block is run asynchronously.
    ///    - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///    - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    open func assertAsyncThrows<E: Error & Equatable>(
        error: E,
        file: StaticString = #file,
        line: UInt = #line,
        _ block: () async throws -> Void,
    ) async {
        do {
            try await block()
            XCTFail("The block did not throw an error.", file: file, line: line)
        } catch let caughtError as E {
            XCTAssertEqual(caughtError, error, file: file, line: line)
        } catch let caughtError {
            XCTFail(
                "The error caught (\(caughtError)) does not match the type of error provided (\(error)).",
                file: file,
                line: line,
            )
        }
    }

    /// Asserts that an asynchronous block of code does not throw an error. The test will fail
    /// if the block throws an error.
    ///
    /// - Parameters:
    ///    - block: The block to be executed. This block is run asynchronously.
    ///    - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///    - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    open func assertAsyncDoesNotThrow(
        _ block: () async throws -> Void,
        file: StaticString = #file,
        line: UInt = #line,
    ) async {
        do {
            try await block()
        } catch {
            XCTFail("The block threw an error.", file: file, line: line)
        }
    }

    /// Make a `UIViewController` the root view controller in the test window. Allows testing
    /// changes to the navigation stack when they would ordinarily be invisible to the testing
    /// environment.
    ///
    /// - Parameters:
    ///     - viewController: The `UIViewController` to make root view controller.
    ///
    open func setKeyWindowRoot(viewController: UIViewController) {
        window.rootViewController = viewController
        window.makeKeyAndVisible()
    }

    /// One synchronous render pass of a hosted window: lets the run loop turn once, lays the window out and draws
    /// it, so SwiftUI commits and realizes what the window shows (lists, refresh controls).
    ///
    /// A window that is hosted in a test is only rendered when the system's display link fires. In a simulator that is
    /// busy (parallel builds, other simulators), hidden or not frontmost this can take many seconds or not happen at
    /// all, so a test that merely waits for "something appears" can wait for minutes. Tests that need rendered content
    /// call this in their polling loop (`waitForRender`) instead of depending on the display link.
    ///
    /// - Parameter window: The window to render.
    ///
    @MainActor
    public func renderPass(of window: UIWindow) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        window.layoutIfNeeded()
        _ = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.layoutIfNeeded()
    }

    /// Waits for a condition of a hosted window, forcing a render pass of the window before every check (see
    /// `renderPass(of:)`). Fails the test if the condition is not met in time.
    ///
    /// - Parameters:
    ///     - window: The hosted window to render while waiting.
    ///     - timeout: How long to wait before failing.
    ///     - failureMessage: Message to display when the condition fails to be met.
    ///     - condition: Return `true` when the awaited content exists.
    /// - Returns: Whether the condition was met.
    ///
    @MainActor
    @discardableResult
    public func waitForRender(
        of window: UIWindow,
        timeout: TimeInterval = 10.0,
        failureMessage: String = "the hosted window did not render the awaited content within the time limit",
        file: StaticString = #file,
        line: UInt = #line,
        until condition: () -> Bool,
    ) -> Bool {
        let limit = Date(timeIntervalSinceNow: timeout)
        renderPass(of: window)
        while !condition(), limit > Date() {
            renderPass(of: window)
        }
        let met = condition()
        if !met { XCTFail(failureMessage, file: file, line: line) }
        return met
    }

    /// Wait for a condition to be true. The test will fail if the condition isn't met before the
    /// specified timeout.
    ///
    /// - Parameters:
    ///     - condition: Return `true` to continue or `false` to keep waiting.
    ///     - timeout: How long to wait before failing.
    ///     - failureMessage: Message to display when the condition fails to be met.
    ///     - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///     - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    open func waitFor(
        _ condition: () -> Bool,
        timeout: TimeInterval = 10.0,
        failureMessage: String = "waitFor condition wasn't met within the time limit",
        file: StaticString = #file,
        line: UInt = #line,
    ) {
        let start = Date()
        let limit = Date(timeIntervalSinceNow: timeout)

        while !condition(), limit > Date() {
            let next = Date(timeIntervalSinceNow: 0.2)
            RunLoop.current.run(mode: RunLoop.Mode.default, before: next)
        }

        warnIfNeeded(start: start, line: line)

        XCTAssert(condition(), failureMessage, file: file, line: line)
    }

    /// Wait for a condition to be true. The test will fail if the condition isn't met before the
    /// specified timeout.
    ///
    /// - Parameters:
    ///     - condition: An expression that evaluates to `true` to continue or `false` to keep waiting.
    ///     - timeout: How long to wait before failing.
    ///     - failureMessage: Message to display when the condition fails to be met.
    ///     - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///     - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    open func waitFor(
        _ condition: @autoclosure () -> Bool,
        timeout: TimeInterval = 10.0,
        failureMessage: String = "waitFor condition wasn't met within the time limit",
        file: StaticString = #file,
        line: UInt = #line,
    ) {
        waitFor(
            condition,
            timeout: timeout,
            failureMessage: failureMessage,
            file: file,
            line: line,
        )
    }

    /// Wait for a condition asynchronously to be true. The test will fail if the condition isn't met before the
    /// specified timeout.
    ///
    /// - Parameters:
    ///     - condition: Return `true` to continue or `false` to keep waiting.
    ///     - timeout: How long to wait before failing.
    ///     - failureMessage: Message to display when the condition fails to be met.
    ///     - file: The file in which the failure occurred. Defaults to the file name of the test
    ///         case in which the function was called from.
    ///     - line: The line number in which the failure occurred. Defaults to the line number on
    ///         which this function was called from.
    ///
    @MainActor
    open func waitForAsync(
        _ condition: @escaping () -> Bool,
        timeout: TimeInterval = 10.0,
        failureMessage: String = "waitForAsync condition wasn't met within the time limit",
        file: StaticString = #file,
        line: UInt = #line,
    ) async throws {
        let start = Date()
        let limit = Date(timeIntervalSinceNow: timeout)

        while !condition(), limit > Date() {
            try await Task.sleep(nanoseconds: 2 * 100_000_000)
        }

        warnIfNeeded(start: start, line: line)

        XCTAssert(condition(), failureMessage, file: file, line: line)
    }

    /// Warns if `functionName` took more than `afterSeconds` to complete
    /// - Parameters:
    ///   - start: When `waitFor` started
    ///   - afterSeconds: The seconds that have passed since `start` to check against
    ///   - functionName: The function name
    ///   - line: File line were this was originated
    private func warnIfNeeded(
        start: Date,
        afterSeconds: Int = 3,
        functionName: String = #function,
        line: UInt = #line,
    ) {
        // If the condition took more than 3 seconds to satisfy, add a warning to the logs to look into it.
        let elapsed = Date().timeIntervalSince(start)
        if elapsed > 3 {
            let numberFormatter = NumberFormatter()
            numberFormatter.maximumFractionDigits = 3
            numberFormatter.minimumFractionDigits = 3
            numberFormatter.minimumIntegerDigits = 1
            let elapsedString: String = numberFormatter.string(from: NSNumber(value: elapsed)) ?? "nil"
            print("warning: \(name) line \(line) `\(functionName)` took \(elapsedString) seconds")
        }
    }
}

extension UIResponder {
    /// After the exchange this is `becomeFirstResponder`; the call inside reaches the original implementation.
    @objc fileprivate func passYGatedBecomeFirstResponder() -> Bool {
        if BaseBitwardenTestCase.blocksFirstResponder { return false }
        return passYGatedBecomeFirstResponder()
    }
}
