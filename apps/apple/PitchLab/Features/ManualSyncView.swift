import SwiftUI

struct ManualSyncView: View {
    private let scope: ManualProvider.Scope
    private var shared: Bool { scope == .exchange }

    init(scope: ManualProvider.Scope = .apple) { self.scope = scope }

    @Environment(\.horizontalSizeClass) private var width
    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    private var title: LocalizedStringKey { shared ? "Exchange with Web" : "Manual sync" }

    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @State private var gist = true
    @State private var address = ""
    @State private var username = ""
    @State private var secret = ""
    @State private var preview: ManualTransfer?
    @State private var creation: GistCreationReview?
    @State private var notice: LocalizedStringKey?
    @State private var operation: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var writing = false
    @State private var matches: [String]?
    @State private var lookupNotice: LocalizedStringKey?

    #if DEBUG && targetEnvironment(simulator)
    private static let fixture: ManualFixture? = {
        let environment = ProcessInfo.processInfo.environment
        guard environment["PITCHLAB_MANUAL_FIXTURE"] == "1",
              UUID(uuidString: environment["PITCHLAB_TEST_HISTORY"] ?? "") != nil else { return nil }
        return ManualFixture()
    }()
    #endif

    var body: some View {
        Form {
            if topTabs { Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            #if DEBUG && targetEnvironment(simulator)
            if Self.fixture != nil {
                Label("Simulation · No network", systemImage: "testtube.2")
                    .accessibilityIdentifier("simulated-provider")
                    .pitchRow()
            }
            #endif
            if let lookupNotice {
                Text(lookupNotice, tableName: "GistSearch")
                    .accessibilityIdentifier("gist-search-notice")
                    .pitchRow()
            }
            if let notice {
                Text(notice)
                    .accessibilityIdentifier("manual-notice")
                    .pitchRow()
            }
            if let creation {
                newGist(creation)
            } else if let preview {
                review(preview)
            } else if let matches {
                Section {
                    Text("Choose an ID to fill in the form. File contents have not been verified.", tableName: "GistSearch")
                    Text(verbatim: scope.filename).font(.footnote.monospaced())
                    ForEach(matches, id: \.self) { id in
                        Button {
                            clear()
                            address = id
                            lookupNotice = "Enter your token again to preview this Gist."
                        } label: {
                            Text(verbatim: id).font(.body.monospaced()).lineLimit(nil)
                        }
                        .accessibilityIdentifier("gist-result")
                    }
                    Button("Cancel", role: .cancel) { cancel() }
                        .accessibilityIdentifier("gist-search-cancel")
                }
                .pitchRow()
            } else if operation == nil {
                form
            }
            if operation != nil {
                ProgressView(writing ? "Writing and verifying…" : "Checking the backup…").pitchRow()
                Button("Cancel", role: .cancel) { cancel() }.pitchRow()
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { cancel() }
        .onChange(of: phase) { if phase != .active { cancel() } }
    }

    @ViewBuilder
    private var form: some View {
        Section {
            Picker("Provider", selection: $gist) {
                Text(verbatim: "GitHub Gist").tag(true)
                Text(verbatim: "WebDAV").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: gist) { cancel() }
            .pitchRow()
            Text(shared ? "Completed Pitch Direction only, including previous imports. Web keeps full trials. Apple shares summaries. No iCloud, voice data or preferences." : "Only Apple device history is included. Web backups, preferences and iCloud records stay separate.")
                .font(.subheadline)
                .foregroundStyle(Color.pitchMuted)
                .pitchRow()
            Text(verbatim: scope.filename)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .pitchRow()
        }
        Section {
            TextField(gist ? "Secret Gist ID" : "HTTPS folder URL", text: $address)
                .keyboardType(gist ? .asciiCapable : .URL)
                .accessibilityIdentifier("manual-address")
                .pitchRow()
            if !gist {
                TextField("WebDAV username", text: $username)
                    .accessibilityIdentifier("manual-user")
                    .pitchRow()
            }
            SecureField(gist ? "GitHub token" : "WebDAV app password", text: $secret)
                .accessibilityIdentifier("manual-secret")
                .pitchRow()
        } footer: {
            if gist {
                Text("Use your own dedicated secret Gist. Anyone with its link can read the plaintext and earlier versions. Use one writer at a time.")
            } else {
                Text("Use a trusted HTTPS folder with Basic authentication and strong ETags. The backup is plaintext.")
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()

        Section {
            Button("Preview download") { prepare(.download) }
                .accessibilityIdentifier("manual-download")
                .pitchRow()
            Button("Preview upload") { prepare(.upload) }
                .accessibilityIdentifier("manual-upload")
                .pitchRow()
        } footer: {
            Text("Preview contacts the provider with your credentials. Nothing is written until you confirm. Credentials are not saved.")
        }

        if gist {
            if address.isEmpty {
                Section {
                    Button(action: search) {
                        Text("Find existing secret Gists", tableName: "GistSearch")
                    }
                    .accessibilityIdentifier("gist-search")
                    .pitchRow()
                } footer: {
                    Text("Use your token to read your GitHub profile ID and Gist list. Only secret Gists with just the named file are shown. This does not create or change any files.", tableName: "GistSearch")
                }
            }
            if !shared && address.isEmpty {
                Section {
                    Button { checkCreation() } label: {
                        Text("Preview a new secret Gist", tableName: "GistSearch")
                    }
                    .accessibilityIdentifier("gist-create-preview")
                } footer: {
                    Text("Checks your GitHub profile and Gist list for an existing Apple backup. Requires a token with Gist access.", tableName: "GistSearch")
                }
            }
            Section("First use") {
                Text("Create a secret Gist with just the file named above. For an empty backup, copy this template.")
                Text(verbatim: shared ? #"{"entries":[],"format":"pitchlab-direction","version":1}"# : #"{"entries":[],"format":"pitchlab-apple-history","version":1}"#)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private func review(_ plan: ManualTransfer) -> some View {
        Section {
            Text(plan.action == .upload ? "Upload preview" : "Download preview")
                .font(.headline)
            Text(verbatim: plan.destination).font(.footnote.monospaced())
            LabeledContent("On this device", value: String(plan.localCount))
            LabeledContent("In the backup", value: String(plan.remoteCount))
            LabeledContent("New records", value: String(plan.additions))
                .accessibilityIdentifier("manual-count")
            if plan.shared {
                LabeledContent("Full trials at source", value: String(plan.trialCount))
                LabeledContent("Summaries at source", value: String(plan.summaryCount))
            }
            if plan.creating {
                Text(shared ? "A new shared file will be created." : "A new Apple history file will be created.")
            }
            if plan.additions == 0 {
                Text("No records to add.")
            } else if plan.action == .upload {
                Text(gist ? "Anyone with the link can read these scores. Concurrent Gist edits can be lost."
                     : "Upload these scores to the displayed WebDAV location?")
            } else {
                Text("Add these scores to device history? They will not be sent to iCloud.")
            }
        }
        if operation == nil {
            Section {
                if plan.additions > 0 {
                    Button(plan.action == .upload ? "Confirm upload" : "Confirm download") { confirm(plan) }
                        .accessibilityIdentifier("manual-confirm")
                }
                Button("Cancel", role: .cancel) { cancel() }.pitchRow()
                    .accessibilityIdentifier("manual-cancel")
            }
        }
    }

    private func gistAccess() -> (any ManualTransport, String) {
        let transport: any ManualTransport
        let token: String
        #if DEBUG && targetEnvironment(simulator)
        if let mock = Self.fixture {
            transport = mock
            token = "fixture"
        } else {
            transport = ManualHTTPS()
            token = secret
        }
        #else
        transport = ManualHTTPS()
        token = secret
        #endif
        return (transport, token)
    }

    @ViewBuilder
    private func newGist(_ plan: GistCreationReview) -> some View {
        Section {
            Text("Create a secret Gist on GitHub?", tableName: "GistSearch").font(.headline)
            LabeledContent {
                Text(verbatim: String(plan.owner)).monospacedDigit()
            } label: {
                Text("GitHub account ID", tableName: "GistSearch")
            }
            .accessibilityIdentifier("gist-create-account")
            Text(verbatim: ManualBackup.filename).font(.footnote.monospaced())
            Text("Device Pitch Direction summaries · \(plan.count)", tableName: "GistSearch")
                .accessibilityIdentifier("gist-create-count")
            Text("Use only your own token. Anyone with the link can read the plaintext and its revision history. This excludes vocals, Web sessions, preferences and iCloud records.", tableName: "GistSearch")
            Text("A second search checks for an existing file. Two simultaneous uploads can still create duplicate Gists. Use one writer.", tableName: "GistSearch")
            if operation == nil {
                Button { publishCreation(plan) } label: {
                    Text("Create and upload once", tableName: "GistSearch")
                }
                .accessibilityIdentifier("gist-create-confirm")
                Button("Cancel", role: .cancel) { cancel() }
                    .accessibilityIdentifier("gist-create-cancel")
            }
        }
        .pitchRow()
    }

    private func checkCreation() {
        guard !shared, gist, address.isEmpty, operation == nil, phase == .active else { return }
        let (transport, token) = gistAccess()
        clear()
        notice = nil
        let ticket = generation
        operation = Task {
            do {
                let plan = try await GistCreationReview.preview(history: history, token: token, transport: transport)
                guard ticket == generation, phase == .active, !Task.isCancelled else { return }
                operation = nil
                creation = plan
            } catch {
                guard ticket == generation else { return }
                clear()
                lookupNotice = "Could not prepare a new Gist. Check local rounds and token access, then look for an existing Apple backup."
            }
        }
    }

    private func publishCreation(_ plan: GistCreationReview) {
        guard creation === plan, phase == .active, operation == nil, gist, !shared else { return }
        let ticket = generation
        writing = true
        operation = Task {
            do {
                let id = try await plan.confirm(history: history)
                guard ticket == generation, phase == .active, !Task.isCancelled else { return }
                clear()
                address = id
                lookupNotice = "New Gist verified. Keep this ID private and enter your token again for later transfers."
            } catch {
                guard ticket == generation else { return }
                fail(error)
            }
        }
    }

    private func search() {
        guard phase == .active, gist, address.isEmpty, operation == nil, preview == nil else { return }
        let (transport, token) = gistAccess()
        clear()
        notice = nil
        let ticket = generation
        let search = GistSearch(scope: scope, transport: transport)
        operation = Task {
            do {
                let ids = try await search.candidates(token: token)
                guard ticket == generation, !Task.isCancelled, phase == .active else { return }
                operation = nil
                if ids.isEmpty {
                    lookupNotice = "No matching ID found in this search. You can enter an existing ID manually."
                } else {
                    matches = ids
                }
            } catch {
                guard ticket == generation, !Task.isCancelled else { return }
                clear()
                lookupNotice = "Search incomplete. Check your token and connection or enter an existing Gist ID."
            }
        }
    }

    private func provider() throws -> ManualProvider {
        #if DEBUG && targetEnvironment(simulator)
        if let mock = Self.fixture {
            return try ManualProvider(target: gist ? .gist(id: address.isEmpty ? (shared ? "fedcb" : "abcde") : address, token: "fixture")
                                      : .webDAV(url: "https://example.invalid/dav/", user: "demo", password: "fixture"),
                                      transport: mock, scope: scope)
        }
        #endif
        return try ManualProvider(target: gist ? .gist(id: address, token: secret)
                                  : .webDAV(url: address, user: username, password: secret),
                                  transport: ManualHTTPS(), scope: scope)
    }

    private func prepare(_ action: ManualTransfer.Action) {
        guard operation == nil, preview == nil else { return }
        let ticket = generation
        notice = nil
        lookupNotice = nil
        do {
            let provider = try provider()
            secret = ""
            operation = Task {
                do {
                    let plan = try await ManualTransfer.preview(action, provider: provider, history: history)
                    guard ticket == generation else { return }
                    preview = plan
                    operation = nil
                } catch {
                    if ticket == generation { fail(error) }
                }
            }
        } catch { fail(error) }
    }

    private func confirm(_ plan: ManualTransfer) {
        guard operation == nil, preview != nil else { return }
        writing = plan.action == .upload
        let ticket = generation
        operation = Task {
            do {
                try await plan.confirm(history: history)
                guard ticket == generation else { return }
                clear()
                notice = plan.action == .upload ? "Upload verified." : "Download saved on this device."
            } catch {
                if ticket == generation { fail(error) }
            }
        }
    }

    private func clear() {
        generation = UUID()
        operation = nil
        preview = nil
        creation = nil
        matches = nil
        lookupNotice = nil
        writing = false
        secret = ""
        username = ""
        address = ""
    }

    private func cancel() {
        let ambiguous = writing
        operation?.cancel()
        clear()
        notice = ambiguous ? "Upload status unknown. Check the remote file before trying again." : nil
    }

    private func fail(_ error: Error) {
        clear()
        switch error as? ManualError {
        case .credentials: notice = "Check your credentials and permissions."
        case .destination: notice = "Enter a Gist ID or a valid HTTPS folder without credentials or query parameters."
        case .missing: notice = "Apple backup not found. Check the destination."
        case .invalid: notice = shared ? "Use a dedicated Pitch Direction exchange file. Other backups are not compatible." : "Unsupported backup or response. Use only a dedicated Apple history file."
        case .tooLarge: notice = "Backup exceeds the size or record limit."
        case .conflict: notice = "History changed or records conflict. Check both copies and preview again."
        case .etag: notice = "A strong WebDAV ETag is required to update this file."
        case .redirect: notice = "Redirect blocked. Enter the final HTTPS location."
        case .uncertain: notice = "Upload status unknown. Check the remote file before trying again."
        case .network: notice = "Could not contact the provider. Try a new preview later."
        case nil: notice = "Could not read or save device history."
        }
    }
}
