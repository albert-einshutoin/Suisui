import Foundation

enum MeetingExtraction: ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
        try ProductWire.bound(input.pages.count <= input.pageBudget)
        try ProductWire.require(Set(input.pages.map(\.page)).count == input.pages.count)
    }

    static func evaluate(_ input: Input) throws -> Output {
        try extract(input, evidence: nil).output
    }

    private static func extract(_ input: Input, evidence: ((String, [ReviewEvidence]) -> Void)?) throws
        -> (output: Output, first: [String: Field]) {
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
                    if problems[field] == nil { evidence?(field, [.init(page, line)]) }
                    problems[field] = "unreadable"
                    continue
                }
                if let previous {
                    evidence?(field, [.init(previous), .init(page, value)])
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
        return (Output(status: status, sourceRef: input.sourceRef, fields: fields, gaps: gaps), first)
    }

    static func verify(_ output: Output, for input: Input) throws {
        guard output.sourceRef == input.sourceRef else { throw ProductFailure.denied }
        // Check all page references before classifying an invalid range, as in v1.
        let pages = try output.fields.map { field in
            guard let page = input.pages.first(where: { $0.page == field.page }) else {
                throw ProductFailure.denied
            }
            return page
        }
        // String equality folds canonical equivalents. Re-read the exact supplied scalar range.
        for (field, page) in zip(output.fields, pages) {
            try ProductWire.require(field.start >= 0 && field.end > field.start)
            let text = page.text.unicodeScalars
            guard let lower = text.index(text.startIndex, offsetBy: field.start, limitedBy: text.endIndex),
                  let upper = text.index(lower, offsetBy: field.end - field.start, limitedBy: text.endIndex)
            else { throw ProductFailure.invalid }
            try ProductWire.require(text[lower..<upper].elementsEqual(field.value.unicodeScalars))
        }
        // A matching substring alone cannot prove its label or rule out a conflicting occurrence.
        let expected = try evaluate(input)
        try ProductWire.require(output == expected)
    }
}

// The host supplies an independently selected, current source. Page numbers alone
// cannot distinguish the original from a report pasted into the same page.
extension MeetingExtraction {
    enum ReviewSkill: String, Hashable, Sendable {
        case meeting = "agents/review_meeting/v1"
        case measures = "agents/review_measures/v1"

        var fields: [String] {
            switch self {
            case .meeting: ["title", "meetingDate", "revision"]
            case .measures: ["amount", "quantity"]
            }
        }
    }

    struct ReviewGrant: Sendable {
        let providerID: String
        let providerVersion: String
        let fields: [String]
    }

    /// The host supplies the grant and approved pages independently of the skill.
    /// Only the closure reached through this call is gated; the host owns its isolation.
    static func withApprovedReviewSkill<T>(
        _ input: Input, context: ProductContext, approvedContext: ProductContext,
        sourceRef: String, requiredPages: [Int: String], skill: ReviewSkill,
        providerID: String, providerVersion: String, fields: [String], grants: [ReviewSkill: ReviewGrant],
        perform: (Input) throws -> T
    ) throws -> T {
        try context.validate()
        try approvedContext.validate()
        guard context.workId == approvedContext.workId, context.scopeRef == approvedContext.scopeRef
        else { throw ProductFailure.denied }
        guard context.revision == approvedContext.revision else { throw ProductFailure.stale }
        try validateSelection(input, sourceRef: sourceRef, requiredPages: requiredPages)
        _ = try ProductWire.encode(ProductWire.Request(schema: schema, requestId: context.requestId,
            scopeRef: context.scopeRef, workId: context.workId, revision: context.revision, input: input))
        try ProductWire.require(!fields.isEmpty && fields.count <= skill.fields.count &&
                                Set(fields).count == fields.count &&
                                Set(fields).isSubset(of: Set(skill.fields)))
        try ProductWire.require(ProductWire.identifier(providerID) && ProductWire.identifier(providerVersion))
        guard let grant = grants[skill] else { throw ProductFailure.denied }
        try ProductWire.require(ProductWire.identifier(grant.providerID) && ProductWire.identifier(grant.providerVersion))
        guard providerID == grant.providerID else { throw ProductFailure.denied }
        guard providerVersion == grant.providerVersion else { throw ProductFailure.stale }
        let permitted = grant.fields
        try ProductWire.require(!permitted.isEmpty && permitted.count <= skill.fields.count &&
                                Set(permitted).count == permitted.count &&
                                Set(permitted).isSubset(of: Set(skill.fields)))
        // Both existing skills return all their defined fields. A narrower grant
        // cannot safely authorize a callback that may return the whole artifact.
        guard Set(permitted) == Set(skill.fields) else { throw ProductFailure.denied }
        return try perform(input)
    }

