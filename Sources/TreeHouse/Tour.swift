import AppKit
import PhotoCore
import SwiftUI

/// The parts of the window the tour points at.
enum TourSpot: Hashable { case photos, canvas, panel, crop, masks, blur, view, compare, export }

struct TourStep {
    let title: String, text: String
    /// Something to do right away.
    var tip: String?
    /// Outlined in green. The photo stays lit too when `showsPhoto` is set, so changes can be judged.
    var spots: [TourSpot] = []
    var showsPhoto = false
    var tool = Tool.none
    var card = CardLayout.Side.middle

    static let all: [TourStep] = [
        TourStep(title: "Your photos", text: "Press + to open photos, or drop them on the window. They stay in this list, so you can stop and pick up later. Edits save as you work, and your original files never change.",
                 spots: [.photos], card: .right),
        TourStep(title: "Light and color", text: "These sliders set the brightness and color of the whole photo. Farther down are color wheels, tone curves and grain.",
                 tip: "Drag Exposure. Double-click it to put it back.", spots: [.panel], showsPhoto: true, card: .left),
        TourStep(title: "Crop", text: "Drag the corners of the photo to crop it. The panel has set proportions, straightening, distortion and shapes such as ovals.",
                 tip: "Drag a corner of the photo.", spots: [.crop, .panel], showsPhoto: true, tool: .crop, card: .left),
        TourStep(title: "Masks", text: "A mask changes one part of the photo and leaves the rest alone. Tree House can find the subject for you, or you can paint the area yourself.",
                 tip: "Add a radial gradient, then raise its exposure.", spots: [.masks, .panel], showsPhoto: true, tool: .mask, card: .left),
        TourStep(title: "Blur", text: "Soften the background, or add movement with motion, spin and zoom blurs. Drag the handles on the photo to place them.",
                 spots: [.blur, .panel], showsPhoto: true, tool: .blur, card: .left),
        TourStep(title: "Look closer", text: "Drag the slider to zoom, or pinch on the photo. Grids and rulers help you line things up, and never appear in the finished photo.",
                 tip: "Double-click the photo to zoom in on that spot.", spots: [.view], showsPhoto: true, card: .above),
        TourStep(title: "Undo, compare and copy", text: "Go back a step, see the photo before your edits, or copy your edits and paste them onto another photo.",
                 spots: [.compare], showsPhoto: true, card: .below),
        TourStep(title: "Export", text: "Save a finished copy when you are happy with it. You can add a border or polaroid frame, a watermark, and the camera settings you used.",
                 spots: [.export], card: .below),
        TourStep(title: "That’s everything", text: "Press Esc to leave any tool, and ⌘Z to undo. To see this again, choose Take the Tour in the Help menu. If something is missing or not working, use Send feedback below your photos."),
    ]
}

/// Shows the welcome page and the tour, and remembers that they were seen.
@MainActor
final class Tour: ObservableObject {
    static let shared = Tour()

    @Published private(set) var showsWelcome = false
    /// The step on screen; nil when the tour is not running.
    @Published private(set) var index: Int?
    @Published private(set) var isStarting = false
    /// The tour opened the sample, so it offers to clear it away again.
    @Published private(set) var usesSample = false

    private var model: EditorModel { .shared }
    private static let seenKey = "welcomeSeen"
    private var seen: Bool {
        get { UserDefaults.standard.bool(forKey: Self.seenKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.seenKey) }
    }

    var step: TourStep? { index.map { TourStep.all[$0] } }
    var isLast: Bool { index == TourStep.all.count - 1 }

    func welcomeIfNew() { if !seen { showsWelcome = true } }
    func showWelcome() { end(); showsWelcome = true }
    func closeWelcome() { seen = true; showsWelcome = false }

    /// From the welcome page. The page stays if no photo is chosen.
    func openPhotos() { model.openPanel(); photoOpened() }
    /// A photo arrived some other way, such as from Finder.
    func photoOpened() { if showsWelcome, model.isLoading { closeWelcome() } }

    // MARK: Moving through the tour

