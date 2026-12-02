import SwiftUI

/// Analysis settings (spec §14.10): the daily review, where facts are
/// learned from, the daily cap, how long AI drafts are kept, and the
/// notification, and what the last review found. In Settings › Learning
/// and from the Writing Guide's and Facts' toolbars.
struct AnalysisSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(NewMailNotifier.analysisKey, store: CoreClient.appDefaults()) private var notify = false
    @State private var settings: AnalysisSettings?
    @State private var error: String?

    /// What the choice of agent means for where mail goes.
    static func agentNote(_ settings: AnalysisSettings) -> String {
        let (chosen, other) = settings.agent == "codex" ? ("Codex", "Claude Code") : ("Claude Code", "Codex")
        return settings.agentFallback
            ? "Learning sends mail to \(chosen), or to \(other) when \(chosen) is not ready. A review or a contact already being read stays with the agent it started with."
            : "Learning sends mail to \(chosen) only, and waits when it is not ready."
    }

    var body: some View {
        Form {
            if let settings {
                Section {
                    Picker("Learn with", selection: bind(\.agent, settings)) {
                        Text("Claude Code").tag("claude-code")
                        Text("Codex").tag("codex")
                    }
                    .pickerStyle(.segmented)
                    .hoverHelp("The agent that reads for reviews, facts, tasks and contacts")
                    Toggle("Use the other agent when this one is not ready", isOn: bind(\.agentFallback, settings))
                        .hoverHelp("If the chosen agent is signed out or missing, learn with the other one instead of waiting")
                } footer: {
                    Text(Self.agentNote(settings))
                        .font(TypeRole.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Learn from new sent mail each week", isOn: bind(\.weeklyLearning, settings))
                        .hoverHelp("Once a week, read up to 100 messages you sent since the last learning run, from any app, and propose rules in Teach Kaluta")
                    Toggle("Review AI drafts each day", isOn: bind(\.dailyReview, settings))
                        .hoverHelp("Once a day, compare what AI drafted with what you sent, and propose changes to your writing guide")
                    Picker("Learn facts from", selection: bind(\.factsFrom, settings)) {
                        Text("Off").tag(FactsFrom.off)
                        Text("Mail written with AI").tag(FactsFrom.mailWrittenWithAi)
                        Text("All mail I send").tag(FactsFrom.allMailISend)
                    }
                    .pickerStyle(.segmented)
                    .hoverHelp("Mail you receive is never read for facts")
                    Picker("Drafts compared a day", selection: bind(\.pairsPerDay, settings)) {
                        ForEach([10, 25, 50, 100, 200] as [UInt32], id: \.self) { n in Text("\(n)").tag(n) }
                    }
                    .hoverHelp("At most this many a day; the rest wait for the next day")
                    Picker("Keep AI drafts for", selection: bind(\.keepDays, settings)) {
                        ForEach([7, 30, 90] as [UInt32], id: \.self) { d in Text("\(d) days").tag(d) }
                    }
                    .hoverHelp("After this long, only how much each draft changed is kept")
                } footer: {
                    Text("Reviews send the AI drafts you edited, and what you sent, to your own agent (Claude Code or Codex); with All mail I send, also the mail you sent that day. Nothing else leaves your Mac.")
                        .font(TypeRole.caption)
                        .foregroundStyle(.secondary)
                }
            } else if model.core != nil, model.openAccountID != nil {
                ProgressView().controlSize(.small)
            } else {
                Text("Open an account to change its learning settings.").foregroundStyle(.secondary)
            }
            if model.core != nil, model.openAccountID != nil {
                ContactLearningSettings()
            }
            Section {
                Toggle("Notify me of new proposals", isOn: $notify)
                    .hoverHelp("Once a day, when a review finds something and Kaluta is not in front")
            }
            if model.openAccountID != nil, model.reviewsAvailable {
                Section("Last review") {
                    if let run = model.analysisProgress?.run {
                        Text(ReviewStatus.summary(run, daily: model.analysisDaily)).foregroundStyle(.secondary)
                    } else if !model.analysisDaily {
                        Text("Daily reviews are off. Run Review Now looks at the AI drafts you sent since the last review.")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("The first review runs today, once mail has synced.").foregroundStyle(.secondary)
                    }
                    if let metrics = model.analysis.metrics, metrics.compared > 0 {
                        Text(ReviewStatus.metricsText(metrics)).foregroundStyle(.secondary)
                    }
                    Button("Run Review Now") { Task { await model.runAnalysisNow() } }
                        .disabled(model.analysisRunActive)
                        .hoverHelp(model.analysisRunActive ? "A review is in progress"
                            : "Compare the AI drafts you sent since the last review now")
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(TypeRole.meta).foregroundStyle(Tone.failure)
            }
        }
        .formStyle(.grouped)
        .task(id: model.openAccountID) { await model.contacts.load() }
        .sheet(item: Binding(get: { model.contacts.settingsSheet }, set: { model.contacts.settingsSheet = $0 })) { sheet in
            switch sheet {
            case .pastMail: PastMailSheet()
            case .tags: ContactTagsSheet()
            }
        }
        .task(id: model.openAccountID) {
            // Nothing from the last account is written into this one.
            settings = nil
            settings = try? await model.core?.analysisSettings()
        }
    }

    /// A binding that saves the whole settings when one changes.
    private func bind<T>(_ key: WritableKeyPath<AnalysisSettings, T>, _ current: AnalysisSettings) -> Binding<T> {
        Binding(get: { settings?[keyPath: key] ?? current[keyPath: key] }, set: { value in
            var next = settings ?? current
            next[keyPath: key] = value
            settings = next
            Task {
                guard let core = model.core else { return }
                do throws(CoreClientError) {
                    try await core.setAnalysisSettings(next)
                    model.analysisDaily = next.dailyReview
                    error = nil
                } catch {
                    self.error = error.message
                }
            }
        })
    }
}
