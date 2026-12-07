import Foundation

public enum ReverseAnalysisError: Error { case malformedBinary, invalidArgument, disabled, outputLimit, appEnumerationUnavailable }
public struct MachOSliceInfo {
    public let cpuType: UInt32
    public let is64Bit: Bool
    public let encrypted: Bool
}
public enum BinaryInspector {
    // Independent implementation, not original MachOInspector source.
    public static func inspect(_ url: URL) throws -> [MachOSliceInfo] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        func u32(_ offset: Int, _ little: Bool) throws -> UInt32 {
            guard offset >= 0, offset <= data.count - 4 else { throw ReverseAnalysisError.malformedBinary }
            let a = Array(data[offset..<offset+4])
            return little ? UInt32(a[0]) | UInt32(a[1]) << 8 | UInt32(a[2]) << 16 | UInt32(a[3]) << 24 : UInt32(a[3]) | UInt32(a[2]) << 8 | UInt32(a[1]) << 16 | UInt32(a[0]) << 24
        }
        func u64BE(_ offset: Int) throws -> UInt64 { UInt64(try u32(offset, false)) << 32 | UInt64(try u32(offset+4, false)) }
        func slice(_ base: Int, _ size: Int) throws -> MachOSliceInfo {
            guard base >= 0, size >= 28, base <= data.count, size <= data.count - base else { throw ReverseAnalysisError.malformedBinary }
            let magic = try u32(base, true)
            let little = magic == 0xfeedface || magic == 0xfeedfacf
            let is64 = magic == 0xfeedfacf || magic == 0xcffaedfe
            guard little || magic == 0xcefaedfe || magic == 0xcffaedfe else { throw ReverseAnalysisError.malformedBinary }
            let header = is64 ? 32 : 28
            guard size >= header else { throw ReverseAnalysisError.malformedBinary }
            let cpu = try u32(base+4, little), count = Int(try u32(base+16, little)), commandSize = Int(try u32(base+20, little))
            guard commandSize <= size-header, count <= commandSize/8 else { throw ReverseAnalysisError.malformedBinary }
            var position = base+header; let end = position+commandSize; var encrypted = false
            for _ in 0..<count {
                guard position <= end-8 else { throw ReverseAnalysisError.malformedBinary }
                let cmd = try u32(position, little), length = Int(try u32(position+4, little))
                guard length >= 8, length <= end-position else { throw ReverseAnalysisError.malformedBinary }
                if cmd == 0x21 || cmd == 0x2c {
                    guard length >= (cmd == 0x2c ? 24 : 20) else { throw ReverseAnalysisError.malformedBinary }
                    // The short-circuit operator rethrows its RHS autoclosure.
                    encrypted = try encrypted || u32(position+16, little) != 0
                }
                position += length
            }
            return MachOSliceInfo(cpuType: cpu, is64Bit: is64, encrypted: encrypted)
        }
        guard data.count >= 4 else { throw ReverseAnalysisError.malformedBinary }
        let magic = try u32(0, false)
        if magic == 0xcafebabe || magic == 0xcafebabf {
            let fat64 = magic == 0xcafebabf, count = Int(try u32(4, false)), stride = fat64 ? 32 : 20
            guard data.count >= 8, count <= (data.count-8)/stride else { throw ReverseAnalysisError.malformedBinary }
            return try (0..<count).map { i in
                let offset = 8+i*stride
                let start = fat64 ? try u64BE(offset+8) : UInt64(try u32(offset+8, false))
                let size = fat64 ? try u64BE(offset+16) : UInt64(try u32(offset+12, false))
                guard start <= UInt64(data.count), size <= UInt64(data.count)-start else { throw ReverseAnalysisError.malformedBinary }
                return try slice(Int(start), Int(size))
            }
        }
        return [try slice(0, data.count)]
    }
    public static func asciiStrings(_ url: URL, minimum: Int = 4, limit: Int = 2000) throws -> [String] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var result: [String] = [], run: [UInt8] = []
        func flush() { if run.count >= max(1, minimum), result.count < max(0, limit) { result.append(String(decoding: run, as: UTF8.self)) }; run.removeAll(keepingCapacity: true) }
        for byte in data {
            if (32...126).contains(byte) { if run.count < 16384 { run.append(byte) } }
            else { flush(); if result.count >= max(0, limit) { break } }
        }
        flush(); return result
    }
    public static func hexdump(_ url: URL, offset: UInt64 = 0, length: Int = 4096) throws -> String {
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        let data = try handle.read(upToCount: min(65536, max(0, length))) ?? Data()
        return stride(from: 0, to: data.count, by: 16).map { i in
            String(format: "%016llx  ", offset+UInt64(i)) + data[i..<min(i+16,data.count)].map { String(format: "%02x", $0) }.joined(separator: " ")
        }.joined(separator: "\n")
    }
}
