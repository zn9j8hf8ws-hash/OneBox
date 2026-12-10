import Foundation

/// Finder 扩展发给主程序的一条请求。
struct BridgeRequest: Codable {
    var id: String = UUID().uuidString
    var action: String
    var type: String?
    var directory: String?
    var items: [String]?
    var text: String?
}

/// 扩展与主程序之间的投递通道。
///
/// 走分布式通知：扩展是沙盒进程，写不了容器外的文件，也读不了别人的容器，
/// 但分布式通知是沙盒允许的跨进程通道。同一条请求还会用 onebox:// URL 兜底发一次，
/// 主程序按 id 去重，两条路任意一条通就能执行。
enum BridgeChannel {
    static let notificationName = "com.liu.onebox.finderRequest"
    static let ackName = "com.liu.onebox.finderAck"

    static func submit(_ request: BridgeRequest) {
        var payload: [AnyHashable: Any] = [
            "id": request.id,
            "action": request.action
        ]
        if let type = request.type { payload["type"] = type }
        if let directory = request.directory { payload["directory"] = directory }
        if let items = request.items { payload["items"] = items }
        if let text = request.text { payload["text"] = text }

        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(notificationName),
            object: nil,
            userInfo: payload,
            deliverImmediately: true
        )
    }

    /// 主程序处理完回执，扩展据此取消「没响应」的提示。
    static func acknowledge(_ id: String) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(ackName),
            object: nil,
            userInfo: ["id": id],
            deliverImmediately: true
        )
    }

    static func request(from userInfo: [AnyHashable: Any]?) -> BridgeRequest? {
        guard let userInfo,
              let action = userInfo["action"] as? String, !action.isEmpty else { return nil }
        return BridgeRequest(
            id: (userInfo["id"] as? String) ?? UUID().uuidString,
            action: action,
            type: userInfo["type"] as? String,
            directory: userInfo["directory"] as? String,
            items: userInfo["items"] as? [String],
            text: userInfo["text"] as? String
        )
    }

    static func url(for request: BridgeRequest) -> URL? {
        var components = URLComponents()
        components.scheme = "onebox"
        components.host = request.action
        var items: [URLQueryItem] = [URLQueryItem(name: "id", value: request.id)]
        if let type = request.type { items.append(URLQueryItem(name: "type", value: type)) }
        if let directory = request.directory { items.append(URLQueryItem(name: "dir", value: directory)) }
        if let text = request.text { items.append(URLQueryItem(name: "text", value: text)) }
        for item in request.items ?? [] {
            items.append(URLQueryItem(name: "item", value: item))
        }
        components.queryItems = items
        return components.url
    }
}
