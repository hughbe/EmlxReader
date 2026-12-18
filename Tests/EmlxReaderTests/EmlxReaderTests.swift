//
//  EmlxReaderTests.swift
//  EmlxReaderTests
//
//  The test files are made here in the layout of Apple Mail's folders: Messages/<id>.emlx, Messages/<id>.partial.emlx and
//  Attachments/<id>/<part>/<file>.
//

import EmlxReader
import Foundation
import MimeReader
import XCTest

final class EmlxReaderTests: XCTestCase {
    static let message = """
    From: Dana Reyes <dana@example.com>
    To: Sam Lee <sam@example.com>
    Subject: Report
    Date: Thu, 17 Dec 2026 09:00:00 +0000
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="b1"

    --b1
    Content-Type: text/plain; charset=us-ascii

    The report is attached.

    --b1
    Content-Type: application/pdf; name="report.pdf"
    Content-Disposition: attachment; filename="report.pdf"
    Content-Transfer-Encoding: base64
    X-Apple-Content-Length: 300

    --b1
    Content-Type: text/plain; name="notes.txt"
    Content-Disposition: attachment; filename="notes.txt"
    Content-Transfer-Encoding: quoted-printable
    X-Apple-Content-Length: 40

    --b1--

    """

    static let report = Data((0..<300).map { UInt8($0 % 256) })
    static let notes = Data("Café notes = 1\nSecond line with a trailing space \n".utf8)

    static func emlx(_ message: String, flags: UInt64, received: Int = 1_797_500_000) throws -> Data {
        let plist = try PropertyListSerialization.data(fromPropertyList: ["flags": flags, "date-received": received],
                                                       format: .xml, options: 0)
        let bytes = Data(message.utf8)
        return Data("\(bytes.count)        \n".utf8) + bytes + plist
    }

    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("EmlxReaderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Messages"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testFlagsAndDates() throws {
        let flags = EmlxFlags.read.rawValue | EmlxFlags.answered.rawValue | EmlxFlags.flagged.rawValue | 3 << 10 | 1 << 24
        let file = try EmlxFile(data: Self.emlx("Subject: Hi\n\nHello\n", flags: flags))
        XCTAssertEqual(String(decoding: file.message, as: UTF8.self), "Subject: Hi\n\nHello\n")
        XCTAssertTrue(file.flags.isSuperset(of: [.read, .answered, .flagged, .junk]))
        XCTAssertEqual(file.flags.attachmentCount, 3)
        XCTAssertFalse(file.flags.contains(.forwarded))
        XCTAssertEqual(file.dateReceived, Date(timeIntervalSince1970: 1_797_500_000))
        XCTAssertFalse(file.isMissingAttachments)
    }

    func testAPartialFileGetsItsAttachmentsBack() throws {
        let url = folder.appendingPathComponent("Messages/1234.partial.emlx")
        try Self.emlx(Self.message, flags: 1).write(to: url)
        for (part, name, data) in [("2", "report.pdf", Self.report), ("3", "notes.txt", Self.notes)] {
            let directory = folder.appendingPathComponent("Attachments/1234/\(part)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(name))
        }

        let file = try EmlxFile(contentsOf: url)
        XCTAssertEqual(file.missingAttachments, [])
        // Read again with the attachments in it, the message has nothing missing and stays the same.
        let again = try EmlxFile(data: Data("\(file.message.count)\n".utf8) + file.message + file.propertyList)
        XCTAssertEqual(again.missingAttachments, [])
        XCTAssertEqual(again.message, file.message)
        let entity = MimeEntity(data: file.message)
        XCTAssertEqual(entity.attachments.map(\.filename), ["report.pdf", "notes.txt"])
        XCTAssertEqual(entity.attachments[0].decodedBody, Self.report)
        XCTAssertEqual(entity.attachments[1].decodedBody, Self.notes)
        XCTAssertEqual(entity.textBody?.trimmingCharacters(in: .whitespacesAndNewlines), "The report is attached.")
    }

    func testAnAttachmentWithAnotherNameIsTheOnlyFileInItsFolder() throws {
        let url = folder.appendingPathComponent("Messages/77.partial.emlx")
        try Self.emlx(Self.message, flags: 0).write(to: url)
        let directory = folder.appendingPathComponent("Attachments/77/2")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.report.write(to: directory.appendingPathComponent("report-1.pdf"))

        let file = try EmlxFile(contentsOf: url)
        XCTAssertEqual(file.missingAttachments, ["3"])
        XCTAssertEqual(MimeEntity(data: file.message).attachments[0].decodedBody, Self.report)
    }

    func testDataAloneCantPutAttachmentsBack() throws {
        let file = try EmlxFile(data: Self.emlx(Self.message, flags: 0))
        XCTAssertEqual(file.missingAttachments, ["2", "3"])
        XCTAssertEqual(String(decoding: file.message, as: UTF8.self), Self.message)
    }

    func testErrors() {
        XCTAssertThrowsError(try EmlxFile(data: Data("From: a@example.com\n\nHi\n".utf8))) { error in
            XCTAssertEqual(error as? EmlxError, .noLengthLine)
        }
        XCTAssertThrowsError(try EmlxFile(data: Data("500\nSubject: Hi\n\n".utf8))) { error in
            XCTAssertEqual(error as? EmlxError, .truncated(expected: 500, available: 13))
        }
        XCTAssertFalse(EmlxFile.looksLikeEmlx(Data("Subject: 1\n".utf8)))
        XCTAssertTrue(EmlxFile.looksLikeEmlx(Data("1234      \nSubject".utf8)))
    }

    func testAMessageWithNoPropertyList() throws {
        let file = try EmlxFile(data: Data("6\nHello\n".utf8))
        XCTAssertEqual(file.message, Data("Hello\n".utf8))
        XCTAssertEqual(file.flags, [])
        XCTAssertNil(file.dateReceived)
    }

    func testAPartInsideANestedMultipartIsNumberedWithItsPath() throws {
        let message = """
        Subject: Logo
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        Content-Type: multipart/related; boundary="inner"

        --inner
        Content-Type: text/html

        <img src="cid:logo">
        --inner
        Content-Type: image/png; name="logo.png"
        Content-ID: <logo>
        Content-Transfer-Encoding: base64
        X-Apple-Content-Length: 300

        --inner--

        --outer--

        """
        let url = folder.appendingPathComponent("Messages/9.partial.emlx")
        try Self.emlx(message, flags: 0).write(to: url)
        let directory = folder.appendingPathComponent("Attachments/9/1.2")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.report.write(to: directory.appendingPathComponent("logo.png"))

        let file = try EmlxFile(contentsOf: url)
        XCTAssertEqual(file.missingAttachments, [])
        XCTAssertEqual(MimeEntity(data: file.message).part(contentId: "logo")?.decodedBody, Self.report)
    }
}
