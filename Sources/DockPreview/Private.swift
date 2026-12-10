import ApplicationServices
import Foundation

// Private / undeclared system calls. These are the same ones used by other
// window switchers (AltTab, DockDoor); there is no public API to map an
// accessibility window to its window id or to focus one specific window.

@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: inout CGWindowID) -> AXError

@_silgen_name("GetProcessForPID") @discardableResult
func GetProcessForPID(_ pid: pid_t, _ psn: inout ProcessSerialNumber) -> OSStatus

@_silgen_name("_SLPSSetFrontProcessWithOptions") @discardableResult
func _SLPSSetFrontProcessWithOptions(_ psn: inout ProcessSerialNumber, _ windowID: CGWindowID, _ mode: UInt32) -> CGError

@_silgen_name("SLPSPostEventRecordTo") @discardableResult
func SLPSPostEventRecordTo(_ psn: inout ProcessSerialNumber, _ bytes: inout UInt8) -> CGError

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> Int32

@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ windowIDs: CFArray) -> CFArray

/// Whether the window server has the window on any Space. Helper windows that an
/// app keeps around but has ordered out (search popups, hidden web views) are on none.
func windowIsOnSomeSpace(_ windowID: CGWindowID) -> Bool {
    let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [windowID] as CFArray) as? [Any]
    return !(spaces ?? []).isEmpty
}

/// Makes `windowID` the key window of the process `psn`.
func makeKeyWindow(_ psn: inout ProcessSerialNumber, _ windowID: CGWindowID) {
    var bytes = [UInt8](repeating: 0, count: 0xf8)
    bytes[0x04] = 0xf8
    bytes[0x3a] = 0x10
    var wid = windowID
    memcpy(&bytes[0x3c], &wid, MemoryLayout<UInt32>.size)
    memset(&bytes[0x20], 0xff, 0x10)
    bytes[0x08] = 0x01
    SLPSPostEventRecordTo(&psn, &bytes[0])
    bytes[0x08] = 0x02
    SLPSPostEventRecordTo(&psn, &bytes[0])
}

// MARK: - Accessibility helpers

func axValue<T>(_ element: AXUIElement, _ attribute: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value as? T
}

/// Frame of an accessibility element in AX coordinates (origin top-left of the primary display).
func axFrame(_ element: AXUIElement) -> CGRect? {
    var posRef: CFTypeRef?
    var sizeRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
          let posRef, let sizeRef,
          CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID()
    else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(posRef as! AXValue, .cgPoint, &origin)
    AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
    return CGRect(origin: origin, size: size)
}