    static func validateSelection(_ input: Input, sourceRef: String, requiredPages: [Int: String]) throws {
        try validateInput(input)
        guard input.sourceRef.utf8.elementsEqual(sourceRef.utf8),
              !requiredPages.isEmpty, input.pages.count == requiredPages.count else {
            throw ProductFailure.denied
        }
        for page in input.pages {
            guard let original = requiredPages[page.page] else { throw ProductFailure.denied }
            guard page.text.utf8.elementsEqual(original.utf8) else { throw ProductFailure.stale }
        }
    }

    /// Verify a received extraction against one independently selected current matter.
    /// Each returned field is an entire v1 value from one original scalar range.
    static func artifactEvidence(_ input: Input, context: ProductContext, receivedContext: ProductContext,
                                 sourceRef: String, requiredPages: [Int: String], requiredEdition: String?,
                                 output: Output, requiredFields: [String]) throws -> [Field] {
        try receivedContext.validate()
        guard context.workId == receivedContext.workId, context.scopeRef == receivedContext.scopeRef
        else { throw ProductFailure.denied }
        guard context.revision == receivedContext.revision else { throw ProductFailure.stale }
        try ProductWire.require(!requiredFields.isEmpty && requiredFields.count <= 3 &&
            Set(requiredFields).count == requiredFields.count &&
            requiredFields.allSatisfy { ["title", "meetingDate", "revision"].contains($0) })
        let needs = try reviewNeeds(input, context: context, sourceRef: sourceRef,
                                    currentRevision: context.revision, requiredPages: requiredPages,
                                    requiredEdition: requiredEdition)
        _ = try ProductWire.encode(output)
        try output.validate()
        try verify(output, for: input)
        guard !needs.items.contains(where: { requiredFields.contains($0.field) || $0.field == "revision" && requiredEdition != nil })
        else { throw ProductFailure.unavailable }
        let fields = try requiredFields.map { name in
            guard let field = output.fields.first(where: { $0.field == name }) else { throw ProductFailure.unavailable }
            return field
        }
        return fields
    }
}

extension ProductPort where P == MeetingExtraction {
    func extractSelected(_ input: MeetingExtraction.Input, context: ProductContext,
                         sourceRef: String, requiredPages: [Int: String]) throws -> MeetingExtraction.Output {
        guard location == .local else { throw ProductFailure.denied }
        try MeetingExtraction.validateSelection(input, sourceRef: sourceRef, requiredPages: requiredPages)
        return try call(input, context: context)
    }
}

// Local references into the host's current snapshot, never new v1 facts or permissions.
extension MeetingExtraction {
    struct ReviewEvidence: Equatable, Sendable {
        let page: Int
        let scalars: Range<Int>

        init(page: Int, scalars: Range<Int>) {
            self.page = page
            self.scalars = scalars
        }

        fileprivate init(_ field: Field) {
            self.init(page: field.page, scalars: field.start..<field.end)
        }

        fileprivate init(_ page: Page, _ span: Substring.UnicodeScalarView) {
            let text = page.text.unicodeScalars
            let start = text.distance(from: text.startIndex, to: span.startIndex)
            self.init(page: page.page, scalars: start..<(start + span.count))
        }
    }

