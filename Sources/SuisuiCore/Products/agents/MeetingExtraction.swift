import Foundation

enum MeetingExtraction: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        try ProductWire.bound(input.pages.count <= input.pageBudget)
        try ProductWire.require(Set(input.pages.map(\.page)).count == input.pages.count)
    }

    static func evaluate(_ input: Input) throws -> Output {
        let labels = ["件名": "title", "Title": "title", "日付": "meetingDate",
                      "Date": "meetingDate", "版": "revision", "Revision": "revision"]
        var first: [String: Field] = [:]
        var problems: [String: String] = [:]
        let spaces = CharacterSet.whitespaces
        for page in input.pages.sorted(by: { $0.page < $1.page }) {
            let text = page.text.unicodeScalars
            for line in text.split(whereSeparator: CharacterSet.newlines.contains) {
                guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }),
                      let field = labels[String(line[..<colon]).trimmingCharacters(in: spaces)] else { continue }
                // v1 has one reason per field. Two distinct valid values prove a conflict permanently.
                if problems[field] == "conflict" { continue }
                var value = line[line.index(after: colon)...].drop(while: spaces.contains)
                while let last = value.last, spaces.contains(last) { value.removeLast() }
                // An exact repeat already passed the length and calendar checks. Keep both
                // its first range and any unreadable observation made since then.
                let previous = first[field]
                if let previous, previous.value.unicodeScalars.elementsEqual(value) { continue }
                let length = value.count
                guard (1...256).contains(length),
                      field != "meetingDate" || ProductWire.utc(String(value) + "T00:00:00Z") else {
                    problems[field] = "unreadable"
                    continue
                }
                if previous != nil {
                    problems[field] = "conflict"
                    continue
                }
                // Keep the page's original indices, including both scalars of CRLF.
                let start = text.distance(from: text.startIndex, to: value.startIndex)
                first[field] = Field(field: field, value: String(value), page: page.page, start: start, end: start + length)
            }
        }
        var fields = [Field]()
        var gaps = [Gap]()
        for key in ["title", "meetingDate", "revision"] {
            if let field = first[key], problems[key] == nil {
                fields.append(field)
            } else {
                gaps.append(Gap(field: key, reason: problems[key] ?? "missing"))
            }
        }
        let status = fields.isEmpty ? "abstain" : (gaps.isEmpty ? "complete" : "partial")
        return Output(status: status, sourceRef: input.sourceRef, fields: fields, gaps: gaps)
    }

    static func verify(_ output: Output, for input: Input) throws {
        guard output.sourceRef == input.sourceRef else { throw ProductFailure.denied }
        let expected = try evaluate(input)
        for field in output.fields where !input.pages.contains(where: { $0.page == field.page }) {
            throw ProductFailure.denied
        }
        // A matching substring alone cannot prove its label or rule out a conflicting occurrence.
        try ProductWire.require(output == expected)
        // Swift String equality also accepts canonically equivalent spellings of the selected text.
        for (field, original) in zip(output.fields, expected.fields) {
            try ProductWire.require(field.value.unicodeScalars.elementsEqual(original.value.unicodeScalars))
        }
    }
}
