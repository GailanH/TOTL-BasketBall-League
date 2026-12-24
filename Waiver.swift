import Foundation

/// The player waiver every member accepts before using the app. When the text changes, bump
/// `currentVersion`: everyone is asked to accept the new version at their next launch.
///
/// DRAFT: this text summarizes the "TOTL Player Waiver (Draft)" doc and is waiting on review
/// by a Texas attorney. Replace `fullText` with the approved wording and bump the version
/// before real players sign up.
enum Waiver {

    static let currentVersion = "2026-11-draft"
    static let title = "TOTL Player Waiver"
    static let minimumAge = 18

    /// The key points, shown above the checkboxes.
    static let summary: [String] = [
        "Basketball is a contact sport. Injuries can happen, including serious ones.",
        "You take part voluntarily and accept those risks.",
        "You release TOTL, its staff and venues from claims for injuries, including ones caused by their ordinary negligence, as far as the law allows.",
        "You'll follow the rules and staff instructions, and stop playing if you're hurt or unwell.",
        "TOTL may film games and use your stats, name and footage for the league, its stream and promotion.",
        "You're at least \(minimumAge) years old."
    ]

    static let fullText = """
    TOTL PLAYER WAIVER, RELEASE OF LIABILITY AND ASSUMPTION OF RISK (DRAFT)

    This is a draft pending attorney review. It is not yet a binding agreement.

    1. Assumption of risk. I understand that basketball involves physical contact, running, jumping and sudden changes of direction, and that injuries, including sprains, fractures, concussions and in rare cases more serious harm, can occur. I take part voluntarily and assume these risks.

    2. Release. To the fullest extent permitted by Texas law, I release TOTL, its owners, staff, volunteers and the venues it uses from claims arising from my participation, INCLUDING CLAIMS CAUSED BY THEIR ORDINARY NEGLIGENCE.

    3. Rules and conduct. I will follow league rules and staff instructions. Staff may remove me from play for unsafe or unsportsmanlike conduct.

    4. Health. I am physically able to play. I will stop if I am injured or unwell. I authorize staff to seek emergency medical care for me if I cannot do so myself.

    5. Media and stats. I agree that TOTL may record games and use my name, stats, image and footage for league operations, live streams and promotion.

    6. Age. I confirm I am at least \(minimumAge) years old.

    7. Electronic acceptance. Checking the boxes and continuing is my electronic signature. TOTL keeps a record of the version I accepted and when.
    """
}
