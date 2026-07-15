import Foundation

/// The token-endpoint response (snake_case keys).
struct Tokens: Codable, Equatable {
    let accessToken: String
    let tokenType: String?
    let expiresIn: Int?
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }

    static func decode(_ data: Data) throws -> Tokens {
        try JSONDecoder().decode(Tokens.self, from: data)
    }
}
