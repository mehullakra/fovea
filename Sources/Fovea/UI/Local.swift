import SwiftUI

/// Stands in for `@State`, which is a macro in recent SDKs and needs a compiler plugin that
/// only ships with full Xcode. This keeps the project buildable with the Command Line Tools.
@propertyWrapper struct Local<T>: DynamicProperty {
    final class Box: ObservableObject { @Published var v: T; init(_ v: T) { self.v = v } }
    @StateObject private var box: Box
    init(wrappedValue: @autoclosure @escaping () -> T) { _box = StateObject(wrappedValue: Box(wrappedValue())) }
    var wrappedValue: T { get { box.v } nonmutating set { box.v = newValue } }
    var projectedValue: Binding<T> { Binding(get: { box.v }, set: { box.v = $0 }) }
}
