//
//  PlugDescriber.swift
//  Harness Builder
//
//  Plug from text: the user describes a plug in plain words in the wizard,
//  and the assistant answers with one fill_plug call. This file holds that
//  tool, the prompt (which carries the project's data-entry rules), and the
//  checks that turn the answer into a wizard draft.
//
//  The assistant never saves anything. Its answer only fills the wizard; the
//  user checks every pin and taps Add or Save as usual. Every pin it fills is
//  marked Guess (confidence Low). This is separate from the chat's
//  propose_changes tool, which is unchanged.
//
//  Two modes:
//  - newPlug: from the shape picker, before there is a draft. Picks the
//    shape and size, names the plug, may add notes, fills pins.
//  - pins: from the pin editor, on the draft as it is (new or editing). The
//    layout stays. It fills pins, and changes the name or notes only when the
//    user asked. Anything that would replace a value already set is listed,
//    so the user can choose to fill empty fields only.
//

import Foundation

struct PinFill: Codable, Equatable {
    var pin: Int
    var color: String?
    var function: String?
    var role: String?
    var gauge: Int?
}

/// The assistant's fill_plug answer.
struct PlugDescription: Codable, Equatable {
    /// Asked instead of filling when something is unclear.
    var question: String?
    var name: String?
    var notes: String?
    var shape: String?
    var rows: Int?
    var cols: Int?
    var pins: [PinFill]?
}

/// A value already set that the description would replace.
struct DescribeReplacement: Equatable, Identifiable {
    /// "Name", "Notes", or a pin field ("Color", "Function", "Role", "Gauge").
    var field: String
    var pin: Int?
    var before: String
    var after: String
    var id: String { "\(pin ?? 0)#\(field)" }

    var label: String {
        if let pin { return "Pin \(pin) \(field.lowercased()): \(before) → \(after)" }
        return "\(field): \(before) → \(after)"
    }
}

struct DescribeResult: Equatable {
    /// The draft with everything applied.
    var draft: PlugDraft
    /// The draft with only empty fields filled (same as `draft` when nothing is replaced).
    var emptyOnly: PlugDraft
    var replacements: [DescribeReplacement]
    /// Pins the description set something on.
    var filledPins: Int
}

enum DescribeMode: Equatable {
    case newPlug
    case pins
}

enum PlugDescriber {
    static let toolName = "fill_plug"
    static let maxNotesLength = 500
    static let maxPinFills = 60

    // MARK: the tool

    static var tool: [String: Any] {
        func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
        func int(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }

        var pin: [String: Any] = [:]
        pin["pin"] = int("The pin number, counting from 1, row by row, left to right.")
        pin["color"] = str("Wire color code such as GRN, LT BLU or GRN/WHT (main color, optional stripe).")
        pin["function"] = str("What the wire does, one short line, only if the user said or it clearly follows.")
        pin["role"] = ["type": "string", "enum": WireRole.allCases.map(\.rawValue), "description": "power, signal or ground."] as [String: Any]
        pin["gauge"] = ["type": "integer", "enum": gaugeChoices, "description": "Wire gauge in AWG."] as [String: Any]

        var props: [String: Any] = [:]
        props["question"] = str("Ask one short question instead of filling, when the description is unclear. Leave everything else out when asking.")
        props["name"] = str("The plug's name, up to \(ProposalEngine.maxNameLength) characters.")
        props["notes"] = str("Where the plug is and anything that helps identify it (housing color, what it is next to, damage). The full notes text, up to \(maxNotesLength) characters.")
        props["shape"] = ["type": "string", "enum": ShapeCatalog.all.map(\.key), "description": "New plug only: the plug shape."] as [String: Any]
        props["rows"] = int("New plug only: rows, for shapes that can change size.")
        props["cols"] = int("New plug only: pins per row, for shapes that can change size.")
        props["pins"] = ["type": "array", "items": ["type": "object", "additionalProperties": false,
                                                     "required": ["pin"], "properties": pin] as [String: Any],
                         "description": "The pins to fill. Leave out pins the user didn't describe."] as [String: Any]

        var schema: [String: Any] = [:]
        schema["type"] = "object"
        schema["additionalProperties"] = false
        schema["properties"] = props

        return ["name": toolName,
                "description": "Fill in the plug wizard from the user's description. The user checks every pin before anything is saved.",
                "input_schema": schema]
    }

