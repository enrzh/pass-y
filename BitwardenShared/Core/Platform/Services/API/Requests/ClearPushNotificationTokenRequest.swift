import Networking

// MARK: - ClearPushNotificationTokenRequest

/// Data model for asking the server to forget this device's push notification token.
///
struct ClearPushNotificationTokenRequest: Request {
    typealias Response = EmptyResponse

    // MARK: Properties

    /// The app ID.
    let appId: String

    /// The HTTP method for this request.
    var method: HTTPMethod { .put }

    /// The URL path for this request.
    var path: String { "/devices/identifier/\(appId)/clear-token" }
}
