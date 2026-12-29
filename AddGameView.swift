import SwiftUI
import CoreData
import UniformTypeIdentifiers

struct CSVImportAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Staff screen for recording a ranked game: two teams, every player's stat line, and the
/// winner. Scoring (win/loss, MVP/SVP, placement, caps) happens in `MatchRecorder`.
struct AddGameView: View {
    @Environment(\.managedObjectContext) private var viewContext

    var employee: Player
    /// Set when staff come from a game night's roster: teams are filled in and the game is
    /// linked to that night.
    var prefill: GamePrefill? = nil

    @Environment(\.gameNightStore) private var nightStore
    @Environment(\.dismiss) private var dismiss
    @State private var didPrefill = false
    @State private var linkedNight: GameNightRecord?

    /// Ranked games are Competitive-only, so Casual members aren't offered.
    @FetchRequest(
        sortDescriptors: [SortDescriptor(\Player.username)],
        predicate: NSPredicate(format: "membership == %@", AppConstants.competitiveMembership),
        animation: .default
    ) private var players: FetchedResults<Player>

    struct Draft: Identifiable {
        let id = UUID()
        let player: Player
        var team: Team
        var points = ""
        var rebounds = ""
        var assists = ""
        var blocks = ""
        var steals = ""
    }

    @State private var drafts: [Draft] = []
    @State private var pickingTeam: Team?
    @State private var winner: Team = .a
    @State private var message = ""
    @State private var messageIsError = false
    @State private var resultAlert: CSVImportAlert? = nil
    @State private var gameResult: GameResult?
    @State private var liveRequest: LiveScoringRequest?

    @State private var showFileImporter = false
    @State private var csvSummary = ""


    private var season: Season? { SeasonManager.activeSeason(in: viewContext) }

