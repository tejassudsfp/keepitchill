import SwiftUI

/// Ask questions about the Mac in plain English, answered on-device from what Keep It Chill measures.
struct AskDetail: View {
    @Environment(AppStore.self) private var store
    private let draft = State(initialValue: "")
    private let focused = FocusState<Bool>()

    static let suggestions = [
        "Why is my Mac slow right now?",
        "What's using the most battery?",
        "What has been busiest today?",
        "Is anything keeping my Mac awake?",
        "How can I free up space?",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.settings.aiEnabled {
                Notice(symbol: "apple.intelligence", title: "Apple Intelligence is off",
                       text: "Turn it on in Keep It Chill's Settings to ask about your Mac.")
            } else if store.aiStatus != .available {
                Notice(symbol: "apple.intelligence", title: "Apple Intelligence isn't available", text: store.aiStatus.message)
            } else {
                inputCard
                if store.conversation.isEmpty {
                    suggestionsCard
                } else {
                    ForEach(store.conversation.reversed()) { turn in
                        TurnCard(turn: turn)
                    }
                    HStack {
                        Spacer()
                        Button("Clear conversation") { store.clearConversation() }
                            .buttonStyle(.ds(.ghost))
                            .disabled(store.isAnswering)
                    }
                }
                Text("Answers come from Apple's on-device model, using only what Keep It Chill measures on this Mac. Nothing is sent anywhere. Check anything important before acting on it.")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .onAppear { focused.wrappedValue = true }
    }

    private var inputCard: some View {
        Surface(padding: 10, glow: DS.violet) {
            HStack(spacing: 8) {
                Image(systemName: "apple.intelligence")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DS.violet)
                TextField("Ask about your Mac…", text: draft.projectedValue)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused(focused.projectedValue)
                    .onSubmit(send)
                    .disabled(store.isAnswering)
                if store.isAnswering {
                    ProgressView().controlSize(.small)
                } else {
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(draft.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty ? DS.text3 : DS.accent)
                    .disabled(draft.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                    .help("Ask")
                }
            }
        }
    }

    private var suggestionsCard: some View {
        Surface(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Overline(text: "Try asking")
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                ForEach(Self.suggestions, id: \.self) { question in
                    Button {
                        store.ask(question)
                    } label: {
                        HStack {
                            Text(question).font(.dsBody).foregroundStyle(DS.text)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.text3)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .rowHover()
                    .padding(.horizontal, 4)
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func send() {
        let question = draft.wrappedValue
        guard !question.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        draft.wrappedValue = ""
        store.ask(question)
    }
}

private struct TurnCard: View {
    let turn: ChatTurn
    @Environment(AppStore.self) private var store

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 8) {
                Text(turn.question)
                    .font(.dsHeadline)
                    .foregroundStyle(DS.text)
                    .fixedSize(horizontal: false, vertical: true)
                AIBody(text: AIText(text: turn.answer, done: turn.done, failed: turn.failed))
                if turn.done, !turn.failed {
                    if !turn.links.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(turn.links, id: \.self) { link in
                                Button {
                                    withAnimation(Nav.animation) { store.perform(link.action) }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(link.label)
                                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                                    }
                                }
                                .buttonStyle(.ds(.secondary))
                            }
                        }
                    }
                    AIBadge()
                }
            }
        }
    }
}

struct Notice: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        Surface {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: symbol, size: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.dsHeadline).foregroundStyle(DS.text)
                    Text(text).font(.dsBody).foregroundStyle(DS.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
