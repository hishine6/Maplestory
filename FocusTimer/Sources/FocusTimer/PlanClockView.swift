import SwiftUI

// ============================================================
//  PlanClockView = 원 모양 하루 계획표.
//  0시가 맨 위, 시계방향으로 1시간짜리 칸 24개가 링을 이뤄요.
//   · 빈 칸에서 드래그   → 그 시간들에 새 계획(부채꼴)이 생겨요. 빈 칸 클릭 = 1시간짜리.
//   · 칠해진 칸에서 드래그 → 그 계획에서 드래그한 시간만 지워요(해제).
//   · 칠해진 칸 / 바깥 메모 클릭 → 선택 → 아래 칸에 할 일 메모, 🗑 = 통째 삭제.
//   · 계획마다 바깥으로 선을 빼서 메모를 보여줘요.
//  메뉴바(.compact)와 대시보드(.regular)가 크기만 달리해서 같은 뷰를 써요.
// ============================================================
struct PlanClockView: View {
    @EnvironmentObject var tracker: TimeTracker
    let date: Date
    var style: Style = .regular

    struct Style {
        let diameter: CGFloat       // 원 바깥 지름
        let ring: CGFloat           // 칸(링) 두께
        let labelWidth: CGFloat     // 바깥 메모 글자 폭
        let labelSpacing: CGFloat   // 메모끼리 최소 세로 간격
        let hourFont: CGFloat       // 칸 안 시각 숫자 크기
        let noteFont: Font          // 바깥 메모 글자
        let showsTimeInLabel: Bool  // 메모 밑에 "9–11시"도 표시할지
        let showsHint: Bool         // 아래에 사용법 안내 한 줄 표시할지
        let vPad: CGFloat           // 원 위아래 여백(메모가 넘칠 자리)

        static let compact = Style(diameter: 136, ring: 22, labelWidth: 60, labelSpacing: 15,
                                   hourFont: 8, noteFont: .system(size: 10, weight: .medium),
                                   showsTimeInLabel: false, showsHint: true, vPad: 14)
        static let regular = Style(diameter: 210, ring: 30, labelWidth: 84, labelSpacing: 28,
                                   hourFont: 9.5, noteFont: .caption.weight(.semibold),
                                   showsTimeInLabel: true, showsHint: false, vPad: 18)
    }

    // 드래그 중 상태: 처음 누른 칸 / 지금 칸 / 지우기 모드인지 / 처음 칸을 벗어난 적 있는지
    private struct DragState { var anchor: Int; var current: Int; var erasing: Bool; var moved: Bool }
    @State private var drag: DragState?
    @State private var selectedID: UUID?
    @FocusState private var noteFocused: Bool

    private let elbow: CGFloat = 12      // 원에서 바깥으로 선이 꺾이기까지 길이
    private let labelGap: CGFloat = 4    // 선 끝과 메모 글자 사이
    private let blockGap: Double = 0.04  // 붙어 있는 계획끼리 살짝 띄우는 틈(시간 단위)

    // ── 크기 계산 ──
    private var rOut: CGFloat { style.diameter / 2 }
    private var rIn: CGFloat { rOut - style.ring }
    private var width: CGFloat { style.diameter + 2 * (elbow + labelGap + style.labelWidth) }
    private var height: CGFloat { style.diameter + 2 * style.vPad }
    private var center: CGPoint { CGPoint(x: width / 2, y: height / 2) }

