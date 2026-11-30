// BubbleExtras.swift — 小猫弹窗的小功能 (v0.2.57)
//   • ➕：给小猫发图片、文件，或剪贴板里的图片。

import AppKit
import PDFKit
import UniformTypeIdentifiers

/// A menu item that runs a closure.
final class BlockMenuItem: NSMenuItem {
    private let block: () -> Void
    init(_ title: String, on: Bool = false, block: @escaping () -> Void) {
        self.block = block
        super.init(title: L10n.t(title), action: #selector(run), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { block() }
}

enum BubbleAttach {
    static let types: [UTType] = [.image, .pdf, .plainText, .text, .sourceCode, .json, .commaSeparatedText, .xml, .html]

    /// Images become JPEG data; PDFs and text files become text (at most 20,000 characters each).
    static func read(_ urls: [URL]) -> (images: [Data], files: [PendingFile], failed: Int) {
        var imgs: [Data] = [], files: [PendingFile] = [], failed = 0
        for u in urls {
            let type = UTType(filenameExtension: u.pathExtension) ?? .data
            if type.conforms(to: .image) {
                if let d = jpegData(from: u) { imgs.append(d) } else { failed += 1 }
            } else if type.conforms(to: .pdf) {
                let t = PDFDocument(url: u)?.string ?? ""
                if t.isEmpty { failed += 1 } else { files.append(PendingFile(name: u.lastPathComponent, text: String(t.prefix(20000)))) }
            } else if let t = try? String(contentsOf: u, encoding: .utf8) {
                files.append(PendingFile(name: u.lastPathComponent, text: String(t.prefix(20000))))
            } else {
                failed += 1
            }
        }
        return (imgs, files, failed)
    }

    static var pasteboardHasImage: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    static func pasteboardImage() -> Data? {
        guard let img = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage else { return nil }
        var r = CGRect(origin: .zero, size: img.size)
        guard let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil) else { return nil }
        return jpegData(cgImage: cg)
    }
}
