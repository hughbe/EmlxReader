//
//  EmlxFile.swift
//  EmlxReader
//

import Foundation
import MimeReader

/// A message from Apple Mail's mail folders: an .emlx or .partial.emlx file.
///
/// The file has the message's length in bytes on its first line, then the message, then an XML property list with Mail's
/// flags and dates for it. Apple doesn't document the format.
///
/// In a .partial.emlx file, Mail has taken the attachments out of the message. Each one's part keeps its header fields,
/// with an `X-Apple-Content-Length` field added, and has an empty body. The file is in `Attachments/<id>/<part>/` next to
/// the `Messages` folder, where `<id>` is the number in the .emlx file's name and `<part>` is the part's number in the
/// message, such as `2` or `1.2`. ``init(contentsOf:)`` puts the attachments back.
public struct EmlxFile: Sendable {
    /// The message, as RFC 5322 data. For a .partial.emlx file read with ``init(contentsOf:)``, the attachments that were
    /// found are back in it.
    public let message: Data
    /// Mail's flags for the message.
    public let flags: EmlxFlags
    /// When Mail received the message, from `date-received`.
    public let dateReceived: Date?
    /// When the message was last read in Mail, from `date-last-viewed`.
    public let dateLastViewed: Date?
    /// The property list after the message, as written. Empty if there is none.
    public let propertyList: Data
    /// The numbers of the parts that Mail took out of the message and that weren't put back, such as "2".
    public let missingAttachments: [String]

    /// Whether Mail took attachments out of the message and some couldn't be put back.
    public var isMissingAttachments: Bool {
        return !missingAttachments.isEmpty
    }

    /// Reads an .emlx file's data. The attachments of a .partial.emlx file aren't put back, so they are listed in
    /// ``missingAttachments``. Throws if the data doesn't start with a length line followed by that many bytes.
    public init(data: Data) throws {
        let (message, propertyList) = try EmlxFile.split(data)
        try self.init(message: message, propertyList: propertyList, attachmentsDirectory: nil)
    }

