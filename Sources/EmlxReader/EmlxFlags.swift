//
//  EmlxFlags.swift
//  EmlxReader
//

/// Mail's flags for a message: the `flags` value in an .emlx file's property list.
///
/// Apple doesn't document the bits. These are the ones other readers of .emlx files use.
public struct EmlxFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let read = EmlxFlags(rawValue: 1 << 0)
    public static let deleted = EmlxFlags(rawValue: 1 << 1)
    public static let answered = EmlxFlags(rawValue: 1 << 2)
    public static let encrypted = EmlxFlags(rawValue: 1 << 3)
    public static let flagged = EmlxFlags(rawValue: 1 << 4)
    public static let recent = EmlxFlags(rawValue: 1 << 5)
    public static let draft = EmlxFlags(rawValue: 1 << 6)
    public static let initial = EmlxFlags(rawValue: 1 << 7)
    public static let forwarded = EmlxFlags(rawValue: 1 << 8)
    public static let redirected = EmlxFlags(rawValue: 1 << 9)
    public static let signed = EmlxFlags(rawValue: 1 << 23)
    public static let junk = EmlxFlags(rawValue: 1 << 24)
    public static let notJunk = EmlxFlags(rawValue: 1 << 25)

    /// The number of attachments Mail counted, from bits 10 to 15.
    public var attachmentCount: Int {
        return Int((rawValue >> 10) & 0x3F)
    }

    /// The priority Mail recorded, from bits 16 to 22.
    public var priority: Int {
        return Int((rawValue >> 16) & 0x7F)
    }
}
