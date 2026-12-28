import SwiftUI
import CoreData

/// Lets staff correct a mistakenly-logged stat line. The whole game is re-scored through
/// `MatchRecorder`, since fixing one player's stats can move MVP/SVP and everyone's RP.
struct EditGameView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) var dismiss

    @ObservedObject var game: Game
    @ObservedObject var player: Player

    @State private var points = ""
    @State private var rebounds = ""
    @State private var assists = ""
    @State private var blocks = ""
    @State private var steals = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            BrandForm {
                if let match = game.match {
                    Section {
                        Text("\(Team(rawValue: game.team ?? "")?.displayName ?? "Team ?") · \(game.won ? "Won" : "Lost")\(game.award.map { " · \($0)" } ?? "")")
                        Text("Saving re-scores all \(MatchRecorder.games(in: match).count) players in this game.")
                            .font(.caption)
                            .foregroundColor(TOTLColor.textMuted)
                    }
                }

                Section(header: BrandSectionHeader("Stats")) {
                    statRow("Points", $points)
                    statRow("Rebounds", $rebounds)
                    statRow("Assists", $assists)
                    statRow("Blocks", $blocks)
                    statRow("Steals", $steals)
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "xmark.circle.fill")
                        .foregroundColor(TOTLColor.negative)
                }

                Button { save() } label: { BrandLabel("Save Changes") }
                    .brandFormAction()
                    .disabled(!MatchRecorder.isEditable(game, in: viewContext))
            }
            .navigationTitle("Edit Game")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.brandToolbarButton()
                }
            }
            .onAppear {
                points = String(game.points)
                rebounds = String(game.rebounds)
                assists = String(game.assists)
                blocks = String(game.blocks)
                steals = String(game.steals)
                if !MatchRecorder.isEditable(game, in: viewContext) {
                    errorMessage = MatchRecorder.RecordError.pastSeason.localizedDescription
                }
            }
        }
    }

    private func statRow(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label).foregroundColor(TOTLColor.text)
            Spacer()
            TextField(label, text: text, prompt: Text.brandPrompt("0"))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(TOTLFont.display(20, relativeTo: .title3))
                .frame(width: 80)
        }
    }

    private func save() {
        guard let p = Int64(points), let r = Int64(rebounds), let a = Int64(assists),
              let b = Int64(blocks), let s = Int64(steals) else {
            errorMessage = "Stats must be whole numbers, 0 or greater."
            return
        }

        do {
            try MatchRecorder.updateStats(of: game, to: StatLine(points: p, rebounds: r, assists: a, blocks: b, steals: s), in: viewContext)
            try viewContext.save()
            dismiss()
        } catch {
            viewContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}
