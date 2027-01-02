import Foundation

extension BusinessReview {
    // Only an explicitly selected, single-record export can become labelled text.
    // Embedded delimiters or ambiguous aliases must not manufacture another field.
    static func normalize(_ text: String, source: Source, rule: Rule) throws -> String {
        guard let format = source.format else { return text }
        guard format == "tsv-v1" else { throw ProductFailure.unsupported }
        try ProductWire.bound(text.unicodeScalars.count <= 65_536)
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if lines.last?.isEmpty == true { lines.removeLast() }
        try ProductWire.require(lines.count == 2)
        let headers = lines[0].split(separator: "\t", omittingEmptySubsequences: false)
        let values = lines[1].split(separator: "\t", omittingEmptySubsequences: false)
        try ProductWire.require(headers.count == values.count && headers.count <= rule.columns.count)
        var seen = Set<String>()
        return try zip(headers, values).map { key, value in
            let label = String(key)
            guard let name = rule.columns[label] ?? (rule.columns.values.contains(label) ? label : nil)
            else { throw ProductFailure.unsupported }
            try ProductWire.require(seen.insert(name).inserted && !value.isEmpty &&
                value == value.trimmingCharacters(in: .whitespaces) &&
                !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
            return name + ":" + value
        }.joined(separator: "\n")
    }

    // The adapter accepts labelled text, not instructions embedded in a document.
    private struct Document {
        let input: MeetingExtraction.Input
        let fields: [String: String]

        init(text: String, origin: String) throws {
            input = .init(sourceRef: origin, pageBudget: 1, pages: [.init(page: 1, text: text)])
            try MeetingExtraction.validateInput(input)
            var labels = [String: String]()
            for line in text.split(whereSeparator: \.isNewline) {
                guard let cut = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { continue }
                let key = line[..<cut].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: cut)...].trimmingCharacters(in: .whitespaces)
                // The meeting reader owns repeated dates and edition conflicts.
                if ["件名", "日付", "版", "Title", "Date", "Revision"].contains(key) { continue }
                try ProductWire.require(labels.updateValue(value, forKey: key) == nil)
            }
            fields = labels
        }

        func identifiers(_ key: String) throws -> [String]? {
            guard let value = fields[key] else { return nil }
            let ids = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            try ProductWire.bound(ids.count <= 128)
            try ProductWire.require(ids.allSatisfy(ProductWire.identifier))
            return ids
        }

