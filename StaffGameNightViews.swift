import SwiftUI

// Staff screens for venues and game nights. All data goes through `GameNightStore`.

/// Staff: every game night (upcoming first, then past), plus New Game Night and Venues.
struct ManageGameNightsView: View {
    let staffUsername: String?

    @Environment(\.gameNightStore) private var store
    @State private var nights: [GameNightRecord] = []
    @State private var activeVenues: [VenueRecord] = []
    @State private var editing: EditorTarget?

    struct EditorTarget: Identifiable {
        let id = UUID()
        let night: GameNightRecord
        let isNew: Bool
    }

    private var upcoming: [GameNightRecord] {
        nights.filter { $0.endDate >= Date() }.sorted { $0.startDate < $1.startDate }
    }
    private var past: [GameNightRecord] {
        nights.filter { $0.endDate < Date() }
    }

    var body: some View {
        BrandList {
            Section {
                if activeVenues.isEmpty {
                    Text("Add a venue first. Game nights need a place.")
                        .foregroundColor(TOTLColor.textMuted)
                } else {
                    Button {
                        let day = LeagueSettings.calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                        editing = EditorTarget(night: .newNight(on: day, at: activeVenues[0]), isNew: true)
                    } label: {
                        BrandLabel("New Game Night", systemImage: "plus")
                    }
                    .brandFormAction()
                    .accessibilityIdentifier("newGameNight")
                }
            }
            Section {
                NavigationLink(value: DashboardRoute.venues) {
                    Label("Venues", systemImage: "mappin.and.ellipse").labelStyle(BrandRowLabelStyle())
                }
            }

            Section(header: BrandSectionHeader("Upcoming")) {
                if upcoming.isEmpty {
                    Text("No upcoming game nights.").foregroundColor(TOTLColor.textMuted)
                }
                ForEach(upcoming) { night in
                    row(night)
                }
            }

            if !past.isEmpty {
                Section(header: BrandSectionHeader("Past")) {
                    ForEach(past) { night in row(night) }
                }
            }
        }
        .navigationTitle("Game Nights")
        .onAppear(perform: load)
        .sheet(item: $editing, onDismiss: load) { target in
            GameNightEditorView(night: target.night, isNew: target.isNew, staffUsername: staffUsername)
        }
    }

    private func row(_ night: GameNightRecord) -> some View {
        NavigationLink(value: DashboardRoute.roster(nightID: night.id)) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(GameNightFormat.dayAndTimes(night))
                        .font(TOTLFont.heading(20, relativeTo: .headline)).foregroundColor(TOTLColor.text)
                        .strikethrough(night.isCancelled)
                    Spacer()
                    if night.displayStatus() == .cancelled || night.displayStatus() == .completed { StatusBadge(status: night.displayStatus()) }
                }
                Text("\(night.venue.name) · \(rowDetail(night))")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Edit") { editing = EditorTarget(night: night, isNew: false) }.tint(TOTLColor.ink)
        }
        .accessibilityIdentifier("manageNightRow")
    }

    private func rowDetail(_ night: GameNightRecord) -> String {
        if let attendance = night.attendance { return attendance.text }
        if night.isCancelled { return "\(night.capacity) spots" }
        if night.endDate < Date() { return "Not closed yet" }
        return night.availabilityText
    }

    private func load() {
        nights = (try? store.allGameNights()) ?? []
        activeVenues = (try? store.venues(includeInactive: false)) ?? []
    }
}

/// Staff: create or edit a game night, or cancel it. Times are entered in league time.
struct GameNightEditorView: View {
    @State var night: GameNightRecord
    let isNew: Bool
    let staffUsername: String?

    @Environment(\.gameNightStore) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var venues: [VenueRecord] = []
    @State private var errorMessage: String?
    @State private var confirmCancel = false
    @State private var capacityText = ""