    /// Reads an .emlx file. For a .partial.emlx file, the attachments are read from the `Attachments` folder next to the
    /// file's `Messages` folder and put back in the message.
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let (message, propertyList) = try EmlxFile.split(data)
        // "1234.partial.emlx" is in Messages/, and its attachments are in ../Attachments/1234/.
        let id = url.lastPathComponent.prefix { $0 != "." }
        let directory = url.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Attachments", isDirectory: true)
            .appendingPathComponent(String(id), isDirectory: true)
        try self.init(message: message, propertyList: propertyList, attachmentsDirectory: directory)
    }

    private init(message: Data, propertyList: Data, attachmentsDirectory: URL?) throws {
        let (completed, missing) = EmlxFile.putBackAttachments(message, from: attachmentsDirectory)
        self.message = completed
        missingAttachments = missing
        self.propertyList = propertyList

        let dictionary = propertyList.isEmpty
            ? nil
            : (try? PropertyListSerialization.propertyList(from: propertyList, format: nil)) as? [String: Any]
        flags = EmlxFlags(rawValue: EmlxFile.unsigned(dictionary?["flags"]) ?? 0)
        dateReceived = EmlxFile.date(dictionary?["date-received"])
        dateLastViewed = EmlxFile.date(dictionary?["date-last-viewed"])
    }

    private static func date(_ value: Any?) -> Date? {
        if let date = value as? Date {
            return date
        }
        return number(value).map { Date(timeIntervalSince1970: $0) }
    }

    /// A whole number in the property list.
    private static func unsigned(_ value: Any?) -> UInt64? {
        switch value {
        case let value as Int: return UInt64(bitPattern: Int64(value))
        case let value as Int64: return UInt64(bitPattern: value)
        case let value as UInt64: return value
        case let value as NSNumber: return value.uint64Value
        default: return nil
        }
    }

    /// A number in the property list. Foundation on Linux gives Swift numbers where Apple platforms give NSNumber.
    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let value as Int: return Double(value)
        case let value as Int64: return Double(value)
        case let value as UInt64: return Double(value)
        case let value as Double: return value
        case let value as NSNumber: return value.doubleValue
        default: return nil
        }
    }

    /// Whether data starts like an .emlx file: a line of digits, perhaps padded with spaces, under 32 bytes long.
    public static func looksLikeEmlx(_ data: Data) -> Bool {
        let start = data.prefix(32)
        guard let newline = start.firstIndex(of: 0x0A) else {
            return false
        }
        let line = start[start.startIndex..<newline]
        return line.contains { (0x30...0x39).contains($0) } && line.allSatisfy { (0x30...0x39).contains($0) || $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
    }

    /// The message and the property list after it.
    static func split(_ data: Data) throws -> (message: Data, propertyList: Data) {
        guard looksLikeEmlx(data), let newline = data.prefix(32).firstIndex(of: 0x0A) else {
            throw EmlxError.noLengthLine
        }
        let text = String(decoding: data[data.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let length = Int(text.prefix { !$0.isWhitespace }), length >= 0 else {
            throw EmlxError.noLengthLine
        }
        let start = data.index(after: newline)
        let available = data.distance(from: start, to: data.endIndex)
        guard available >= length else {
            throw EmlxError.truncated(expected: length, available: available)
        }
        let end = data.index(start, offsetBy: length)
        return (Data(data[start..<end]), Data(data[end...]))
    }

    // MARK: - Attachments of a .partial.emlx file

    /// The message with each part that has an `X-Apple-Content-Length` field and an empty or blank body given its file from the
    /// attachments directory, encoded with the part's Content-Transfer-Encoding, and the numbers of the parts whose file
    /// wasn't found.
    static func putBackAttachments(_ message: Data, from directory: URL?) -> (Data, [String]) {
        guard message.range(of: Data("X-Apple-Content-Length".utf8)) != nil
                || message.range(of: Data("x-apple-content-length".utf8)) != nil else {
            return (message, [])
        }

        let entity = MimeEntity(data: message)
        var stripped: [(part: MimeEntity, number: String)] = []
        func collect(_ entity: MimeEntity, number: String) {
            if entity.contentType.isMultipart {
                for (index, part) in entity.parts.enumerated() {
                    collect(part, number: number.isEmpty ? "\(index + 1)" : "\(number).\(index + 1)")
                }
            } else if entity.header("X-Apple-Content-Length") != nil, entity.body.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0D || $0 == 0x0A }) {
                // A part whose body is there, such as one that was put back before, is left as it is.
                // A message that isn't multipart has one part, numbered 1.
                stripped.append((entity, number.isEmpty ? "1" : number))
            }
        }
        collect(entity, number: "")
        guard !stripped.isEmpty else {
            return (message, [])
        }

        let bytes = [UInt8](message)
        let lineBreak: [UInt8] = bytes.firstIndex(of: 0x0A).map { $0 > 0 && bytes[$0 - 1] == 0x0D } == true ? [0x0D, 0x0A] : [0x0A]
        var result = [UInt8]()
        result.reserveCapacity(bytes.count)
        var position = 0
        var missing: [String] = []
        for (part, number) in stripped {
            guard let directory, let file = attachmentFile(for: part, in: directory.appendingPathComponent(number, isDirectory: true)),
                  let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
                missing.append(number)
                continue
            }
            // The body is empty or blank lines; the file replaces it.
            result.append(contentsOf: bytes[position..<part.bodyRange.lowerBound])
            // The line break before the next boundary belongs to the boundary ([RFC 2046] 5.1.1), so none is added.
            result.append(contentsOf: encode(data, as: part.contentTransferEncoding, lineBreak: lineBreak))
            position = part.bodyRange.upperBound
        }
        result.append(contentsOf: bytes[position...])
        return (Data(result), missing)
    }

    /// The file for a part: the one with the part's file name, or the only file in the folder.
    private static func attachmentFile(for part: MimeEntity, in directory: URL) -> URL? {
        let manager = FileManager.default
        if let name = part.filename, !name.contains("/") {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if manager.fileExists(atPath: url.path) {
                return url
            }
        }
        let files = ((try? manager.contentsOfDirectory(atPath: directory.path)) ?? []).filter { !$0.hasPrefix(".") }
        return files.count == 1 ? directory.appendingPathComponent(files[0], isDirectory: false) : nil
    }

    /// The file encoded with a Content-Transfer-Encoding: base64 in lines of 76 characters, quoted-printable, or as it is
    /// for 7bit, 8bit and binary.
    static func encode(_ data: Data, as encoding: String?, lineBreak: [UInt8]) -> [UInt8] {
        switch encoding?.lowercased() {
        case "base64":
            let encoded = [UInt8](data.base64EncodedData())
            var result = [UInt8]()
            result.reserveCapacity(encoded.count + encoded.count / 76 * lineBreak.count + lineBreak.count)
            var start = 0
            while start < encoded.count {
                let end = min(start + 76, encoded.count)
                result.append(contentsOf: encoded[start..<end])
                if end < encoded.count {
                    result.append(contentsOf: lineBreak)
                }
                start = end
            }
            return result
        case "quoted-printable":
            return quotedPrintable([UInt8](data), lineBreak: lineBreak)
        default:
            return [UInt8](data)
        }
    }

    /// Quoted-printable ([RFC 2045] 6.7): bytes other than printable ASCII, and "=", are written as =XX, lines are broken
    /// with a soft line break before 76 characters, and line breaks in the data are kept.
    private static func quotedPrintable(_ bytes: [UInt8], lineBreak: [UInt8]) -> [UInt8] {
        let hex = Array("0123456789ABCDEF".utf8)
        var result = [UInt8]()
        result.reserveCapacity(bytes.count + bytes.count / 4)
        var lineLength = 0
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x0A || (byte == 0x0D && index + 1 < bytes.count && bytes[index + 1] == 0x0A) {
                // A space or tab before a line break is encoded, so it isn't lost.
                if let last = result.last, last == 0x20 || last == 0x09 {
                    result.removeLast()
                    result.append(contentsOf: [UInt8(ascii: "="), hex[Int(last >> 4)], hex[Int(last & 0x0F)]])
                }
                result.append(contentsOf: lineBreak)
                lineLength = 0
                index += byte == 0x0D ? 2 : 1
                continue
            }
            let literal = (byte >= 0x21 && byte <= 0x7E && byte != UInt8(ascii: "=")) || byte == 0x20 || byte == 0x09
            let width = literal ? 1 : 3
            if lineLength + width > 75 {
                result.append(UInt8(ascii: "="))
                result.append(contentsOf: lineBreak)
                lineLength = 0
            }
            if literal {
                result.append(byte)
            } else {
                result.append(contentsOf: [UInt8(ascii: "="), hex[Int(byte >> 4)], hex[Int(byte & 0x0F)]])
            }
            lineLength += width
            index += 1
        }
        if let last = result.last, last == 0x20 || last == 0x09 {
            result.removeLast()
            result.append(contentsOf: [UInt8(ascii: "="), hex[Int(last >> 4)], hex[Int(last & 0x0F)]])
        }
        return result
    }
}

/// Why an .emlx file couldn't be read.
public enum EmlxError: Error, Sendable, Hashable, CustomStringConvertible {
    /// The data doesn't start with a line giving the message's length.
    case noLengthLine
    /// The data is shorter than the length line says.
    case truncated(expected: Int, available: Int)

    public var description: String {
        switch self {
        case .noLengthLine:
            return "The data doesn't start with a line giving the message's length."
        case let .truncated(expected, available):
            return "The length line says the message is \(expected) bytes, but only \(available) follow it."
        }
    }
}
