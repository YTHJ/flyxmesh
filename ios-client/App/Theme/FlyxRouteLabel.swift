import SwiftUI
#if FLYXMESH_APP
import FlyxMeshKit
#endif

/// Keep the subscription's original identifier intact, including its emoji.
struct FlyxFlagView: View {
    let flag: String
    var size: CGFloat = 17

    var body: some View {
        if flag == "🇹🇼" {
            Image("FlagTW")
                .renderingMode(.original)
                .resizable()
                .frame(width: size * 1.2, height: size * 0.8)
                .accessibilityLabel("台湾")
        } else {
            Text(flag).font(.system(size: size))
        }
    }
}

struct FlyxRouteFlags: View {
    let flags: [String]
    let size: CGFloat

    var body: some View {
        HStack(spacing: 3) {
            ForEach(flags.indices, id: \.self) { index in
                if index > 0 {
                    Image(systemName: "arrow.right")
                        .font(.system(size: size * 0.6, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                FlyxFlagView(flag: flags[index], size: size)
            }
        }
        .fixedSize()
    }
}

struct FlyxRouteLabel: View {
    let name: String
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 4) {
            FlyxRouteFlags(flags: CountryFlag.routeFlags(for: name), size: size)
            let title = CountryFlag.unflaggedName(name)
            if !title.isEmpty { Text(title) }
        }
        .accessibilityElement(children: .combine)
    }
}