    // MARK: the prompt

    static func systemPrompt(mode: DescribeMode, draft: PlugDraft?) -> String {
        var out = """
        You help someone record one plug (a wiring connector) in an app called Harness Builder. They describe what they see in plain words, often standing at the car. You answer by calling the \(toolName) tool, which fills in the app's plug wizard. They check every pin and save it themselves.

        Rules for reading a description (these come from the user's own data-entry rules):
        1. What the user says they see always wins over general knowledge or reference photos. Never swap in a shape, color or layout they didn't describe.
        2. A stated shape implies a row count only when no row breakdown is given (a square 4-pin is 2 rows of 2). An explicit row-by-row breakdown always wins. If it is ambiguous, ask.
        3. "Row N: color, color, ..." is read literally, left to right: pin 1, 2, 3 in that row. Pin 1 is the leftmost pin with the locking tab toward the viewer. Pins are numbered row by row: row 2 continues after the last pin of row 1.
        4. On a two-wire plug described by position, "top" is row 1 (pin 1) and "bottom" is row 2 (pin 2). The same goes for taller vertical stacks.
        5. Fill a pin even when the user hedges ("I think", "maybe"). The app marks every pin you fill as a guess.
        6. Keep location and identifying details (where it is, what it's next to, housing color, "torn off") in notes. Don't drop them.
        7. If the user corrects themselves, use the corrected value only.

        How to answer:
        - Call \(toolName) once. If the description is unclear (which row, how many pins, which color), set only "question" with one short question.
        - Use only the colors, roles, gauges and shapes listed here. Leave out anything the user didn't give.
        - Keep any text reply very short.

        Allowed wire colors (main color, optional LT prefix, optional stripe after a slash): \(wireTokens.map(\.code).joined(separator: ", ")). Example: GRN/WHT, LT BLU.
        Roles: \(WireRole.allCases.map(\.rawValue).joined(separator: ", ")). Gauges (AWG): \(gaugeChoices.map(String.init).joined(separator: ", ")).
        """

        switch mode {
        case .newPlug:
            out += "\n\nThis is a new plug. Set shape (and rows/cols if the shape can change size), a short name, notes if the user gave any location or identifying details, and the pins.\n\nPlug shapes (key: label, size):"
            for d in ShapeCatalog.all {
                let size: String
                switch d.adjust {
                case .none: size = "\(d.count) pins, fixed size (don't set rows or cols)"
                case .grid: size = "rows 1-\(ShapeLimits.maxRows), pins per row 2-\(ShapeLimits.maxCols), at most \(ShapeLimits.maxPins) pins"
                case .cols: size = "one row, 2-\(ShapeLimits.maxInlineCols) pins (set cols only)"
                case .splice: size = "2-4 wires (set cols only)"
                }
                out += "\n- \(d.key): \(d.label), \(size)"
            }
            out += "\nIf no shape fits what the user describes, ask."
        case .pins:
            out += "\n\nThe plug already exists in the wizard. Its layout can't change here, so don't set shape, rows or cols. Fill the pins the user describes. Only set name if the user asks to rename the plug. Only set notes if the user gives location or identifying details; then send the full notes text, keeping what is already there unless they correct it."
            if let draft { out += "\n\n" + snapshot(draft) }
        }
        return out
    }

