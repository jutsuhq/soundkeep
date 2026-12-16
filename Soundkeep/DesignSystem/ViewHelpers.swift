import SwiftUI

extension Binding {
    /// True while the optional holds a value; setting it to false clears the value, so a system dismiss resets it.
    func isPresent<T>() -> Binding<Bool> where Value == T? {
        Binding<Bool> {
            wrappedValue != nil
        } set: { isPresented in
            if !isPresented { wrappedValue = nil }
        }
    }
}

extension View {
    /// An alert with an OK button that shows while `message` holds a text.
    func errorAlert(_ title: LocalizedStringKey, message: Binding<String?>) -> some View {
        alert(title, isPresented: message.isPresent(), presenting: message.wrappedValue) { _ in
        } message: {
            Text($0)
        }
    }
}

func openAppSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}
