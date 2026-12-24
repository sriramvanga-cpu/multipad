import Foundation

/// Looks up a function Apple doesn't document, such as `MTDeviceStart` in
/// `PrivateFrameworks/MultitouchSupport`.
///
/// Returns nil if a macOS update has removed it, so one feature stops working instead of the app.
func privateFunction<T>(_ name: String, in framework: String) -> T? {
    let binary = "/System/Library/\(framework).framework/\((framework as NSString).lastPathComponent)"
    guard let library = dlopen(binary, RTLD_NOW), let symbol = dlsym(library, name) else { return nil }
    return unsafeBitCast(symbol, to: T.self)
}
