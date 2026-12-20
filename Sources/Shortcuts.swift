import Carbon
import AppKit

final class ShortcutService {
    private static let signature = OSType(0x43525A48) // CRZH
    private var handler: EventHandlerRef?
    private var registrations: [Chord: (UInt32, EventHotKeyRef)] = [:]
    private var nextID: UInt32 = 0
    private var held = Set<UInt32>()
    var pressed: ((Chord) -> Void)?

    func start() throws {
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let count = events.count
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout.size(ofValue: id), nil, &id)
            guard status == noErr, id.signature == ShortcutService.signature, let context else {
                return OSStatus(eventNotHandledErr)
            }
            let service = Unmanaged<ShortcutService>.fromOpaque(context).takeUnretainedValue()
            service.handle(id.id, GetEventKind(event))
            return noErr
        }, count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw Problem("Can't listen for shortcuts (\(String(status))).") }
    }

    private func handle(_ id: UInt32, _ kind: UInt32) {
        if kind == kEventHotKeyReleased {
            held.remove(id)
            return
        }
        guard held.insert(id).inserted,
              let key = registrations.first(where: { $0.value.0 == id })?.key else { return }
        pressed?(key)
    }

    // Keep existing keys until all new keys and the file are committed.
    func apply(_ config: Config, commit: () throws -> Void = {}) throws {
        let keys = Set(try config.validated().shortcuts.map(\.id))
        let previous = Set(registrations.keys)
        do {
            for key in keys.subtracting(previous) {
                nextID += 1
                let identifier = EventHotKeyID(signature: Self.signature, id: nextID)
                var ref: EventHotKeyRef?
                let status = RegisterEventHotKey(key.code, key.mask, identifier,
                    GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
                guard status == noErr, let ref else {
                    throw Problem("\(key.label) is in use or unavailable (\(String(status))).")
                }
                registrations[key] = (nextID, ref)
            }
            try commit()
        } catch {
            remove(keys.subtracting(previous))
            throw error
        }
        remove(previous.subtracting(keys))
    }

    private func remove(_ keys: Set<Chord>) {
        for key in keys {
            guard let (id, ref) = registrations.removeValue(forKey: key) else { continue }
            held.remove(id)
            UnregisterEventHotKey(ref)
        }
    }

    deinit {
        remove(Set(registrations.keys))
        if let handler { RemoveEventHandler(handler) }
    }
}

extension Chord {
    init(event: NSEvent) throws {
        var mask = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.shift) { mask |= shiftKey }
        if flags.contains(.command) { mask |= cmdKey }
        try self.init(code: UInt32(event.keyCode), mask: UInt32(mask))
    }
}
