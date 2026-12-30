import Compression
import CryptoKit
import Foundation
import PDFKit
import AppKit

/// Clean-room, App-Sandbox-safe local document text extractor with ZIP-bomb and XXE defenses.
public enum DocumentParser {
    /// Strict 50 MB decompressed payload cap to prevent ZIP-bomb memory exhaustion.
    private static let maxUncompressedBytes = 50 * 1024 * 1024

    public static func parseDocument(at fileURL: URL, workspaceRoot: URL) -> DocumentItem? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }

        let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
        let fileSize = Int64(values?.fileSize ?? 0)
        let modDate = values?.contentModificationDate ?? Date()
        let format = DocumentFormat.detect(from: fileURL)

        let extractedText = extractText(from: fileURL, format: format)
        let wordCount = extractedText.split { $0.isWhitespace || $0.isNewline }.count
        let tags = extractTags(from: extractedText)
        let wikiLinks = extractWikiLinks(from: extractedText)

        let relativePath: String
        let rootPath = workspaceRoot.standardizedFileURL.path
        let fullPath = fileURL.standardizedFileURL.path
        if fullPath.hasPrefix(rootPath) {
            let trimmed = String(fullPath.dropFirst(rootPath.count))
            relativePath = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        } else {
            relativePath = fileURL.lastPathComponent
        }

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

    public static func extractText(from url: URL, format: DocumentFormat) -> String {
        switch format {
        case .markdown, .plainText:
            return (try? String(contentsOf: url, encoding: .utf8))
                ?? (try? String(contentsOf: url, encoding: .utf16))
                ?? ""
        case .richText:
            if let attr = try? NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ) {
                return attr.string
            }
            return ""
        case .html:
            guard let data = try? Data(contentsOf: url) else { return "" }
            return stripHTMLTags(from: String(decoding: data, as: UTF8.self))
        case .pdf:
            return extractPDFText(url: url)
        case .wordDocx:
            return extractDocxText(url: url)
        case .applePages:
            return extractPagesText(url: url)
        case .other:
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                return text
            }
            return ""
        }
    }

    private static func extractPDFText(url: URL) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        return extractPDFText(document: doc)
    }

    private static func extractPDFText(document: PDFDocument) -> String {
        var pages: [String] = []
        pages.reserveCapacity(document.pageCount)
        for idx in 0..<document.pageCount {
            if let text = document.page(at: idx)?.string, !text.isEmpty {
                pages.append(text)
            }
        }
        return pages.joined(separator: "\n\n")
    }

    private static func extractDocxText(url: URL) -> String {
        guard let archiveData = try? Data(contentsOf: url),
              let xmlData = extractZipEntry(named: "word/document.xml", from: archiveData) else {
            return ""
        }
        let extractor = OOXMLTextExtractor()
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

        // Single-file zipped .pages archive
        guard let archiveData = try? Data(contentsOf: url) else { return "" }
        if let pdfData = extractZipEntry(named: "QuickLook/Preview.pdf", from: archiveData),
           let doc = PDFDocument(data: pdfData) {
            return extractPDFText(document: doc)
        }
        return ""
    }

    private static func stripHTMLTags(from html: String) -> String {
        // Safe offline regex strip (never executes scripts or remote fetches)
        var cleaned = html.replacingOccurrences(
            of: #"(?is)<(script|style)[^>]*>.*?</\1>"#,
            with: " ",
            options: .regularExpression
        )
        cleaned = cleaned.replacingOccurrences(
            of: #"(?s)<[^>]+>"#,
            with: " ",
            options: .regularExpression
        )
        cleaned = cleaned
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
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

    // MARK: - Pure-Swift App-Sandbox-Safe ZIP Entry Reader (ZLIB Deflate + Stored)

    private static func extractZipEntry(named targetPath: String, from data: Data) -> Data? {
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 22 else { return nil }

        // Locate End of Central Directory (EOCD) signature 0x06054b50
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

            if name.caseInsensitiveCompare(targetPath) == .orderedSame {
                guard uncompressedSize >= 0, uncompressedSize <= maxUncompressedBytes else { return nil }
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
                    return Data(bytes[payloadStart..<payloadEnd])
                } else if compressionMethod == 8 {
                    return inflateRawDeflate(
                        Array(bytes[payloadStart..<payloadEnd]),
                        expectedSize: max(uncompressedSize, 4096)
                    )
                }
                return nil
            }

            cursor = nameStart + nameLen + extraLen + commentLen
        }
        return nil
    }

    private static func inflateRawDeflate(_ compressed: [UInt8], expectedSize: Int) -> Data? {
        let bufferSize = min(max(expectedSize, 4096), maxUncompressedBytes)
        var destination = [UInt8](repeating: 0, count: bufferSize)
        let decodedCount = compressed.withUnsafeBytes { srcPtr -> Int in
            guard let base = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &destination,
                bufferSize,
                base,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard decodedCount > 0 else { return nil }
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

/// Safe OOXML `word/document.xml` text extractor with external entity resolution strictly disabled (anti-XXE).
private final class OOXMLTextExtractor: NSObject, XMLParserDelegate {
    private var output = ""
    private var insideTextNode = false

    func extract(from xmlData: Data) -> String {
        output = ""
        let parser = XMLParser(data: xmlData)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = self
        parser.parse()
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
            output.append("\t")
        } else if elementName == "w:br" {
            output.append("\n")
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideTextNode {
            output.append(string)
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
            output.append("\n")
        }
    }
}
