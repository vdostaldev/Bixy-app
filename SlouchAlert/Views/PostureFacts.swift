import SwiftUI

/// Short, sourced facts about head and neck posture for the Progress tab.
/// Wording stays close to what each study found; associations are not
/// presented as proven causes.
struct PostureFact: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let body: String
    let source: String
}

enum PostureFacts {
    /// Estimated load on the neck by forward head tilt (degrees, kilograms),
    /// from Hansraj's model of the cervical spine.
    static let neckLoad: [(degrees: Double, kilograms: Double)] = [
        (0, 5), (15, 12), (30, 18), (45, 22), (60, 27),
    ]

    /// Interpolated load in kilograms at `degrees` of forward tilt.
    static func load(atDegrees degrees: Double) -> Double {
        let d = min(max(degrees, 0), 60)
        for (a, b) in zip(neckLoad, neckLoad.dropFirst()) where d <= b.degrees {
            let t = (d - a.degrees) / (b.degrees - a.degrees)
            return a.kilograms + t * (b.kilograms - a.kilograms)
        }
        return neckLoad.last?.kilograms ?? 27
    }

    static let all: [PostureFact] = [
        PostureFact(
            id: "load",
            symbol: "scalemass",
            title: "Your head gets heavier as it tips",
            body: "Upright, your neck holds about 5 kg. Tipped 15° forward the load is about 12 kg, at 30° about 18 kg and at 60° about 27 kg, because the head acts like a weight on a longer lever. Those numbers come from a computer model, but the idea is simple physics.",
            source: "Hansraj, Surgical Technology International, 2014"),
        PostureFact(
            id: "pain",
            symbol: "figure.walk.motion",
            title: "Linked to neck pain in adults",
            body: "A review of 15 studies found that adults with neck pain hold their head further forward than adults without it. (In teenagers the link was not clear.) This shows a link, not proof that posture alone causes the pain.",
            source: "Mahmoud et al., Current Reviews in Musculoskeletal Medicine, 2019"),
        PostureFact(
            id: "headache",
            symbol: "brain.head.profile",
            title: "Tension headaches",
            body: "People with chronic tension-type headache had a more forward head posture than people without headaches, and the further forward, the more frequent the headaches tended to be.",
            source: "Fernández-de-las-Peñas et al., Cephalalgia, 2006"),
        PostureFact(
            id: "lungs",
            symbol: "lungs",
            title: "Slumping leaves less room to breathe",
            body: "When healthy adults sat slumped instead of upright, they could breathe out less air and less quickly. Sitting tall gives the ribs and diaphragm more room.",
            source: "Lin et al., Archives of Physical Medicine and Rehabilitation, 2006"),
        PostureFact(
            id: "mood",
            symbol: "face.smiling",
            title: "Posture and mood",
            body: "In an experiment where people did a stressful task while sitting upright or slumped, the upright group reported better mood and more self-esteem, and used fewer negative words. The effect was small, but it is free.",
            source: "Nair et al., Health Psychology, 2015"),
        PostureFact(
            id: "fix",
            symbol: "arrow.up.forward",
            title: "It can be trained",
            body: "A review of exercise trials found that a few weeks of targeted exercises, such as chin tucks and strengthening the upper back, measurably reduced forward head posture. Frequent reminders build the same habit through the day.",
            source: "Sheikhhoseini et al., Journal of Manipulative and Physiological Therapeutics, 2018"),
        PostureFact(
            id: "move",
            symbol: "arrow.triangle.2.circlepath",
            title: "Keep moving",
            body: "No single posture is perfect for hours. What helps most is not getting stuck: sit tall, take breaks and change position often.",
            source: "General guidance from physiotherapy"),
    ]
}

/// The facts as a List section, with the load at the user's own threshold.
struct PostureFactsSection: View {
    @AppStorage(SettingsKey.threshold) private var threshold = SettingsDefault.threshold

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.0f kg", PostureFacts.load(atDegrees: threshold)))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("on your neck at your \(Int(threshold))° alert angle, instead of about 5 kg upright")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            ForEach(PostureFacts.all) { fact in
                VStack(alignment: .leading, spacing: 6) {
                    Label {
                        Text(fact.title).font(.headline)
                    } icon: {
                        Image(systemName: fact.symbol).foregroundStyle(.secondary)
                    }
                    Text(fact.body)
                        .font(.subheadline)
                    Text(fact.source)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Why it matters")
        } footer: {
            Text("General information from published studies, not medical advice. If you have ongoing pain, see a doctor or physiotherapist.")
        }
    }
}
