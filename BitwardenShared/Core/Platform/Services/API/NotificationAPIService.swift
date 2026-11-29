import Networking

/// A protocol for an API service used to make notification requests.
///
protocol NotificationAPIService {
    /// Performs an API request to remove this device's push notification token from the backend.
    ///
    /// - Parameter appId: The app ID.
    ///
    func clearPushNotificationToken(for appId: String) async throws

    /// Performs an API request to save the push notification token to the backend.
    ///
    /// - Parameters:
    ///   - appId: The app ID.
    ///   - token: The push notification received from successfully registering for push notifications.
    ///
    func savePushNotificationToken(for appId: String, token: String) async throws
}

extension APIService: NotificationAPIService {
    func clearPushNotificationToken(for appId: String) async throws {
        _ = try await apiService.send(ClearPushNotificationTokenRequest(appId: appId))
    }

    func savePushNotificationToken(for appId: String, token: String) async throws {
        _ = try await apiService.send(PushNotificationTokenRequest(appId: appId, requestBody: .init(pushToken: token)))
    }
}