    var body: some View {
        BrandForm {
            if let linkedNight {
                Section(header: BrandSectionHeader("Game Night")) {
                    Label("\(GameNightFormat.dayAndTimes(linkedNight)) · \(linkedNight.venue.name)", systemImage: "calendar")
                        .font(.subheadline)
                        .accessibilityIdentifier("linkedGameNight")
                }
            }
            seasonSection

            ForEach(Team.allCases) { team in
                Section(header: BrandSectionHeader(team.displayName)) {
                    ForEach(drafts.filter { $0.team == team }) { draft in
                        DraftRow(draft: binding(for: draft.id)) {
                            drafts.removeAll { $0.id == draft.id }
                        }
                    }
                    addPlayerButton(for: team)
                }
            }

            if hasBothTeams {
                Section {
                    Button {
                        liveRequest = LiveScoringRequest(kind: .new(teamA: usernames(.a), teamB: usernames(.b), nightID: linkedNight?.id))
                    } label: {
                        Label("Score It Live", systemImage: "hand.tap")
                            .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.accent)
                    }
                    // Stays in place once typing starts: removing it would move the fields being typed in.
                    .disabled(!canScoreLive)
                    .opacity(canScoreLive ? 1 : 0.4)
                    .accessibilityIdentifier("scoreLive")
                }
            }

            Section(header: BrandSectionHeader("Result")) {
                Picker("Winner", selection: $winner) {
                    ForEach(Team.allCases) { team in
                        Text("\(team.displayName) won").tag(team)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button { submitGame() } label: { BrandLabel("Submit Game") }
                    .brandFormAction()
                    .disabled(drafts.isEmpty)
            }

            if !message.isEmpty {
                Section {
                    Label(message, systemImage: messageIsError ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundColor(messageIsError ? TOTLColor.negative : TOTLColor.positive)
                }
            }

            csvSection
        }
        .navigationTitle("Record Game")
        .toolbar {
            // Number pads have no Return key; this lets staff dismiss the keyboard.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .alert(item: $resultAlert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
        // From a roster: back to the roster for the next game.
        .fullScreenCover(item: $gameResult, onDismiss: returnToRoster) { result in
            GameResultView(result: result) { gameResult = nil }
        }
        .liveScorer($liveRequest, onRecorded: { drafts = [] }, onDismiss: returnToRoster)
        .onAppear(perform: applyPrefill)
        .sheet(item: $pickingTeam) { team in
            PlayerPickerSheet(team: team, players: availablePlayers) { player in
                drafts.append(Draft(player: player, team: team))
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            onCompletion: handleCSVImport
        )
    }

    // MARK: Sections

    @ViewBuilder
    private var seasonSection: some View {
        Section(header: BrandSectionHeader("Season")) {
            if let season {
                Text(season.name ?? "Current Season")
                    .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.text)
                if SeasonManager.isPastScheduledEnd(season) {
                    Label("This season's 3 months are up. Start a new season from the Seasons screen.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(TOTLColor.warning)
                }
            } else {
                Text("Season 1 starts with the first recorded game.")
                    .foregroundColor(TOTLColor.textMuted)
            }
        }
    }

    private var availablePlayers: [Player] {
        let taken = Set(drafts.map { $0.player.objectID })
        return players.filter { !taken.contains($0.objectID) }
    }

    private func addPlayerButton(for team: Team) -> some View {
        Button {
            pickingTeam = team
        } label: {
            Label("Add Player", systemImage: "plus.circle")
        }
        .disabled(availablePlayers.isEmpty)
        .accessibilityIdentifier("addPlayer-\(team.rawValue)")
    }

    @ViewBuilder
    private var csvSection: some View {
        Section(header: BrandSectionHeader("Batch Upload (CSV)")) {
            Text("Columns: \(GameCSVImporter.requiredColumns.joined(separator: ", ")), and optionally date (YYYY-MM-DD). One row per player. Rows with the same \"game\" value are one game. team is A or B, result is W or L. Games are recorded oldest first.")
                .font(.footnote)
                .foregroundColor(TOTLColor.textMuted)

            Button("Choose CSV File") { showFileImporter = true }
                .foregroundColor(TOTLColor.accent)
                .frame(minHeight: 44)

            if !csvSummary.isEmpty {
                Text(csvSummary)
                    .font(.caption)
                    .foregroundColor(TOTLColor.textMuted)
            }
        }
    }

    private func binding(for id: UUID) -> Binding<Draft> {
        Binding(
            get: { drafts.first { $0.id == id } ?? Draft(player: employee, team: .a) },
            set: { newValue in
                if let index = drafts.firstIndex(where: { $0.id == id }) { drafts[index] = newValue }
            }
        )
    }

    // MARK: Prefill from a game night

    private func applyPrefill() {
        guard let prefill, !didPrefill else { return }
        didPrefill = true
        linkedNight = try? nightStore.gameNight(id: prefill.nightID)
        let byName = Dictionary(players.compactMap { p in p.username.map { ($0.lowercased(), p) } },
                                uniquingKeysWith: { first, _ in first })
        drafts = prefill.teamA.compactMap { byName[$0.lowercased()].map { Draft(player: $0, team: .a) } }
            + prefill.teamB.compactMap { byName[$0.lowercased()].map { Draft(player: $0, team: .b) } }
        drafts = DemoMode.withSampleStats(drafts) // Demo mode hook
    }

    // MARK: Manual entry

    private func submitGame() {
        var entries: [MatchEntry] = []
        for draft in drafts {
            guard let p = Int64(draft.points), let r = Int64(draft.rebounds), let a = Int64(draft.assists),
                  let b = Int64(draft.blocks), let s = Int64(draft.steals) else {
                show(error: "Enter all five stats as whole numbers for \(draft.player.username ?? "every player").")
                return
            }
            entries.append(MatchEntry(player: draft.player, team: draft.team,
                                      stats: StatLine(points: p, rebounds: r, assists: a, blocks: b, steals: s)))
        }

        do {
            gameResult = try GameSubmission.submit(entries, winner: winner, gameNightID: linkedNight?.id, in: viewContext)
            messageIsError = false
            message = "Game recorded."
            drafts = []
        } catch {
            show(error: error.localizedDescription)
        }
    }

    private var hasBothTeams: Bool { !usernames(.a).isEmpty && !usernames(.b).isEmpty }

    /// Nothing typed yet, so switching to live scoring loses nothing.
    private var canScoreLive: Bool {
        drafts.allSatisfy { ($0.points + $0.rebounds + $0.assists + $0.blocks + $0.steals).isEmpty }
    }

    private func usernames(_ team: Team) -> [String] {
        drafts.filter { $0.team == team }.compactMap(\.player.username)
    }

    private func returnToRoster() {
        if prefill != nil && drafts.isEmpty { dismiss() }
    }

    private func show(error: String) {
        messageIsError = true
        message = error
    }

    // MARK: CSV

    private func handleCSVImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            finishCSVImport(title: "Import Failed", message: "Couldn't open file: \(error.localizedDescription)")
        case .success(let url):
            importCSV(from: url)
        }
    }

    private func finishCSVImport(title: String, message: String) {
        csvSummary = message
        resultAlert = CSVImportAlert(title: title, message: message)
    }

    private func importCSV(from url: URL) {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer { if didStartAccessing { url.stopAccessingSecurityScopedResource() } }
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
            finishCSVImport(title: "Import Failed", message: "Couldn't read that file as text.")
            return
        }
        let result = GameCSVImporter.importCSV(contents, in: viewContext)
        finishCSVImport(title: result.recorded > 0 ? "Import Complete" : "Nothing Imported", message: result.summary)
    }
}

/// One player's stat entry inside the Record Game form.
private struct DraftRow: View {
    @Binding var draft: AddGameView.Draft
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.player.username ?? "Unknown")
                        .font(TOTLFont.heading(20, relativeTo: .headline)).foregroundColor(TOTLColor.text)
                    Text(rankCaption).font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundColor(TOTLColor.negative)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(draft.player.username ?? "player")")
            }
            HStack(spacing: 6) {
                statField("PTS", $draft.points)
                statField("REB", $draft.rebounds)
                statField("AST", $draft.assists)
                statField("BLK", $draft.blocks)
                statField("STL", $draft.steals)
            }
        }
        .padding(.vertical, 4)
    }

    private var rankCaption: String {
        let rank = RankSystem.rankName(for: draft.player.rankPoints)
        let left = draft.player.placementGamesRemaining
        return left > 0 ? "\(rank) · placement (\(left) left)" : "\(rank) · \(draft.player.rankPoints) RP"
    }

    private func statField(_ label: String, _ text: Binding<String>) -> some View {
        VStack(spacing: 2) {
            Text(label).font(TOTLFont.label(14)).foregroundColor(TOTLColor.textMuted)
            TextField("0", text: text, prompt: Text("0").foregroundColor(TOTLColor.textMuted))
                .keyboardType(.numberPad)
                .accessibilityIdentifier("stat-\(draft.player.username ?? "")-\(label)")
                .multilineTextAlignment(.center)
                .font(TOTLFont.display(20, relativeTo: .title3))
                .foregroundColor(TOTLColor.text)
                .textFieldStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(TOTLColor.background)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(TOTLColor.textMuted.opacity(0.6), lineWidth: 1))
        }
    }
}

/// Searchable list of Competitive players not yet in this game. Tapping one adds them to the
/// team and closes the sheet.
private struct PlayerPickerSheet: View {
    let team: Team
    let players: [Player]
    let onPick: (Player) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [Player] {
        guard !search.isEmpty else { return players }
        return players.filter { $0.username?.localizedCaseInsensitiveContains(search) ?? false }
    }

    var body: some View {
        NavigationStack {
            BrandList {
                ForEach(filtered, id: \.objectID) { player in
                    Button {
                        onPick(player)
                        dismiss()
                    } label: {
                        HStack {
                            Text(player.username ?? "Unknown")
                                .foregroundColor(TOTLColor.text)
                            Spacer()
                            if player.placementGamesRemaining > 0 {
                                BrandTag(text: "Placement")
                            } else {
                                TierBadge(rankName: RankSystem.rankName(for: player.rankPoints))
                            }
                        }
                        .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("pick-\(player.username ?? "")")
                }
            }
            .searchable(text: $search, prompt: "Search players")
            .navigationTitle("Add to \(team.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.brandToolbarButton()
                }
            }
            .overlay {
                if filtered.isEmpty {
                    Text("No players match.").foregroundColor(TOTLColor.textMuted)
                }
            }
        }
    }
}