        func weight() throws -> Decimal? {
            guard let value = try MeetingExtraction.measures(input)["quantity"] else { return nil }
            let parts = value.split(separator: " ")
            guard parts.count == 2, ["kg", "g"].contains(parts[1]),
                  let n = Decimal(string: String(parts[0]), locale: Locale(identifier: "en_US_POSIX"))
            else { throw ProductFailure.invalid }
            return n * (parts[1] == "kg" ? 1000 : 1)
        }
    }

    static func compare(_ input: Request, rule: Rule, origins: [String]) throws -> Finding {
        let docs = try zip(input.docs, origins).map { try Document(text: $0, origin: $1) }
        guard let first = docs.first else { return Finding("incomplete", .missing) }
        let request = input.request
        if let key = rule.identity {
            let observed = docs.compactMap { $0.fields[key] }
            guard observed.count == docs.count else {
                return Finding("incomplete", .missing)
            }
            if let originals = input.originals {
                let field = rule.operation.rawValue
                let readings = try zip(input.sources, observed).map { source, value in
                    guard let revision = source.revision else { throw ProductFailure.invalid }
                    return SenseLintReviewCore.TargetDocument(source: source.id, role: source.role,
                        field: field, revision: revision, value: value)
                }
                let records = originals.map { row in
                    SenseLintReviewCore.TargetOriginal(document: .init(source: row.source, role: row.role,
                        field: field, revision: row.revision, value: row.value),
                        origin: row.origin, authority: row.authority, target: row.target)
                }
                guard try SenseLintReviewCore.sameTarget(expected: input.target, observed: readings,
                    originals: records, requiredRoles: rule.roles, minimum: rule.roles.count)
                else { return Finding("unverified_sources", .missing) }
            }
            guard try SenseLintReviewCore.sameTarget(expected: input.target, observed: observed,
                                                      origins: origins, minimum: rule.roles.count) else {
                switch rule.operation {
                case .mass: return Finding("wrong_lot", .difference)
                case .agreement: return Finding("wrong_order", .difference)
                default: return Finding("conflict", .difference)
                }
            }
        }
        switch rule.operation {
        case .meeting:
            return try meeting(input, first)
        case .edition:
            let editions = try docs.map { try MeetingExtraction.evaluate($0.input) }
            if editions.contains(where: { $0.gaps.contains { $0.reason == "conflict" } }) {
                return Finding("conflict", .missing)
            }
            let versions = editions.compactMap { $0.fields.first { $0.field == "revision" }?.value }
            guard versions.count == docs.count else { return Finding("incomplete", .missing) }
            guard let edition = input.edition else { throw ProductFailure.invalid }
            let matches = versions.allSatisfy { $0 == edition }
            let facts = Dictionary(uniqueKeysWithValues: zip(rule.roles, versions))
            return Finding(matches ? "consistent" : "conflict", matches ? .matched : .missing, facts: facts)
        case .agreement:
            let values = try docs.map { try MeetingExtraction.measures($0.input) }
            guard values.allSatisfy({ $0["amount"] != nil && $0["quantity"] != nil }) else {
                return Finding("incomplete", .missing)
            }
            let currencies = values.compactMap { $0["amount"]?.split(separator: " ").last }
            var facts = [String: String]()
            for (role, readings) in zip(rule.roles, values) {
                for (key, value) in readings { facts[role + "." + key] = value }
            }
            guard Set(currencies).count == 1 else { return Finding("currency", .difference, facts: facts) }
            guard values.dropFirst().allSatisfy({ $0 == values.first }) else { return Finding("conflict", .difference, facts: facts) }
            return rule.approval == true ? Finding("approval", .proposal, facts: facts)
                                         : Finding("consistent", .matched, facts: facts)
        case .mass:
            guard docs.count == 2, let ordered = try first.weight(), let received = try docs[1].weight()
            else { return Finding("incomplete", .missing) }
            let delta = ordered - received
            let facts = ["orderedGrams": "\(ordered)", "receivedGrams": "\(received)"]
            if delta == 0 { return Finding("consistent", .matched, facts: facts) }
            return Finding((delta > 0 ? "short_" : "over_") + "\(abs(delta))g", .difference, facts: facts)
        case .sum:
            return try total(request, docs, shipment: input.target)
        case .interval:
            return try interval(request, target: input.target, docs: docs)
        case .difference:
            guard let names = request.wholeMatch(of: #/名簿([A-Za-z0-9_.-]+(?:・[A-Za-z0-9_.-]+)*)(?:と提出[^A-Za-z0-9・]*)?/#),
                  let answers = try first.identifiers("提出") else { return Finding("incomplete", .missing) }
            let ids = names.1.split(separator: "・").map(String.init)
            let roster = Set(ids)
            try ProductWire.require(roster.count == ids.count && ids.count <= 128 && ids.allSatisfy(ProductWire.identifier))
            guard Set(answers).isSubset(of: roster) else { return Finding("review_roster", .difference) }
            let missing = roster.subtracting(answers).sorted()
            let facts = ["missingCount": "\(missing.count)"]
            return missing.isEmpty ? Finding("none", .matched, facts: facts)
                                   : Finding(missing.joined(separator: ","), .proposal, facts: facts)
        case .verification:
            guard let version = request.wholeMatch(of: #/修正版([A-Za-z0-9_.-]+)(?:の[^A-Za-z0-9]*)?/#)?.1,
                  let artifact = first.fields["成果物"], let end = first.fields["試験終了"]
            else { return Finding("uncertain", .missing) }
            guard artifact == String(version), end == artifact else { return Finding("unverified", .missing) }
            guard let report = first.fields["報告"], ProductWire.identifier(report)
            else { return Finding("uncertain", .missing) }
            guard let proof = input.verification else { return Finding("uncertain", .missing) }
            guard proof.scopeRef == input.target,
                  proof.required.allSatisfy({ $0.revision == artifact && $0.currentRevision == artifact }),
                  proof.checks.contains(where: { $0.evidenceRef == report }) else { throw ProductFailure.denied }
            let score = try EvalFolioVerification.score(proof)
            switch score.verdict {
            case .pass: return Finding("release", .matched, facts: ["revision": artifact, "evidence": report])
            case .fail: return Finding("unverified", .missing)
            case .unknown: return Finding("uncertain", .missing)
            }
        case .settlement:
            throw ProductFailure.invalid // Handled before checking document coverage.
        }
    }

    static func settlement(_ input: Request, covered: Bool) throws -> Finding {
        guard let op = input.operation, ProductWire.identifier(op) else { throw ProductFailure.invalid }
        let pending = Finding("reconcile", .pending, operation: op)
        if let ledger = input.ledger {
            try RunEvaluation.validateInput(ledger)
            guard ledger.caseRef == input.target, ledger.operationRef == op, ledger.traceRef != ledger.stateRef,
                  ledger.expected == 1, ledger.attempts.allSatisfy({ $0.id == op }),
                  ledger.receipts.allSatisfy({ $0.attemptId == op }) else { throw ProductFailure.denied }
            let count = Set(ledger.receipts.map(\.id)).count
            if count > 1 { return Finding("duplicate", .difference, operation: op, facts: ["accepted": "\(count)"]) }
        }
        guard covered, let text = input.docs.first, let source = input.sources.first else { return pending }
        let doc = try Document(text: text, origin: source.id)
        guard doc.fields["試行"] == op else { throw ProductFailure.denied }
        let ids = Set(try doc.identifiers("受理") ?? [])
        // A second ID in a document alone cannot establish two independent deliveries.
        guard let ledger = input.ledger, ids.count == 1, doc.fields["照会"] == nil,
              ids == Set(ledger.receipts.map(\.id)), try RunEvaluation.evaluate(ledger).verdict == "pass"
        else { return pending }
        return Finding("confirmed", .matched, operation: op, facts: ["accepted": "1"])
    }

    private static func meeting(_ input: Request, _ doc: Document) throws -> Finding {
        guard let args = input.request.wholeMatch(of: #/(.+?)の(?:([0-9]{4})年)?([0-9]{1,2})月([0-9]{1,2})日・第([0-9]+)版[^0-9第版]*/#)
        else { throw ProductFailure.invalid }
        let fields = try MeetingExtraction.evaluate(doc.input)
        if fields.gaps.contains(where: { $0.reason == "conflict" }) { return Finding("ask", .missing) }
        let values = Dictionary(uniqueKeysWithValues: fields.fields.map { ($0.field, $0.value) })
        guard let date = values["meetingDate"], let title = values["title"], let edition = values["revision"]
        else { return Finding("incomplete", .missing) }
        let parts = date.split(separator: "-")
        guard input.date == date, input.edition == edition, parts.count == 3, title.utf8.elementsEqual(args.1.utf8),
              args.2 == nil || args.2 == parts[0], Int(parts[1]) == Int(args.3),
              Int(parts[2]) == Int(args.4), edition == String(args.5) else { return Finding("stale", .missing) }
        guard case .candidate(let checked, _, _, _) = try MeetingExtraction.reviewMeetingDate(doc.input, requiredPages: [1]),
              checked == date else { return Finding("ask", .missing) }
        return Finding("suppress", .matched, facts: ["date": date, "edition": edition])
    }

    private static func total(_ request: String, _ docs: [Document], shipment: String) throws -> Finding {
        // Do not accept the trailing digits of e.g. a decimal or negative request.
        guard let count = request.wholeMatch(of: #/[^0-9+\-.,，−０-９]*([1-9][0-9]*)個[^0-9０-９]*/#),
              let target = Int(count.1) else { throw ProductFailure.invalid }
        var byOrigin = [String: String]()
        var byReceipt = [String: Int]()
        var total = 0
        for doc in docs {
            let text = doc.input.pages[0].text
            if let previous = byOrigin.updateValue(text, forKey: doc.input.sourceRef) {
                guard previous.utf8.elementsEqual(text.utf8) else { return Finding("conflicting_receipt", .difference) }
                continue
            }
            if let declared = doc.fields["出荷"], declared != shipment { throw ProductFailure.denied }
            guard let id = doc.fields["受領"], let value = try MeetingExtraction.measures(doc.input)["quantity"]
            else { return Finding("incomplete", .missing) }
            guard ProductWire.identifier(id), value.hasSuffix(" 個"), let n = Int(value.dropLast(2)), n > 0
            else { throw ProductFailure.invalid }
            if let prior = byReceipt.updateValue(n, forKey: id) {
                guard prior == n else { return Finding("conflicting_receipt", .difference) }
            } else {
                guard total <= Int.max - n else { throw ProductFailure.limit }
                total += n
            }
        }
        let facts = ["ordered": "\(target)", "received": "\(total)", "receipts": "\(byReceipt.count)"]
        if total == target { return Finding("complete", .matched, facts: facts) }
        return total > target ? Finding("over_\(total - target)", .difference, facts: facts)
                              : Finding("remaining_\(target - total)", .proposal, facts: facts)
    }

    private static func interval(_ request: String, target: String?, docs: [Document]) throws -> Finding {
        func minute(_ h: Substring, _ m: Substring?) throws -> Int {
            guard let hour = Int(h), let minutes = Int(m ?? "0"), hour < 24, minutes < 60 else {
                throw ProductFailure.invalid
            }
            return hour * 60 + minutes
        }
        func clock(_ value: String) throws -> Int {
            guard let x = value.wholeMatch(of: #/([0-9]{2}):([0-9]{2})/#) else { throw ProductFailure.invalid }
            return try minute(x.1, x.2)
        }
        guard let target, let x = request.wholeMatch(
            of: #/[^0-9+\-.,，−０-９午時分半〜]*([0-9]{1,2})時(?:([0-9]{1,2})分)?〜([0-9]{1,2})時(?:([0-9]{1,2})分)?(?:の[^0-9０-９時分半〜]*|まで)?/#
        ) else { throw ProductFailure.invalid }
        let start = try minute(x.1, x.2), end = try minute(x.3, x.4)
        try ProductWire.require(start < end)
        let facts = ["startMinute": "\(start)", "endMinute": "\(end)"]
        for doc in docs {
            guard let room = doc.fields["室"], let from = doc.fields["開始"], let to = doc.fields["終了"]
            else { return Finding("incomplete", .missing) }
            let a = try clock(from), b = try clock(to)
            try ProductWire.require(ProductWire.identifier(room) && a < b)
            if target == room && a < end && start < b { return Finding("overlap", .difference, facts: facts) }
        }
        return Finding("available", .matched, facts: facts)
    }
}