    private var blocks: [PlanBlock] { tracker.plans(on: date) }
    private var selected: PlanBlock? { blocks.first { $0.id == selectedID } }
    private var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: tracker.now) }
    // 오늘 0시부터 지금까지 몇 시간 지났나 (0~24, 소수)
    private var nowHour: Double {
        tracker.now.timeIntervalSince(Calendar.current.startOfDay(for: tracker.now)) / 3600
    }

    var body: some View {
        VStack(spacing: 8) {
            dial
            editor.frame(height: 30)
        }
        // 다른 날로 넘어가면(대시보드 날짜 이동·자정) 선택/드래그 초기화
        .onChange(of: Calendar.current.startOfDay(for: date)) { _, _ in
            selectedID = nil
            drag = nil
        }
    }

    // ====================================================
    //  원판
    // ====================================================
    private var dial: some View {
        ZStack {
            // 그림 (클릭은 안 받음)
            ZStack {
                // 1) 바탕 칸 24개 — 번갈아 톤을 달리해서 '칸' 느낌
                ForEach(0..<24, id: \.self) { h in
                    RingSector(rIn: rIn, rOut: rOut, from: Double(h), to: Double(h + 1))
                        .fill(Color.secondary.opacity(h % 2 == 0 ? 0.10 : 0.17))
                }

                // 2) 계획 부채꼴 (오늘이면 이미 지난 계획은 흐리게)
                ForEach(blocks) { b in
                    RingSector(rIn: rIn, rOut: rOut,
                               from: Double(b.start) + blockGap, to: Double(b.end) - blockGap)
                        .fill(b.color.opacity(isToday && Double(b.end) <= nowHour ? 0.5 : 0.92))
                }

                // 3) 드래그 미리보기 (칠하기 = 새 색 반투명, 지우기 = 빨강)
                if let d = drag, d.moved, let r = effectiveRange(d) {
                    RingSector(rIn: rIn, rOut: rOut, from: Double(r.lowerBound), to: Double(r.upperBound))
                        .fill(d.erasing
                              ? Color.red.opacity(0.45)
                              : TagStyle.palette[tracker.nextPlanColorIndex(for: r, on: date)].opacity(0.55))
                }

                // 4) 선택된 계획 테두리
                if let s = selected {
                    RingSector(rIn: rIn - 2, rOut: rOut + 2,
                               from: Double(s.start) + blockGap, to: Double(s.end) - blockGap)
                        .stroke(Color.primary.opacity(0.85), lineWidth: 2)
                }

                // 5) 칸 경계선
                Path { p in
                    for h in 0..<24 {
                        p.move(to: point(rIn, Double(h)))
                        p.addLine(to: point(rOut, Double(h)))
                    }
                }
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)

                // 6) 칸 안 시각 숫자 (칠해진 칸은 흰 글씨)
                ForEach(0..<24, id: \.self) { h in
                    Text("\(h)")
                        .font(.system(size: style.hourFont, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isFilled(h) ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .position(point((rIn + rOut) / 2, Double(h) + 0.5))
                }

                // 7) 계획 → 바깥 메모로 빼는 선
                ForEach(labelSpots()) { spot in
                    Path { p in
                        p.move(to: spot.anchor)
                        p.addLine(to: spot.elbow)
                        p.addLine(to: spot.end)
                    }
                    .stroke(spot.block.color.opacity(0.8), lineWidth: 1)
                    Circle().fill(spot.block.color)
                        .frame(width: 4, height: 4)
                        .position(spot.anchor)
                }

                // 8) 지금 시각 바늘 (오늘만)
                if isToday {
                    Path { p in
                        p.move(to: point(rIn - 5, nowHour))
                        p.addLine(to: point(rOut + 3, nowHour))
                    }
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    Circle().fill(Color.red)
                        .frame(width: 5, height: 5)
                        .position(point(rIn - 5, nowHour))
                }

                // 9) 가운데 글자
                centerLabel.position(center)
            }
            .allowsHitTesting(false)

            // 드래그·클릭을 받는 링 영역 (도넛 모양만 반응)
            Color.clear
                .contentShape(RingHitShape(rIn: rIn - 4, rOut: rOut + 4), eoFill: true)
                .gesture(ringGesture)

            // 바깥 메모 (클릭 = 선택, 우클릭 = 삭제)
            ForEach(labelSpots()) { spot in
                noteLabel(spot)
            }
        }
        .frame(width: width, height: height)
    }

    private func noteLabel(_ spot: LabelSpot) -> some View {
        let b = spot.block
        let align: HorizontalAlignment = spot.right ? .leading : .trailing
        return Button {
            selectedID = (selectedID == b.id) ? nil : b.id
            noteFocused = selectedID != nil
        } label: {
            VStack(alignment: align, spacing: 0) {
                Text(b.note.isEmpty ? "할 일…" : b.note)
                    .font(style.noteFont)
                    .foregroundStyle(b.note.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if style.showsTimeInLabel {
                    Text(b.timeLabel)
                        .font(.system(size: 9.5)).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: style.labelWidth, alignment: spot.right ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(b.timeLabel) \(b.note)")
        .contextMenu {
            Button("이 계획 삭제", role: .destructive) { delete(b) }
        }
        .position(x: spot.right ? spot.end.x + labelGap + style.labelWidth / 2
                                : spot.end.x - labelGap - style.labelWidth / 2,
                  y: spot.end.y)
    }

    // 가운데: 선택 중이면 그 계획 시간, 아니면 (오늘) 지금 할 일 / 총 계획 시간
    private var centerLabel: some View {
        let big: Font = style.showsTimeInLabel ? .headline : .caption.weight(.bold)
        let current = isToday ? blocks.first { $0.range.contains(Int(nowHour)) } : nil
        return VStack(spacing: 2) {
            if let s = selected {
                Text(s.timeLabel).font(big).monospacedDigit()
                Text("\(s.hours)시간").font(.caption2).foregroundStyle(.secondary)
            } else if let c = current {
                Text("지금").font(.caption2).foregroundStyle(.secondary)
                Text(c.note.isEmpty ? c.timeLabel : c.note).font(big).lineLimit(2)
            } else {
                let h = tracker.plannedHours(on: date)
                Text(h > 0 ? "\(h)시간" : "계획 없음").font(big).monospacedDigit()
                Text(h > 0 ? "계획" : "드래그로 추가").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .frame(width: 2 * rIn - 14)
    }

    // ====================================================
    //  아래 칸: 선택한 계획의 메모 입력 / 평소엔 사용법 안내
    // ====================================================
    @ViewBuilder private var editor: some View {
        if let b = selected {
            HStack(spacing: 8) {
                Circle().fill(b.color).frame(width: 8, height: 8)
                Text(b.timeLabel)
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                TextField("할 일 메모", text: Binding(
                    get: { selected?.note ?? "" },
                    set: { tracker.setPlanNote($0, for: b.id, on: date) }))
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($noteFocused)
                    .onSubmit { selectedID = nil }
                    .onExitCommand { selectedID = nil }
                Button { delete(b) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("이 계획 삭제")
                Button { selectedID = nil } label: { Image(systemName: "checkmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("완료 (Enter)")
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.5)))
        } else if style.showsHint {
            Text("빈 칸 드래그 = 추가 · 칠한 칸 드래그 = 지우기 · 클릭 = 메모")
                .font(.caption2).foregroundStyle(.tertiary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func delete(_ b: PlanBlock) {
        tracker.deletePlan(b.id, on: date)
        if selectedID == b.id { selectedID = nil }
    }

    // ====================================================
    //  드래그 / 클릭
    // ====================================================
    private var ringGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let h = hour(at: v.location)
                guard var d = drag else {
                    // 누른 칸이 이미 칠해져 있으면 '지우기', 비어 있으면 '칠하기'
                    drag = DragState(anchor: h, current: h,
                                     erasing: tracker.planBlock(at: h, on: date) != nil, moved: false)
                    return
                }
                guard h != d.current else { return }
                // 자정(23시↔0시)은 못 넘어가요: 한 번에 12칸 넘게 튀면 넘어간 걸로 보고 끝 칸에 멈춰요.
                if abs(h - d.current) > 12 {
                    d.current = d.current >= 12 ? 23 : 0
                } else {
                    d.current = h
                }
                if d.current != d.anchor { d.moved = true }
                drag = d
            }
            .onEnded { _ in
                guard let d = drag else { return }
                drag = nil
                if !d.moved {
                    // 클릭: 칠해진 칸 → 그 계획 선택(다시 누르면 해제), 빈 칸 → 1시간 계획 추가
                    if let b = tracker.planBlock(at: d.anchor, on: date) {
                        selectedID = (selectedID == b.id) ? nil : b.id
                    } else {
                        selectedID = tracker.addPlan(d.anchor..<(d.anchor + 1), on: date)
                    }
                    noteFocused = selectedID != nil
                } else if let r = effectiveRange(d) {
                    if d.erasing {
                        tracker.clearPlanHours(r, on: date)
                        if selected == nil { selectedID = nil }   // 통째로 지워졌으면 선택 해제
                    } else {
                        selectedID = tracker.addPlan(r, on: date)   // 새 계획 → 바로 메모 입력
                        noteFocused = selectedID != nil
                    }
                }
            }
    }

    // 드래그가 실제로 바꿀 칸 범위.
    //  · 칠하기: 처음 칸에서 드래그 방향으로, 이미 찬 칸을 만나기 직전까지만 (남의 계획 안 덮음)
    //  · 지우기: 처음 누른 그 계획 안에서만
    private func effectiveRange(_ d: DragState) -> Range<Int>? {
        let lo = min(d.anchor, d.current), hi = max(d.anchor, d.current)
        if d.erasing {
            guard let b = tracker.planBlock(at: d.anchor, on: date) else { return nil }
            let r = max(lo, b.start)..<min(hi + 1, b.end)
            return r.isEmpty ? nil : r
        }
        let taken = Set(blocks.flatMap { Array($0.range) })
        guard !taken.contains(d.anchor) else { return nil }
        var a = d.anchor, z = d.anchor
        while z < hi, !taken.contains(z + 1) { z += 1 }
        while a > lo, !taken.contains(a - 1) { a -= 1 }
        return a..<(z + 1)
    }

    private func isFilled(_ h: Int) -> Bool {
        blocks.contains { $0.range.contains(h) }
    }

    // ====================================================
    //  각도 / 위치 계산 (0시 = 맨 위, 시계방향)
    // ====================================================
    private func point(_ r: CGFloat, _ hour: Double) -> CGPoint {
        let a = hour / 24 * 2 * .pi - .pi / 2
        return CGPoint(x: center.x + r * CGFloat(cos(a)), y: center.y + r * CGFloat(sin(a)))
    }

    // 화면 위치 → 칸 번호(0~23)
    private func hour(at p: CGPoint) -> Int {
        var a = atan2(Double(p.y - center.y), Double(p.x - center.x)) + .pi / 2
        if a < 0 { a += 2 * .pi }
        return min(23, max(0, Int(a / (2 * .pi) * 24)))
    }

    // ── 바깥 메모 자리 잡기 ──
    // 0~12시 계획은 오른쪽, 12~24시는 왼쪽에 메모를 두고,
    // 같은 쪽 메모끼리 겹치지 않게 위아래로 밀어 간격을 벌려요.
    private struct LabelSpot: Identifiable {
        let block: PlanBlock
        let anchor: CGPoint   // 원 바깥 테두리 위 시작점
        let elbow: CGPoint    // 꺾이는 점
        let end: CGPoint      // 메모 쪽 끝점
        let right: Bool
        var id: UUID { block.id }
    }

    private func labelSpots() -> [LabelSpot] {
        var spots: [LabelSpot] = []
        for right in [true, false] {
            let side = blocks
                .map { (block: $0, mid: Double($0.start + $0.end) / 2) }
                .filter { ($0.mid < 12) == right }
                .sorted { point(rOut + elbow, $0.mid).y < point(rOut + elbow, $1.mid).y }
            guard !side.isEmpty else { continue }

            let gap = style.labelSpacing
            let minY = gap / 2, maxY = height - gap / 2
            var ys = side.map { point(rOut + elbow, $0.mid).y }
            for i in ys.indices { ys[i] = max(ys[i], i == 0 ? minY : ys[i - 1] + gap) }
            for i in ys.indices.reversed() { ys[i] = min(ys[i], i == ys.count - 1 ? maxY : ys[i + 1] - gap) }

            let columnX = right ? center.x + rOut + elbow : center.x - rOut - elbow
            for (i, item) in side.enumerated() {
                let out = point(rOut + elbow, item.mid)
                spots.append(LabelSpot(block: item.block,
                                       anchor: point(rOut + 1, item.mid),
                                       elbow: CGPoint(x: out.x, y: ys[i]),
                                       end: CGPoint(x: columnX, y: ys[i]),
                                       right: right))
            }
        }
        return spots
    }
}


// ── 링 위 부채꼴 조각 (from~to 시, 0~24) ─────────────────────
// 호는 점을 촘촘히 찍어 그려요(SwiftUI arc의 시계/반시계 방향 헷갈림 방지).
struct RingSector: Shape {
    var rIn: CGFloat
    var rOut: CGFloat
    var from: Double
    var to: Double

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func pt(_ r: CGFloat, _ h: Double) -> CGPoint {
            let a = h / 24 * 2 * .pi - .pi / 2
            return CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
        }
        guard to > from else { return Path() }
        let steps = max(2, Int((to - from) * 8))   // 1시간에 8점
        var p = Path()
        p.move(to: pt(rOut, from))
        for i in 1...steps { p.addLine(to: pt(rOut, from + (to - from) * Double(i) / Double(steps))) }
        for i in stride(from: steps, through: 0, by: -1) {
            p.addLine(to: pt(rIn, from + (to - from) * Double(i) / Double(steps)))
        }
        p.closeSubpath()
        return p
    }
}


// ── 도넛 모양 클릭 영역 (안쪽 원은 구멍) ─────────────────────
struct RingHitShape: Shape {
    var rIn: CGFloat
    var rOut: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - rOut, y: c.y - rOut, width: 2 * rOut, height: 2 * rOut))
        p.addEllipse(in: CGRect(x: c.x - rIn, y: c.y - rIn, width: 2 * rIn, height: 2 * rIn))
        return p
    }
}
