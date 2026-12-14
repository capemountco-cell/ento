import Foundation
import EntoCore

/// Client for the `ento-api` edge function. No keys ship in the app: each
/// install authenticates with its own random device id and secret.
enum API {
    static let endpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/ento-api")!

    struct Failure: LocalizedError {
        var status: Int
        var code: String
        var message: String
        var errorDescription: String? { message }
    }

    struct TeamInfo: Decodable { var id: String; var name: String; var code: String }
    struct Me: Decodable { var id: String; var role: String; var name: String }
    struct MemberDTO: Decodable {
        var id: String; var name: String; var role: String; var joinedAt: Double; var removed: Bool
        var member: Member {
            Member(id: id, name: name, role: Role(rawValue: role) ?? .viewer,
                   joinedAt: Date(timeIntervalSince1970: joinedAt / 1000), removed: removed)
        }
    }
    struct TeamResponse: Decodable { var team: TeamInfo; var me: Me; var members: [MemberDTO] }
    struct SyncResponse: Decodable {
        var records: [SyncRecord]; var cursor: Int; var hasMore: Bool; var rejected: Int
        var team: TeamInfo; var me: Me; var members: [MemberDTO]
    }
    struct URLResponseBody: Decodable { var url: String }
    struct LeftResponse: Decodable { var left: Bool }
    struct WaitResponse: Decodable { var changed: Bool }
    struct PairStart: Decodable { var pairingId: String; var token: String; var expiresIn: Double }
    struct PairStatus: Decodable {
        var status: String; var team: TeamInfo?; var me: Me?; var members: [MemberDTO]?
    }
    struct PairApproved: Decodable { var linked: Bool; var deviceName: String }
    private struct ErrorBody: Decodable { var error: String; var message: String? }

    static func call<T: Decodable>(_ body: [String: Any], as type: T.Type = T.self, timeout: TimeInterval = 30) async throws -> T {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let parsed = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw Failure(status: status, code: parsed?.error ?? "http_\(status)",
                          message: parsed?.message ?? "The server returned an error (\(status)).")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func upload(_ data: Data, to url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 60
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (body, response) = try await URLSession.shared.upload(for: request, from: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Failure(status: status, code: "upload_failed",
                          message: String(data: body, encoding: .utf8) ?? "Photo upload failed.")
        }
    }

    static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Failure(status: status, code: "download_failed", message: "Photo download failed.")
        }
        return data
    }
}