    struct ReviewItem: Equatable, Sendable {
        enum Reason: String, Sendable { case missing, unreadable, conflict, editionMismatch }
        let field: String
        let reason: Reason
        let evidence: [ReviewEvidence]
    }

    struct ReviewNeeds: Sendable {
        let context: ProductContext
        let sourceRef: String
        let requiredPages: [Int]
        let items: [ReviewItem]
    }

    /// Recompute from approved text. A prior reply, even a complete one, cannot clear a gap.
    static func reviewNeeds(_ input: Input, context: ProductContext, sourceRef: String,
                            currentRevision: String, requiredPages: [Int: String],
                            requiredEdition: String? = nil) throws -> ReviewNeeds {
        try reviewDetails(input, context: context, sourceRef: sourceRef, currentRevision: currentRevision,
                          requiredPages: requiredPages, requiredEdition: requiredEdition).needs
    }

    // A valid occurrence in an unreadable field may disprove agreement across sources.
    // Keep it separate from both the v1 output and the public list of unresolved items.
    static func reviewDetails(_ input: Input, context: ProductContext, sourceRef: String,
                              currentRevision: String, requiredPages: [Int: String],
                              requiredEdition: String? = nil) throws
        -> (needs: ReviewNeeds, first: [String: Field], date: (decision: DateReview, first: DateReview)) {
        try context.validate()
        guard context.revision.utf8.elementsEqual(currentRevision.utf8) else { throw ProductFailure.stale }
        if let requiredEdition { try ProductWire.require((1...256).contains(requiredEdition.unicodeScalars.count)) }
        try validateSelection(input, sourceRef: sourceRef, requiredPages: requiredPages)
        _ = try ProductWire.encode(ProductWire.Request(schema: schema, requestId: context.requestId,
            scopeRef: context.scopeRef, workId: context.workId, revision: context.revision, input: input))

        var locations = [String: [ReviewEvidence]]()
        let (extraction, first) = try extract(input) { locations[$0] = $1 }
        var date: (decision: DateReview, first: DateReview) = (.conflict, .missing)
        var items = [ReviewItem]()
        for field in ["title", "meetingDate", "revision"] {
            var reason: ReviewItem.Reason?
            if let gap = extraction.gaps.first(where: { $0.field == field }) {
                guard let known = ReviewItem.Reason(rawValue: gap.reason) else { throw ProductFailure.invalid }
                reason = known
            }
            var evidence = locations[field] ?? []
            if field == "meetingDate", reason != .conflict {
                var extra = [ReviewEvidence]()
                date = scanDate(input, evidence: { extra = $0 })
                switch date.decision {
                case .conflict:
                    reason = .conflict
                    evidence = extra
                case .unreadable:
                    reason = .unreadable
                    if evidence.isEmpty { evidence = extra }
                case .candidate(_, _, let page, let scalars):
                    // An alias can guide a recheck but never fill a missing v1 field.
                    if reason == .missing { evidence = [.init(page: page, scalars: scalars)] }
                case .missing:
                    if reason == nil { reason = .missing }
                }
            }
            if field == "revision", let requiredEdition,
               let edition = extraction.fields.first(where: { $0.field == field }),
               !edition.value.utf8.elementsEqual(requiredEdition.utf8) {
                reason = .editionMismatch
                evidence = [.init(edition)]
            }
            if let reason { items.append(.init(field: field, reason: reason, evidence: evidence)) }
        }
        let needs = ReviewNeeds(context: context, sourceRef: sourceRef, requiredPages: requiredPages.keys.sorted(), items: items)
        return (needs, first, date)
    }
}

// Optional, local review. The caller establishes a single meeting, authorization and
// version independently. The v1 exchange still uses evaluate + verify unchanged.
extension MeetingExtraction {
    enum DateReview: Equatable, Sendable {
        case candidate(iso: String, literal: String, page: Int, scalars: Range<Int>)
        case missing, unreadable, conflict
    }

