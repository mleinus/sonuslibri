#if os(Linux)
import Foundation
import Synchronization

/// Commands to a drive through Linux's generic SCSI interface: the `SG_IO` request on the
/// drive's device (`/dev/sr0`, or its `/dev/sg` twin). In a container the device is passed in;
/// nothing else is needed, and nothing is mounted.
package final class SGTransport: SCSITransport {
    private let fd: Int32
    /// A drive takes one command at a time.
    private let sending = Mutex(())

    /// The kernel's `sg_io_hdr`, field for field (its header isn't among those Swift sees).
    private struct Header {
        var interface: Int32 = 0x53            // 'S'
        var direction: Int32 = -1
        var commandLength: UInt8 = 0
        var senseRoom: UInt8 = 0
        var vectors: UInt16 = 0
        var dataLength: UInt32 = 0
        var data: UnsafeMutableRawPointer?
        var command: UnsafeMutablePointer<UInt8>?
        var sense: UnsafeMutablePointer<UInt8>?
        var timeout: UInt32 = 0                // milliseconds
        var flags: UInt32 = 0
        var pack: Int32 = 0
        var user: UnsafeMutableRawPointer?
        var status: UInt8 = 0
        var maskedStatus: UInt8 = 0
        var messageStatus: UInt8 = 0
        var senseWritten: UInt8 = 0
        var hostStatus: UInt16 = 0
        var driverStatus: UInt16 = 0
        var residual: Int32 = 0
        var duration: UInt32 = 0
        var info: UInt32 = 0
        /// The kernel's block is 88 bytes, rounded up to its pointers' size.
        var padding: UInt32 = 0
    }

    package static var headerSize: Int { MemoryLayout<Header>.size }

    private static let request: UInt = 0x2285   // SG_IO
    private static let nothing: Int32 = -1, fromDrive: Int32 = -3

    /// Nil when the device can't be opened (not there, or not passed into the container).
    /// `forChanges` opens the drive for writing where that is allowed: the kernel passes some
    /// commands (unlocking the tray among them) on only from such a handle.
    package init?(device: String, forChanges: Bool = false) {
        // Without waiting: opening a drive with no disc in it otherwise fails.
        var opened = forChanges ? open(device, O_RDWR | O_NONBLOCK | O_CLOEXEC) : -1
        if opened < 0 { opened = open(device, O_RDONLY | O_NONBLOCK | O_CLOEXEC) }
        guard opened >= 0 else { return nil }
        fd = opened
    }

    deinit { close(fd) }

    package func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data {
        try sending.withLock { _ in
            var command = cdb
            var sense = [UInt8](repeating: 0, count: 64)
            var data = [UInt8](repeating: 0, count: max(count, 1))
            var header = Header()
            header.direction = count > 0 ? Self.fromDrive : Self.nothing
            header.commandLength = UInt8(command.count)
            header.senseRoom = UInt8(sense.count)
            header.dataLength = UInt32(count)
            header.timeout = UInt32(max(1, timeout) * 1000)
            let result = command.withUnsafeMutableBufferPointer { commandBytes in
                sense.withUnsafeMutableBufferPointer { senseBytes in
                    data.withUnsafeMutableBytes { dataBytes -> Int32 in
                        header.command = commandBytes.baseAddress
                        header.sense = senseBytes.baseAddress
                        header.data = count > 0 ? dataBytes.baseAddress : nil
                        return ioctl(fd, Self.request, &header)
                    }
                }
            }
            guard result == 0 else { throw SCSIFailure("The drive can't be reached (\(String(cString: strerror(errno)))).") }
            if header.senseWritten > 0, header.status != 0 || header.driverStatus & 0x08 != 0 {
                throw SCSIFailure(sense: Array(sense.prefix(Int(header.senseWritten))))
            }
            guard header.status == 0, header.hostStatus == 0, header.driverStatus & 0x0F == 0 else {
                throw SCSIFailure(header.hostStatus == 0x03 ? "The drive didn't answer in time." : "The drive didn't answer.")
            }
            return Data(data.prefix(max(0, count - Int(header.residual))))
        }
    }
}
#endif
