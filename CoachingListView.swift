import SwiftUI
import CoreData

struct CoachingListView: View {
    @Environment(\.managedObjectContext) private var viewContext
    var player: Player

    @FetchRequest(
        sortDescriptors: [SortDescriptor(\CoachingSession.date)],
        animation: .default
    ) private var sessions: FetchedResults<CoachingSession>

    @State private var showAddSheet = false
    @State private var sessionToEdit: CoachingSession?
    @State private var sessionToCancel: CoachingSession?
    @State private var sessionToDelete: CoachingSession?
    @State private var alertMessage: CoachingAlertMessage?

    /// A session only counts toward the monthly quota while it's still upcoming — otherwise a
    /// player who attended sessions weeks ago would stay blocked from booking new ones forever.
    private func isUpcoming(_ session: CoachingSession) -> Bool {
        (session.date ?? .distantPast) >= Date()
    }

    private var myUpcomingSessions: [CoachingSession] {
        sessions.filter { $0.player == player && isUpcoming($0) }
            .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    /// Casual: 1 coaching session/month. Competitive: 3/month. Matches the membership plan —
    /// extra sessions beyond this require a paid add-on that isn't billed by the app yet.
    private func monthlyQuota(for player: Player) -> Int {
        AppConstants.isRanked(player.membership) ? 3 : 1
    }

    private func mySessionsInSameMonth(as date: Date?) -> [CoachingSession] {
        guard let date else { return [] }
        let calendar = Calendar.current
        return myUpcomingSessions.filter {
            guard let sessionDate = $0.date else { return false }
            return calendar.isDate(sessionDate, equalTo: date, toGranularity: .month)
        }
    }

    struct CoachingAlertMessage: Identifiable {
        let id = UUID()
        let message: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    BrandHeading("Coaching Sessions", size: 30)
                    if !AppConstants.isStaff(player.role) {
                        Text("Your monthly quota: \(monthlyQuota(for: player)) session\(monthlyQuota(for: player) == 1 ? "" : "s") (\(player.membership ?? "No membership"))")
                            .font(.subheadline)
                            .foregroundColor(TOTLColor.textMuted)
                    }
                }
                .padding(.top)

                if !myUpcomingSessions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        BrandEyebrow("Your Booked Sessions")
                        ForEach(Array(myUpcomingSessions.enumerated()), id: \.element) { index, mySession in
                            VStack(alignment: .leading, spacing: 8) {
                                sessionInfo(mySession)
                                Button("Cancel Booking", role: .destructive) {
                                    sessionToCancel = mySession
                                }
                                .foregroundColor(TOTLColor.negative)
                                .frame(minHeight: 44)
                            }
                            if index < myUpcomingSessions.count - 1 {
                                Rectangle().fill(TOTLColor.hairline).frame(height: 1)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }

                if sessions.isEmpty {
                    Text("No sessions scheduled yet.")
                        .foregroundColor(TOTLColor.textMuted)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardStyle()
                }

                VStack(spacing: 12) {
                    ForEach(sessions) { session in
                        sessionRow(session)
                    }
                }

                if AppConstants.isStaff(player.role) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("Add Session", systemImage: "plus")
                    }
                    .buttonStyle(.brandPrimary)
                    .accessibilityLabel("Add Session")
                }

                Spacer(minLength: 20)
            }
            .padding(.horizontal)
        }
        .brandScreen()
        .sheet(isPresented: $showAddSheet) {
            AddSessionView()
        }
        .sheet(item: $sessionToEdit) { session in
            AddSessionView(sessionToEdit: session)
        }
        .alert(item: $alertMessage) { alert in
            Alert(title: Text("Notice"), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
        .confirmationDialog(
            "Cancel this booking?",
            isPresented: Binding(get: { sessionToCancel != nil }, set: { if !$0 { sessionToCancel = nil } }),
            titleVisibility: .visible
        ) {
            Button("Cancel Booking", role: .destructive) {
                if let sessionToCancel {
                    cancelBooking(sessionToCancel)
                }
                sessionToCancel = nil
            }
            Button("Keep Booking", role: .cancel) { sessionToCancel = nil }
        }
        .confirmationDialog(
            "Delete this session?",
            isPresented: Binding(get: { sessionToDelete != nil }, set: { if !$0 { sessionToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Session", role: .destructive) {
                if let sessionToDelete {
                    deleteSession(sessionToDelete)
                }
                sessionToDelete = nil
            }
            Button("Cancel", role: .cancel) { sessionToDelete = nil }
        }
        .navigationTitle("Coaching")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func sessionRow(_ session: CoachingSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                sessionInfo(session)
                Spacer(minLength: 4)
                if AppConstants.isStaff(player.role) {
                    Button {
                        sessionToEdit = session
                    } label: {
                        Image(systemName: "pencil")
                            .foregroundColor(TOTLColor.text)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit session")

                    Button {
                        sessionToDelete = session
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(TOTLColor.negative)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete session")
                }
            }

            if session.isBooked {
                if session.player == player {
                    BrandTag(text: "Booked by you", color: TOTLColor.positive)
                } else {
                    BrandTag(text: "Booked")
                }
            } else if !isUpcoming(session) {
                BrandTag(text: "Session passed")
            } else if AppConstants.isStaff(player.role) {
                BrandTag(text: "Open", color: TOTLColor.positive)
            } else {
                let quotaUsed = mySessionsInSameMonth(as: session.date).count >= monthlyQuota(for: player)
                Button("Book Session") {
                    bookSession(session, quotaUsed: quotaUsed)
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel("Book Session")
                .disabled(quotaUsed)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func sessionInfo(_ session: CoachingSession) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(session.title ?? "Untitled")
                .font(TOTLFont.heading(22)).foregroundColor(TOTLColor.text)
            Text("Coach: \(session.coachName ?? "Unknown")")
                .font(.subheadline).foregroundColor(TOTLColor.text)
            Text(session.date?.formatted(date: .abbreviated, time: .shortened) ?? "Date to be decided")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted)
        }
    }

    private func bookSession(_ session: CoachingSession, quotaUsed: Bool) {
        if quotaUsed {
            alertMessage = CoachingAlertMessage(message: "You've used all \(monthlyQuota(for: player)) coaching session(s) for this month.")
            return
        }
        session.player = player
        session.isBooked = true
        do {
            try viewContext.save()
            alertMessage = CoachingAlertMessage(message: "Session booked!")
        } catch {
            viewContext.rollback()
            alertMessage = CoachingAlertMessage(message: "Couldn't book: \(error.localizedDescription)")
        }
    }

    private func cancelBooking(_ session: CoachingSession) {
        session.isBooked = false
        session.player = nil
        do {
            try viewContext.save()
            alertMessage = CoachingAlertMessage(message: "Session canceled.")
        } catch {
            viewContext.rollback()
            alertMessage = CoachingAlertMessage(message: "Couldn't cancel: \(error.localizedDescription)")
        }
    }

    private func deleteSession(_ session: CoachingSession) {
        viewContext.delete(session)
        do {
            try viewContext.save()
        } catch {
            viewContext.rollback()
            alertMessage = CoachingAlertMessage(message: "Couldn't delete: \(error.localizedDescription)")
        }
    }
}