    static func reviewMeetingDate(_ input: Input, requiredPages: Set<Int>) throws -> DateReview {
        try validateInput(input)
        guard !requiredPages.isEmpty, Set(input.pages.map(\.page)) == requiredPages else {
            throw ProductFailure.denied
        }
        _ = try ProductWire.encode(input)
        return scanDate(input, evidence: nil).decision
    }

    private static func scanDate(_ input: Input, evidence: (([ReviewEvidence]) -> Void)?)
        -> (decision: DateReview, first: DateReview) {
        var first: DateReview = .missing
        var unreadable = false
        for page in input.pages.sorted(by: { $0.page < $1.page }) {
            let text = page.text.unicodeScalars
            var table: (width: Int, column: Int, rows: Int, last: Substring.UnicodeScalarView)?
            func markUnreadable(_ line: Substring.UnicodeScalarView) {
                if !unreadable { evidence?([.init(page, line)]) }
                unreadable = true
            }
            for line in text.split(whereSeparator: CharacterSet.newlines.contains) {
                var observed: Substring.UnicodeScalarView?
                if line.contains("\t") {
                    let cells = line.split(separator: "\t", maxSplits: 16, omittingEmptySubsequences: false)
                    // The unsplit tail may hide another date column. Never accept a partial row.
                    guard cells.count <= 16 else { markUnreadable(line); table = nil; continue }
                    let names = cells.map { String($0).trimmingCharacters(in: .whitespaces) }
                    // A schedule can span meetings. An ISO line elsewhere cannot fill
                    // its blank month, select a row or resolve a merged date cell.
                    // Still check any active date column for a stronger conflict.
                    let schedule = scheduleHeader(names)
                    if schedule != .none { markUnreadable(line) }
                    let columns = names.indices.filter { dateHeaders.contains(names[$0]) }
                    if let column = columns.first {
                        // Preserve an inline alias separated from its value by a tab.
                        if column == 0, cells.count == 2, !otherHeaders.contains(names[1]),
                           calendarDay(names[1]) != nil {
                            if let table, table.rows == 0 { markUnreadable(table.last) }
                            table = nil
                            observed = dateValue(line)
                        } else {
                            if let table, table.rows == 0 { markUnreadable(table.last) }
                            table = nil
                            guard columns.count == 1, Set(names).count == names.count,
                                  schedule == .known || names.allSatisfy({ dateHeaders.contains($0) || otherHeaders.contains($0) })
                            else { markUnreadable(line); continue }
                            table = (cells.count, column, 0, line)
                            continue
                        }
                    } else if let previous = table, dateValue(line) == nil {
                        let separator = text[previous.last.endIndex..<line.startIndex]
                        guard cells.count == previous.width,
                              separator.count == 1 || separator.elementsEqual("\r\n".unicodeScalars)
                        else { markUnreadable(line); table = nil; continue }
                        // A second record may belong to a different meeting, even on the same day.
                        if previous.rows > 0 { markUnreadable(line) }
                        table = (previous.width, previous.column, previous.rows + 1, line)
                        observed = trimmed(cells[previous.column])
                    }
                }
                if observed == nil {
                    if let table, table.rows == 0 { markUnreadable(table.last) }
                    table = nil
                    observed = dateValue(line)
                }
                guard let value = observed else { continue }
                if case let .candidate(_, raw, _, _) = first, raw.unicodeScalars.elementsEqual(value) {
                    continue
                }
                guard value.count <= 64, let iso = calendarDay(String(value)) else {
                    markUnreadable(line)
                    continue
                }
                if case let .candidate(previous, _, number, range) = first {
                    if previous != iso {
                        evidence?([.init(page: number, scalars: range), .init(page, value)])
                        return (.conflict, first)
                    }
                } else {
                    let start = text.distance(from: text.startIndex, to: value.startIndex)
                    first = .candidate(iso: iso, literal: String(value), page: page.page,
                                       scalars: start..<(start + value.count))
                }
            }
            if let table, table.rows == 0 { markUnreadable(table.last) }
        }
        return (unreadable ? .unreadable : first, first)
    }

