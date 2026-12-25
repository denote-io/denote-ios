import SwiftUI

extension View {
    /// Shows a failure until the user closes it.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Something went wrong",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: {
            Text($0)
        }
    }

    /// Shows a short confirmation that goes away by itself.
    func notice(_ message: Binding<String?>) -> some View {
        overlay(alignment: .bottom) {
            if let text = message.wrappedValue {
                Text(text)
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect()
                    .padding()
                    .transition(.opacity)
                    .task(id: text) {
                        AccessibilityNotification.Announcement(text).post()
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { message.wrappedValue = nil }
                    }
            }
        }
        .animation(.default, value: message.wrappedValue)
    }

    /// Denote's paper and graphite behind lists and forms.
    func canvasBackground() -> some View {
        // Past the safe area, so it also shows behind the rounded corners of the keyboard.
        scrollContentBackground(.hidden).background { Color.canvas.ignoresSafeArea() }
    }

    /// The main action of an empty screen, readable on moss in light and dark.
    func primaryAction() -> some View {
        buttonStyle(.glassProminent).foregroundStyle(.canvas)
    }

    /// Runs `action` now and every `interval` while the view is on screen.
    func pollWhileVisible(every interval: Duration = .seconds(2), _ action: () async -> Void) async {
        while !Task.isCancelled {
            await action()
            try? await Task.sleep(for: interval)
        }
    }
}
