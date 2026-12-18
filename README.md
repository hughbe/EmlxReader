# EmlxReader

A Swift reader for Apple Mail's message files: the .emlx and .partial.emlx files in Mail's folders.

An .emlx file has the message's length in bytes on its first line, then the message, then an XML property list with Mail's flags and dates for it. In a .partial.emlx file, Mail has taken the attachments out of the message and saved them in a separate folder. EmlxReader puts them back, so the message can be read like an .eml file.

It depends on [MimeReader](https://github.com/hughbe/MimeReader), and builds on Apple platforms and Linux.

## Installation

```swift
.package(url: "https://github.com/hughbe/EmlxReader", from: "1.0.0")
```

## Usage

```swift
import EmlxReader

let file = try EmlxFile(contentsOf: url)   // An .emlx or .partial.emlx file
file.message                                // The message, as RFC 5322 data
file.flags.contains(.read)                  // Mail's flags: read, answered, flagged, forwarded, junk and others
file.flags.attachmentCount                  // The number of attachments Mail counted
file.dateReceived                           // When Mail received the message
file.missingAttachments                     // Parts whose attachment wasn't found, such as ["2"]

let message = MimeEntity(data: file.message) // Read it with MimeReader
```

`EmlxFile(data:)` reads a file's bytes. It can't find the attachments of a .partial.emlx file, so they are listed in `missingAttachments` and their parts stay empty.

## The format

Apple doesn't document the format. EmlxReader reads it as other readers of .emlx files do.

- **The length line:** the message's length in decimal, padded with spaces, then a line break.
- **The property list:** an XML property list after the message. `flags` is a number whose bits are Mail's flags: bit 0 read, 1 deleted, 2 answered, 3 encrypted, 4 flagged, 5 recent, 6 draft, 7 initial, 8 forwarded, 9 redirected, 10 to 15 the number of attachments, 16 to 22 the priority, 23 signed, 24 junk and 25 not junk. `date-received` and `date-last-viewed` are seconds since 1970.
- **Attachments of a .partial.emlx file:** each part Mail took out keeps its header fields, with an `X-Apple-Content-Length` field added, and has an empty body. The attachment is in `Attachments/<id>/<part>/` next to the `Messages` folder. `<id>` is the number in the file's name, such as 1234 in `1234.partial.emlx`, and `<part>` is the part's number in the message, such as `2`, or `1.2` for the second part of the first part. The file has the part's file name, or is the only file in the folder. EmlxReader encodes it with the part's Content-Transfer-Encoding and puts it in the part's body.

## What it doesn't do

- It doesn't read Mail's mailbox folders or its database. Pass it the path of each file.
- It doesn't read `.emlxpart` files, which older versions of Mail wrote.

## Test data

The tests make their files in the layout of Mail's folders. No real mail is included.
