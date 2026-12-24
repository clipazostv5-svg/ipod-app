import SwiftUI

enum Theme {
    static let ink = Color(red: 0.063, green: 0.090, blue: 0.133)
    static let surface = Color(red: 0.110, green: 0.157, blue: 0.220)
    static let text = Color(red: 0.953, green: 0.961, blue: 0.969)
    static let soft = Color(red: 0.62, green: 0.68, blue: 0.75)
    static let music = Color(red: 0.267, green: 0.843, blue: 0.741)
    static let video = Color(red: 1.0, green: 0.729, blue: 0.333)
    static let trip = Color(red: 0.514, green: 0.737, blue: 1.0)

    static func setUp() {
        UITableView.appearance().backgroundColor = .clear
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(ink)
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(ink)
        nav.shadowColor = .clear
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }
}

func clock(_ seconds: Double) -> String {
    let s = seconds.isFinite ? Int(max(0, seconds)) : 0
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

extension View {
    func inkBackground() -> some View { background(Theme.ink.ignoresSafeArea()) }
    func rowLine() -> some View { listRowBackground(Color.clear).listRowSeparatorTint(Color.white.opacity(0.07)) }
    func card() -> some View { padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.surface).cornerRadius(12) }
}

struct Empty: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundColor(Theme.soft)
            Text(text).multilineTextAlignment(.center).foregroundColor(Theme.soft)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Al tocar, se hunde un poco.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension Folder {
    var icon: String {
        switch self {
        case .strokes: return "guitars.fill"
        case .hard: return "bolt.fill"
        case .makina: return "speaker.wave.3.fill"
        case .mix: return "flame.fill"
        case .spanish: return "music.mic"
        case .urban: return "headphones"
        case .indie: return "guitars"
        case .english: return "globe.europe.africa.fill"
        case .other: return "square.stack.fill"
        }
    }

    private var hue: (Double, Double) {
        switch self {
        case .strokes: return (0.98, 0.08)
        case .hard: return (0.74, 0.62)
        case .makina: return (0.52, 0.60)
        case .mix: return (0.03, 0.93)
        case .spanish: return (0.09, 0.03)
        case .urban: return (0.36, 0.45)
        case .indie: return (0.45, 0.54)
        case .english: return (0.60, 0.68)
        case .other: return (0.60, 0.60)
        }
    }

    var color: Color { Color(hue: hue.0, saturation: self == .other ? 0.2 : 0.7, brightness: 0.85) }
    var gradient: LinearGradient {
        let s = self == .other ? 0.25 : 0.78
        return LinearGradient(colors: [Color(hue: hue.0, saturation: s, brightness: 0.68), Color(hue: hue.1, saturation: s, brightness: 0.30)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