    /// Uses the open photo, or a sample when there is none.
    func start() {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            while model.isLoading { try? await Task.sleep(nanoseconds: 50_000_000) }
            var sample = model.source?.url == SamplePhoto.url
            if model.source == nil {
                do { model.add([try await Task.detached(priority: .userInitiated) { try SamplePhoto.make() }.value]) }
                catch { model.errorMessage = "The sample photo could not be made, so please open a photo first. \(error.localizedDescription)"; return }
                while model.isLoading { try? await Task.sleep(nanoseconds: 50_000_000) }
                sample = true
            }
            guard model.source != nil else { return }
            usesSample = sample
            closeWelcome()
            model.sheet = nil; model.showsSidebar = true
            show(0)
        }
    }

    func next() { if let i = index { if isLast { end() } else { show(i + 1) } } }
    func back() { if let i = index, i > 0 { show(i - 1) } }

    func end() {
        guard index != nil else { return }
        index = nil
        model.tool = .none
    }

    /// Clears the sample away and asks for the user's own photos. If none are chosen, the sample stays.
    func finishWithOwnPhotos() {
        end()
        model.openPanel()
        guard model.isLoading, let sample = model.entries.first(where: { $0.path == SamplePhoto.url.standardizedFileURL.path }) else { return }
        Task {
            while model.isLoading { try? await Task.sleep(nanoseconds: 50_000_000) }
            guard model.currentID != sample.id else { return }
            model.remove(sample); SamplePhoto.delete()
        }
    }

    private func show(_ i: Int) {
        index = i
        let s = TourStep.all[i]
        model.tool = s.tool
        model.showOriginal = false
        AccessibilityNotification.Announcement("\(s.title). \(s.text)").post()
    }

    /// Keys while the welcome page or the tour is up. Nil leaves the key to the rest of the app.
    func handle(_ e: NSEvent) -> Bool? {
        guard showsWelcome || index != nil else { return nil }
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift]), key = e.charactersIgnoringModifiers ?? ""
        if flags.contains(.command) {
            // The photo is hidden behind the welcome page, so nothing may change it unseen.
            return showsWelcome && !["q", "w", "h", "m", "o", ","].contains(key)
        }
        guard flags.isEmpty else { return nil }
        switch e.keyCode {
        case 36, 76: if showsWelcome { start() } else { next() }
        case 53: if showsWelcome { closeWelcome() } else { end() }
        case 124 where index != nil: next()
        case 123 where index != nil: back()
        case 48, 49: return false // Tab and Space still reach buttons
        default: break // tool letters would pull the tour out of step
        }
        return true
    }
}

// MARK: Finding the spots

private struct SpotKey: PreferenceKey {
    static let defaultValue: [TourSpot: [Anchor<CGRect>]] = [:]
    static func reduce(value: inout [TourSpot: [Anchor<CGRect>]], nextValue: () -> [TourSpot: [Anchor<CGRect>]]) {
        value.merge(nextValue(), uniquingKeysWith: +)
    }
}

extension View {
    /// Marks a part of the window for the tour. Parts with the same name count as one.
    func tourSpot(_ s: TourSpot) -> some View { transformAnchorPreference(key: SpotKey.self, value: .bounds) { $0[s, default: []].append($1) } }
    /// Lays the tour and the welcome page over the window.
    func guided() -> some View { modifier(Guided()) }
}

private struct Guided: ViewModifier {
    @ObservedObject private var tour = Tour.shared
    @EnvironmentObject private var model: EditorModel
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .disabled(tour.showsWelcome).accessibilityHidden(tour.showsWelcome)
            .overlayPreferenceValue(SpotKey.self) { anchors in
                GeometryReader { geo in
                    if let i = tour.index {
                        TourOverlay(index: i, frames: anchors.mapValues { $0.map { geo[$0] }.reduce(CGRect.null) { $0.union($1) } }, size: geo.size)
                            .transition(.opacity)
                    }
                }
                .ignoresSafeArea()
            }
            .overlay { if tour.showsWelcome { WelcomePage().transition(.opacity) } }
            .animation(still ? nil : .easeInOut(duration: 0.28), value: tour.index)
            .animation(still ? nil : .easeInOut(duration: 0.28), value: tour.showsWelcome)
            .onChange(of: model.source == nil) { _, gone in if gone { tour.end() } }
    }
}

// MARK: The tour

private struct TourOverlay: View {
    @ObservedObject private var tour = Tour.shared
    let index: Int, frames: [TourSpot: CGRect], size: CGSize

    private var step: TourStep { TourStep.all[index] }
    private var outlined: [CGRect] { step.spots.compactMap { frames[$0] } }