    private static let dateHeaders: Set<String> = ["開催日", "Meeting date", "Meeting Date"]
    private enum ScheduleHeader { case none, ambiguous, known }

    private static func scheduleHeader(_ names: [String]) -> ScheduleHeader {
        var roles = Set<String>()
        var ambiguous = false
        for name in names where !dateHeaders.contains(name) && !otherHeaders.contains(name) {
            let role: String
            switch name.filter({ !$0.isWhitespace }) {
            case "月": role = "月"
            case "日": role = "日"
            case "月日", "年月日": role = "月日"
            case "曜", "曜日": role = "曜日"
            case "日程", "会議日程": role = "日程"
            default: ambiguous = true; continue
            }
            if !roles.insert(role).inserted { ambiguous = true }
        }
        let month = roles.contains("月"), day = roles.contains("日")
        let combined = roles.contains("月日")
        let weekday = roles.contains("曜日"), agenda = roles.contains("日程")
        guard (month && day) || (combined && (weekday || agenda)) || (weekday && agenda)
        else { return .none }
        // Only a complete, unambiguous layout may contribute an explicit date to a conflict.
        if ambiguous || month != day || (month && combined) { return .ambiguous }
        return .known
    }

    private static let otherHeaders: Set<String> = [
        "回", "会議名", "時刻", "開催時間", "会議資料", "議事録",
        "Time", "Agenda", "Minutes", "Board papers", "Board Papers", "Released"
    ]

    private static func trimmed(_ cell: Substring.UnicodeScalarView) -> Substring.UnicodeScalarView {
        let space = CharacterSet.whitespaces.contains
        var value = cell.drop(while: space)
        while let last = value.last, space(last) { value.removeLast() }
        return value
    }

    private static func dateValue(_ line: Substring.UnicodeScalarView) -> Substring.UnicodeScalarView? {
        let space = CharacterSet.whitespaces.contains
        let body = line.drop(while: space)
        for label in ["Date", "日付", "開催日", "Meeting date", "Meeting Date"]
            where body.starts(with: label.unicodeScalars) {
            let tail = body.dropFirst(label.unicodeScalars.count)
            var value = tail.drop(while: space)
            if value.first == ":" || value.first == "：" {
                value = value.dropFirst().drop(while: space)
            } else if label == "Date" || label == "日付" || (!tail.isEmpty && tail.startIndex == value.startIndex) {
                return nil
            }
            return trimmed(value)
        }
        return nil
    }

    private static let months = ["January", "February", "March", "April", "May", "June",
                                 "July", "August", "September", "October", "November", "December"]
    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    private static func calendarDay(_ raw: String) -> String? {
        guard !raw.isEmpty, raw.utf8.count <= 64 else { return nil }
        if raw.utf8.count == 10 && raw.contains("-") {
            return ProductWire.utc(raw + "T00:00:00Z") ? raw : nil
        }
        let iso: String
        let weekday: Int?
        if raw.contains("年") {
            guard let m = raw.wholeMatch(of: /([0-9]{4})年([0-9]{1,2})月([0-9]{1,2})日(?:（([日月火水木金土])(?:曜日?)?）)?/)
            else { return nil }
            iso = "\(m.1)-\(("0" + m.2).suffix(2))-\(("0" + m.3).suffix(2))"
            weekday = m.4.flatMap { ["日", "月", "火", "水", "木", "金", "土"].firstIndex(of: String($0)) }
        } else {
            // Preserve empty components so repeated separators are not silently normalized.
            let words = raw.split(separator: " ", omittingEmptySubsequences: false)
            guard (3...4).contains(words.count) else { return nil }
            let day = words[words.count - 3], year = words[words.count - 1]
            guard (1...2).contains(day.utf8.count), day.utf8.allSatisfy({ (48...57).contains($0) }),
                  year.utf8.count == 4, year.utf8.allSatisfy({ (48...57).contains($0) }),
                  let month = months.firstIndex(of: String(words[words.count - 2])) else { return nil }
            iso = "\(year)-\(("0" + String(month + 1)).suffix(2))-\(("0" + day).suffix(2))"
            if words.count == 4 {
                let name = words[0].last == "," ? words[0].dropLast() : words[0]
                guard let index = weekdays.firstIndex(of: String(name)) else { return nil }
                weekday = index
            } else {
                weekday = nil
            }
        }
        let stamp = iso + "T00:00:00Z"
        guard ProductWire.utc(stamp) else { return nil }
        if let weekday {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            guard let date = try? Date(stamp, strategy: .iso8601),
                  calendar.component(.weekday, from: date) == weekday + 1 else { return nil }
        }
        return iso
    }
}