    var body: some View {
        NavigationStack {
            BrandForm {
                Section(header: BrandSectionHeader("Where")) {
                    Picker("Venue", selection: $night.venue) {
                        ForEach(venueChoices) { venue in
                            Text(venue.isActive ? venue.name : "\(venue.name) (inactive)").tag(venue)
                        }
                    }
                    if !night.venue.address.isEmpty {
                        Text(night.venue.address).font(.footnote).foregroundColor(TOTLColor.textMuted)
                    }
                    Stepper("Courts: \(night.courtsInUse) of \(night.venue.courtCount)",
                            value: $night.courtsInUse, in: 1...max(1, night.venue.courtCount))
                }

                Section(header: BrandSectionHeader("When (San Antonio time)")) {
                    DatePicker("Starts", selection: $night.startDate)
                        .onChange(of: night.startDate) { newStart in
                            // Keep the same length when the start moves.
                            if night.endDate <= newStart {
                                night.endDate = newStart.addingTimeInterval(LeagueSettings.defaultDuration)
                            }
                        }
                    DatePicker("Ends", selection: $night.endDate, in: night.startDate...)
                }
                .environment(\.timeZone, LeagueSettings.timeZone)

                Section(header: BrandSectionHeader("Players")) {
                    HStack {
                        Text("Capacity")
                        Spacer()
                        TextField("20", text: $capacityText, prompt: Text.brandPrompt("20"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .accessibilityIdentifier("capacityField")
                    }
                    TextField("Notes for players (optional)", text: $night.notes, prompt: Text.brandPrompt("Notes for players (optional)"), axis: .vertical)
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "xmark.circle.fill").foregroundColor(TOTLColor.negative)
                    }
                }

                if !isNew && !night.isCancelled {
                    Section {
                        Button("Cancel This Game Night", role: .destructive) { confirmCancel = true }
                            .foregroundColor(TOTLColor.negative)
                    } footer: {
                        BrandSectionFooter("Players who were planning to come will be told it's cancelled once notifications are set up.")
                    }
                }
            }
            .navigationTitle(isNew ? "New Game Night" : "Edit Game Night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.brandToolbarButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Create" : "Save") { save() }.brandToolbarButton()
                        .accessibilityIdentifier("saveGameNight")
                }
            }
            .confirmationDialog("Cancel this game night?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel Game Night", role: .destructive) { cancelNight() }
                Button("Keep It", role: .cancel) {}
            }
            .onAppear {
                venues = (try? store.venues(includeInactive: true)) ?? []
                capacityText = String(night.capacity)
            }
        }
    }

    /// Active venues, plus this night's venue even if it has since been deactivated.
    private var venueChoices: [VenueRecord] {
        var choices = venues.filter(\.isActive)
        if !choices.contains(where: { $0.id == night.venue.id }) { choices.insert(night.venue, at: 0) }
        return choices
    }

    private func save() {
        guard let capacity = Int16(capacityText) else {
            errorMessage = "Capacity has to be a whole number."
            return
        }
        night.capacity = capacity
        night.courtsInUse = min(night.courtsInUse, night.venue.courtCount)
        do {
            try store.saveGameNight(night, createdBy: isNew ? staffUsername : nil)
            syncReminders()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelNight() {
        do {
            try store.cancelGameNight(id: night.id)
            syncReminders()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Staff may be in this night too. Other players' devices catch up when they next open the
    /// app (instant change alerts need the backend).
    private func syncReminders() {
        let username = staffUsername
        let store = store
        Task { @MainActor in await NotificationScheduler.shared.sync(username: username, store: store) }
    }
}

/// Staff: the list of venues.
struct VenuesView: View {
    @Environment(\.gameNightStore) private var store
    @State private var venues: [VenueRecord] = []
    @State private var editing: VenueRecord?

    var body: some View {
        BrandList {
            Section {
                Button {
                    editing = VenueRecord()
                } label: {
                    BrandLabel("Add Venue", systemImage: "plus")
                }
                .brandFormAction()
                .accessibilityIdentifier("addVenue")
            }
            Section {
                if venues.isEmpty {
                    Text("No venues yet.").foregroundColor(TOTLColor.textMuted)
                }
                ForEach(venues) { venue in
                    Button {
                        editing = venue
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(venue.name).font(TOTLFont.heading(20, relativeTo: .headline))
                                if !venue.isActive {
                                    BrandTag(text: "Inactive")
                                }
                            }
                            Text(venue.address).font(.footnote).foregroundColor(TOTLColor.textMuted)
                            Text("\(venue.courtCount) court\(venue.courtCount == 1 ? "" : "s")").font(.footnote)
                        }
                        .foregroundColor(TOTLColor.text)
                    }
                }
            }
        }
        .navigationTitle("Venues")
        .onAppear(perform: load)
        .sheet(item: $editing, onDismiss: load) { venue in
            VenueEditorView(venue: venue)
        }
    }

    private func load() {
        venues = (try? store.venues(includeInactive: true)) ?? []
    }
}

/// Staff: add or edit a venue.
struct VenueEditorView: View {
    @State var venue: VenueRecord

    @Environment(\.gameNightStore) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            BrandForm {
                Section(header: BrandSectionHeader("Venue")) {
                    TextField("Name", text: $venue.name, prompt: Text.brandPrompt("Name"))
                        .accessibilityIdentifier("venueName")
                    TextField("Address", text: $venue.address, prompt: Text.brandPrompt("Address"), axis: .vertical)
                        .textContentType(.fullStreetAddress)
                        .accessibilityIdentifier("venueAddress")
                    Stepper("Courts: \(venue.courtCount)", value: $venue.courtCount, in: 1...20)
                }
                Section(header: BrandSectionHeader("For players"), footer: BrandSectionFooter("Parking, which entrance, anything that helps players find the court.")) {
                    TextField("Notes (optional)", text: $venue.notes, prompt: Text.brandPrompt("Notes (optional)"), axis: .vertical)
                    TextField("Map link (optional)", text: Binding(
                        get: { venue.mapURL ?? "" },
                        set: { venue.mapURL = $0.isEmpty ? nil : $0 }
                    ), prompt: Text.brandPrompt("Map link (optional)"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
                Section {
                    Toggle("Active", isOn: $venue.isActive)
                } footer: {
                    BrandSectionFooter("Inactive venues can't be picked for new game nights. Past nights keep their venue.")
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "xmark.circle.fill").foregroundColor(TOTLColor.negative)
                    }
                }
            }
            .navigationTitle(venue.name.isEmpty ? "New Venue" : venue.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.brandToolbarButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.brandToolbarButton().accessibilityIdentifier("saveVenue")
                }
            }
        }
    }

    private func save() {
        do {
            try store.saveVenue(venue)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
