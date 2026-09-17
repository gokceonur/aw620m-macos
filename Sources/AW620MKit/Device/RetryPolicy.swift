import Foundation

/// How `MouseDevice` waits for replies and retries after silence.
public struct RetryPolicy: Sendable {
    /// Total attempts per packet, including the first.
    public var maxAttempts: Int
    /// Pause before attempt n+1, indexed by n (0-based). The last value repeats.
    public var backoff: [Duration]
    /// How long to wait for a matching reply on each attempt.
    public var replyTimeout: Duration
    /// How often to ask for a status report while attached. Nil disables the timer.
    public var statusRefreshInterval: Duration?
    /// Ask for link state and status as soon as a device attaches.
    public var requestStatusOnAttach: Bool
    /// How often to ask for the RF link state while the mouse is not linked. Nil disables it.
    public var linkPollInterval: Duration?

    public init(maxAttempts: Int, backoff: [Duration], replyTimeout: Duration, statusRefreshInterval: Duration?, requestStatusOnAttach: Bool = true, linkPollInterval: Duration? = nil) {
        precondition(maxAttempts >= 1)
        precondition(!backoff.isEmpty)
        self.maxAttempts = maxAttempts
        self.backoff = backoff
        self.replyTimeout = replyTimeout
        self.statusRefreshInterval = statusRefreshInterval
        self.requestStatusOnAttach = requestStatusOnAttach
        self.linkPollInterval = linkPollInterval
    }

    public func backoff(afterAttempt attempt: Int) -> Duration {
        backoff[min(attempt, backoff.count - 1)]
    }

    public static let `default` = RetryPolicy(
        maxAttempts: 3,
        backoff: [.milliseconds(150), .milliseconds(400), .milliseconds(1000)],
        replyTimeout: .milliseconds(750),
        statusRefreshInterval: .seconds(30),
        linkPollInterval: .seconds(5)
    )

    /// Default timings without any automatic traffic: no query on attach, no timers.
    /// Used by hidprobe so captures contain only what the user asked for.
    public static let passive = RetryPolicy(
        maxAttempts: 3,
        backoff: [.milliseconds(150), .milliseconds(400), .milliseconds(1000)],
        replyTimeout: .milliseconds(750),
        statusRefreshInterval: nil,
        requestStatusOnAttach: false,
        linkPollInterval: nil
    )

    /// Fast timings for unit tests; no automatic status request on attach.
    public static let test = RetryPolicy(
        maxAttempts: 3,
        backoff: [.milliseconds(5)],
        replyTimeout: .milliseconds(20),
        statusRefreshInterval: nil,
        requestStatusOnAttach: false
    )

    /// Test timings with the automatic status request on attach.
    public static let testWithAutoStatus = RetryPolicy(
        maxAttempts: 3,
        backoff: [.milliseconds(5)],
        replyTimeout: .milliseconds(20),
        statusRefreshInterval: nil,
        requestStatusOnAttach: true
    )
}
