import SwiftUI

/// The Cc line of a workflow reply (spec §14.13): the people the user
/// copies, as chips, and a field offering names from the mailbox as they
/// are typed. Return or Tab takes a name; with nothing typed they go back
/// to the email, as Esc does.
struct WorkflowCcField: View {
    @Environment(AppModel.self) private var model
    @Bindable var writer: WorkflowWriter
    let kind: WorkflowKind
    /// Back to what is being written.
    let done: () -> Void
    @FocusState private var focused: Bool
    /// Which of the names offered ↑ and ↓ or Tab have reached; Return takes it.
    @State private var pick = 0

    var body: some View {
        let typed = writer.ccText.trimmingCharacters(in: .whitespaces)
        let suggestions = typed.isEmpty ? [] : (model.core?.suggestContactsNow(typed, limit: 5) ?? [])
            .filter { s in !writer.cc.contains { $0.email.lowercased() == s.email.lowercased() } }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text("Cc").font(TypeRole.workflowContext).foregroundStyle(.secondary)
                ForEach(writer.cc, id: \.email) { r in
                    HStack(spacing: Space.xs) {
                        Text(r.name?.isEmpty == false ? r.name! : r.email).lineLimit(1)
                        Button { writer.removeCc(r.email) } label: {
                            Image(systemName: "xmark").font(TypeRole.workflowKey)
                        }
                        .buttonStyle(.plain)
                        .hoverHelp("Remove \(r.email)")
                        .accessibilityLabel("Remove \(r.email)")
                    }
                    .font(TypeRole.workflowContext)
                    .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                    .background(Tone.workflow(kind).opacity(0.14), in: Capsule())
                }
                TextField(writer.cc.isEmpty ? "Name or address" : "Add another", text: $writer.ccText)
                    .font(TypeRole.workflowContent)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit {
                        // The name reached with ↑ and ↓ (the first, to
                        // start), else what was typed; nothing typed goes
                        // back to the email.
                        if !suggestions.isEmpty {
                            take(suggestions[min(pick, suggestions.count - 1)])
                        } else if typed.isEmpty {
                            leave()
                        } else {
                            // Not an address: the writer says so.
                            _ = writer.takeTypedCc()
                        }
                    }
                    .onKeyPress(.downArrow) {
                        guard !suggestions.isEmpty else { return .ignored }
                        pick = WorkflowWriteView.nextPick(pick, count: suggestions.count, back: false)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard !suggestions.isEmpty else { return .ignored }
                        pick = WorkflowWriteView.nextPick(pick, count: suggestions.count, back: true)
                        return .handled
                    }
                    .onChange(of: writer.ccText) { pick = 0 }
                    // Tab and ⇧Tab: through the names offered; with none,
                    // Tab goes back to the email, taking an address typed.
                    .onKeyPress(keys: [.tab, WorkflowWriteView.backtab], phases: .down) { press in
                        let back = press.key == WorkflowWriteView.backtab || press.modifiers.contains(.shift)
                        if !suggestions.isEmpty {
                            pick = WorkflowWriteView.nextPick(pick, count: suggestions.count, back: back)
                            return .handled
                        }
                        guard !back else { return .ignored }
                        if writer.takeTypedCc() { leave() }
                        return .handled
                    }
                    .onExitCommand { leave() }
                    .accessibilityLabel("Cc")
            }
            .padding(Space.xl)
            .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
            if !suggestions.isEmpty {
                // One row a name, with its address: two people of one name,
                // or one person's two addresses, are told apart.
                VStack(alignment: .leading, spacing: Space.hair) {
                    ForEach(Array(suggestions.enumerated()), id: \.element.email) { i, s in
                        let shown = WorkflowWriteView.offered(s)
                        let reached = i == min(pick, suggestions.count - 1)
                        Button { take(s) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                                Text(shown.title).lineLimit(1)
                                if let address = shown.address {
                                    Text(address).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
                            .background(reached ? Tone.workflow(kind).opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: Radius.control))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverHelp("Copy \(shown.title) (↑↓ or Tab, then Return)")
                        .accessibilityLabel(shown.address.map { "\(shown.title), \($0)" } ?? shown.title)
                        .accessibilityAddTraits(reached ? .isSelected : [])
                    }
                    Text("↑↓ or Tab to move, Return to choose")
                        .foregroundStyle(.secondary).padding(.horizontal, Space.m).padding(.top, Space.xs)
                }
                .font(TypeRole.workflowContext)
            }
        }
        // The line takes the keyboard as it opens, and each time it is
        // asked for (⇧⌘C from the email).
        .task(id: writer.ccAsked) {
            for _ in 0..<8 {
                focused = true
                try? await Task.sleep(for: .milliseconds(50))
                if focused { return }
            }
        }
    }

    /// A name offered: copied, and the field stays for another.
    private func take(_ address: AddressInfo) {
        writer.addCc(address)
        writer.ccText = ""
    }

    /// Back to the email; the line closes when nobody is on it.
    private func leave() {
        writer.closeCcIfEmpty()
        done()
    }
}
