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
