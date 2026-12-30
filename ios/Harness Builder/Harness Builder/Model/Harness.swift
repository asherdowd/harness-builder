//
//  Harness.swift
//  Harness Builder
//
//  Data model. Field names match the harness JSON used by the web app, so the
//  same files decode here. Unknown keys in the JSON are ignored.
//

import Foundation

// MARK: - Pin

/// One wire slot in a plug.
struct Pin: Codable, Hashable {
    var position: Int
    var populated: Bool
    var color: String?          // e.g. "BRN/BLK", "LT BLU"
    var guess: String?          // what the wire does
    var confidence: String?     // "High", "Med-High", "Med", "Low-Med", "Low"
    var netId: String?          // same netId = same electrical net
    var netType: String?        // which harness group the pin belongs to
    var colorNote: String?
    var colorCrossRef: ColorCrossRef?
    var role: String?           // app-only: "power", "signal" or "ground" (set by hand)
    var gauge: Int?             // app-only: wire gauge in AWG (optional)
    var test: PinTest?          // app-only: the last continuity test of this pin

    init(position: Int,
         populated: Bool = true,
         color: String? = nil,
         guess: String? = nil,
         confidence: String? = "High",
         netId: String? = nil,
         netType: String? = nil,
         colorNote: String? = nil,
         colorCrossRef: ColorCrossRef? = nil,
         role: String? = nil,
         gauge: Int? = nil,
         test: PinTest? = nil) {
        self.position = position
        self.populated = populated
        self.color = color
        self.guess = guess
        self.confidence = confidence
        self.netId = netId
        self.netType = netType
        self.colorNote = colorNote
        self.colorCrossRef = colorCrossRef
        self.role = role
        self.gauge = gauge
        self.test = test
    }

    enum CodingKeys: String, CodingKey {
        case position, populated, color, guess, confidence, netId, netType, colorNote, colorCrossRef, role, gauge, test
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        position = try c.decode(Int.self, forKey: .position)
        populated = try c.decodeIfPresent(Bool.self, forKey: .populated) ?? true
        color = try c.decodeIfPresent(String.self, forKey: .color)
        guess = try c.decodeIfPresent(String.self, forKey: .guess)
        confidence = try c.decodeIfPresent(String.self, forKey: .confidence)
        netId = try c.decodeIfPresent(String.self, forKey: .netId)
        netType = try c.decodeIfPresent(String.self, forKey: .netType)
        colorNote = try c.decodeIfPresent(String.self, forKey: .colorNote)
        colorCrossRef = try c.decodeIfPresent(ColorCrossRef.self, forKey: .colorCrossRef)
        role = try c.decodeIfPresent(String.self, forKey: .role)
        gauge = try c.decodeIfPresent(Int.self, forKey: .gauge)
        test = try c.decodeIfPresent(PinTest.self, forKey: .test)
    }
}

// MARK: - Continuity test record (app-only)

/// The last continuity test of one pin. Cleared when the pin's wiring changes.
struct PinTest: Codable, Hashable {
    enum Result: String, Codable {
        case pass       // read within the limit (or the part's expected value)
        case flag       // read too high, or no continuity
        case problem    // the user marked it a problem
        case part       // a diode, fuse, switch or relay: can't be tested with continuity
        case off        // the wire goes off canvas; the user accepted it
    }
    var result: Result
    /// Ohms after the leads were zeroed. nil when no reading was taken.
    var ohms: Double?
    /// When it was tested (ISO 8601).
    var date: String
    /// The meter used, or nil when the user tapped OK without one.
    var meter: String?
    /// The pin's confidence before a flag set it to Low, so a pass can put it back.
    var priorConfidence: String?

    /// Passed, has a part that can't be tested, or goes off canvas and was accepted.
    var isDone: Bool { result == .pass || result == .part || result == .off }
}

/// One pin on a plug, by plug id and pin number (1-based).
struct PinKey: Codable, Hashable {
    var plug: String
    var pin: Int
}

