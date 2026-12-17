import SwiftUI
import UIKit

struct CodaCoverFlowItem: Identifiable {
    let id: String
    let title: String
    let artworkURL: URL?
    let fallbackURL: URL?

    init(id: String, title: String, artworkURL: URL?, fallbackURL: URL? = nil) {
        self.id = id
        self.title = title
        self.artworkURL = artworkURL
        self.fallbackURL = fallbackURL
    }
}

enum CodaCoverFlowMetrics {
    static let centerHeightFraction: CGFloat = 0.55
    static let maxCoversPerSide = 4
    static let sideRotationDegrees: Double = 60
    static let spacingFraction: CGFloat = 0.30
    static let reflectionHeightFraction: CGFloat = 0.30
    static let reflectionTopOpacity: Double = 0.35
    static let reflectionBottomOpacity: Double = 0.0

    static func centerSide(landscapeHeight: CGFloat) -> CGFloat {
        max(1, landscapeHeight * centerHeightFraction)
    }

    static func spacing(coverSide: CGFloat) -> CGFloat {
        coverSide * spacingFraction
    }

    static func reflectionHeight(coverSide: CGFloat) -> CGFloat {
        coverSide * reflectionHeightFraction
    }

    /// Side cards face away by 60 degrees. Clamping keeps every card on a
    /// side at the same 60-degree angle while a drag is in progress.
    static func yRotation(forRelativePosition position: CGFloat) -> Double {
        Double(max(-1, min(1, position))) * sideRotationDegrees
    }
}

/// Pure drag / edge / feedback state used by the Cover Flow view.
struct CodaCoverFlowTracker: Equatable {
    var count: Int
    var index: Int

    init(count: Int, index: Int = 0) {
        self.count = max(0, count)
        self.index = self.count == 0 ? 0 : min(max(0, index), self.count - 1)
    }

    func nearestIndex(base: Int, translation: CGFloat, spacing: CGFloat) -> Int {
        guard count > 0, spacing > 0 else { return 0 }
        // Swiping left (negative translation) advances to the next cover.
        let raw = CGFloat(base) - translation / spacing
        return min(max(Int(raw.rounded()), 0), count - 1)
    }

    /// No wrapping. Dragging past the first/last cover uses resistance and
    /// springs back; a single gesture can only reach the four side covers.
    func resistedTranslation(_ raw: CGFloat, base: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0, spacing > 0 else { return 0 }
        let base = min(max(0, base), count - 1)
        let maxTravel = spacing * CGFloat(maxCoversPerSide)
        let minTranslation = max(-maxTravel, -CGFloat(count - 1 - base) * spacing)
        let maxTranslation = min(maxTravel, CGFloat(base) * spacing)
        if raw < minTranslation {
            return minTranslation + (raw - minTranslation) * 0.25
        }
        if raw > maxTranslation {
            return maxTranslation + (raw - maxTranslation) * 0.25
        }
        return raw
    }

    /// Returns the new center index when the nearest index crosses a cover.
    mutating func updateNearestIndex(base: Int, translation: CGFloat, spacing: CGFloat) -> Int? {
        let next = nearestIndex(base: base, translation: translation, spacing: spacing)
        guard next != index else { return nil }
        index = next
        return next
    }

    private var maxCoversPerSide: Int { CodaCoverFlowMetrics.maxCoversPerSide }
}

struct CodaCoverFlowView: View {
    let items: [CodaCoverFlowItem]
    let emptyText: String
    let onActivate: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var dragTranslation: CGFloat = 0
    @State private var feedbackIndex = 0
    @State private var tracker = CodaCoverFlowTracker(count: 0)

