import Carbon
import XCTest
@testable import BarPup

final class PlayHotKeyTests: XCTestCase {
    func testOnlyFirstPressAfterReleaseFires() {
        var key = PlayHotKey.Press()
        let down = UInt32(kEventHotKeyPressed)
        let up = UInt32(kEventHotKeyReleased)
        XCTAssertFalse(key.shouldFire(up))
        XCTAssertTrue(key.shouldFire(down))
        XCTAssertFalse(key.shouldFire(down))
        XCTAssertFalse(key.shouldFire(UInt32(kEventRawKeyRepeat)))
        XCTAssertFalse(key.shouldFire(down))
        XCTAssertFalse(key.shouldFire(up))
        XCTAssertTrue(key.shouldFire(down))
    }

    @MainActor
    func testConflictRequiresAnEnabledMatchingSystemShortcut() async {
        func shortcut(_ key: Int, _ flags: Int, enabled: Bool = true) -> [String: Any] {
            [kHISymbolicHotKeyCode as String: NSNumber(value:key),
             kHISymbolicHotKeyModifiers as String: NSNumber(value:flags),
             kHISymbolicHotKeyEnabled as String: NSNumber(value:enabled)]
        }
        let flags = controlKey | shiftKey
        let others = [shortcut(kVK_ANSI_B, flags, enabled:false),
                      shortcut(kVK_ANSI_B, flags | optionKey),
                      shortcut(kVK_ANSI_A, flags)]
        XCTAssertFalse(PlayHotKey.conflicts(with:others))
        XCTAssertTrue(PlayHotKey.conflicts(with:others + [shortcut(kVK_ANSI_B, flags)]))
    }
}
