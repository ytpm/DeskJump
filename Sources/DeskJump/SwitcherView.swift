import SwiftUI

/// The quick switcher's search text, results and selection.
@Observable
final class SwitcherModel {
    /// Every desktop that can be picked.
    let desktops: [Desktop]
    /// What the user typed. Typing selects the best match.
    var query = "" {
        didSet {
            selectedIndex = 0
            Log.ui.debug("Switcher search has \(self.results.count) results")
        }
    }
    /// The highlighted row.
    private(set) var selectedIndex = 0

    /// Starts with every desktop listed and the first one selected.
    init(desktops: [Desktop]) {
        self.desktops = desktops
        Log.ui.debug("Switcher opened with \(desktops.count) desktops")
    }

    /// Desktops that match the search. Names that start with the text come first.
    var results: [Desktop] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return desktops }
        let matches = desktops.filter { $0.name.localizedStandardContains(text) || String($0.number) == text }
        let startsWithText = { (desktop: Desktop) in
            desktop.name.range(of: text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
        return matches.filter(startsWithText) + matches.filter { !startsWithText($0) }
    }

    /// The highlighted desktop, or nil when nothing matches.
    var selected: Desktop? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : nil
    }

    /// Moves the highlight up or down, wrapping at the ends.
    func moveSelection(by offset: Int) {
        let count = results.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + offset + count) % count
        Log.ui.debug("Switcher selection is row \(self.selectedIndex)")
    }
}

/// The quick switcher: type a few letters, press Return, and jump.
struct SwitcherView: View {
    /// Search text, results and selection.
    @State var model: SwitcherModel
    /// Called with the desktop the user picked.
    let onPick: (Desktop) -> Void
    /// Puts the cursor in the search field.
    @FocusState private var isSearchFocused: Bool

    /// Height of one row.
    private static let rowHeight: CGFloat = 40
    /// Rows shown before the list scrolls.
    private static let maxVisibleRows = 8
    /// Height the list keeps while searching, so the panel does not jump around.
    private var listHeight: CGFloat {
        CGFloat(min(max(model.desktops.count, 1), Self.maxVisibleRows)) * Self.rowHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Jump to desktop", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($isSearchFocused)
                .padding(.horizontal, 20)
                .frame(height: 56)
                .onSubmit(pickSelected)
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.upArrow) { move(by: -1) }
            Divider()
            list
                .frame(height: listHeight)
                .padding(8)
        }
        .frame(width: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(24)  // Room for the glass shadow.
        .onAppear { isSearchFocused = true }
    }

    /// The matching desktops, or a message when there are none.
    @ViewBuilder private var list: some View {
        if model.results.isEmpty {
            Text("No desktop with that name")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.results) { desktop in
                            row(for: desktop)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.selectedIndex) {
                    if let id = model.selected?.id { proxy.scrollTo(id) }
                }
            }
        }
    }

    /// One desktop in the list.
    private func row(for desktop: Desktop) -> some View {
        let isSelected = desktop == model.selected
        return Button {
            onPick(desktop)
        } label: {
            HStack(spacing: 12) {
                Text("\(desktop.number)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 20, alignment: .trailing)
                Text(desktop.name)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(desktop.isVisible ? "\(desktop.displayName) · showing" : desktop.displayName)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: Self.rowHeight)
            .background(isSelected ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Picks the highlighted desktop.
    private func pickSelected() {
        guard let desktop = model.selected else {
            Log.ui.debug("Return pressed with no match")
            return
        }
        onPick(desktop)
    }

    /// Moves the highlight and keeps the key from also moving the text cursor.
    private func move(by offset: Int) -> KeyPress.Result {
        model.moveSelection(by: offset)
        return .handled
    }
}