    private var snapAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.42, dampingFraction: 0.82)
    }

    var body: some View {
        GeometryReader { proxy in
            let screenShortSide = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height)
            let landscapeHeight = max(proxy.size.height, screenShortSide)
            let side = CodaCoverFlowMetrics.centerSide(landscapeHeight: landscapeHeight)
            let spacing = CodaCoverFlowMetrics.spacing(coverSide: side)
            let reflection = CodaCoverFlowMetrics.reflectionHeight(coverSide: side)
            let displayPosition = CGFloat(currentIndex) - (spacing > 0 ? dragTranslation / spacing : 0)

            ZStack {
                Color.black
                if items.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ZStack {
                        ForEach(visibleIndices(center: currentIndex), id: \.self) { index in
                            let relative = CGFloat(index) - displayPosition
                            if abs(relative) <= CGFloat(CodaCoverFlowMetrics.maxCoversPerSide) + 0.05 {
                            coverCard(index: index, side: side, reflection: reflection)
                                .frame(width: side, height: side + reflection)
                                .offset(x: relative * spacing)
                                .rotation3DEffect(
                                    .degrees(CodaCoverFlowMetrics.yRotation(forRelativePosition: relative)),
                                    axis: (x: 0, y: 1, z: 0),
                                    anchor: .center,
                                    perspective: 0.72
                                )
                                .zIndex(-Double(abs(relative)))
                                .onTapGesture {
                                    if index == currentIndex && abs(dragTranslation) < 0.5 {
                                        onActivate(currentIndex)
                                    } else {
                                        select(index)
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(items[index].title)
                                .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                guard !items.isEmpty, spacing > 0 else { return }
                                if feedbackIndex != currentIndex { feedbackIndex = currentIndex }
                                let resisted = tracker.resistedTranslation(
                                    value.translation.width,
                                    base: currentIndex,
                                    spacing: spacing
                                )
                                dragTranslation = resisted
                                let next = tracker.nearestIndex(
                                    base: currentIndex,
                                    translation: resisted,
                                    spacing: spacing
                                )
                                if next != feedbackIndex {
                                    feedbackIndex = next
                                    let feedback = UISelectionFeedbackGenerator()
                                    feedback.prepare()
                                    feedback.selectionChanged()
                                }
                            }
                            .onEnded { _ in
                                guard !items.isEmpty, spacing > 0 else {
                                    dragTranslation = 0
                                    return
                                }
                                let target = tracker.nearestIndex(
                                    base: currentIndex,
                                    translation: dragTranslation,
                                    spacing: spacing
                                )
                                withAnimation(snapAnimation) {
                                    currentIndex = target
                                    dragTranslation = 0
                                }
                                feedbackIndex = target
                                tracker = CodaCoverFlowTracker(count: items.count, index: target)
                            }
                    )
                }
            }
        }
        .background(Color.black)
        .accessibilityIdentifier("CodaCoverFlow")
        .onAppear {
            syncTracker()
            CodaLog.logger.notice("coverflow appear items=\(items.count, privacy: .public)")
        }
        .onChange(of: items.count) { _ in syncTracker() }
        .onChange(of: items.map(\.id)) { _ in syncTracker() }
    }

    private func visibleIndices(center: Int) -> [Int] {
        guard !items.isEmpty else { return [] }
        let lower = max(0, center - CodaCoverFlowMetrics.maxCoversPerSide)
        let upper = min(items.count - 1, center + CodaCoverFlowMetrics.maxCoversPerSide)
        return Array(lower...upper)
    }

    private func coverCard(index: Int, side: CGFloat, reflection: CGFloat) -> some View {
        let item = items[index]
        return VStack(spacing: 0) {
            Artwork(
                url: item.artworkURL,
                fallbackURL: item.fallbackURL,
                size: side,
                track: nil
            )
            .frame(width: side, height: side)
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(index == currentIndex ? 0.10 : 0.04), lineWidth: 0.5)
            }

            Artwork(
                url: item.artworkURL,
                fallbackURL: item.fallbackURL,
                size: side,
                track: nil
            )
            .frame(width: side, height: side)
            .scaleEffect(y: -1)
            .frame(width: side, height: reflection, alignment: .top)
            .clipped()
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(CodaCoverFlowMetrics.reflectionTopOpacity), location: 0),
                        .init(color: Color.white.opacity(CodaCoverFlowMetrics.reflectionBottomOpacity), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
        }
        .frame(width: side, height: side + reflection, alignment: .top)
    }

    private func select(_ index: Int) {
        let target = min(max(0, index), max(0, items.count - 1))
        guard target != currentIndex else { return }
        let feedback = UISelectionFeedbackGenerator()
        feedback.prepare()
        feedback.selectionChanged()
        withAnimation(snapAnimation) {
            currentIndex = target
            dragTranslation = 0
        }
        feedbackIndex = target
        tracker = CodaCoverFlowTracker(count: items.count, index: target)
    }

    private func syncTracker() {
        if items.isEmpty {
            currentIndex = 0
            feedbackIndex = 0
            dragTranslation = 0
            tracker = CodaCoverFlowTracker(count: 0)
            return
        }
        currentIndex = min(max(0, currentIndex), items.count - 1)
        feedbackIndex = currentIndex
        dragTranslation = 0
        tracker = CodaCoverFlowTracker(count: items.count, index: currentIndex)
    }
}
