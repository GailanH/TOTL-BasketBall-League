import SwiftUI
import EventKit
import EventKitUI

// Player-facing game night screens. All data comes through `GameNightStore`.

/// Who is looking at a game night: decides the RSVP card and the staff Roster link.
struct NightViewer: Hashable {
    let username: String
    let membership: String?
    let isStaff: Bool

    init(username: String, membership: String?, isStaff: Bool) {
        self.username = username; self.membership = membership; self.isStaff = isStaff
    }

    init?(_ player: Player?) {
        guard let player, let username = player.username else { return nil }
        self.init(username: username, membership: player.membership, isStaff: AppConstants.isStaff(player.role))
    }
}

/// "Upcoming Game Nights" preview on the dashboard: the next few nights and a link to all.
struct UpcomingGameNightsSection: View {
    var viewer: NightViewer? = nil

    @Environment(\.gameNightStore) private var store
    @State private var nights: [GameNightRecord] = []
    @State private var myStates: [UUID: MyRSVPState] = [:]
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                BrandHeading("Upcoming Game Nights")
                Spacer()
                if !nights.isEmpty {
                    NavigationLink("See all", value: DashboardRoute.upcomingGameNights)
                        .font(TOTLFont.label(18, relativeTo: .subheadline))
                        .foregroundColor(TOTLColor.accent)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
            }

