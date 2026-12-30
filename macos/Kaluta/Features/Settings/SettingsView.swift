import SwiftUI

/// The Settings window's tabs; `AppModel.settingsTab` picks one before
/// the window opens (the agent column's Agent Settings…).
enum SettingsTab: String, Hashable {
    case general, accounts, agents, permissions, tasks, snippets, analysis, facts, routines, forwarding, integrations, privacy
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            mailTabs
            learningTabs
        }
        .frame(width: 640, height: 520)
    }

    // In two groups: a tab view's builder takes ten at most.
    @TabContentBuilder<SettingsTab> private var mailTabs: some TabContent<SettingsTab> {
        Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
            GeneralSettings()
        }
        Tab("Accounts", systemImage: "person.crop.circle", value: SettingsTab.accounts) {
            AccountSettings()
        }
        Tab("Agents", systemImage: "sparkles", value: SettingsTab.agents) {
            AgentSettings()
        }
        Tab("Permissions", systemImage: "hand.raised", value: SettingsTab.permissions) {
            AgentPermissionsSettings()
        }
        Tab("Tasks", systemImage: "checklist", value: SettingsTab.tasks) {
            TaskSettings()
        }
        Tab("Snippets", systemImage: "text.quote", value: SettingsTab.snippets) {
            SnippetsSettings()
        }
    }

    @TabContentBuilder<SettingsTab> private var learningTabs: some TabContent<SettingsTab> {
        Tab("Learning", systemImage: "sparkle.magnifyingglass", value: SettingsTab.analysis) {
            AnalysisSettingsView()
        }
        Tab("Facts", systemImage: "globe", value: SettingsTab.facts) {
            FactsSettings()
        }
        Tab("Routines", systemImage: "clock.arrow.2.circlepath", value: SettingsTab.routines) {
            RoutineSettings()
        }
        Tab("Forwarding", systemImage: "arrowshape.turn.up.right", value: SettingsTab.forwarding) {
            ForwardingSettings()
        }
        Tab("Integrations", systemImage: "puzzlepiece.extension", value: SettingsTab.integrations) {
            IntegrationSettings()
        }
        Tab("Privacy", systemImage: "lock.shield", value: SettingsTab.privacy) {
            PrivacySettings()
        }
    }
}

private struct GeneralSettings: View {
    @AppStorage(NewMailNotifier.notifyKey, store: CoreClient.appDefaults()) private var notify = true
    @AppStorage(NewMailNotifier.badgeKey, store: CoreClient.appDefaults()) private var badge = true
    @AppStorage(Updater.betaKey, store: CoreClient.appDefaults()) private var betas = false
    @AppStorage(Theme.key, store: CoreClient.appDefaults()) private var theme = Theme.standard.rawValue
    @AppStorage(AppModel.workflowsEnabledKey, store: CoreClient.appDefaults()) private var workflows = false
    @AppStorage(WorkflowSound.playSoundsKey, store: CoreClient.appDefaults()) private var sounds = true
    @AppStorage(AppModel.triageByPriorityKey, store: CoreClient.appDefaults()) private var triageByPriority = true
    @AppStorage(CampaignsStore.capKey, store: CoreClient.appDefaults()) private var campaignCap = Int(CampaignsStore.defaultCap)
    @AppStorage(CampaignsStore.windowKey, store: CoreClient.appDefaults()) private var campaignWindow = true
    /// Per account, in its store (spec §14.13).
    @State private var waitingDays = 3
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater

    var body: some View {
        Form {
            Section("Sending") {
                Picker("Undo send", selection: Binding(
                    get: { model.undoSendSeconds }, set: { model.undoSendSeconds = $0 })) {
                    ForEach(AppModel.undoSendChoices, id: \.self) { seconds in
                        Text(seconds == 0 ? "Off" : "\(seconds) seconds").tag(seconds)
                    }
                }
                .hoverHelp("How long a sent message waits so you can take it back")
                Text("Messages wait this long before they go, so you can take one back with Undo (⌘Z). Quitting sends them at once.")
                    .font(TypeRole.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Campaigns") {
                Picker("At most in a day", selection: $campaignCap) {
                    ForEach(CampaignsStore.capChoices, id: \.self) { Text("\($0.formatted()) messages").tag(Int($0)) }
                }
                .hoverHelp("The most mail this account sends in any 24 hours while a campaign is sending, your other mail counted")
                .onChange(of: campaignCap) { Task { await model.runCampaignQueue() } }
                Toggle("Send only on weekdays from nine to five", isOn: $campaignWindow)
                    .hoverHelp("Outside these hours a campaign's mail waits and goes on by itself")
                    .onChange(of: campaignWindow) { Task { await model.runCampaignQueue() } }
                Text("A campaign's mail goes about one a minute. Over the limit it is delayed, not failed, and goes on by itself. Mail you send yourself is never held back.")
                    .font(TypeRole.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Window") {
                Picker("Look", selection: $theme) {
                    ForEach(Theme.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .hoverHelp("Paper is a warm ground, hairlines and a serif for what is read")
                .onChange(of: theme) { model.theme = Theme.current }
            }
            Section("Workflows") {
                Toggle("Open on Today (preview)", isOn: $workflows)
                    .hoverHelp("Open Kaluta on Today, with the daily workflows; the Inbox is one key (M) away")
                    .onChange(of: workflows) { model.workflowsSettingChanged() }
                Stepper(value: $waitingDays, in: 1...30) {
                    Text("Waiting on others after \(waitingDays) day\(waitingDays == 1 ? "" : "s") without an answer")
                }
                .hoverHelp("How long a sent message waits for an answer before it joins Waiting on others")
                .onChange(of: waitingDays) { _, days in Task { try? await model.core?.setWaitingDays(UInt32(days)) } }
                .task { if let days = try? await model.core?.waitingDays() { waitingDays = Int(days) } }
                Toggle("Triage what matters most first", isOn: $triageByPriority)
                    .hoverHelp("Start Triage with answers to you, questions and people you write to; off, people come first, the newest first")
                    .onChange(of: triageByPriority) { model.workflowsSettingChanged() }
                Text("Applies to the next set: one started today keeps its order.")
                    .font(TypeRole.caption)
                    .foregroundStyle(.secondary)
                Toggle("Play sounds", isOn: $sounds)
                    .hoverHelp("A short chord when a workflow's set is done; silent when macOS's sound effects are off")
            }
            Section("New Mail") {
                Toggle("Notify me about new mail in the Inbox", isOn: $notify)
                    .hoverHelp("Show a notification when new mail arrives in the Inbox")
                Toggle("Show unread count on the Dock icon", isOn: $badge)
                    .hoverHelp("Badge the Dock icon with the Inbox's unread count")
                    .onChange(of: badge) { model.updateBadge() }
            }
            Section("Updates") {
                if updater.isConfigured {
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { updater.automaticallyChecks }, set: { updater.automaticallyChecks = $0 }))
                        .hoverHelp("Look for new versions of Kaluta in the background")
                    Toggle("Include beta versions", isOn: $betas)
                        .hoverHelp("Also offer beta versions when checking for updates")
                    Button("Check Now") { updater.checkForUpdates() }
                        .hoverHelp("Look for a new version of Kaluta now")
                        .disabled(!updater.canCheckForUpdates)
                } else {
                    Text("This build does not update itself. Official releases do.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
