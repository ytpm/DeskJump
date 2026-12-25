import SwiftUI

/// Asks for a desktop's name.
struct RenameView: View {
    /// The desktop being renamed.
    let desktop: Desktop
    /// Called with the new name.
    let onSave: (String) -> Void
    /// Called when the user backs out.
    let onCancel: () -> Void

    /// The text being edited.
    @State private var name: String
    /// Puts the cursor in the name field.
    @FocusState private var isNameFocused: Bool

    /// Starts with the current custom name filled in.
    init(desktop: Desktop, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.desktop = desktop
        self.onSave = onSave
        self.onCancel = onCancel
        _name = State(initialValue: desktop.customName ?? "")
        Log.ui.debug("Rename opened for desktop \(desktop.number)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename \(desktop.name)")
                .font(.headline)
                .lineLimit(1)
            TextField(desktop.defaultName, text: $name)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($isNameFocused)
                .onSubmit { onSave(name) }
            Text("Leave it empty to go back to \(desktop.defaultName).")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Rename") { onSave(name) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(24)  // Room for the glass shadow.
        .onAppear { isNameFocused = true }
    }
}
