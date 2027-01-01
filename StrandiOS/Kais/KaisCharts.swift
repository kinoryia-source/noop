#if os(iOS)
import SwiftUI

// Rings and charts for the Kaïs redesign. Pure drawing: values come in, pixels go out.

struct KaisRing: View {
    /// 0…1 fill, nil = no data.
    let fraction: Double?
    let value: String
    let unit: String?
    let label: String
    let color: Color
    var size: CGFloat = 96
    var delay: Double = 0

    @State private var shown: Double = 0

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: shown)
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.55), color], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * max(shown, 0.01))),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(0.45), radius: 8)
                VStack(spacing: 0) {
                    Text(value)
                        .font(KaisFont.number(size * 0.24))
                        .foregroundStyle(fraction == nil ? KaisColor.text3 : KaisColor.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    if let unit {
                        Text(unit)
                            .font(KaisFont.tiny)
                            .foregroundStyle(KaisColor.text3)
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(width: size, height: size)
            Text(label)
                .font(KaisFont.label)
                .foregroundStyle(KaisColor.text2)
                .lineLimit(1)
        }
        .onAppear { animate() }
        .onChange(of: fraction) { _, _ in animate() }
    }

    private func animate() {
        let target = min(max(fraction ?? 0, 0), 1)
        shown = 0
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 1.2).delay(delay)) { shown = target }
    }
}

struct KaisPoint: Identifiable, Equatable {
    let id = UUID()
    let x: Double
    let y: Double?
    let label: String

    static func == (a: KaisPoint, b: KaisPoint) -> Bool { a.x == b.x && a.y == b.y && a.label == b.label }
}

/// Line chart with a horizontal grid, bottom time labels and a finger scrub that shows the exact
/// value at the touched point. Nil values break the line.
struct KaisLineChart: View {
    let points: [KaisPoint]
    var color: Color = KaisColor.green
    var yMin: Double? = nil
    var yMax: Double? = nil
    var gridSteps: Int = 3
    var xLabels: [(x: Double, text: String)] = []
    var format: (Double) -> String = { KaisFormat.num($0) }
    var height: CGFloat = 150
    var fill: Bool = true
    var colorFor: ((Double) -> Color)? = nil

    @State private var scrubIndex: Int?

    private var valid: [KaisPoint] { points.filter { $0.y != nil } }

    private var bounds: (lo: Double, hi: Double) {
        let ys = valid.compactMap(\.y)
        var lo = yMin ?? (ys.min() ?? 0)
        var hi = yMax ?? (ys.max() ?? 1)
        if yMin == nil || yMax == nil {
            let pad = max((hi - lo) * 0.12, 1)
            if yMin == nil { lo -= pad }
            if yMax == nil { hi += pad }
        }
        if hi <= lo { hi = lo + 1 }
        return (lo, hi)
    }

