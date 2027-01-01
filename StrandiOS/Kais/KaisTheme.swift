#if os(iOS)
import SwiftUI

// Kaïs redesign — visual language shared by every Kais* screen.
// Front-end only: nothing here reads or writes strap data.

enum KaisColor {
    static let green = Color(kaisHex: 0x7BD389)
    static let amber = Color(kaisHex: 0xF2B84B)
    static let coral = Color(kaisHex: 0xF2705E)
    static let lavender = Color(kaisHex: 0xA99BFF)
    static let orange = Color(kaisHex: 0xFF9A4D)
    static let teal = Color(kaisHex: 0x5CC8C0)
    static let blue = Color(kaisHex: 0x7FA8FF)
    static let pink = Color(kaisHex: 0xE58BE0)

    static let text = Color.white.opacity(0.94)
    static let text2 = Color.white.opacity(0.62)
    static let text3 = Color.white.opacity(0.40)
    static let card = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.08)
    static let hair = Color.white.opacity(0.08)

    /// Recovery colour scale: green ≥ 67, amber 34–66, coral below.
    static func recovery(_ v: Double?) -> Color {
        guard let v else { return text3 }
        if v >= 67 { return green }
        if v >= 34 { return amber }
        return coral
    }

    /// Reliability colour: ≥7 green, 5–6 amber, ≤4 coral.
    static func reliability(_ score: Int) -> Color {
        if score >= 7 { return green }
        if score >= 5 { return amber }
        return coral
    }

    /// Battery dot colour: ≥50 green, 20–49 amber, <20 coral.
    static func battery(_ pct: Double?) -> Color {
        guard let pct else { return text3 }
        if pct >= 50 { return green }
        if pct >= 20 { return amber }
        return coral
    }
}

extension Color {
    init(kaisHex hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum KaisFont {
    static func title(_ size: CGFloat = 30) -> Font { .system(size: size, weight: .bold, design: .default) }
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded).monospacedDigit() }
    static let section = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 14, weight: .regular)
    static let small = Font.system(size: 12, weight: .regular)
    static let tiny = Font.system(size: 10.5, weight: .medium)
    static let label = Font.system(size: 11, weight: .semibold)
}

/// Slate gradient with a slowly drifting green aura behind everything.
struct KaisBackground: View {
    var auraColor: Color = KaisColor.green
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(kaisHex: 0x242B31), location: 0),
                    .init(color: Color(kaisHex: 0x1C2226), location: 0.22),
                    .init(color: Color(kaisHex: 0x161A1E), location: 0.5),
                    .init(color: Color(kaisHex: 0x111418), location: 0.78),
                    .init(color: Color(kaisHex: 0x0A0B0C), location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
            GeometryReader { geo in
                Circle()
                    .fill(auraColor.opacity(0.16))
                    .frame(width: geo.size.width * 1.1, height: geo.size.width * 1.1)
                    .blur(radius: 90)
                    .offset(x: drift ? geo.size.width * 0.18 : -geo.size.width * 0.22,
                            y: drift ? -geo.size.width * 0.32 : -geo.size.width * 0.52)
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// What the "i" button reveals: a plain explanation plus a reliability score out of 10.
struct KaisInfo {
    let text: String
    let reliability: Int
    var reliabilityNote: String? = nil
}

struct KaisReliabilityBar: View {
    let score: Int
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    Capsule()
                        .fill(i < score ? KaisColor.reliability(score) : Color.white.opacity(0.12))
                        .frame(width: 11, height: 5)
                }
            }
            Text("\(score)/10")
                .font(KaisFont.label)
                .foregroundStyle(KaisColor.reliability(score))
        }
    }
}

struct KaisInfoPanel: View {
    let info: KaisInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(info.text)
                .font(KaisFont.small)
                .foregroundStyle(KaisColor.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("Fiabilité")
                    .font(KaisFont.label)
                    .foregroundStyle(KaisColor.text3)
                KaisReliabilityBar(score: info.reliability)
            }
            if let note = info.reliabilityNote {
                Text(note)
                    .font(KaisFont.tiny)
                    .foregroundStyle(KaisColor.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.28)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(KaisColor.hair, lineWidth: 1))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

struct KaisInfoButton: View {
    @Binding var isOpen: Bool
    var body: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { isOpen.toggle() }
        } label: {
            Image(systemName: isOpen ? "xmark" : "info")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isOpen ? KaisColor.text : KaisColor.text2)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(isOpen ? 0.16 : 0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Explication"))
    }
}

/// Glass card with a title row, an optional trailing accessory and an optional info dropdown.
struct KaisCard<Content: View, Accessory: View>: View {
    let title: String?
    let info: KaisInfo?
    let accessory: Accessory
    let content: Content
    @State private var infoOpen = false

    init(_ title: String? = nil, info: KaisInfo? = nil,
         @ViewBuilder accessory: () -> Accessory,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.info = info
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || info != nil {
                HStack(spacing: 8) {
                    if let title {
                        Text(title)
                            .font(KaisFont.section)
                            .foregroundStyle(KaisColor.text)
                    }
                    Spacer(minLength: 6)
                    accessory
                    if info != nil { KaisInfoButton(isOpen: $infoOpen) }
                }
            }
            if infoOpen, let info { KaisInfoPanel(info: info) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(KaisColor.card))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(KaisColor.cardStroke, lineWidth: 1))
    }
}