    var body: some View {
        let lit = Lit(rects: outlined + (step.showsPhoto ? [frames[.canvas] ?? .zero] : []))
        ZStack(alignment: .topLeading) {
            lit.fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                .contentShape(lit, eoFill: true) // the lit parts still work; the rest waits
                .onTapGesture {}
                .accessibilityHidden(true)
            ForEach(Array(outlined.enumerated()), id: \.offset) { _, r in
                RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent, lineWidth: 2)
                    .frame(width: max(r.width, 0), height: max(r.height, 0)).offset(x: r.minX, y: r.minY)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            CardLayout(target: outlined.last ?? CGRect(origin: .zero, size: size), side: step.card) { card }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(index + 1) of \(TourStep.all.count)").font(Theme.font(11.5)).monospacedDigit().foregroundStyle(Theme.muted)
                Spacer()
                if !tour.isLast { Button("Skip tour") { tour.end() }.buttonStyle(QuietButton()).help("End the tour (Esc)").uiCheck("tour skip") }
            }
            .frame(height: 28)
            Text(step.title).font(Theme.font(17, .semibold)).accessibilityAddTraits(.isHeader)
            Text(step.text).font(Theme.font(13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            if let tip = step.tip {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "hand.point.up.left").font(.system(size: 12)).accessibilityHidden(true)
                    Text(tip).font(Theme.font(12.5, .medium)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.accent).padding(.top, 2)
            }
            HStack(spacing: 6) {
                if index > 0 { Button("Back") { tour.back() }.buttonStyle(QuietButton()).fixedSize().help("Previous step (←)").uiCheck("tour back") }
                Spacer(minLength: 0)
                if tour.isLast, tour.usesSample {
                    Button("Keep the sample") { tour.end() }.buttonStyle(QuietButton(outlined: true)).fixedSize().uiCheck("tour keep")
                    Button("Open my photos") { tour.finishWithOwnPhotos() }.buttonStyle(MainButton()).fixedSize()
                } else {
                    Button(tour.isLast ? "Start editing" : "Next") { tour.next() }.buttonStyle(MainButton()).help("Press Return").uiCheck("tour next")
                }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
        .frame(width: 364)
        .background { RoundedRectangle(cornerRadius: 12).fill(Theme.background).shadow(color: .black.opacity(0.22), radius: 18, y: 6) }
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
        .uiCheck("tour card")
        .accessibilityElement(children: .contain)
    }
}

/// The whole window with up to three openings in it.
private struct Lit: Shape {
    var a: CGRect, b: CGRect, c: CGRect
    init(rects: [CGRect]) {
        func at(_ i: Int) -> CGRect { i < rects.count ? rects[i] : .zero }
        a = at(0); b = at(1); c = at(2)
    }
    var animatableData: AnimatablePair<CGRect.AnimatableData, AnimatablePair<CGRect.AnimatableData, CGRect.AnimatableData>> {
        get { AnimatablePair(a.animatableData, AnimatablePair(b.animatableData, c.animatableData)) }
        set { a.animatableData = newValue.first; b.animatableData = newValue.second.first; c.animatableData = newValue.second.second }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        for r in [a, b, c] where r.width > 1 && r.height > 1 { p.addRoundedRect(in: r, cornerSize: CGSize(width: 8, height: 8)) }
        return p
    }
}

/// Puts the card beside the spot it talks about, always fully inside the window.
struct CardLayout: Layout {
    enum Side { case left, right, above, below, middle }
    var target: CGRect, side: Side

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first else { return }
        let s = card.sizeThatFits(.unspecified), gap: CGFloat = 16
        let t = target.offsetBy(dx: bounds.minX, dy: bounds.minY)
        var p: CGPoint
        switch side {
        case .left: p = CGPoint(x: t.minX - gap - s.width, y: t.maxY - s.height - gap)
        case .right: p = CGPoint(x: t.maxX + gap, y: t.minY + 90)
        case .above: p = CGPoint(x: t.maxX - s.width - gap, y: t.minY - gap - s.height)
        case .below: p = CGPoint(x: t.maxX - s.width, y: t.maxY + gap)
        case .middle: p = CGPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2)
        }
        p.x = min(max(p.x, bounds.minX + gap), max(bounds.maxX - gap - s.width, bounds.minX + gap))
        p.y = min(max(p.y, bounds.minY + gap), max(bounds.maxY - gap - s.height, bounds.minY + gap))
        card.place(at: p, proposal: .unspecified)
    }
}