            if let loadError {
                Text(loadError).font(.footnote).foregroundColor(TOTLColor.negative)
            } else if nights.isEmpty {
                Text("No game nights scheduled yet. Check back soon. New nights show up here with the time and place.")
                    .font(.subheadline)
                    .foregroundColor(TOTLColor.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .cardStyle()
            } else {
                if let next = nights.first {
                    NextGameNightCard(night: next, myState: myStates[next.id], viewer: viewer)
                }
                ForEach(nights.prefix(LeagueSettings.dashboardUpcomingCount).dropFirst()) { night in
                    NavigationLink(value: DashboardRoute.gameNight(id: night.id)) {
                        GameNightRow(night: night, myState: myStates[night.id])
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        do {
            nights = try store.upcomingGameNights(now: Date())
            myStates = Self.myStates(for: nights, viewer: viewer, store: store)
            loadError = nil
        } catch {
            loadError = "Couldn't load game nights: \(error.localizedDescription)"
        }
    }

    static func myStates(for nights: [GameNightRecord], viewer: NightViewer?, store: GameNightStore) -> [UUID: MyRSVPState] {
        guard let viewer else { return [:] }
        var states: [UUID: MyRSVPState] = [:]
        for night in nights {
            if let state = try? store.myRSVP(nightID: night.id, username: viewer.username) { states[night.id] = state }
        }
        return states
    }
}

/// One game night as a card: when, where, capacity, status.
struct GameNightRow: View {
    let night: GameNightRecord
    var myState: MyRSVPState? = nil

    var body: some View {
        let status = night.displayStatus()
        HStack(alignment: .top, spacing: 14) {
            DateTile(date: night.startDate)

            VStack(alignment: .leading, spacing: 4) {
                Text(GameNightFormat.dayAndTimes(night))
                    .font(TOTLFont.heading(20, relativeTo: .headline))
                    .foregroundColor(TOTLColor.text)
                    .strikethrough(status == .cancelled)
                Text(night.venue.name).font(.subheadline).foregroundColor(TOTLColor.text)
                Text(night.venue.shortAddress).font(.footnote).foregroundColor(TOTLColor.textMuted)
                if status == .scheduled || status == .full {
                    Text(night.availabilityText).font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
                HStack(spacing: 6) {
                    if status == .cancelled || status == .completed || (status == .full && MyRSVPBadge(state: myState) == nil) {
                        StatusBadge(status: status)
                    }
                    if let badge = MyRSVPBadge(state: myState) { badge }
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").foregroundColor(TOTLColor.textMuted)
                .font(.caption.weight(.semibold)).padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gameNightRow")
    }
}

/// The day as a calendar tile: month over an Anton number, in league time.
struct DateTile: View {
    let date: Date
    @ScaledMetric(relativeTo: .title) private var width: CGFloat = 50

    var body: some View {
        VStack(spacing: 0) {
            Text(month)
                .font(TOTLFont.label(14)).tracking(1)
                .foregroundColor(TOTLColor.background)
                .frame(maxWidth: .infinity).padding(.vertical, 2)
                .background(TOTLColor.text)
            Text(day)
                .font(TOTLFont.display(26, relativeTo: .title))
                .foregroundColor(TOTLColor.text)
                .padding(.vertical, 3)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(width: width)
        .background(TOTLColor.background)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(TOTLColor.hairline, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private var month: String {
        let f = DateFormatter(); f.timeZone = LeagueSettings.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM"
        return f.string(from: date).uppercased()
    }
    private var day: String {
        String(LeagueSettings.calendar.component(.day, from: date))
    }
}

/// "You're in" / "Waitlist #2" next to a night.
struct MyRSVPBadge: View {
    let text: String
    let color: Color

    init?(state: MyRSVPState?) {
        switch state {
        case .confirmed(let checkedIn):
            text = checkedIn ? "Checked in" : "You're in"; color = TOTLColor.positive
        case .waitlisted(let position):
            text = "Waitlist #\(position)"; color = TOTLColor.warning
        case .noShow:
            text = "No-show"; color = TOTLColor.negative
        case .sittingOut:
            text = "Sitting out"; color = TOTLColor.negative
        case .some(MyRSVPState.none), nil:
            return nil
        }
    }

    var body: some View {
        BrandTag(text: text, color: color)
    }
}

struct StatusBadge: View {
    let status: GameNightStatus

    var body: some View {
        BrandTag(text: status.label, color: color)
    }

    private var color: Color {
        switch status {
        case .scheduled, .completed: return TOTLColor.textMuted
        case .full: return TOTLColor.warning
        case .cancelled: return TOTLColor.negative
        }
    }
}

/// All upcoming game nights.
struct UpcomingGameNightsView: View {
    var viewer: NightViewer? = nil

    @Environment(\.gameNightStore) private var store
    @State private var nights: [GameNightRecord] = []
    @State private var myStates: [UUID: MyRSVPState] = [:]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if nights.isEmpty {
                    Text("No game nights scheduled yet. New nights show up here with the time and place.")
                        .foregroundColor(TOTLColor.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 40)
                }
                ForEach(nights) { night in
                    NavigationLink(value: DashboardRoute.gameNight(id: night.id)) {
                        GameNightRow(night: night, myState: myStates[night.id])
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .brandScreen()
        .navigationTitle("Game Nights")
        .onAppear {
            nights = (try? store.upcomingGameNights(now: Date())) ?? []
            myStates = UpcomingGameNightsSection.myStates(for: nights, viewer: viewer, store: store)
        }
    }
}

/// One game night: when, where, venue notes, and Open in Maps / Add to Calendar / Share.
struct GameNightDetailView: View {
    let nightID: UUID
    var viewer: NightViewer? = nil

    @Environment(\.gameNightStore) private var store
    @Environment(\.openURL) private var openURL
    @State private var night: GameNightRecord?
    @State private var myState: MyRSVPState = .none
    @State private var rsvpMessage: String?
    @State private var confirmCancelRSVP = false
    @State private var offerReminders = false
    @State private var showCalendar = false
    @State private var calendarMessage: String?

    var body: some View {
        ScrollView {
            if let night {
                content(night)
                    .padding()
            } else {
                Text("This game night no longer exists.")
                    .foregroundColor(TOTLColor.textMuted)
                    .padding(.top, 40)
            }
        }
        .brandScreen()
        .navigationTitle("Game Night")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .alert("RSVP", isPresented: Binding(get: { rsvpMessage != nil }, set: { if !$0 { rsvpMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(rsvpMessage ?? "")
        }
        .confirmationDialog("Cancel your RSVP?", isPresented: $confirmCancelRSVP, titleVisibility: .visible) {
            Button("Cancel RSVP", role: .destructive, action: cancelRSVP)
                .accessibilityIdentifier("confirmCancelRSVP")
            Button("Keep My Spot", role: .cancel) {}
        } message: {
            Text("If you change your mind later you'll go to the back of the line.")
        }
        .alert("Get game-night reminders?", isPresented: $offerReminders) {
            Button("Turn On") {
                Task { @MainActor in
                    _ = await NotificationScheduler.shared.requestAuthorization()
                    syncReminders()
                }
            }
            Button("Not Now", role: .cancel) { ReminderPreferences.hasAskedForPermission = true }
        } message: {
            Text("We'll remind you the day before and \(Int(LeagueSettings.reminderShortlyBefore / 3600)) hours before each night you're in, with the venue and parking notes. You can change this in Profile.")
        }
        .sheet(isPresented: $showCalendar) {
            if let night {
                CalendarEventEditor(night: night) { message in
                    showCalendar = false
                    calendarMessage = message
                }
                .ignoresSafeArea()
            }
        }
        .alert("Calendar", isPresented: Binding(get: { calendarMessage != nil }, set: { if !$0 { calendarMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(calendarMessage ?? "")
        }
    }

    @ViewBuilder
    private func content(_ night: GameNightRecord) -> some View {
        let status = night.displayStatus()
        VStack(alignment: .leading, spacing: 18) {
            if status == .cancelled {
                Label("This game night is cancelled.", systemImage: "xmark.octagon.fill")
                    .font(.headline)
                    .foregroundColor(TOTLColor.negative)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(TOTLColor.negative.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(GameNightFormat.day(night.startDate))
                    .font(TOTLFont.display(48)).textCase(.uppercase)
                    .foregroundColor(TOTLColor.text)
                    .strikethrough(status == .cancelled)
                    .accessibilityLabel(GameNightFormat.day(night.startDate))
                    .accessibilityAddTraits(.isHeader)
                BrandLine().frame(width: 72).padding(.bottom, 4)
                Text("\(GameNightFormat.time(night.startDate)) – \(GameNightFormat.time(night.endDate))")
                    .font(TOTLFont.heading(28)).foregroundColor(TOTLColor.text)
                Text("San Antonio time")
                    .font(.footnote)
                    .foregroundColor(TOTLColor.textMuted)
                if status != .scheduled { StatusBadge(status: status).padding(.top, 4) }
            }

            if let viewer { rsvpCard(night, viewer: viewer) }

            VStack(alignment: .leading, spacing: 8) {
                BrandEyebrow("Where")
                Text(night.venue.name)
                    .font(TOTLFont.heading(24)).foregroundColor(TOTLColor.text)
                Text(night.venue.address).font(.subheadline).foregroundColor(TOTLColor.textMuted)
                if !night.venue.notes.isEmpty { detailLine(night.venue.notes, icon: "info.circle") }
                Rectangle().fill(TOTLColor.hairline).frame(height: 1).padding(.vertical, 4)
                detailLine("\(night.courtsInUse) court\(night.courtsInUse == 1 ? "" : "s")", icon: "sportscourt")
                if let season = night.seasonName { detailLine(season, icon: "trophy") }
                if !night.notes.isEmpty { detailLine(night.notes, icon: "text.bubble") }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            VStack(spacing: 10) {
                if let url = night.venue.mapsURL {
                    Button {
                        openURL(url)
                    } label: {
                        Label("Open in Maps", systemImage: "map")
                    }
                    .brandButton(primary: isConfirmed && status != .cancelled && status != .completed)
                    .accessibilityLabel("Open in Maps")
                }

                if status != .cancelled && status != .completed {
                    Button {
                        showCalendar = true
                    } label: {
                        Label("Add to Calendar", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.brandSecondary)
                    .accessibilityLabel("Add to Calendar")
                }

                ShareLink(item: GameNightFormat.shareText(night)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel("Share")
            }
        }
    }

    private var isConfirmed: Bool {
        if case .confirmed = myState { return true }
        return false
    }

    private func detailLine(_ text: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundColor(TOTLColor.textMuted).frame(width: 22)
                .accessibilityHidden(true)
            Text(text).foregroundColor(TOTLColor.text)
        }
        .font(.subheadline)
    }

    /// How full the night is.
    private func capacityMeter(_ night: GameNightRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(night.availabilityText)
                    .font(TOTLFont.heading(22)).foregroundColor(TOTLColor.text)
                Spacer()
                Text("\(night.confirmedCount) going").font(.subheadline).foregroundColor(TOTLColor.textMuted)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(TOTLColor.hairline)
                    Rectangle().fill(TOTLColor.text)
                        .frame(width: proxy.size.width * min(1, CGFloat(night.confirmedCount) / CGFloat(max(1, night.capacity))))
                }
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .accessibilityHidden(true)
        }
    }

    // MARK: RSVP

    @ViewBuilder
    private func rsvpCard(_ night: GameNightRecord, viewer: NightViewer) -> some View {
        let refusal = RSVPPolicy.refusalToRSVP(night: night, membership: viewer.membership,
                                               alreadyActive: myState != .none, now: Date())
        VStack(alignment: .leading, spacing: 12) {
            if night.displayStatus() == .scheduled || night.displayStatus() == .full { capacityMeter(night) }
            switch myState {
            case .confirmed(let checkedIn):
                Label(checkedIn ? "You're checked in. Have a good run!" : "You're in.", systemImage: "checkmark.seal.fill")
                    .font(TOTLFont.heading(20, relativeTo: .headline)).foregroundColor(TOTLColor.positive)
                    .accessibilityIdentifier("rsvpState")
                if !checkedIn && night.displayStatus() != .completed {
                    Text("Check in with staff when you get there. Can't make it? Cancel so someone on the waitlist gets your spot.")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted)
                    cancelButton
                }
            case .waitlisted(let position):
                Label("You're #\(position) on the waitlist.", systemImage: "hourglass")
                    .font(TOTLFont.heading(20, relativeTo: .headline)).foregroundColor(TOTLColor.warning)
                    .accessibilityIdentifier("rsvpState")
                Text("If a spot opens up you move in automatically.")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
                cancelButton
            case .sittingOut:
                Label(RSVPPolicy.Refusal.sittingOut.localizedDescription, systemImage: "pause.circle.fill")
                    .font(.subheadline).foregroundColor(TOTLColor.negative)
                    .accessibilityIdentifier("rsvpState")
            case .noShow:
                Label("You RSVP'd but didn't check in.", systemImage: "person.fill.xmark")
                    .font(TOTLFont.heading(20, relativeTo: .headline)).foregroundColor(TOTLColor.negative)
                    .accessibilityIdentifier("rsvpState")
                Text("If you can't make a night, cancel ahead so someone on the waitlist gets your spot.")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            case .none:
                if let refusal, refusal != .alreadyIn {
                    Label(refusal.localizedDescription, systemImage: "info.circle")
                        .font(.subheadline).foregroundColor(TOTLColor.textMuted)
                        .accessibilityIdentifier("rsvpState")
                } else {
                    Button(action: rsvp) {
                        Text(night.spotsLeft > 0 ? "RSVP" : "Join Waitlist")
                    }
                    .buttonStyle(.brandPrimary)
                    .accessibilityLabel(night.spotsLeft > 0 ? "RSVP" : "Join Waitlist")
                    .accessibilityIdentifier("rsvpButton")
                    Text("RSVPs close \(GameNightFormat.day(RSVPPolicy.rsvpDeadline(for: night))) at \(GameNightFormat.time(RSVPPolicy.rsvpDeadline(for: night))).")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
            }
            if viewer.isStaff {
                NavigationLink(value: DashboardRoute.roster(nightID: night.id)) {
                    Label("Roster & Check-in", systemImage: "list.bullet.clipboard")
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel("Roster & Check-in")
                .accessibilityIdentifier("openRoster")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var cancelButton: some View {
        Button(role: .destructive) {
            confirmCancelRSVP = true
        } label: {
            Text("Cancel RSVP")
        }
        .buttonStyle(.brandSecondary)
        .accessibilityLabel("Cancel RSVP")
        .accessibilityIdentifier("cancelRSVP")
    }

    private func load() {
        night = try? store.gameNight(id: nightID)
        if let viewer { myState = (try? store.myRSVP(nightID: nightID, username: viewer.username)) ?? .none }
    }

    private func rsvp() {
        guard let viewer else { return }
        do {
            let status = try store.rsvp(nightID: nightID, username: viewer.username, now: Date())
            load()
            syncReminders()
            if status == .waitlisted, case .waitlisted(let position) = myState {
                rsvpMessage = "The night is full, so you're #\(position) on the waitlist. You'll move in automatically if a spot opens."
            } else if status == .confirmed {
                maybeOfferReminders()
            }
        } catch {
            rsvpMessage = error.localizedDescription
        }
    }

    private func cancelRSVP() {
        guard let viewer else { return }
        do {
            try store.cancelRSVP(nightID: nightID, username: viewer.username, now: Date())
            load()
            syncReminders()
        } catch {
            rsvpMessage = error.localizedDescription
        }
    }

    private func syncReminders() {
        let username = viewer?.username
        Task { @MainActor in await NotificationScheduler.shared.sync(username: username, store: store) }
    }

    /// After a player's first confirmed RSVP, offer reminders (once), instead of asking for
    /// notification permission at first launch.
    private func maybeOfferReminders() {
        #if DEBUG // DebugTools: no permission prompts during UI tests.
        if DemoData.isUITesting { return }
        #endif
        guard !ReminderPreferences.hasAskedForPermission else { return }
        Task { @MainActor in
            if await NotificationScheduler.shared.authorizationStatus() == .notDetermined { offerReminders = true }
        }
    }
}

/// The system "New Event" sheet, prefilled with the game night. On iOS 17+ this needs no
/// calendar permission (the user saves it themselves); on iOS 16 we ask for access first.
struct CalendarEventEditor: UIViewControllerRepresentable {
    let night: GameNightRecord
    let onFinish: (String?) -> Void

    private static let eventStore = EKEventStore()

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIViewController {
        let editor = EKEventEditViewController()
        editor.eventStore = Self.eventStore
        editor.editViewDelegate = context.coordinator

        let event = EKEvent(eventStore: Self.eventStore)
        event.title = night.isCancelled ? "TOTL Game Night (cancelled)" : "TOTL Game Night"
        event.startDate = night.startDate
        event.endDate = night.endDate
        event.timeZone = LeagueSettings.timeZone
        event.location = "\(night.venue.name), \(night.venue.address)"
        var notes = [String]()
        if !night.venue.notes.isEmpty { notes.append(night.venue.notes) }
        if !night.notes.isEmpty { notes.append(night.notes) }
        event.notes = notes.isEmpty ? nil : notes.joined(separator: "\n")
        event.url = night.venue.mapsURL
        editor.event = event

        if #unavailable(iOS 17) {
            Self.eventStore.requestAccess(to: .event) { granted, _ in
                if !granted {
                    DispatchQueue.main.async {
                        onFinish("Allow calendar access for TOTL in Settings to add game nights to your calendar.")
                    }
                }
            }
        }
        return editor
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onFinish: (String?) -> Void
        init(onFinish: @escaping (String?) -> Void) { self.onFinish = onFinish }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            onFinish(action == .saved ? "Added to your calendar." : nil)
        }
    }
}