// Local, single-source review. The host binds the current revision and required
// pages independently before comparing documents. This is not a v1 wire operation.
extension MeetingExtraction {
    static func measures(_ input: Input) throws -> [String: String] {
        var values = [String: String]()
        for (field, reading) in try measureReadings(input) {
            // A dictionary cannot report conflicting or unreadable evidence as a separate state.
            if let reason = reading.reason, reason != .missing { throw ProductFailure.invalid }
            values[field] = reading.value
        }
        return values
    }

    private typealias Cell = Substring.UnicodeScalarView

    private enum Measure: String, CaseIterable {
        case amount, quantity

        init?(label: String) {
            switch label {
            case "Amount", "金額": self = .amount
            case "Quantity", "数量": self = .quantity
            default: return nil
            }
        }

        func accepts(header: String) -> Bool {
            switch self {
            case .amount: header == "Currency" || header == "通貨"
            case .quantity: header == "Unit" || header == "単位"
            }
        }

        func canonical(_ literal: Cell, _ unit: Cell) -> String? {
            guard literal.count <= 32, (1...3).contains(unit.count) else { return nil }
            let symbol = String(unit)
            switch self {
            case .amount: guard ["JPY", "円", "USD", "EUR"].contains(symbol) else { return nil }
            case .quantity: guard ["g", "kg", "m", "cm", "個", "pcs"].contains(symbol) else { return nil }
            }
            // Exact decimal text. No rounding, scale inference or exchange rates.
            let parts = String(literal).split(separator: ".", omittingEmptySubsequences: false)
            guard (1...2).contains(parts.count) else { return nil }
            let groups = parts[0].split(separator: ",", omittingEmptySubsequences: false)
            guard groups.count == 1 || ((1...3).contains(groups[0].count) && groups.dropFirst().allSatisfy({ $0.count == 3 }))
            else { return nil }
            let whole = groups.joined()
            var fraction = parts.count == 2 ? String(parts[1]) : ""
            guard (1...18).contains(whole.count), whole.count == 1 || whole.first != "0",
                  parts.count == 1 || (1...6).contains(fraction.count),
                  (whole + fraction).utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            while fraction.last == "0" { fraction.removeLast() }
            return whole + (fraction.isEmpty ? "" : "." + fraction) + " " + (symbol == "円" ? "JPY" : symbol)
        }
    }

    // Shared by explicit single-value fields. A conflict survives any later unreadable entry.
    struct FieldReading {
        private var first: String?
        private var spans = [ReviewEvidence]()
        private var invalid: ReviewEvidence?

        fileprivate mutating func add(_ value: String?, location: @autoclosure () -> ReviewEvidence) {
            guard spans.count < 2 else { return }
            guard let value else {
                if invalid == nil { invalid = location() }
                return
            }
            if first == value { return }
            if first == nil { first = value }
            spans.append(location())
        }

        var reason: ReviewItem.Reason? {
            if spans.count == 2 { return .conflict }
            if invalid != nil { return .unreadable }
            return first == nil ? .missing : nil
        }

        var value: String? { reason == nil ? first : nil }
        var withheld: String? { reason == .unreadable ? first : nil }
        var evidence: [ReviewEvidence] {
            if let invalid, reason == .unreadable { return [invalid] + spans }
            return spans
        }
    }

