import Combine
import SwiftUI

@MainActor
final class BrainViewModel: ObservableObject {
    @Published var profiles: [ProfileSummary] = []
    @Published var selectedProfile: String = "default"
    @Published var documents: [BrainDocument] = []
    @Published var selectedFile: String = "SOUL.md"
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var isSaving = false
    @Published var saveMessage: String?
    @Published var saveError: String?

    private var filePaths: [String: String] = [:]

    var currentDocument: BrainDocument? {
        documents.first(where: { $0.id == selectedFile })
    }

    func load(isSignedIn: Bool) async {
        guard isSignedIn else {
            documents = []
            profiles = []
            loadError = nil
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        loadError = nil
        saveError = nil
        saveMessage = nil
        filePaths = [:]

        var profile = selectedProfile
        do {
            let fetched = try await QuantyAPI.shared.fetchProfiles()
            profiles = fetched
            if let match = fetched.first(where: { $0.id == selectedProfile }) {
                profile = match.id
            } else if let preferred = fetched.first(where: { $0.isDefault }) ?? fetched.first {
                profile = preferred.id
                selectedProfile = preferred.id
            }
        } catch {
            profiles = []
        }

        do {
            let soul = try await QuantyAPI.shared.fetchSoul(profile: profile)
            filePaths["SOUL.md"] = "/api/profiles/\(QuantyAPI.encodePathComponent(profile))/soul"
            upsert(soul)
        } catch {
            loadError = error.localizedDescription
            upsert(BrainDocument(
                id: "SOUL.md",
                content: "",
                exists: false,
                availability: .unavailable(error.localizedDescription),
                savedAt: nil
            ))
        }

        for file in BrainDocument.canonicalFiles where file != "SOUL.md" {
            let (document, path) = await QuantyAPI.shared.fetchBrainFile(profile: profile, file: file)
            if let path { filePaths[file] = path }
            upsert(document)
        }
    }

    func selectProfile(_ profile: String) async {
        guard profile != selectedProfile else { return }
        selectedProfile = profile
        documents = []
        await load(isSignedIn: true)
    }

    func updateContent(_ text: String) {
        guard let index = documents.firstIndex(where: { $0.id == selectedFile }) else { return }
        documents[index].content = text
        saveMessage = nil
        saveError = nil
    }

    func save() async {
        guard let document = currentDocument, document.isEditable, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        saveMessage = nil
        saveError = nil
        do {
            if document.id == "SOUL.md" {
                try await QuantyAPI.shared.saveSoul(profile: selectedProfile, content: document.content)
            } else if let path = filePaths[document.id] {
                try await QuantyAPI.shared.saveBrainFile(path: path, content: document.content)
            } else {
                throw APIError.http(status: 404, message: "This server does not expose \(document.id) for editing yet.")
            }
            if let index = documents.firstIndex(where: { $0.id == document.id }) {
                documents[index].savedAt = Date()
                documents[index].exists = true
                documents[index].availability = .available
            }
            saveMessage = "\(document.id) saved"
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func upsert(_ document: BrainDocument) {
        if let index = documents.firstIndex(where: { $0.id == document.id }) {
            documents[index] = document
        } else {
            documents.append(document)
            documents.sort { lhs, rhs in
                let left = BrainDocument.canonicalFiles.firstIndex(of: lhs.id) ?? 99
                let right = BrainDocument.canonicalFiles.firstIndex(of: rhs.id) ?? 99
                return left < right
            }
        }
    }
}

struct BrainView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = BrainViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        if !appState.isSignedIn {
                            signInRequired
                        } else {
                            editorSection
                            librarySection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await viewModel.load(isSignedIn: appState.isSignedIn)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: appState.isSignedIn) {
            await viewModel.load(isSignedIn: appState.isSignedIn)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Brain")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("Editable markdown memory for your Quanty agent.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 6)
            QuantyIconButton(systemName: "arrow.clockwise") {
                Task { await viewModel.load(isSignedIn: appState.isSignedIn) }
            }
        }
    }

