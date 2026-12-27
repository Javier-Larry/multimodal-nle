import EditTools
import Foundation

private struct AgentCompactedToolReceipt: Encodable {
    let compressed = true
    let isOK: Bool
    let timelineVersion: Int
    let tool: String?
    let originalCharacters: Int
    let note: String
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case compressed
        case isOK = "ok"
        case timelineVersion
        case tool
        case originalCharacters
        case note
        case error
    }
}

extension EditAgentSession {
    // Keep the model context usable without making another cloud call.
    //
    // User instructions and the system prompt are never touched. Old tool
    // results become tiny JSON receipts and old assistant prose is clipped;
    // the most recent turn stays complete so the model can finish it.
    // swiftlint:disable:next cyclomatic_complexity
    func compactContextIfNeeded() {
        let budget = configuration.contextCharacterBudget
        guard budget > 0 else { return }
        var total = promptCharacterCount()
        guard total > budget else { return }
        var changed = 0
        var saved = 0
        let lastTool = messages.lastIndex { $0.role == .tool }
        for index in messages.indices where index > 0 {
            if total <= budget { break }
            guard messages[index].role == .tool,
                  index != lastTool,
                  let content = messages[index].content,
                  content.count > 600,
                  let replacement = Self.compactedToolResult(content, name: messages[index].name)
            else {
                continue
            }
            let delta = content.count - replacement.count
            guard delta > 0 else { continue }
            messages[index].content = replacement
            total -= delta
            saved += delta
            changed += 1
        }
        for index in messages.indices where index > 0 && index < messages.count - 2 {
            if total <= budget { break }
            guard messages[index].role == .assistant,
                  let content = messages[index].content,
                  content.count > 600 else {
                continue
            }
            let replacement = Self.compactedProse(content)
            let delta = content.count - replacement.count
            guard delta > 0 else { continue }
            messages[index].content = replacement
            total -= delta
            saved += delta
            changed += 1
        }
        guard changed > 0 else { return }
        contextCompactions += 1
        contextCharactersSaved += saved
    }

    private func promptCharacterCount() -> Int {
        messages.reduce(0) { total, message in
            let callArguments = message.toolCalls.reduce(0) { sum, call in
                let data = try? JSONEncoder().encode(call.arguments)
                return sum + (data?.count ?? 0)
            }
            return total + (message.content?.count ?? 0) + callArguments
        }
    }

    private static func compactedToolResult(
        _ content: String,
        name: String?
    ) -> String? {
        guard let data = content.data(using: .utf8),
              let result = try? JSONDecoder().decode(ToolResult.self, from: data)
        else {
            return nil
        }
        let receipt = AgentCompactedToolReceipt(
            isOK: result.isOK,
            timelineVersion: result.timelineVersion,
            tool: name,
            originalCharacters: content.count,
            note: "Earlier tool result compacted locally. Call get_timeline again if exact details are needed.",
            error: result.error.map { "\($0.code.rawValue): \($0.message)" }
        )
        guard let encoded = try? JSONEncoder().encode(receipt),
              let text = String(data: encoded, encoding: .utf8) else {
            return nil
        }
        return text
    }

    private static func compactedProse(_ text: String) -> String {
        let head = text.prefix(240)
        let tail = text.suffix(120)
        return "\(head)\n… [older assistant text compacted: \(text.count) chars] …\n\(tail)"
    }
}
