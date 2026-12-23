import Foundation

public enum HelperConstants {
    public static let machServiceName = "com.irontomato.helper"
    public static let helperLabel = "com.irontomato.helper"
    public static let helperVersion = "0.2.0"
    public static let bundleIdentifier = "com.irontomato.app"
    public static let helperInstallPath = "/Library/PrivilegedHelperTools/com.irontomato.helper"
    public static let helperPlistPath = "/Library/LaunchDaemons/com.irontomato.helper.plist"
    public static let stateDirectoryPath = "/Library/Application Support/IronTomato"
}

@objc public protocol HelperXPCProtocol {
    func fetchState(withReply reply: @escaping (Data) -> Void)
    func startWork(_ requestData: Data, withReply reply: @escaping (Data) -> Void)
    func cancelWork(withReply reply: @escaping (Data) -> Void)
}

public enum WireCoding {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }
}
