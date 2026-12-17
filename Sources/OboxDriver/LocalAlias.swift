import Darwin
import Dispatch
import dnssd

/// One optional, interface-scoped mDNS name for an already enabled LAN listener.
/// The Driver owns this object and starts and stops it on the main queue.
final class LocalAlias {
    static let hostname = "obox.local"

    // The C context is an opaque number, never a pointer to a Swift object.
    // Removing its entry makes even a late reply from an earlier start harmless.
    private static var serial: UInt = 0
    private static var replies: [UInt: (Bool) -> Void] = [:]
    private var ticket: UInt = 0
    private var connection: DNSServiceRef?
    private var monitor: DispatchSourceTimer?
    private var accepted = false

    init() {}
    deinit { stop() }

    func start(address: LocalAddress, onChange: @escaping (Bool) -> Void) {
        stop()
        var ip = in_addr()
        guard address != .loopback, address.allows(address.ip),
              let name = address.interfaceName, inet_pton(AF_INET, address.ip, &ip) == 1 else {
            return onChange(false)
        }
        let index = if_nametoindex(name)
        // Zero would publish on *all* interfaces.
        func stillSelected() -> Bool {
            index != 0 && if_nametoindex(name) == index && LocalAddress.available().contains(address)
        }
        var ref: DNSServiceRef?
        guard stillSelected(), DNSServiceCreateConnection(&ref) == kDNSServiceErr_NoError, let ref else {
            return onChange(false)
        }
        connection = ref
        Self.serial += 1
        let id = Self.serial
        ticket = id
        Self.replies[id] = { [weak self] success in
            guard let self, self.ticket == id else { return }
            guard success, stillSelected() else {
                self.stop()
                return onChange(false)
            }
            if !self.accepted {
                self.accepted = true
                onChange(true)
            }
        }

        var record: DNSRecordRef?
        let result = DNSServiceRegisterRecord(
            ref, &record, DNSServiceFlags(kDNSServiceFlagsUnique),
            index, Self.hostname + ".", UInt16(kDNSServiceType_A), UInt16(kDNSServiceClass_IN),
            UInt16(MemoryLayout<in_addr>.size), &ip, 30, { _, _, _, error, context in
                guard let context else { return }
                let key = UInt(bitPattern: context)
                // Let DNS-SD finish processing the reply before a handler can deallocate its connection.
                DispatchQueue.main.async { LocalAlias.replies[key]?(error == kDNSServiceErr_NoError) }
            }, UnsafeMutableRawPointer(bitPattern: id))
        guard result == kDNSServiceErr_NoError, record != nil,
              DNSServiceSetDispatchQueue(ref, .main) == kDNSServiceErr_NoError else {
            stop()
            return onChange(false)
        }

        // A successful API call alone does not mean the name passed conflict detection.
        let deadline = DispatchTime.now() + 15
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self, self.ticket == id else { return }
            if (!self.accepted && DispatchTime.now() >= deadline) || !stillSelected() {
                Self.replies[id]?(false)
            }
        }
        monitor = timer
        timer.resume()
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        monitor?.cancel()
        monitor = nil
        Self.replies[ticket] = nil
        ticket = 0
        accepted = false
        // The dedicated connection owns its record and deregisters it at deallocation.
        if let ref = connection {
            connection = nil
            DNSServiceRefDeallocate(ref)
        }
    }
}
