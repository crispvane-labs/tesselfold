import AppKit
import Compression
import CryptoKit
import Foundation
import PDFKit

/// Clean-room, App-Sandbox-safe local document text extractor with strict size caps,
/// ZIP-bomb / stored-entry mismatch defenses, XXE / DOCTYPE rejection, and O(n) HTML stripping.
public enum DocumentParser {
    /// Strict size limits to prevent memory exhaustion / DoS from oversized files or ZIP bombs.
    private static let maxPlainTextBytes: Int64 = 10 * 1024 * 1024      // 10 MiB for plain text/HTML/RTF
    private static let maxArchiveFileBytes: Int64 = 80 * 1024 * 1024    // 80 MiB for .docx/.pages/.pdf
    private static let maxUncompressedBytes: Int = 50 * 1024 * 1024     // 50 MiB decompressed ZIP entry cap
    private static let maxExtractedChars: Int = 2_000_000

    public static func parseDocument(at fileURL: URL, workspaceRoot: URL) -> DocumentItem? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }

        let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isPackageKey])
        let isRegular = values?.isRegularFile ?? false
        let isPackage = (values?.isPackage ?? false)
            || ["pages", "rtfd", "key", "numbers"].contains(fileURL.pathExtension.lowercased())
        guard isRegular || isPackage else { return nil }

        let fileSize = Int64(values?.fileSize ?? 0)
        let modDate = values?.contentModificationDate ?? Date()
        let format = DocumentFormat.detect(from: fileURL)

        let extractedText = extractText(from: fileURL, format: format, fileSizeBytes: fileSize)
        let wordCount = extractedText.split { $0.isWhitespace || $0.isNewline }.count
        let tags = extractTags(from: extractedText)
        let wikiLinks = extractWikiLinks(from: extractedText)

        let relativePath = computeSafeRelativePath(fileURL: fileURL, workspaceRoot: workspaceRoot)

        let hashData = Data(extractedText.utf8)
        let digest = SHA256.hash(data: hashData)
        let shaHex = digest.map { String(format: "%02x", $0) }.joined()

        return DocumentItem(
            id: relativePath.lowercased(),
            fileName: fileURL.lastPathComponent,
            relativePath: relativePath,
            format: format,
            fileSizeBytes: fileSize,
            modifiedDate: modDate,
            extractedText: extractedText,
            wordCount: wordCount,
            tags: tags,
            wikiLinks: wikiLinks,
            contentSHA256: shaHex
        )
    }

    /// HIGH-3 fix: Requires trailing slash on workspaceRoot so sibling directories sharing a prefix never match.
    public static func computeSafeRelativePath(fileURL: URL, workspaceRoot: URL) -> String {
        let rootPath = workspaceRoot.resolvingSymlinksInPath().standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")
        let fullPath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path

        if fullPath.hasPrefix(rootPrefix) {
            let rel = String(fullPath.dropFirst(rootPrefix.count))
            let components = rel.split(separator: "/")
            if !components.contains("..") && !rel.isEmpty {
                return rel
            }
        }
        return fileURL.lastPathComponent
    }

    public static func extractText(from url: URL, format: DocumentFormat, fileSizeBytes: Int64 = 0) -> String {
        switch format {
        case .markdown, .plainText:
            guard fileSizeBytes <= maxPlainTextBytes else { return "" }
            return decodeTextSafely(at: url)
        case .richText:
            guard fileSizeBytes <= maxPlainTextBytes else { return "" }
            if let attr = try? NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ) {
                return String(attr.string.prefix(maxExtractedChars))
            }
            return ""
        case .html:
            guard fileSizeBytes <= maxPlainTextBytes,
                  let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return "" }
            return stripHTMLTagsLinear(from: String(decoding: data, as: UTF8.self))
        case .pdf:
            guard fileSizeBytes <= maxArchiveFileBytes else { return "" }
            return extractPDFText(url: url)
        case .wordDocx:
            guard fileSizeBytes <= maxArchiveFileBytes else { return "" }
            return extractDocxText(url: url)
        case .applePages:
            guard fileSizeBytes <= maxArchiveFileBytes else { return "" }
            return extractPagesText(url: url)
        case .other:
            guard fileSizeBytes <= maxPlainTextBytes else { return "" }
            return decodeTextSafely(at: url)
        }
    }

    /// H7 fix: Decodes UTF-8 first; only decodes UTF-16 when a valid UTF-16 BOM is present; falls back safely to ISO Latin-1 without mojibake.
    private static func decodeTextSafely(at url: URL) -> String {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              Int64(data.count) <= maxPlainTextBytes else { return "" }

        if let utf8 = String(data: data, encoding: .utf8) {
            return String(utf8.prefix(maxExtractedChars))
        }
        if data.count >= 2 {
            let b0 = data[0], b1 = data[1]
            if (b0 == 0xFE && b1 == 0xFF) || (b0 == 0xFF && b1 == 0xFE),
               let utf16 = String(data: data, encoding: .utf16) {
                return String(utf16.prefix(maxExtractedChars))
            }
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return String(latin1.prefix(maxExtractedChars))
        }
        return ""
    }

    private static func extractPDFText(url: URL) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        return extractPDFText(document: doc)
    }

    private static func extractPDFText(document: PDFDocument) -> String {
        var pages: [String] = []
        pages.reserveCapacity(document.pageCount)
        var totalChars = 0
        for idx in 0..<document.pageCount {
            if let text = document.page(at: idx)?.string, !text.isEmpty {
                pages.append(text)
                totalChars += text.count
                if totalChars >= maxExtractedChars { break }
            }
        }
        return String(pages.joined(separator: "\n\n").prefix(maxExtractedChars))
    }

    private static func extractDocxText(url: URL) -> String {
        guard let archiveData = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              Int64(archiveData.count) <= maxArchiveFileBytes,
              let xmlData = extractZipEntry(named: "word/document.xml", from: archiveData) else {
            return ""
        }
        let extractor = OOXMLTextExtractor(maxCharacters: maxExtractedChars)
        return extractor.extract(from: xmlData)
    }

    private static func extractPagesText(url: URL) -> String {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            let previewPDF = url.appendingPathComponent("QuickLook/Preview.pdf")
            if let doc = PDFDocument(url: previewPDF) {
                return extractPDFText(document: doc)
            }
            return ""
        }

        guard let archiveData = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              Int64(archiveData.count) <= maxArchiveFileBytes else { return "" }
        if let pdfData = extractZipEntry(named: "QuickLook/Preview.pdf", from: archiveData),
           let doc = PDFDocument(data: pdfData) {
            return extractPDFText(document: doc)
        }
        return ""
    }

    /// H9(d) fix: Linear O(n) single-pass HTML tag/script/style stripper (immune to quadratic regex DoS).
    public static func stripHTMLTagsLinear(from html: String) -> String {
        var result = String()
        result.reserveCapacity(min(html.count, maxExtractedChars))

        let chars = Array(html)
        let n = chars.count
        var i = 0
        var skippingTag: String? = nil

        while i < n && result.count < maxExtractedChars {
            if let endTag = skippingTag {
                if chars[i] == "<", i + 1 < n, chars[i + 1] == "/" {
                    let closeStart = i + 2
                    var j = closeStart
                    while j < n && chars[j].isLetter { j += 1 }
                    let foundName = String(chars[closeStart..<j]).lowercased()
                    if foundName == endTag {
                        while j < n && chars[j] != ">" { j += 1 }
                        i = min(n, j + 1)
                        skippingTag = nil
                        continue
                    }
                }
                i += 1
                continue
            }

            if chars[i] == "<" {
                var j = i + 1
                while j < n && chars[j].isWhitespace { j += 1 }
                let nameStart = j
                while j < n && chars[j].isLetter { j += 1 }
                let tagName = String(chars[nameStart..<j]).lowercased()

                while j < n && chars[j] != ">" { j += 1 }
                if j < n && chars[j] == ">" {
                    i = j + 1
                    if tagName == "script" || tagName == "style" {
                        skippingTag = tagName
                    } else {
                        result.append(" ")
                    }
                } else {
                    // Unclosed '<' at end of file: stop scanning linearly
                    break
                }
            } else {
                result.append(chars[i])
                i += 1
            }
        }

        return result
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .split { $0.isWhitespace || $0.isNewline }
            .joined(separator: " ")
    }

    private static func extractTags(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|[\s(])#([A-Za-z][A-Za-z0-9_\-/]{1,40})"#) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        var results: [String] = []
        for match in regex.matches(in: text, range: nsRange) {
            if let range = Range(match.range(at: 1), in: text) {
                let tag = String(text[range]).lowercased()
                if seen.insert(tag).inserted {
                    results.append(tag)
                }
            }
        }
        return results
    }

    private static func extractWikiLinks(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\[\[([^\[\]\|#]+)(?:[\|#][^\[\]]*)?\]\]"#) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        var results: [String] = []
        for match in regex.matches(in: text, range: nsRange) {
            if let range = Range(match.range(at: 1), in: text) {
                let target = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !target.isEmpty, seen.insert(target.lowercased()).inserted {
                    results.append(target)
                }
            }
        }
        return results
    }

    // MARK: - Hardened Pure-Swift App-Sandbox-Safe ZIP Entry Reader

    public static func extractZipEntry(named targetPath: String, from data: Data) -> Data? {
        guard Int64(data.count) <= maxArchiveFileBytes else { return nil }
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 22 else { return nil }

        let minEOCD = max(0, count - 65557)
        var eocdOffset: Int?
        var idx = count - 22
        while idx >= minEOCD {
            if bytes[idx] == 0x50, bytes[idx + 1] == 0x4b, bytes[idx + 2] == 0x05, bytes[idx + 3] == 0x06 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else { return nil }

        let cdCount = Int(readUInt16(bytes, at: eocd + 10))
        let cdOffset = Int(readUInt32(bytes, at: eocd + 16))
        guard cdOffset >= 0, cdOffset < count else { return nil }

        var cursor = cdOffset
        for _ in 0..<cdCount {
            guard cursor + 46 <= count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4b,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else {
                break
            }

            let gpFlags = readUInt16(bytes, at: cursor + 8)
            let compressionMethod = readUInt16(bytes, at: cursor + 10)
            let compressedSize = Int(readUInt32(bytes, at: cursor + 20))
            let uncompressedSize = Int(readUInt32(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16(bytes, at: cursor + 30))
            let commentLen = Int(readUInt16(bytes, at: cursor + 32))
            let localHeaderOffset = Int(readUInt32(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLen <= count else { break }
            let name = String(bytes: bytes[nameStart..<(nameStart + nameLen)], encoding: .utf8) ?? ""

            // Reject ZIP-slip traversal names or encrypted entries
            let isSafeName = !name.hasPrefix("/") && !name.contains("..") && !name.contains("\\")
            let isEncrypted = (gpFlags & 0x0001) != 0

            if isSafeName && !isEncrypted && name.caseInsensitiveCompare(targetPath) == .orderedSame {
                guard uncompressedSize >= 0, uncompressedSize <= maxUncompressedBytes,
                      compressedSize >= 0, compressedSize <= maxUncompressedBytes else { return nil }
                guard localHeaderOffset + 30 <= count,
                      bytes[localHeaderOffset] == 0x50, bytes[localHeaderOffset + 1] == 0x4b,
                      bytes[localHeaderOffset + 2] == 0x03, bytes[localHeaderOffset + 3] == 0x04 else {
                    return nil
                }

                let localNameLen = Int(readUInt16(bytes, at: localHeaderOffset + 26))
                let localExtraLen = Int(readUInt16(bytes, at: localHeaderOffset + 28))
                let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
                let payloadEnd = payloadStart + compressedSize
                guard payloadStart >= 0, payloadEnd <= count else { return nil }

                if compressionMethod == 0 {
                    // HIGH-1 fix: Stored entries must strictly match compressedSize == uncompressedSize
                    guard compressedSize == uncompressedSize else { return nil }
                    return Data(bytes[payloadStart..<payloadEnd])
                } else if compressionMethod == 8 {
                    // M2 fix: Inflate into maxUncompressedBytes + 1 and reject any entry exceeding declared/cap bounds
                    return inflateRawDeflateStrict(
                        Array(bytes[payloadStart..<payloadEnd]),
                        expectedSize: uncompressedSize
                    )
                }
                return nil
            }

            cursor = nameStart + nameLen + extraLen + commentLen
        }
        return nil
    }

    private static func inflateRawDeflateStrict(_ compressed: [UInt8], expectedSize: Int) -> Data? {
        let cap = min(maxUncompressedBytes, max(expectedSize, 4096))
        let probeSize = min(maxUncompressedBytes + 1, cap + 1)
        var destination = [UInt8](repeating: 0, count: probeSize)
        let decodedCount = compressed.withUnsafeBytes { srcPtr -> Int in
            guard let base = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &destination,
                probeSize,
                base,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard decodedCount > 0, decodedCount <= maxUncompressedBytes else { return nil }
        if expectedSize > 0 && decodedCount != expectedSize {
            return nil
        }
        return Data(destination.prefix(decodedCount))
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
        (UInt32(bytes[offset + 1]) << 8) |
        (UInt32(bytes[offset + 2]) << 16) |
        (UInt32(bytes[offset + 3]) << 24)
    }
}

/// Safe OOXML `word/document.xml` text extractor with external entity resolution disabled
/// and explicit rejection of DOCTYPE / ENTITY declarations and oversized text payloads.
private final class OOXMLTextExtractor: NSObject, XMLParserDelegate {
    private let maxCharacters: Int
    private var output = ""
    private var insideTextNode = false
    private var aborted = false

    init(maxCharacters: Int) {
        self.maxCharacters = maxCharacters
    }

    func extract(from xmlData: Data) -> String {
        // Explicitly reject DOCTYPE / ENTITY declarations before parsing
        if let probe = String(data: xmlData.prefix(4096), encoding: .utf8)?.uppercased(),
           probe.contains("<!DOCTYPE") || probe.contains("<!ENTITY") {
            return ""
        }
        output = ""
        aborted = false
        let parser = XMLParser(data: xmlData)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = self
        guard parser.parse(), !aborted else { return "" }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "w:t" || elementName == "t" {
            insideTextNode = true
        } else if elementName == "w:tab" {
            appendSafe("\t", parser: parser)
        } else if elementName == "w:br" {
            appendSafe("\n", parser: parser)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideTextNode {
            appendSafe(string, parser: parser)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "w:t" || elementName == "t" {
            insideTextNode = false
        } else if elementName == "w:p" || elementName == "p" {
            appendSafe("\n", parser: parser)
        }
    }

    private func appendSafe(_ chunk: String, parser: XMLParser) {
        if output.count + chunk.count > maxCharacters {
            aborted = true
            parser.abortParsing()
            return
        }
        output.append(chunk)
    }
}
