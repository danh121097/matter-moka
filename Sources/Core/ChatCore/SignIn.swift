import ChatBridge

/// Finding a server and signing in. Neither the password nor the code is kept.
public enum SignIn {
    public struct Refusal: Error, Equatable {
        public let message: String
    }

    public static func check(_ address: String) async throws(Refusal) -> ServerInfo {
        do {
            return try await checkServer(address: address)
        } catch BridgeError.Told(let message) {
            throw Refusal(message: message)
        } catch {
            throw Refusal(message: "The server could not be checked. Try again.")
        }
    }

    public static func enter(_ server: ServerInfo, login: String, password: String, code: String) async -> SignInAnswer {
        await signIn(url: server.url, login: login, password: password, code: code)
    }

    /// `nil` for a text that is no saved session.
    public static func info(of account: String) -> AccountInfo? { accountInfo(account: account) }
}
