import SwiftUI

/// The login screen's way into the demo. Everything the demo shows hangs off this button, so
/// the logged-in app never sees a demo person and nothing is saved.
struct DemoEntryButton: View {
    @State private var session: DemoSession?

    var body: some View {
        Button {
            let session = DemoSession()
            DemoMode.begin(session)
            self.session = session
        } label: {
            BrandLabel("Explore the demo league", systemImage: "basketball")
        }
        .buttonStyle(.brandSecondary)
        .accessibilityHint("Opens a sample league. No account needed.")
        .accessibilityIdentifier("enterDemo")
        .fullScreenCover(item: $session, onDismiss: { DemoMode.end() }) { session in
            DemoRootView(session: session) {
                session.close()
                self.session = nil
            }
        }
    }
}

/// The whole demo: the bar on top, and below it the chooser or the league.
struct DemoRootView: View {
    @ObservedObject var session: DemoSession
    let onExit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            DemoBar(session: session, onExit: onExit)
            if let side = session.side, let league = session.league {
                if ProcessInfo.processInfo.arguments.contains("-xNoWindow") { leagueScreens(league, side: side) } else {
                DemoWindow(id: side, content: AnyView(leagueScreens(league, side: side)))
                    .ignoresSafeArea(.all, edges: [.bottom, .horizontal])
                }
            } else if session.side != nil || session.errorMessage != nil {
                DemoLoadingView(session: session)
            } else {
                DemoChooserView(session: session)
            }
        }
        .brandScreen()
        .task { await session.load() }
    }

    /// The real app's screens, on the demo's data. Logging out from Profile leaves the demo.
    private func leagueScreens(_ league: DemoLeague, side: DemoSide) -> some View {
        DashboardView(playerID: league.personID(for: side),
                      loggedInPlayer: Binding(get: { nil }, set: { if $0 == nil { onExit() } }))
            .environment(\.managedObjectContext, league.viewContext)
            .environment(\.gameNightStore, league.store)
            .environment(\.demoSession, session)
            .id(side)
    }
}

/// Always on top while the demo runs, so nobody takes it for the real league.
struct DemoBar: View {
    @ObservedObject var session: DemoSession
    let onExit: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                title
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 0) {
                title.padding(.top, 8)
                HStack(spacing: 14) {
                    buttons
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .foregroundColor(TOTLColor.ink)
        .background(TOTLColor.orange.ignoresSafeArea(edges: [.top, .horizontal]))
        // Slim on purpose: it grows with text size, but only so far.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var title: some View {
        Text("DEMO LEAGUE · SAMPLE DATA")
            .font(TOTLFont.label(14, relativeTo: .footnote)).tracking(0.8)
            .lineLimit(1).fixedSize()
            .accessibilityLabel("Demo league. Sample data.")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("demoBar")
    }

    @ViewBuilder
    private var buttons: some View {
        if let side = session.side, session.league != nil {
            Button { session.show(side.other) } label: {
                Label(side == .player ? "Staff view" : "Player view", systemImage: "arrow.left.arrow.right")
                    .font(TOTLFont.label(15, relativeTo: .footnote))
                    .lineLimit(1).fixedSize()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the same demo league from the other side.")
            .accessibilityIdentifier("demoSwitchSide")
        }
        Button(action: onExit) {
            Text("Exit")
                .font(TOTLFont.label(15, relativeTo: .footnote)).underline()
                .lineLimit(1).fixedSize()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Exit demo")
        .accessibilityIdentifier("exitDemo")
    }
}

/// "How do you want to look around?"
struct DemoChooserView: View {
    @ObservedObject var session: DemoSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step into the league")
                        .font(TOTLFont.display(38)).textCase(.uppercase)
                        .foregroundColor(TOTLColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Step into the league")
                        .accessibilityAddTraits(.isHeader)
                    BrandLine().frame(width: 96)
                    Text("A made-up league, halfway through its second season. The players are invented; the scoring and ranks are the real thing. Try anything: it all resets when you leave.")
                        .foregroundColor(TOTLColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                choice(.player, title: "Climb the ranks", icon: "chart.line.uptrend.xyaxis",
                       text: "Play as \(DemoLeagueData.playerUsername), one good game from Gold. See your season and grab a spot at the next run.")
                choice(.staff, title: "Run game night", icon: "list.bullet.clipboard",
                       text: "Tonight just tipped off. Check players in, get even teams, and record a game that moves the ladder.")
                Text("You can switch sides any time from the bar at the top.")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func choice(_ side: DemoSide, title: String, icon: String, text: String) -> some View {
        Button { session.show(side) } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icon)
                    .font(.title2).foregroundColor(TOTLColor.accent)
                    .frame(width: 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).brandHeading(26).accessibilityLabel(title)
                    Text(text)
                        .font(.subheadline).foregroundColor(TOTLColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.bold()).foregroundColor(TOTLColor.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(18)
            .cardStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(side == .player ? "demoPlayer" : "demoStaff")
    }
}

/// Only seen if someone picks a side before the league is ready, or if building it failed.
struct DemoLoadingView: View {
    @ObservedObject var session: DemoSession

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image("TOTLLogo").resizable().scaledToFit().frame(maxWidth: 180)
                .accessibilityHidden(true)
            if let message = session.errorMessage {
                BrandHeading("The demo league couldn't start.", size: 22)
                Text(message).font(.footnote).foregroundColor(TOTLColor.textMuted)
                    .multilineTextAlignment(.center)
                Button { Task { await session.load() } } label: { BrandLabel("Try Again") }
                    .buttonStyle(.brandPrimary)
                    .frame(maxWidth: 260)
            } else {
                ProgressView().tint(TOTLColor.orange)
                BrandEyebrow("Playing two seasons of games")
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}
