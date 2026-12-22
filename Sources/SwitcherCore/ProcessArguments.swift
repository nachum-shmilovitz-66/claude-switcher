import Darwin
import Foundation

/// Reads the arguments a process was started with, to tell which account a running Claude uses.
public enum ProcessArguments {
    public static let folderSwitch = "--user-data-dir="
    /// Chromium also accepts one dash.
    private static let folderSwitches = [folderSwitch, "-user-data-dir="]

    /// The arguments of a running process of this user, or nil when it is gone.
    public static func of(pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return parse(Array(buffer.prefix(size)))
    }

    /// Layout of KERN_PROCARGS2: argc (Int32), executable path, NUL padding, argc arguments, environment.
    /// Stops after argc, before the environment.
    static func parse(_ bytes: [UInt8]) -> [String]? {
        guard bytes.count > 4 else { return nil }
        let count = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard count > 0 else { return nil }
        var index = 4
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < Int(count), index < bytes.count {
            let end = bytes[index...].firstIndex(of: 0) ?? bytes.count
            arguments.append(String(decoding: bytes[index..<end], as: UTF8.self))
            index = end + 1
        }
        return arguments.count == Int(count) ? arguments : nil
    }

    /// The data folder named in the arguments, or nil when Claude was started normally.
    public static func dataFolder(in arguments: [String]) -> String? {
        arguments.dropFirst().reversed().lazy.compactMap { argument in
            folderSwitches.first(where: argument.hasPrefix).map { String(argument.dropFirst($0.count)) }
        }.first
    }
}