    /// Each page owns its table. Only adjacent, explicitly labelled value/unit pairs are supported.
    static func measureReadings(_ input: Input) throws -> [(field: String, reading: FieldReading)] {
        try validateInput(input)
        guard !input.pages.isEmpty else { throw ProductFailure.denied }
        _ = try ProductWire.encode(input)
        let space = CharacterSet.whitespaces.contains
        var readings = [Measure: FieldReading]()
        for page in input.pages.sorted(by: { $0.page < $1.page }) {
            let text = page.text.unicodeScalars
            func span(_ first: Cell, through last: Cell) -> ReviewEvidence {
                ReviewEvidence(page, text[first.startIndex..<last.endIndex])
            }
            func adjacent(_ previous: Cell, _ line: Cell) -> Bool {
                let gap = text[previous.endIndex..<line.startIndex]
                return gap.count == 1 || gap.elementsEqual("\r\n".unicodeScalars)
            }
            func unreadable(_ keys: [Measure], at line: Cell) {
                for key in keys { readings[key, default: FieldReading()].add(nil, location: .init(page, line)) }
            }
            var table: (keys: [Measure], header: Cell, last: Cell, empty: Bool)?
            func closeTable() {
                if let table, table.empty { unreadable(table.keys, at: table.header) }
                table = nil
            }
            for line in text.split(whereSeparator: CharacterSet.newlines.contains) {
                // Check every column before accepting an inline field. Another labelled cell
                // can invalidate an earlier observation even when the first field is malformed.
                let cells = line.contains("\t") ? line.split(separator: "\t", omittingEmptySubsequences: false).map(trimmed) : []
                let keys = cells.compactMap { cell in
                    Measure(label: String(trimmed(cell.prefix { $0 != ":" && $0 != "：" })))
                }
                if keys.count <= 1, let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }),
                   let key = Measure(label: String(trimmed(line[..<colon]))) {
                    closeTable()
                    var parts = line[line.index(after: colon)...].split(maxSplits: 2, whereSeparator: space)
                    // A compact value still needs the complete, case-sensitive unit and numeric grammar.
                    if parts.count == 1, let token = parts.first,
                       let boundary = token.firstIndex(where: CharacterSet.letters.contains),
                       boundary != token.startIndex {
                        parts = [token[..<boundary], token[boundary...]]
                    }
                    if parts.count == 2 {
                        readings[key, default: FieldReading()].add(key.canonical(parts[0], parts[1]),
                                                                  location: span(parts[0], through: parts[1]))
                    } else {
                        unreadable([key], at: line)
                    }
                    continue
                }
                guard !cells.isEmpty else {
                    if let empty = Measure(label: String(trimmed(line))) { unreadable([empty], at: line) }
                    // A number immediately below a row may have lost its unit column.
                    // Keep the broken row as evidence and do not carry its header past the break.
                    if let previous = table, !previous.empty, adjacent(previous.last, line),
                       let first = line.drop(while: { space($0) || "+-−.,".unicodeScalars.contains($0) }).first,
                       CharacterSet.decimalDigits.contains(first) {
                        unreadable(previous.keys, at: line)
                    }
                    closeTable()
                    continue
                }
                // Only exact header cells may establish a table.
                if !keys.isEmpty, cells.count == keys.count * 2, Set(keys).count == keys.count,
                   keys.enumerated().allSatisfy({ i, key in
                       Measure(label: String(cells[2*i])) == key && key.accepts(header: String(cells[2*i+1]))
                   }) {
                    closeTable()
                    table = (keys, line, line, true)
                    continue
                }
                // A malformed cell can itself be a label. Keep reading other established pairs.
                unreadable(keys, at: line)
                if let previous = table {
                    guard cells.count == previous.keys.count * 2, adjacent(previous.last, line) else {
                        unreadable(previous.keys, at: line)
                        table = nil
                        continue
                    }
                    for (i, key) in previous.keys.enumerated() {
                        let number = cells[2*i], unit = cells[2*i+1]
                        let value = key.canonical(number, unit)
                        readings[key, default: FieldReading()].add(value, location:
                            value == nil ? .init(page, line) : span(number, through: unit))
                    }
                    table = (previous.keys, previous.header, line, false)
                }
            }
            closeTable()
        }
        return Measure.allCases.map { ($0.rawValue, readings[$0, default: FieldReading()]) }
    }
}

