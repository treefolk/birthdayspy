import Observation
import SwiftUI

enum BackgroundChoice: String, CaseIterable, Identifiable {
    static let storageKey = "selectedBackground.v1"

    case softGlow
    case softPaper
    case pastelWatercolor
    case birthdayCartoon
    case japaneseKawaii
    case retroPop
    case clayCharacters
    case celestialNight
    case scandinavianFolk
    case psytrance
    case techno
    case drumAndBass
    case handpan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .softGlow: "Soft Glow"
        case .softPaper: "Soft Paper"
        case .pastelWatercolor: "Watercolor"
        case .birthdayCartoon: "Birthday Cartoon"
        case .japaneseKawaii: "Japanese Kawaii"
        case .retroPop: "Retro Pop"
        case .clayCharacters: "Clay Characters"
        case .celestialNight: "Celestial Night"
        case .scandinavianFolk: "Folk Garden"
        case .psytrance: "Psytrance"
        case .techno: "Techno"
        case .drumAndBass: "Drum & Bass"
        case .handpan: "Handpan"
        }
    }

    var assetName: String? {
        switch self {
        case .softGlow: nil
        case .softPaper: "BackgroundSoftPaper"
        case .pastelWatercolor: "BackgroundPastelWatercolor"
        case .birthdayCartoon: "BackgroundBirthdayCartoon"
        case .japaneseKawaii: "BackgroundJapaneseKawaii"
        case .retroPop: "BackgroundRetroPop"
        case .clayCharacters: "BackgroundClayCharacters"
        case .celestialNight: "BackgroundCelestialNight"
        case .scandinavianFolk: "BackgroundScandinavianFolk"
        case .psytrance: "BackgroundPsytrance"
        case .techno: "BackgroundTechno"
        case .drumAndBass: "BackgroundDrumAndBass"
        case .handpan: "BackgroundHandpan"
        }
    }

    var isDarkArtwork: Bool {
        switch self {
        case .celestialNight, .psytrance, .techno, .drumAndBass: true
        default: false
        }
    }
}

@MainActor @Observable
final class BackgroundSettings {
    private let defaults: UserDefaults
    private(set) var selection: BackgroundChoice

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selection = defaults.string(forKey: BackgroundChoice.storageKey)
            .flatMap(BackgroundChoice.init(rawValue:)) ?? .softGlow
    }

    func select(_ choice: BackgroundChoice) {
        selection = choice
        defaults.set(choice.rawValue, forKey: BackgroundChoice.storageKey)
    }
}

struct BackgroundArtwork: View {
    let choice: BackgroundChoice
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            if let assetName = choice.assetName {
                Image(assetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else {
                let span = max(geometry.size.width, geometry.size.height)
                ZStack {
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(red: 0.09, green: 0.09, blue: 0.14), Color(red: 0.06, green: 0.07, blue: 0.10)]
                            : [Color(red: 0.98, green: 0.97, blue: 0.96), Color(red: 0.95, green: 0.95, blue: 0.99)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [Color(red: 0.65, green: 0.58, blue: 0.91).opacity(colorScheme == .dark ? 0.14 : 0.20), .clear],
                        center: UnitPoint(x: 0.95, y: 0.05),
                        startRadius: 0,
                        endRadius: span * 0.65
                    )
                    RadialGradient(
                        colors: [Color(red: 0.98, green: 0.75, blue: 0.65).opacity(colorScheme == .dark ? 0.06 : 0.17), .clear],
                        center: UnitPoint(x: 0.0, y: 0.65),
                        startRadius: 0,
                        endRadius: span * 0.55
                    )
                }
            }
        }
    }
}

private struct BirthdayBackground: View {
    @Environment(BackgroundSettings.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var overlayOpacity: Double {
        guard settings.selection != .softGlow else { return 0 }
        if contrast == .increased { return 0.42 }
        if colorScheme == .light { return 0.18 }
        if settings.selection.isDarkArtwork {
            return 0.14
        }
        return 0.30
    }

    var body: some View {
        ZStack {
            if settings.selection == .softGlow {
                (colorScheme == .dark ? Color(uiColor: .systemGroupedBackground) : Color(uiColor: .systemGroupedBackground))
            } else {
                BackgroundArtwork(choice: settings.selection)
            }
            (colorScheme == .dark ? Color.black : Color.white)
                .opacity(overlayOpacity)
            if settings.selection != .softGlow, colorScheme == .light {
                LinearGradient(
                    colors: [Color.white.opacity(0.28), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.32)
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func softBirthdayBackground() -> some View {
        scrollContentBackground(.hidden)
            .background { BirthdayBackground() }
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(.regularMaterial, for: .navigationBar)
    }
}
