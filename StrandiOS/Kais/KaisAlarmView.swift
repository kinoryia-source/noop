#if os(iOS)
import SwiftUI

/// Kaïs redesign — "Réveil intelligent". The limit time, days and on/off are NOOP's own smart-alarm
/// settings (BehaviorStore → AppModel.applySmartAlarm), so the strap alarm and the backup notification
/// keep working exactly as before. The wake window on top is handled by `KaisWakeWatcher`.
struct KaisAlarmView: View {
    @EnvironmentObject var behavior: BehaviorStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var live: LiveState
    @ObservedObject private var wake = KaisWakeWatcher.shared

    @AppStorage(KaisWakeWatcher.enabledKey) private var smartWake = true
    @AppStorage(KaisWakeWatcher.windowKey) private var windowMin = 30

    private var windowIndex: Binding<Int> {
        Binding(get: { [15, 30, 45].firstIndex(of: windowMin) ?? 1 },
                set: { windowMin = [15, 30, 45][$0] })
    }

    var body: some View {
        KaisScreen("Réveil", subtitle: "Réveil intelligent", aura: KaisColor.lavender) {
            timeCard
            smartCard
            daysCard
            statusCard
            requirementsCard
            howCard
        }
        .onAppear { KaisWakeWatcher.shared.attach(model) }
        .onChange(of: behavior.smartAlarmEnabled) { _, _ in model.applySmartAlarm() }
        .onChange(of: behavior.smartAlarmMinutes) { _, _ in model.applySmartAlarm() }
        .onChange(of: behavior.smartAlarmWeekdays) { _, _ in model.applySmartAlarm() }
    }

    // MARK: - Limit time

