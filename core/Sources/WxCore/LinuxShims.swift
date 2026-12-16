import Foundation

#if !canImport(Darwin)
extension String {
    /// Linux has no String Catalogs: the English text as written.
    init(localized text: String) { self = text }
}
#endif

#if canImport(Glibc)
import Glibc
#endif

/// Standard output a line at a time, even into a pipe or a Monitor. (On Linux, Swift 6
/// refuses glibc's global `stdout`: the same FILE*, looked up by name.)
public func lineBufferStandardOutput() {
    #if canImport(Glibc)
    if let symbol = dlsym(nil, "stdout"), let out = symbol.assumingMemoryBound(to: UnsafeMutablePointer<FILE>?.self).pointee {
        setvbuf(out, nil, _IOLBF, 0)
    }
    #else
    setvbuf(stdout, nil, _IOLBF, 0)
    #endif
}