extension KaisCard where Accessory == EmptyView {
    init(_ title: String? = nil, info: KaisInfo? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, info: info, accessory: { EmptyView() }, content: content)
    }
}

/// Screen scaffold: background, big title, scrolling column.
struct KaisScreen<Content: View>: View {
    let title: String
    let subtitle: String?
    var aura: Color = KaisColor.green
    let onRefresh: (() async -> Void)?
    let content: Content

    init(_ title: String, subtitle: String? = nil, aura: Color = KaisColor.green,
         onRefresh: (() async -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.aura = aura
        self.onRefresh = onRefresh
        self.content = content()
    }

    var body: some View {
        ZStack {
            KaisBackground(auraColor: aura)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let subtitle {
                            Text(subtitle)
                                .font(KaisFont.label)
                                .textCase(.uppercase)
                                .kerning(0.8)
                                .foregroundStyle(KaisColor.text3)
                        }
                        Text(title)
                            .font(KaisFont.title())
                            .foregroundStyle(KaisColor.text)
                    }
                    .padding(.top, 8)
                    content
                    Color.clear.frame(height: 90)
                }
                .padding(.horizontal, 16)
            }
            .refreshable { if let onRefresh { await onRefresh() } }
        }
        .preferredColorScheme(.dark)
    }
}

struct KaisChip: View {
    let text: String
    let selected: Bool
    var color: Color = KaisColor.green
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text)
                .font(KaisFont.label)
                .lineLimit(1)
                .foregroundStyle(selected ? Color.black.opacity(0.85) : KaisColor.text2)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(selected ? color : Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }
}

struct KaisSegmented: View {
    let options: [String]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = i }
                } label: {
                    Text(options[i])
                        .font(KaisFont.label)
                        .lineLimit(1)
                        .foregroundStyle(selection == i ? KaisColor.text : KaisColor.text3)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selection == i ? Color.white.opacity(0.13) : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.05)))
    }
}

/// Small key/value tile used in grids.
struct KaisTile: View {
    let label: String
    let value: String
    var unit: String? = nil
    var note: String? = nil
    var color: Color = KaisColor.text
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(KaisFont.tiny)
                .foregroundStyle(KaisColor.text3)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(KaisFont.number(20))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(KaisFont.tiny)
                        .foregroundStyle(KaisColor.text3)
                        .lineLimit(1)
                }
            }
            if let note {
                Text(note)
                    .font(KaisFont.tiny)
                    .foregroundStyle(KaisColor.text3)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
    }
}

enum KaisFormat {
    static let fr = Locale(identifier: "fr_FR")

    static func num(_ v: Double?, _ digits: Int = 0) -> String {
        guard let v, v.isFinite else { return "—" }
        let f = NumberFormatter()
        f.locale = fr
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        let s = f.string(from: NSNumber(value: v)) ?? "—"
        // Avoid "-0" / "-0,0".
        if s.hasPrefix("-"), abs(v) < 0.5 * pow(10, -Double(digits)) { return String(s.dropFirst()) }
        return s
    }

    static func signed(_ v: Double?, _ digits: Int = 1) -> String {
        guard let v, v.isFinite else { return "—" }
        let body = num(abs(v), digits)
        if body == num(0, digits) { return body }
        return (v >= 0 ? "+" : "−") + body
    }

    static func hm(minutes: Double?) -> String {
        guard let m = minutes, m.isFinite, m > 0 else { return "—" }
        let total = Int(m.rounded())
        return "\(total / 60) h \(String(format: "%02d", total % 60))"
    }

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = DateFormatter()
        f.locale = fr
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    static func clock(minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    static func dayLabel(_ key: String, format: String = "EEE") -> String {
        let p = DateFormatter()
        p.locale = fr
        p.dateFormat = "yyyy-MM-dd"
        guard let d = p.date(from: key) else { return key }
        let f = DateFormatter()
        f.locale = fr
        f.dateFormat = format
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    static func longDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = fr
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: date)
    }

    /// "aujourd'hui", "hier" or "le 24 déc." for a YYYY-MM-DD key.
    static func since(_ key: String) -> String {
        let today = Repository.localDayKey(Date())
        let yesterday = Repository.localDayKey(Date().addingTimeInterval(-86_400))
        if key == today { return "aujourd'hui" }
        if key == yesterday { return "hier" }
        return "le " + dayLabel(key, format: "d MMM")
    }

    /// True when a day key is today or yesterday.
    static func isRecent(_ key: String) -> Bool {
        key >= Repository.localDayKey(Date().addingTimeInterval(-86_400))
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "jamais" }
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "à l'instant" }
        if s < 3600 { return "il y a \(Int(s / 60)) min" }
        if s < 86_400 { return "il y a \(Int(s / 3600)) h" }
        return "il y a \(Int(s / 86_400)) j"
    }
}
#endif
