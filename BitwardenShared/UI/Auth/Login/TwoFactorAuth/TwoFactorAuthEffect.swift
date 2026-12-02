// MARK: - TwoFactorAuthEffect

/// Effects that can be processed by a `TwoFactorAuthProcessor`.
enum TwoFactorAuthEffect: Equatable {
    /// The two factor auth view appeared.
    case appeared

    /// Attempts to authenticate via Duo.
    case beginDuoAuth

    /// Attempts to authenticate via WebAuthn.
    case beginWebAuthn

    /// The continue button was tapped.
    case continueTapped

    /// The app received a DUO 2FA token.
    case receivedDuoToken(String)

    /// The resend email button was tapped.
    case resendEmailTapped
}