/// A part in the path between two pins: a resistor, a diode, or a fuse, switch or relay.
struct WirePart: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case resistor, diode, fuse
        var label: String {
            switch self {
            case .resistor: return "Resistor"
            case .diode: return "Diode"
            case .fuse: return "Fuse, switch or relay"
            }
        }
    }
    var a: PinKey
    var b: PinKey
    var kind: Kind
    /// Expected ohms (resistor only).
    var ohms: Double?
    /// Allowed difference as a fraction of `ohms` (0.1 = ±10%).
    var tolerance: Double?
    /// True when the assistant filled it in and the user hasn't confirmed it.
    var guess: Bool?

    func joins(_ x: PinKey, _ y: PinKey) -> Bool { (a == x && b == y) || (a == y && b == x) }

    /// True when a reading is within the expected value.
    func accepts(_ reading: Double) -> Bool {
        guard kind == .resistor, let ohms else { return false }
        return abs(reading - ohms) <= ohms * (tolerance ?? 0.1)
    }

    var summary: String {
        switch kind {
        case .resistor:
            let t = Int(((tolerance ?? 0.1) * 100).rounded())
            return "Resistor \(ohms.map { MeterFormat.ohms($0) } ?? "?") ± \(t)%"
        case .diode, .fuse: return kind.label
        }
    }
}

/// Result of comparing a wire color against other wires with the same function.
struct ColorCrossRef: Codable, Hashable {
    var matchCount: Int?
    var isOrphan: Bool?
    var signal: String?
}

// MARK: - Row

struct Row: Codable, Hashable {
    var row: Int
    var positions: Int
    var pins: [Pin]
}

// MARK: - Connector (a "plug" in the UI)

/// A link from a plug to a plug on another harness (used by components).
struct PlugLink: Codable, Hashable {
    var hid: String   // harness id
    var cid: String   // connector id
}

struct Connector: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var displayName: String?
    var location: String?
    var shape: String
    var shapeNote: String?
    var housingColor: String?
    var totalPositions: Int?
    var populatedPositions: Int?
    var rows: [Row]
    var description: String?
    var anomalies: [String]?
    var status: String?
    var condition: String?
    var buildAction: String?
    var partNumber: String?
    var gender: String?
    var sameCircuitAs: [String]?
    var shapeProvisional: Bool?
    var membershipUncertain: Bool?
    var hasOpenIssue: Bool?

    // App-only fields (not in the web app's data files)
    var custom: Bool?           // built by the user in the app
    var noRef: Bool?            // hide the reference tag (component copies)
    var link: PlugLink?         // logical link to a plug on another harness
    var locked: String?         // date (ISO 8601) the plug passed a full continuity test; nil = unlocked

    /// The name shown in the app.
    var title: String { displayName ?? name }

    /// All pins in reading order, numbered from 1 across rows.
    var flatPins: [FlatPin] {
        var out: [FlatPin] = []
        var n = 0
        for (rowIndex, r) in rows.enumerated() {
            for p in r.pins {
                n += 1
                out.append(FlatPin(number: n, rowIndex: rowIndex, pin: p))
            }
        }
        return out
    }

    var pinCount: Int { totalPositions ?? flatPins.count }
}

/// A pin together with its overall number (1-based, reading order).
struct FlatPin: Hashable {
    var number: Int
    var rowIndex: Int
    var pin: Pin
}

// MARK: - Harness (one tab)

enum HarnessKind: String, Codable {
    case harness
    case component
}

struct Harness: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var tab: String?            // short label for the tab; nil = use title
    var kind: HarnessKind
    var connectors: [Connector]
    /// App-only: parts in the path between two pins (resistors, diodes, fuses).
    var parts: [WirePart]? = nil

    var tabLabel: String { tab ?? title }
}

// MARK: - Whole app state (what gets saved on the device)

struct AppState: Codable, Equatable {
    var harnesses: [Harness]
    var activeID: String

    /// First-open state: one empty harness.
    static func blank() -> AppState {
        AppState(harnesses: [Harness(id: "H1", title: "My harness", tab: nil, kind: .harness, connectors: [])],
                 activeID: "H1")
    }
}
