import Carbon
import Foundation

struct Shortcut: Codable, Equatable {
    var key = "V"
    var control = true
    var shift = true
    var option = false
    var command = false

    private static let keyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D,
        "E": kVK_ANSI_E, "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H,
        "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L,
        "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O, "P": kVK_ANSI_P,
        "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X,
        "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "F1": kVK_F1, "F2": kVK_F2, "F3": kVK_F3, "F4": kVK_F4,
        "F5": kVK_F5, "F6": kVK_F6, "F7": kVK_F7, "F8": kVK_F8,
        "F9": kVK_F9, "F10": kVK_F10, "F11": kVK_F11, "F12": kVK_F12,
    ]

    static let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init)
        + (1...12).map { "F\($0)" }

    var code: UInt32? { Self.keyCodes[key].map(UInt32.init) }
    var isValid: Bool { code != nil && (control || option || command || key.count > 1) }
    var title: String {
        var parts = [String]()
        if control { parts.append("Control") }
        if option { parts.append("Option") }
        if shift { parts.append("Shift") }
        if command { parts.append("Command") }
        return (parts + [key]).joined(separator: " + ")
    }

    var modifiers: UInt32 {
        var flags = 0
        if control { flags |= controlKey }
        if option { flags |= optionKey }
        if shift { flags |= shiftKey }
        if command { flags |= cmdKey }
        return UInt32(flags)
    }
}

final class HotKey {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var activeID: UInt32 = 0
    private var shortcut: Shortcut?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func register(_ candidate: Shortcut) -> Bool {
        guard candidate.isValid, let code = candidate.code else { return false }
        if shortcut == candidate { return true }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), nil,
                                               MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                guard result == noErr, identifier.signature == 0x564E5348,
                      identifier.id == owner.activeID else { return OSStatus(eventNotHandledErr) }
                owner.action()
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }

        var replacement: EventHotKeyRef?
        let newID: UInt32 = activeID == 1 ? 2 : 1
        let identifier = EventHotKeyID(signature: 0x564E5348, id: newID)
        let result = RegisterEventHotKey(code, candidate.modifiers, identifier, GetApplicationEventTarget(),
                                         UInt32(kEventHotKeyExclusive), &replacement)
        guard result == noErr, let replacement else { return false }
        if let registration { UnregisterEventHotKey(registration) }
        registration = replacement
        activeID = newID
        shortcut = candidate
        return true
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