    private var xBounds: (lo: Double, hi: Double) {
        let xs = points.map(\.x)
        let lo = xs.min() ?? 0
        var hi = xs.max() ?? 1
        if hi <= lo { hi = lo + 1 }
        return (lo, hi)
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width - 34
                let h = geo.size.height
                let b = bounds
                let xb = xBounds
                let px: (Double) -> CGFloat = { x in CGFloat((x - xb.lo) / (xb.hi - xb.lo)) * w }
                let py: (Double) -> CGFloat = { y in h - CGFloat((y - b.lo) / (b.hi - b.lo)) * h }

                ZStack(alignment: .topLeading) {
                    // Grid + y labels
                    ForEach(0...gridSteps, id: \.self) { i in
                        let v = b.lo + (b.hi - b.lo) * Double(i) / Double(max(gridSteps, 1))
                        let y = py(v)
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                        .stroke(Color.white.opacity(0.07), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        Text(format(v))
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(KaisColor.text3)
                            .position(x: w + 18, y: y)
                    }
                    // Vertical guides at the x labels
                    ForEach(xLabels.indices, id: \.self) { i in
                        let x = px(xLabels[i].x)
                        Path { p in
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: h))
                        }
                        .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }
                    if fill {
                        areaPath(px: px, py: py, baseY: h)
                            .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)],
                                                 startPoint: .top, endPoint: .bottom))
                    }
                    linePath(px: px, py: py)
                        .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .shadow(color: color.opacity(0.35), radius: 4)

                    if let i = scrubIndex, points.indices.contains(i), let y = points[i].y {
                        let x = px(points[i].x)
                        let yy = py(y)
                        let c = colorFor?(y) ?? color
                        Path { p in
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: h))
                        }
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        Circle()
                            .fill(c)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 2))
                            .position(x: x, y: yy)
                        VStack(spacing: 1) {
                            Text(format(y))
                                .font(KaisFont.number(13))
                                .foregroundStyle(KaisColor.text)
                            Text(points[i].label)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(KaisColor.text2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.75)))
                        .fixedSize()
                        .position(x: min(max(x, 40), w - 40), y: max(yy - 30, 14))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let xv = xb.lo + Double(max(0, min(g.location.x, w)) / max(w, 1)) * (xb.hi - xb.lo)
                            scrubIndex = nearestIndex(to: xv)
                        }
                        .onEnded { _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { scrubIndex = nil }
                        })
            }
            .frame(height: height)

            if !xLabels.isEmpty {
                GeometryReader { geo in
                    let w = geo.size.width - 34
                    let xb = xBounds
                    ForEach(xLabels.indices, id: \.self) { i in
                        Text(xLabels[i].text)
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(KaisColor.text3)
                            .fixedSize()
                            .position(x: CGFloat((xLabels[i].x - xb.lo) / (xb.hi - xb.lo)) * w, y: 6)
                    }
                }
                .frame(height: 12)
            }
        }
    }

    private func nearestIndex(to x: Double) -> Int? {
        var best: Int?
        var bestD = Double.infinity
        for (i, p) in points.enumerated() where p.y != nil {
            let d = abs(p.x - x)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    private func linePath(px: (Double) -> CGFloat, py: (Double) -> CGFloat) -> Path {
        Path { p in
            var started = false
            for pt in points {
                guard let y = pt.y else { started = false; continue }
                let cg = CGPoint(x: px(pt.x), y: py(y))
                if started { p.addLine(to: cg) } else { p.move(to: cg); started = true }
            }
        }
    }

    private func areaPath(px: (Double) -> CGFloat, py: (Double) -> CGFloat, baseY: CGFloat) -> Path {
        Path { p in
            var runStart: CGFloat?
            var lastX: CGFloat = 0
            for pt in points {
                guard let y = pt.y else {
                    if let s = runStart {
                        p.addLine(to: CGPoint(x: lastX, y: baseY))
                        p.addLine(to: CGPoint(x: s, y: baseY))
                        p.closeSubpath()
                        runStart = nil
                    }
                    continue
                }
                let x = px(pt.x)
                if runStart == nil {
                    runStart = x
                    p.move(to: CGPoint(x: x, y: baseY))
                }
                p.addLine(to: CGPoint(x: x, y: py(y)))
                lastX = x
            }
            if let s = runStart {
                p.addLine(to: CGPoint(x: lastX, y: baseY))
                p.addLine(to: CGPoint(x: s, y: baseY))
                p.closeSubpath()
            }
        }
    }
}

/// Vertical bar chart with an optional 0/50/100-style axis, a reference line and tap-to-read.
struct KaisBarChart: View {
    let values: [Double?]
    let labels: [String]
    var maxValue: Double? = nil
    var axis: [Double] = []
    var reference: Double? = nil
    var referenceLabel: String? = nil
    var format: (Double) -> String = { KaisFormat.num($0) }
    var colorFor: (Double) -> Color = { _ in KaisColor.green }
    var height: CGFloat = 130

    @State private var selected: Int?
    @State private var grown = false

    private var top: Double {
        let m = maxValue ?? max(values.compactMap { $0 }.max() ?? 1, reference ?? 0) * 1.15
        return max(m, 0.0001)
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width - (axis.isEmpty ? 0 : 28)
                let h = geo.size.height
                let n = max(values.count, 1)
                let slot = w / CGFloat(n)
                let barW = max(min(slot * 0.56, 22), 3)
                ZStack(alignment: .topLeading) {
                    ForEach(axis.indices, id: \.self) { i in
                        let y = h - CGFloat(axis[i] / top) * h
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                        .stroke(Color.white.opacity(0.07), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        Text(format(axis[i]))
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(KaisColor.text3)
                            .position(x: w + 14, y: y)
                    }
                    ForEach(values.indices, id: \.self) { i in
                        if let v = values[i] {
                            let bh = max(CGFloat(min(v, top) / top) * h * (grown ? 1 : 0), 2)
                            RoundedRectangle(cornerRadius: min(barW / 2, 6), style: .continuous)
                                .fill(colorFor(v).opacity(selected == nil || selected == i ? 1 : 0.35))
                                .frame(width: barW, height: bh)
                                .position(x: slot * (CGFloat(i) + 0.5), y: h - bh / 2)
                        } else {
                            Capsule()
                                .fill(Color.white.opacity(0.08))
                                .frame(width: barW, height: 3)
                                .position(x: slot * (CGFloat(i) + 0.5), y: h - 1.5)
                        }
                    }
                    if let reference {
                        let y = h - CGFloat(min(reference, top) / top) * h
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                        .stroke(KaisColor.text2, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                        if let referenceLabel {
                            Text(referenceLabel)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(KaisColor.text2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.6)))
                                .fixedSize()
                                .position(x: w - 40, y: max(y - 10, 8))
                        }
                    }
                    if let s = selected, values.indices.contains(s), let v = values[s] {
                        VStack(spacing: 1) {
                            Text(format(v)).font(KaisFont.number(12)).foregroundStyle(KaisColor.text)
                            if labels.indices.contains(s) {
                                Text(labels[s]).font(.system(size: 9)).foregroundStyle(KaisColor.text2)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.8)))
                        .fixedSize()
                        .position(x: min(max(slot * (CGFloat(s) + 0.5), 30), w - 30), y: 12)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let i = Int(g.location.x / max(slot, 1))
                            selected = min(max(i, 0), n - 1)
                        }
                        .onEnded { _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { selected = nil }
                        })
            }
            .frame(height: height)
            HStack(spacing: 0) {
                ForEach(labels.indices, id: \.self) { i in
                    Text(labels[i])
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(KaisColor.text3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                }
                if !axis.isEmpty { Color.clear.frame(width: 28, height: 1) }
            }
        }
        .onAppear {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.9)) { grown = true }
        }
    }
}

/// Tiny bar sparkline for list rows.
struct KaisSparkBars: View {
    let values: [Double?]
    var color: Color = KaisColor.green
    var body: some View {
        GeometryReader { geo in
            let vs = values.compactMap { $0 }
            let lo = (vs.min() ?? 0)
            let hi = (vs.max() ?? 1)
            let span = max(hi - lo, 0.0001)
            let n = max(values.count, 1)
            let slot = geo.size.width / CGFloat(n)
            ZStack(alignment: .bottomLeading) {
                ForEach(values.indices, id: \.self) { i in
                    let v = values[i]
                    let frac = v.map { 0.2 + 0.8 * ($0 - lo) / span } ?? 0.06
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(v == nil ? Color.white.opacity(0.1) : color.opacity(i == values.count - 1 ? 1 : 0.55))
                        .frame(width: max(slot * 0.6, 2), height: max(geo.size.height * CGFloat(frac), 2))
                        .position(x: slot * (CGFloat(i) + 0.5),
                                  y: geo.size.height - max(geo.size.height * CGFloat(frac), 2) / 2)
                }
            }
        }
    }
}
#endif
