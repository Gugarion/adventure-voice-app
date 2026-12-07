import Foundation

/// Finding a table by its short code (TableCode), the way in for a person who can't tap or scan a link: the
/// host reads K7M-P3X out, a friend types it. The code itself carries nothing, so something has to remember
/// which table it stands for. No free service does that yet, so the app doesn't show codes; a lookup service
/// becomes one more adapter of this port.
///
/// A code only ever stands for a link that may be shared (a table nearby, or an iCloud invite), never for a
/// phone's own way back to its seat. An adapter that keeps codes on a server keeps the iCloud invite there too,
/// so it must keep it as private as the invite link itself.
protocol TableCodeLookup: Sendable {
    /// The table a code stands for, or nil when no table has it (never listed, withdrawn or expired).
    func find(_ code: TableCode) async throws -> JoinTarget?
    /// Lists a table under a code, so friends can type it in.
    func publish(_ target: JoinTarget, as code: TableCode) async throws
    /// Takes a code down, for example when the host stops sharing the table.
    func withdraw(_ code: TableCode) async throws
}

enum TableCodeError: Error, Equatable {
    /// The code already stands for another table: pick a new one.
    case taken
    /// A phone's own way back to its seat can't be given a code.
    case notShareable
}

/// Codes kept in memory, for tests and for anything that serves codes from its own storage.
actor MemoryTableCodes: TableCodeLookup {
    private var tables: [TableCode: JoinTarget] = [:]

    init() {}

    func find(_ code: TableCode) async throws -> JoinTarget? { tables[code] }

    func publish(_ target: JoinTarget, as code: TableCode) async throws {
        guard target.isShareable else { throw TableCodeError.notShareable }
        if let existing = tables[code], existing != target { throw TableCodeError.taken }
        tables[code] = target
    }

    func withdraw(_ code: TableCode) async throws { tables[code] = nil }
}
