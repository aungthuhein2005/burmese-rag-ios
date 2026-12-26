import BurmeseRAGCore
import Foundation
import PDFKit
import UniformTypeIdentifiers

enum TextLoader {
    static let types: [UTType] = [.plainText, .pdf, .html] + [UTType(filenameExtension: "md")].compactMap { $0 }

    static func load(_ url: URL) -> String? {
        if url.pathExtension.lowercased() == "pdf" {
            guard let raw = PDFDocument(url: url)?.string else { return nil }
            return TextRepair.repairExtractedText(raw)
        }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        else { return nil }
        guard ["html", "htm"].contains(url.pathExtension.lowercased()) else { return text }
        return text
            .replacingOccurrences(of: "(?is)<(script|style).*?</\\1>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)<br\\s*/?>|</p>|</div>|</h\\d>|</li>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    }
}
