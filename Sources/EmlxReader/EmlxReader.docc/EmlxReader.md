# ``EmlxReader``

Read Apple Mail's message files: .emlx and .partial.emlx.

## Overview

An .emlx file has the message's length in bytes on its first line, then the message, then an XML property list with Mail's flags and dates for it. In a .partial.emlx file, Mail has taken the attachments out of the message. ``EmlxFile/init(contentsOf:)`` reads them from Mail's `Attachments` folder and puts them back.

```swift
let file = try EmlxFile(contentsOf: url)
print(file.flags.contains(.read), file.dateReceived ?? "-", file.message.count)
```

## Topics

### Reading

- ``EmlxFile``
- ``EmlxError``

### Flags

- ``EmlxFlags``
