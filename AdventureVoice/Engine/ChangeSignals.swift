import Foundation
#if canImport(Combine)
import Combine
#endif

// On Apple platforms `ObservableObject` and `@Published` come from Combine and drive SwiftUI. Other platforms
// have no Combine, so this file supplies the same two names with the same meaning: an object says "I'm about
// to change" whenever one of its published properties is set. A screen on Android, or a test, listens with
// `ObjectChanges.observe`. The shared code is written once and reads the same everywhere.
#if !canImport(Combine)

protocol ObservableObject: AnyObject {}

extension ObservableObject {
    /// For the places that announce a change by hand: `objectWillChange.send()`.
    var objectWillChange: ObjectChanges.Signal { ObjectChanges.Signal(object: self) }
}

enum ObjectChanges {
    struct Signal {
        fileprivate let object: AnyObject
        func send() { ObjectChanges.willChange(object) }
    }

    /// Keeps a listener alive; let go of it (or call `cancel`) to stop listening.
    final class Listener {
        fileprivate let id = UUID()
        fileprivate let key: ObjectIdentifier
        fileprivate init(key: ObjectIdentifier) { self.key = key }
        func cancel() { ObjectChanges.remove(self) }
        deinit { ObjectChanges.remove(self) }
    }

    private struct Entry { weak var object: AnyObject?; var handlers: [UUID: () -> Void] }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var entries: [ObjectIdentifier: Entry] = [:]

    /// Calls `handler` each time `object` is about to change, on whichever thread changes it.
    static func observe(_ object: AnyObject, _ handler: @escaping () -> Void) -> Listener {
        let listener = Listener(key: ObjectIdentifier(object))
        lock.lock(); defer { lock.unlock() }
        var entry = entries[listener.key].flatMap { $0.object === object ? $0 : nil } ?? Entry(object: object, handlers: [:])
        entry.handlers[listener.id] = handler
        entries[listener.key] = entry
        return listener
    }

    static func willChange(_ object: AnyObject) {
        lock.lock()
        let key = ObjectIdentifier(object)
        var handlers: [() -> Void] = []
        if let entry = entries[key] {
            if entry.object === object { handlers = Array(entry.handlers.values) } else { entries[key] = nil }   // an old object's leftovers
        }
        lock.unlock()
        for handler in handlers { handler() }
    }

    private static func remove(_ listener: Listener) {
        lock.lock(); defer { lock.unlock() }
        entries[listener.key]?.handlers[listener.id] = nil
        if entries[listener.key]?.handlers.isEmpty == true { entries[listener.key] = nil }
    }
}

@propertyWrapper
struct Published<Value> {
    private var value: Value
    init(wrappedValue: Value) { value = wrappedValue }

    @available(*, unavailable, message: "@Published belongs on a property of a class")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    static subscript<Owner: AnyObject>(_enclosingInstance owner: Owner,
                                      wrapped wrappedKeyPath: ReferenceWritableKeyPath<Owner, Value>,
                                      storage storageKeyPath: ReferenceWritableKeyPath<Owner, Published<Value>>) -> Value {
        get { owner[keyPath: storageKeyPath].value }
        set {
            ObjectChanges.willChange(owner)
            owner[keyPath: storageKeyPath].value = newValue
        }
    }
}

#endif

/// Listening to a shared object's changes, written once for every platform. Keep what it returns for as long
/// as you want to listen.
enum ChangeWatch {
    #if canImport(Combine)
    static func observe<T: ObservableObject>(_ object: T, _ handler: @escaping () -> Void) -> AnyObject
    where T.ObjectWillChangePublisher == ObservableObjectPublisher {
        object.objectWillChange.sink { _ in handler() }
    }
    #else
    static func observe<T: ObservableObject>(_ object: T, _ handler: @escaping () -> Void) -> AnyObject {
        ObjectChanges.observe(object, handler)
    }
    #endif
}

/// Whether the app is in front of the player. Each platform's shell answers this for the shared code.
enum AppPresence {
    case active, inactive, background
}
