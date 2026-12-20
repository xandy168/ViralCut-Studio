import Foundation

public struct EditsMCPTool: Identifiable, Codable, Sendable, Hashable {
    public let name: String
    public let description: String?

    public var id: String { name }

    public init(name: String, description: String?) {
        self.name = name
        self.description = description
    }
}

public struct EditsMCPConnectionConfig: Codable, Sendable, Hashable {
    public var endpointURLString: String
    public var autoRefreshToolsAfterCall: Bool

    public static let defaultEndpoint = "http://127.0.0.1:19501/mcp"

    public init(
        endpointURLString: String = Self.defaultEndpoint,
        autoRefreshToolsAfterCall: Bool = true
    ) {
        self.endpointURLString = endpointURLString
        self.autoRefreshToolsAfterCall = autoRefreshToolsAfterCall
    }

    public var endpointURL: URL? {
        URL(string: endpointURLString)
    }
}

public struct EditsPackageManifest: Codable, Sendable {
    public let projectName: String
    public let createdAt: Date
    public let clips: [String]
    public let captionFile: String?
    public let notes: String
}

public struct EditsConnectionSnapshot: Sendable, Hashable {
    public let isConnected: Bool
    public let serverName: String?
    public let toolCount: Int
    public let statusMessage: String

    public init(isConnected: Bool, serverName: String? = nil, toolCount: Int = 0, statusMessage: String) {
        self.isConnected = isConnected
        self.serverName = serverName
        self.toolCount = toolCount
        self.statusMessage = statusMessage
    }
}