    private var timeCard: some View {
        KaisCard(nil) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heure limite")
                        .font(KaisFont.label)
                        .foregroundStyle(KaisColor.text3)
                    Text(behavior.smartAlarmEnabled ? "Réveil activé" : "Réveil désactivé")
                        .font(KaisFont.small)
                        .foregroundStyle(behavior.smartAlarmEnabled ? KaisColor.lavender : KaisColor.text3)
                }
                Spacer()
                Toggle("", isOn: $behavior.smartAlarmEnabled)
                    .labelsHidden()
                    .tint(KaisColor.lavender)
            }
            HStack(spacing: 18) {
                stepButton("minus") { behavior.smartAlarmMinutes = (behavior.smartAlarmMinutes - 5 + 1440) % 1440 }
                Text(KaisFormat.clock(minutes: behavior.smartAlarmMinutes))
                    .font(KaisFont.number(56))
                    .foregroundStyle(behavior.smartAlarmEnabled ? KaisColor.text : KaisColor.text3)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                stepButton("plus") { behavior.smartAlarmMinutes = (behavior.smartAlarmMinutes + 5) % 1440 }
            }
            windowBar
        }
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(KaisColor.text)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
    }

    private var windowBar: some View {
        let limit = behavior.smartAlarmMinutes
        let start = limit - (smartWake ? windowMin : 0)
        return VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                let frac = smartWake ? CGFloat(windowMin) / 60.0 : 0.02
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(LinearGradient(colors: [KaisColor.lavender.opacity(0.25), KaisColor.lavender],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(w * frac * 0.75, 8))
                        .offset(x: w * 0.75 - max(w * frac * 0.75, 8))
                    Circle()
                        .fill(KaisColor.lavender)
                        .frame(width: 12, height: 12)
                        .offset(x: w * 0.75 - 6)
                        .shadow(color: KaisColor.lavender, radius: 6)
                }
            }
            .frame(height: 12)
            HStack {
                Text(smartWake ? "Fenêtre \(KaisFormat.clock(minutes: start)) – \(KaisFormat.clock(minutes: limit))"
                               : "Sonne à \(KaisFormat.clock(minutes: limit)) pile")
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text2)
                Spacer()
            }
        }
    }

    // MARK: - Smart window

    private var smartCard: some View {
        KaisCard("Réveil intelligent", accessory: {
            Toggle("", isOn: $smartWake).labelsHidden().tint(KaisColor.lavender)
        }) {
            Text(smartWake
                 ? "Te réveille au meilleur moment dans les \(windowMin) minutes avant l'heure limite, quand tu remontes d'un cycle de sommeil. Au plus tard : l'heure limite."
                 : "Le bracelet vibrera exactement à l'heure limite.")
                .font(KaisFont.small)
                .foregroundStyle(KaisColor.text2)
                .fixedSize(horizontal: false, vertical: true)
            if smartWake {
                KaisSegmented(options: ["15 min", "30 min", "45 min"], selection: windowIndex)
            }
        }
    }

    // MARK: - Days

    private var daysCard: some View {
        // Calendar weekday numbers: 1 = Sunday … 7 = Saturday. Shown Monday first.
        let order = [2, 3, 4, 5, 6, 7, 1]
        let letters = [2: "L", 3: "M", 4: "M", 5: "J", 6: "V", 7: "S", 1: "D"]
        let all = behavior.smartAlarmWeekdays.isEmpty
        return KaisCard("Jours") {
            HStack(spacing: 6) {
                ForEach(order, id: \.self) { d in
                    let on = all || behavior.smartAlarmWeekdays.contains(d)
                    Button {
                        var set = all ? Set(1...7) : behavior.smartAlarmWeekdays
                        if set.contains(d) { set.remove(d) } else { set.insert(d) }
                        // Never leave an empty set selected by hand: empty means "every day" in NOOP.
                        if set.isEmpty { set = [d] }
                        behavior.smartAlarmWeekdays = set.count == 7 ? [] : set
                    } label: {
                        Text(letters[d] ?? "?")
                            .font(KaisFont.label)
                            .foregroundStyle(on ? Color.black.opacity(0.85) : KaisColor.text3)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(Circle().fill(on ? KaisColor.lavender : Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(all ? "Tous les jours" : "\(behavior.smartAlarmWeekdays.count) jour(s) par semaine")
                .font(KaisFont.tiny)
                .foregroundStyle(KaisColor.text3)
        }
    }

    // MARK: - Status

    private var statusCard: some View {
        KaisCard("Cette nuit") {
            HStack(spacing: 10) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(statusText)
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Label("Garde l'iPhone près de toi avec NOOP ouvert en arrière-plan (ne le ferme pas dans le sélecteur d'applis) et le Bluetooth activé.",
                      systemImage: "iphone.radiowaves.left.and.right")
                Label("La vibration à l'heure limite et la notification de secours restent toujours actives.",
                      systemImage: "bell.badge")
            }
            .font(KaisFont.tiny)
            .foregroundStyle(KaisColor.text3)
            HStack(spacing: 8) {
                Button {
                    wake.testBuzz()
                } label: {
                    Text("Tester la vibration")
                        .font(KaisFont.label)
                        .foregroundStyle(KaisColor.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(!live.connected)
                if showStopButton {
                    Button {
                        wake.stopThisMorning()
                    } label: {
                        Text("Je suis réveillé")
                            .font(KaisFont.label)
                            .foregroundStyle(Color.black.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(KaisColor.lavender))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var showStopButton: Bool {
        switch wake.phase {
        case .fired, .watching: return true
        default: return false
        }
    }

    private var statusColor: Color {
        switch wake.phase {
        case .off: return KaisColor.text3
        case .waiting: return KaisColor.blue
        case .watching: return KaisColor.amber
        case .fired: return KaisColor.green
        case .stopped: return KaisColor.text2
        }
    }

    private var statusText: String {
        if !behavior.smartAlarmEnabled { return "Réveil désactivé." }
        if !smartWake { return "Réveil classique : vibration à \(KaisFormat.clock(minutes: behavior.smartAlarmMinutes))." }
        switch wake.phase {
        case .off:
            return "En attente."
        case .waiting(let start, let limit):
            return "Prêt. La surveillance commencera à \(KaisFormat.clock(start)), réveil au plus tard à \(KaisFormat.clock(limit))."
        case .watching(let limit, let samples, let trough):
            let t = trough.map { "\($0) bpm" } ?? "—"
            return "Surveillance en cours jusqu'à \(KaisFormat.clock(limit)) · \(samples) mesures · cœur le plus bas \(t)."
        case .fired(let at, _):
            return "Réveillé à \(KaisFormat.clock(at)), pendant une remontée de sommeil."
        case .stopped(let limit):
            return "Alarme de \(KaisFormat.clock(limit)) arrêtée. Elle se réarme toute seule pour le prochain réveil."
        }
    }

    // MARK: - Requirements / help

    @ViewBuilder private var requirementsCard: some View {
        if !PuffinExperiment.isEnabled {
            KaisCard("À activer pour le WHOOP 5.0") {
                Text("Sur le 5.0, NOOP n'envoie l'alarme au bracelet que si « Sondes de protocole » est activé dans le Centre de test.")
                    .font(KaisFont.small)
                    .foregroundStyle(KaisColor.text2)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    TestCentreView()
                } label: {
                    HStack {
                        Text("Ouvrir le Centre de test").font(KaisFont.label)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(KaisColor.amber)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var howCard: some View {
        KaisCard("Comment ça marche", info: KaisInfo(
            text: "Pendant la fenêtre, l'appli suit ton cœur en direct. Elle note le pouls le plus bas, puis dès qu'il remonte d'au moins 6 bpm (signe que tu sors d'un sommeil profond), le bracelet vibre 3 fois et ton iPhone affiche une notification. Si rien ne se passe, l'alarme sonne à l'heure limite.",
            reliability: 4,
            reliabilityNote: "Méthode simple reprise de NOOP Android, pas une vraie détection des phases. Teste-la quelques nuits en gardant un réveil de secours.")) {
            Text("Le cœur est suivi en direct toute la nuit quand un réveil est prévu dans les 10 h : ça consomme un peu plus de batterie du bracelet.")
                .font(KaisFont.tiny)
                .foregroundStyle(KaisColor.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