    private var signInRequired: some View {
        QuantyEmptyState(
            icon: "brain.head.profile",
            title: "Sign in to open your Brain",
            message: "Brain loads SOUL.md from your Quanty profile and saves edits over your authenticated session.",
            actionTitle: "Sign in with QuantID"
        ) {
            appState.showSignInSheet = true
        }
    }

    @ViewBuilder
    private var editorSection: some View {
        if viewModel.isLoading && viewModel.documents.isEmpty {
            ProgressView("Loading Brain documents…")
                .tint(Theme.accent)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if viewModel.profiles.count > 1 {
                    profilePicker
                }
                if let loadError = viewModel.loadError {
                    QuantyBanner(text: loadError, color: Theme.danger)
                }

                filePicker

                if let document = viewModel.currentDocument {
                    editorCard(document)
                } else {
                    QuantyEmptyState(
                        icon: "doc.text",
                        title: "No document selected",
                        message: "Choose a Brain document above to edit it."
                    )
                }
            }
        }
    }

    private var profilePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.profiles) { profile in
                    Button {
                        Task { await viewModel.selectProfile(profile.id) }
                    } label: {
                        Text(profile.displayName)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(viewModel.selectedProfile == profile.id ? Theme.textPrimary : Theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(viewModel.selectedProfile == profile.id ? Theme.accent.opacity(0.25) : Theme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var filePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BrainDocument.canonicalFiles, id: \.self) { file in
                    let available = viewModel.documents.first(where: { $0.id == file })
                    Button {
                        viewModel.selectedFile = file
                        viewModel.saveError = nil
                        viewModel.saveMessage = nil
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: icon(for: file))
                                .font(.system(size: 11, weight: .semibold))
                            Text(file)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            if let available, case .unavailable = available.availability {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.warning)
                            }
                        }
                        .foregroundStyle(viewModel.selectedFile == file ? Theme.textPrimary : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(viewModel.selectedFile == file ? Theme.accent.opacity(0.22) : Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(viewModel.selectedFile == file ? Theme.accent.opacity(0.5) : Theme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func icon(for file: String) -> String {
        switch file {
        case "SOUL.md": return "sparkles"
        case "USER.md": return "person.text.rectangle"
        case "MEMORY.md": return "tray.full"
        case "GOALS.md": return "target"
        default: return "doc.text"
        }
    }

    @ViewBuilder
    private func editorCard(_ document: BrainDocument) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(document.id)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if let note = document.statusNote {
                    Text(note)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                }
            }

            if document.isEditable {
                TextEditor(text: Binding(
                    get: { viewModel.currentDocument?.content ?? "" },
                    set: { viewModel.updateContent($0) }
                ))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 240)
                .padding(10)
                .background(Theme.background.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if document.content.isEmpty {
                        Text("Write markdown for \(document.id)…")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.textMuted)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await viewModel.save() }
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.isSaving {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "square.and.arrow.down.fill")
                            }
                            Text(viewModel.isSaving ? "Saving…" : "Save \(document.id)")
                        }
                    }
                    .buttonStyle(QuantyPrimaryButtonStyle())
                    .disabled(viewModel.isSaving)

                    Spacer()
                    Text("\(document.content.count) chars")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                }

                if let saveMessage = viewModel.saveMessage {
                    Label(saveMessage, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.success)
                }
                if let saveError = viewModel.saveError {
                    QuantyBanner(text: saveError, color: Theme.danger)
                }
            } else {
                QuantyEmptyState(
                    icon: "lock.doc",
                    title: "\(document.id) is not available here",
                    message: document.statusNote ?? "This server does not expose \(document.id) yet."
                )
            }
        }
        .quantyCard()
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "Notebooks & playbooks", subtitle: "Knowledge notebooks and Team Playbooks live in the Quanty web workspace.")
            VStack(spacing: 8) {
                Link(destination: AppConfig.webAppURL) {
                    libraryRow(icon: "book.closed.fill", title: "Knowledge notebooks", subtitle: "Open Quanty Brain & Library")
                }
                Link(destination: AppConfig.webAppURL) {
                    libraryRow(icon: "person.3.fill", title: "Team playbooks", subtitle: "Open Quanty Market in the web app")
                }
            }
        }
    }

    private func libraryRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accentCyan)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.textMuted)
        }
        .quantyCard()
    }
}