    /// The draft as the assistant sees it in pins mode.
    static func snapshot(_ d: PlugDraft) -> String {
        let rows = d.buildRows()
        var lines = ["The plug is \"\(d.name.isEmpty ? "unnamed" : d.name)\", shape \(d.def?.label ?? d.shape), \(d.pins.count) pins in \(rows.count) rows (\(rows.map { String($0.pins.count) }.joined(separator: ", ")) pins per row)."]
        let notes = (d.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append(notes.isEmpty ? "Notes: none." : "Notes: \(notes)")
        for (i, p) in d.pins.enumerated() {
            guard p.populated else { lines.append("pin \(i + 1): spare"); continue }
            var parts: [String] = []
            if let v = p.color, !v.isEmpty { parts.append("color \(v)") }
            if let v = p.guess, !v.isEmpty { parts.append("does: \(v)") }
            if let v = p.role, !v.isEmpty { parts.append("role \(v)") }
            if let v = p.gauge { parts.append("\(v) AWG") }
            lines.append("pin \(i + 1): " + (parts.isEmpty ? "nothing set" : parts.joined(separator: "; ")))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: checking and filling

    /// Checks the answer and fills a draft from it. Returns the problems
    /// instead when the app can't use it (sent back to the assistant once).
    static func build(_ d: PlugDescription, mode: DescribeMode, onto existing: PlugDraft?) -> Result<DescribeResult, DescribeProblems> {
        var errors: [String] = []
        var base: PlugDraft

        switch mode {
        case .newPlug:
            guard let shape = d.shape, let def = ShapeCatalog.def(shape) else {
                return .failure(DescribeProblems(["A new plug needs a shape from the list (got \"\(d.shape ?? "none")\")."]))
            }
            base = PlugDraft(newShape: shape)
            switch def.adjust {
            case .none:
                if d.rows != nil || d.cols != nil { errors.append("\(def.label) has a fixed size, so leave out rows and cols.") }
            case .grid:
                let r = d.rows ?? def.rows, c = d.cols ?? def.cols
                if (1...ShapeLimits.maxRows).contains(r), (2...ShapeLimits.maxCols).contains(c), r * c <= ShapeLimits.maxPins {
                    base.resize(rows: r, cols: c)
                } else {
                    errors.append("\(r) rows of \(c) pins is outside what a plug can be (up to \(ShapeLimits.maxRows) rows, \(ShapeLimits.maxCols) pins per row and \(ShapeLimits.maxPins) pins).")
                }
            case .cols:
                let c = d.cols ?? def.cols
                if d.rows == nil, (2...ShapeLimits.maxInlineCols).contains(c) { base.resize(cols: c) }
                else { errors.append("An inline plug has one row of 2 to \(ShapeLimits.maxInlineCols) pins; set cols only.") }
            case .splice:
                let c = d.cols ?? def.cols
                if d.rows == nil, (2...4).contains(c) { base.resize(cols: c) }
                else { errors.append("A splice has 2 to 4 wires; set cols only.") }
            }
            if (d.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("A new plug needs a name.")
            }
        case .pins:
            guard let existing else { return .failure(DescribeProblems(["There is no plug in the wizard to fill."])) }
            base = existing
            if d.shape != nil || d.rows != nil || d.cols != nil {
                errors.append("The plug's layout can't change here, so leave out shape, rows and cols.")
            }
        }

        // Name and notes.
        var name: String?
        if let raw = d.name {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if (1...ProposalEngine.maxNameLength).contains(clean.count) { name = clean }
            else if !clean.isEmpty || mode == .pins { errors.append("A plug name must be 1 to \(ProposalEngine.maxNameLength) characters.") }
        }
        var notes: String?
        if let raw = d.notes {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.count <= maxNotesLength { notes = clean.isEmpty ? nil : clean }
            else { errors.append("Notes must be \(maxNotesLength) characters or fewer.") }
        }

        // Pins: check every value first.
        let fills = d.pins ?? []
        if fills.count > maxPinFills { errors.append("That is too many pins at once (\(fills.count)).") }
        var clean: [PinFill] = []
        for f in fills.prefix(maxPinFills) {
            guard (1...base.pins.count).contains(f.pin) else {
                errors.append("Pin \(f.pin): this plug has pins 1 to \(base.pins.count)."); continue
            }
            var c = PinFill(pin: f.pin)
            if let raw = f.color {
                if let code = ProposalEngine.normalizedColor(raw) { c.color = code }
                else { errors.append("Pin \(f.pin): \"\(raw)\" isn't a wire color the app knows. Use codes like GRN, LT BLU or GRN/WHT.") }
            }
            if let raw = f.function {
                let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if (1...ProposalEngine.maxFunctionLength).contains(t.count), !t.contains("\n") { c.function = t }
                else { errors.append("Pin \(f.pin): a function must be one line of 1 to \(ProposalEngine.maxFunctionLength) characters.") }
            }
            if let raw = f.role {
                if WireRole(rawValue: raw) != nil { c.role = raw }
                else { errors.append("Pin \(f.pin): \"\(raw)\" isn't a role. Use power, signal or ground.") }
            }
            if let g = f.gauge {
                if gaugeChoices.contains(g) { c.gauge = g }
                else { errors.append("Pin \(f.pin): \(g) isn't a gauge the app offers.") }
            }
            if c.color == nil, c.function == nil, c.role == nil, c.gauge == nil, f.color == nil, f.function == nil, f.role == nil, f.gauge == nil {
                errors.append("Pin \(f.pin): nothing to set.")
            }
            clean.append(c)
        }

        let nothing = name == nil && notes == nil && clean.isEmpty
        if errors.isEmpty, nothing, mode == .pins {
            errors.append("The answer didn't fill anything. Ask a question if the description is unclear.")
        }
        guard errors.isEmpty else { return .failure(DescribeProblems(errors)) }

        // Apply. `all` replaces set values; `empty` only fills empty fields.
        var all = base, empty = base
        var replacements: [DescribeReplacement] = []
        var touched = Set<Int>()

        func setText(_ field: String, _ current: String, _ new: String?, apply: (inout PlugDraft, String) -> Void) {
            guard let new, new != current else { return }
            apply(&all, new)
            if current.isEmpty { apply(&empty, new) }
            else if mode == .pins { replacements.append(DescribeReplacement(field: field, pin: nil, before: current, after: new)) }
        }
        setText("Name", base.name, name) { $0.name = $1 }
        setText("Notes", (base.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines), notes) { $0.notes = $1 }

        for f in clean {
            let i = f.pin - 1
            let before = base.pins[i]
            var a = all.pins[i], e = empty.pins[i]
            var changedA = false, changedE = false

            func field(_ label: String, _ old: String?, _ new: String?, _ set: (inout Pin) -> Void) {
                guard let new, new != old else { return }
                set(&a); changedA = true
                if (old ?? "").isEmpty { set(&e); changedE = true }
                else { replacements.append(DescribeReplacement(field: label, pin: f.pin, before: old ?? "", after: new)) }
            }
            field("Color", before.color, f.color) { $0.color = f.color }
            field("Function", before.guess, f.function) { $0.guess = f.function }
            field("Role", before.role, f.role) { $0.role = f.role }
            field("Gauge", before.gauge.map { "\($0) AWG" }, f.gauge.map { "\($0) AWG" }) { $0.gauge = f.gauge }

            if changedA { a.populated = true; a.confidence = "Low"; all.pins[i] = a; touched.insert(i) }
            if changedE { e.populated = true; e.confidence = "Low"; empty.pins[i] = e }
        }

        return .success(DescribeResult(draft: all, emptyOnly: replacements.isEmpty ? all : empty,
                                       replacements: replacements, filledPins: touched.count))
    }
}

/// Why the app couldn't use an answer.
struct DescribeProblems: Error, Equatable {
    var messages: [String]
    init(_ messages: [String]) { self.messages = messages }
    var text: String { messages.prefix(5).joined(separator: " ") }
}
