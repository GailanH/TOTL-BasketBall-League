import SwiftUI

// Staff: one game night's roster. Check players in, add walk-ins, pick the next game's players,
// get balanced teams, and open Record Game already filled in and linked to the night.

/// What Record Game needs to start pre-filled from a game night.
struct GamePrefill: Hashable {
    let nightID: UUID
    let teamA: [String]
    let teamB: [String]
}

struct RosterView: View {
    let nightID: UUID
    let staffUsername: String?

    @Environment(\.gameNightStore) private var store
    @State private var night: GameNightRecord?
    @State private var roster: Roster = .empty
    @State private var played: [String: Int] = [:]
    @State private var selected: Set<String> = []
    @State private var split: TeamSplit?
    @State private var errorMessage: String?
    @State private var showWalkIns = false
    @State private var editing = false
    @State private var confirmClose = false
    @Environment(\.managedObjectContext) private var viewContext
    @State private var liveRequest: LiveScoringRequest?
    @State private var unfinishedGames: [LiveGame] = []

    /// Teams as usernames so staff can move players between them.
    struct TeamSplit: Equatable {
        var teamA: [String]
        var teamB: [String]
    }

    var body: some View {
        BrandList {
            if let night {
                headerSection(night)
                if !unfinishedGames.isEmpty {
                    Section(header: BrandSectionHeader("Unfinished Game")) {
                        ForEach(unfinishedGames) { game in
                            ResumeGameRow(game: game) { liveRequest = .resume(game) }
                        }
                    }
                }
                closeSection(night)
                checkInSection(night)
                if !roster.noShows.isEmpty { noShowSection }
                if !roster.waitlist.isEmpty { waitlistSection }
                if !isClosed { nextGameSection }
            } else {
                Text("This game night no longer exists.").foregroundColor(TOTLColor.textMuted)
            }
        }
        .navigationTitle("Roster")
        .toolbar {
            if night != nil {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Edit") { editing = true }.brandToolbarButton()
                        .accessibilityIdentifier("editGameNight")
                }
            }
        }
        .onAppear(perform: load)
        .liveScorer($liveRequest, onRecorded: { selected = []; split = nil }, onDismiss: load)
        .sheet(isPresented: $editing, onDismiss: load) {
            if let night {
                GameNightEditorView(night: night, isNew: false, staffUsername: staffUsername)
            }
        }
        .sheet(isPresented: $showWalkIns, onDismiss: load) {
            WalkInPickerSheet(nightID: nightID)
        }
        .confirmationDialog("Close this night?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Close Night", role: .destructive, action: closeNight)
                .accessibilityIdentifier("confirmCloseNight")
            Button("Cancel", role: .cancel) {}
        } message: {
            let missing = roster.confirmed.count - roster.checkedIn.count
            Text(missing == 0
                 ? "Everyone who RSVP'd checked in. You can reopen the night later if something's wrong."
                 : "\(missing) player\(missing == 1 ? "" : "s") who RSVP'd didn't check in and will be marked no-show. You can reopen the night later if something's wrong.")
        }
        .alert("Roster", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Sections

    private func headerSection(_ night: GameNightRecord) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(GameNightFormat.dayAndTimes(night))
                    .font(TOTLFont.heading(24)).foregroundColor(TOTLColor.text)
                    .strikethrough(night.isCancelled)
                Text(night.venue.name).font(.subheadline)
                HStack {
                    if night.displayStatus() == .cancelled || night.displayStatus() == .completed { StatusBadge(status: night.displayStatus()) }
                    Text(night.availabilityText).font(.footnote).foregroundColor(TOTLColor.textMuted)
                        .accessibilityIdentifier("rosterAvailability")
                }
                Text(checkInNote(night)).font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
        }
    }

    private var isClosed: Bool { night?.status == .completed }

    @ViewBuilder
    private func closeSection(_ night: GameNightRecord) -> some View {
        if let attendance = night.attendance {
            Section(header: BrandSectionHeader("Night Closed")) {
                Text(attendance.text).font(.subheadline)
                    .accessibilityIdentifier("attendanceSummary")
                if attendance.attended - attendance.walkIns + attendance.noShows > 0 {
                    Text("\(Int((attendance.showRate * 100).rounded()))% of RSVPs showed up · capacity \(attendance.capacity)")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
                Button("Reopen Night", action: reopenNight)
                    .accessibilityIdentifier("reopenNight")
            }
        } else if RSVPPolicy.refusalToClose(night: night, now: Date()) == nil {
            Section {
                Button {
                    confirmClose = true
                } label: {
                    Label("Close Night", systemImage: "flag.checkered")
                }
                .accessibilityIdentifier("closeNight")
            } footer: {
                BrandSectionFooter("Close the night when play is done. Anyone who RSVP'd and didn't check in is marked a no-show, and the turnout is saved.")
            }
        }
    }

    private var noShowSection: some View {
        Section(header: BrandSectionHeader("No-shows (\(roster.noShows.count))")) {
            ForEach(roster.noShows) { rsvp in
                HStack {
                    Text(rsvp.username)
                    Spacer()
                    Text(rsvp.rank).font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
            }
        }
    }

    private func checkInSection(_ night: GameNightRecord) -> some View {
        Section(header: BrandSectionHeader("Players (\(roster.checkedIn.count) of \(roster.confirmed.count) checked in)")) {
            if roster.confirmed.isEmpty {
                Text("No RSVPs yet.").foregroundColor(TOTLColor.textMuted)
            }
            ForEach(roster.confirmed) { rsvp in
                confirmedRow(rsvp)
            }
            Button {
                showWalkIns = true
            } label: {
                Label("Add Walk-in", systemImage: "person.badge.plus")
            }
            .disabled(night.isCancelled || isClosed || night.spotsLeft == 0)
            .accessibilityIdentifier("addWalkIn")
            if night.spotsLeft == 0 && !night.isCancelled && !isClosed {
                Text("The night is full. Raise the capacity (Edit) to add walk-ins.")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
        }
    }

    private func confirmedRow(_ rsvp: RSVPRecord) -> some View {
        HStack(spacing: 12) {
            Button {
                toggleCheckIn(rsvp)
            } label: {
                Image(systemName: rsvp.isCheckedIn ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .foregroundColor(rsvp.isCheckedIn ? TOTLColor.positive : TOTLColor.textMuted)
            }
            .buttonStyle(.borderless)
            .disabled(isClosed)
            .accessibilityLabel(rsvp.isCheckedIn ? "Checked in \(rsvp.username)" : "Check in \(rsvp.username)")
            .accessibilityIdentifier("checkIn-\(rsvp.username)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rsvp.username).font(.body.weight(.semibold)).foregroundColor(TOTLColor.text)
                    if rsvp.isWalkIn {
                        BrandTag(text: "Walk-in")
                    }
                    if rsvp.isLate {
                        BrandTag(text: "Late", color: TOTLColor.warning)
                            .accessibilityIdentifier("late-\(rsvp.username)")
                    }
                }
                Text(caption(rsvp)).font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
            Spacer()
            if rsvp.isCheckedIn && !isClosed {
                Button {
                    toggleSelection(rsvp.username)
                } label: {
                    Image(systemName: selected.contains(rsvp.username) ? "basketball.fill" : "basketball")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .foregroundColor(selected.contains(rsvp.username) ? TOTLColor.accent : TOTLColor.textMuted)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(selected.contains(rsvp.username) ? "In next game: \(rsvp.username)" : "Add \(rsvp.username) to next game")
                .accessibilityIdentifier("select-\(rsvp.username)")
            }
        }
    }

    private var waitlistSection: some View {
        Section(header: BrandSectionHeader("Waitlist (\(roster.waitlist.count))"),
                footer: BrandSectionFooter("The first player in line moves up automatically when someone cancels or capacity goes up.")) {
            ForEach(Array(roster.waitlist.enumerated()), id: \.element.id) { index, rsvp in
                HStack {
                    Text("#\(index + 1)").font(TOTLFont.display(16, relativeTo: .body)).foregroundColor(TOTLColor.text).frame(minWidth: 28, alignment: .leading)
                    Text(rsvp.username)
                    Spacer()
                    Text(rsvp.rank).font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
            }
        }
    }

    @ViewBuilder
    private var nextGameSection: some View {
        let checkedIn = roster.checkedIn.map(\.username)
        Section(header: BrandSectionHeader("Next Game (\(selected.count) selected)"),
                footer: BrandSectionFooter("Tap the ball next to checked-in players to pick who plays next. Suggest Teams splits them by RP; tap a player to move them to the other team.")) {
            HStack {
                Button("Select All Checked In") {
                    selected = Set(checkedIn); split = nil
                }
                .disabled(checkedIn.isEmpty)
                .accessibilityIdentifier("selectAllCheckedIn")
                Spacer()
                if !selected.isEmpty {
                    Button("Clear") { selected = []; split = nil }
                }
            }
            .buttonStyle(.borderless)

            Button {
                suggestTeams()
            } label: {
                Label("Suggest Teams", systemImage: "scalemass")
            }
            .disabled(selected.count < 2)
            .accessibilityIdentifier("suggestTeams")

            if let split {
                teamList("Team A", split.teamA, toOther: true)
                teamList("Team B", split.teamB, toOther: false)
                Text(balanceText(split)).font(.footnote).foregroundColor(TOTLColor.textMuted)
                    .accessibilityIdentifier("teamBalance")
                NavigationLink(value: DashboardRoute.recordGame(GamePrefill(nightID: nightID, teamA: split.teamA, teamB: split.teamB))) {
                    Label("Record This Game", systemImage: "square.and.pencil")
                        .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.accent)
                }
                .disabled(split.teamA.isEmpty || split.teamB.isEmpty)
                .accessibilityIdentifier("recordThisGame")
                Button {
                    liveRequest = .new(GamePrefill(nightID: nightID, teamA: split.teamA, teamB: split.teamB))
                } label: {
                    Label("Score It Live", systemImage: "hand.tap")
                        .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.accent)
                }
                .disabled(split.teamA.isEmpty || split.teamB.isEmpty)
                .accessibilityIdentifier("scoreLive")
            }
        }
    }

    private func teamList(_ title: String, _ members: [String], toOther fromA: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(title) · \(total(members)) RP")
                .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.text)
            ForEach(members, id: \.self) { name in
                Button {
                    move(name, fromA: fromA)
                } label: {
                    HStack {
                        Text(name).foregroundColor(TOTLColor.text)
                        Spacer()
                        Text(rankText(name)).font(.footnote).foregroundColor(TOTLColor.textMuted)
                        Image(systemName: fromA ? "arrow.down" : "arrow.up").font(.footnote).foregroundColor(TOTLColor.textMuted)
                    }
                }
                .buttonStyle(.borderless)
                .foregroundColor(TOTLColor.text)
                .accessibilityIdentifier("team-\(name)")
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Actions

    private func load() {
        do {
            night = try store.gameNight(id: nightID)
            roster = try store.roster(nightID: nightID)
            played = try store.gamesPlayed(nightID: nightID)
            unfinishedGames = LiveGameRecorder.resumable(in: viewContext).filter { $0.nightID == nightID }
            let checkedIn = Set(roster.checkedIn.map(\.username))
            selected = selected.intersection(checkedIn)
            if let current = split, !Set(current.teamA + current.teamB).isSubset(of: checkedIn) { split = nil }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleCheckIn(_ rsvp: RSVPRecord) {
        do {
            try store.setCheckedIn(!rsvp.isCheckedIn, nightID: nightID, username: rsvp.username, now: Date())
            if rsvp.isCheckedIn { selected.remove(rsvp.username) }
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func closeNight() {
        do {
            try store.closeGameNight(id: nightID, now: Date())
            selected = []; split = nil
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reopenNight() {
        do {
            try store.reopenGameNight(id: nightID)
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleSelection(_ username: String) {
        if selected.contains(username) { selected.remove(username) } else { selected.insert(username) }
        split = nil
    }

    private func suggestTeams() {
        let players = roster.checkedIn
            .filter { selected.contains($0.username) }
            .map { TeamBalancer.Player(id: $0.username, rankPoints: $0.rankPoints) }
        let result = TeamBalancer.suggest(players)
        split = TeamSplit(teamA: result.teamA.map(\.id), teamB: result.teamB.map(\.id))
    }

    private func move(_ name: String, fromA: Bool) {
        guard var current = split else { return }
        if fromA {
            current.teamA.removeAll { $0 == name }; current.teamB.append(name)
        } else {
            current.teamB.removeAll { $0 == name }; current.teamA.append(name)
        }
        split = current
    }

    // MARK: Text

    private func rp(_ name: String) -> Int64 {
        roster.confirmed.first { $0.username == name }?.rankPoints ?? 0
    }
    private func total(_ names: [String]) -> Int64 { names.reduce(0) { $0 + rp($1) } }
    private func rankText(_ name: String) -> String {
        guard let r = roster.confirmed.first(where: { $0.username == name }) else { return "" }
        return r.placementGamesRemaining > 0 ? "Placement" : "\(r.rank) · \(r.rankPoints)"
    }

    private func caption(_ rsvp: RSVPRecord) -> String {
        var parts = [rsvp.placementGamesRemaining > 0 ? "Placement" : "\(rsvp.rank) · \(rsvp.rankPoints) RP"]
        if let games = played[rsvp.username], games > 0 { parts.append("played \(games)") }
        if rsvp.pastNoShows > 0 { parts.append(NoShowPolicy.countText(rsvp.pastNoShows)) }
        return parts.joined(separator: " · ")
    }

    private func balanceText(_ split: TeamSplit) -> String {
        let diff = abs(total(split.teamA) - total(split.teamB))
        let sizes = "\(split.teamA.count) v \(split.teamB.count)"
        return diff == 0 ? "\(sizes) · dead even on RP" : "\(sizes) · \(diff) RP apart"
    }

    private func checkInNote(_ night: GameNightRecord) -> String {
        if night.isCancelled { return "This night is cancelled." }
        if night.status == .completed { return "This night is closed." }
        if RSVPPolicy.checkInIsOpen(night: night, now: Date()) { return "Check-in is open." }
        let opens = night.startDate.addingTimeInterval(-LeagueSettings.checkInOpensBefore)
        if Date() < opens { return "Check-in opens at \(GameNightFormat.time(opens)). You can still check players in early." }
        return "This night is over."
    }
}

/// Staff: Competitive members not on tonight's list, to add as walk-ins (checked in right away).
struct WalkInPickerSheet: View {
    let nightID: UUID

    @Environment(\.gameNightStore) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [MemberSummary] = []
    @State private var search = ""
    @State private var errorMessage: String?

    private var filtered: [MemberSummary] {
        search.isEmpty ? candidates : candidates.filter { $0.username.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            BrandList {
                ForEach(filtered) { member in
                    Button {
                        add(member.username)
                    } label: {
                        HStack {
                            Text(member.username).foregroundColor(TOTLColor.text)
                            Spacer()
                            TierBadge(rankName: member.rank)
                        }
                        .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("walkIn-\(member.username)")
                }
            }
            .searchable(text: $search)
            .navigationTitle("Add Walk-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.brandToolbarButton() }
            }
            .onAppear { candidates = (try? store.walkInCandidates(nightID: nightID)) ?? [] }
            .alert("Walk-in", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func add(_ username: String) {
        do {
            try store.addWalkIn(nightID: nightID, username: username, now: Date())
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