extension MeetingExtraction {
    // The host classifies the selected source independently of any claims inside it.
    enum HandoffSource: Sendable { case report, quotation, candidate, assignment }

    /// A current individual assignment from the host, never constructed from a mention alone.
    struct OwnerAssignment: Sendable {
        let context: ProductContext
        let input: Input
        let personID: String
        let evidence: ReviewEvidence
    }

    struct ReviewHandoff: Sendable {
        enum Owner: Equatable, Sendable {
            case missing, unreadable, conflict, unverified
            case confirmed(String)
        }
        let needs: ReviewNeeds
        let source: HandoffSource
        let owner: Owner
        let evidence: [ReviewEvidence]
    }

    /// Source references and an optional individual ID only. Never a notification or approval.
    static func reviewHandoff(_ input: Input, context: ProductContext, sourceRef: String,
                              currentRevision: String, requiredPages: [Int: String],
                              requiredEdition: String? = nil, source: HandoffSource,
                              assignment: OwnerAssignment? = nil) throws -> ReviewHandoff {
        let needs = try reviewNeeds(input, context: context, sourceRef: sourceRef,
                                    currentRevision: currentRevision, requiredPages: requiredPages,
                                    requiredEdition: requiredEdition)
        if let assignment {
            try assignment.context.validate()
            guard source == .assignment, assignment.context.workId == context.workId,
                  assignment.context.scopeRef == context.scopeRef else { throw ProductFailure.denied }
            guard assignment.context.revision == currentRevision else { throw ProductFailure.stale }
            try validateSelection(assignment.input, sourceRef: sourceRef, requiredPages: requiredPages)
            try ProductWire.require(individualID(assignment.personID))
        }

        var reading = FieldReading()
        for page in input.pages.sorted(by: { $0.page < $1.page }) {
            for line in page.text.unicodeScalars.split(whereSeparator: CharacterSet.newlines.contains) {
                let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" })
                let label = trimmed(line[..<(colon ?? line.endIndex)])
                guard label.elementsEqual("担当".unicodeScalars) || label.elementsEqual("Owner".unicodeScalars)
                else { continue }
                let literal = colon.map { trimmed(line[line.index(after: $0)...]) } ?? line[line.endIndex...]
                let id = String(literal.first == "@" ? literal.dropFirst() : literal)
                let valid = individualID(id)
                reading.add(valid ? id : nil, location: .init(page, valid ? literal : line))
            }
        }

        let owner: ReviewHandoff.Owner
        switch reading.reason {
        case .missing: owner = .missing
        case .unreadable: owner = .unreadable
        case .conflict: owner = .conflict
        case .editionMismatch: owner = .unverified
        case nil:
            let editionBlocked = needs.items.contains {
                $0.field == "revision" && (requiredEdition != nil || $0.reason != .missing)
            }
            if let assignment, !editionBlocked {
                guard assignment.personID == reading.value, assignment.evidence == reading.evidence.first
                else { throw ProductFailure.denied }
                owner = .confirmed(assignment.personID)
            } else {
                owner = .unverified
            }
        }
        return ReviewHandoff(needs: needs, source: source, owner: owner, evidence: reading.evidence)
    }

    private static func individualID(_ id: String) -> Bool {
        guard (1...64).contains(id.utf8.count),
              id.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_-]*/) != nil else { return false }
        return !["here", "all", "everyone", "channel", "thread", "team", "group", "room"].contains(id.lowercased())
    }
}
