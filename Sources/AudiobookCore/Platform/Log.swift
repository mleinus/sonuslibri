import Foundation

/// Notes for whoever reads the program's log: the system log on the Mac, standard error
/// elsewhere (where a service manager or Docker collects it).
package enum Log {
    package static func note(_ message: String) {
        #if canImport(Darwin)
        NSLog("%@", message)
        #else
        FileHandle.standardError.write(Data((message + "\n").utf8))
        #endif
    }
}
