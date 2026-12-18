import SwiftUI
import UIKit

struct CodaCoverFlowItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let fallbackURL: URL?

    init(id: String, title: String, subtitle: String = "", artworkURL: URL?, fallbackURL: URL? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.fallbackURL = fallbackURL
    }
}

/// Retained legacy metrics used by the original CodaEffectsTests. The build24
/// view uses `CodaCoverFlowSpec` below.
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
        let raw = CGFloat(base) - translation / spacing
        return min(max(Int(raw.rounded()), 0), count - 1)
    }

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

    mutating func updateNearestIndex(base: Int, translation: CGFloat, spacing: CGFloat) -> Int? {
        let next = nearestIndex(base: base, translation: translation, spacing: spacing)
        guard next != index else { return nil }
        index = next
        return next
    }

    private var maxCoversPerSide: Int { CodaCoverFlowMetrics.maxCoversPerSide }
}

enum CodaCoverFlowSpec {
    static let centerHeightFraction: CGFloat = 0.66
    static let centerWidthFraction: CGFloat = 0.46
    static let centerYFraction: CGFloat = 0.46
    static let sideRotationDegrees: Double = 66
    static let sideScale: CGFloat = 0.9
    static let firstSideOffsetRatio: CGFloat = 0.62
    static let nextSideOffsetIncrement: CGFloat = 0.25
    static let reflectionHeightFraction: CGFloat = 0.42
    static let reflectionTopOpacity: Double = 0.34
    static let reflectionBottomOpacity: Double = 0.0
    static let transitionRatio: CGFloat = 0.42
    static let m34Factor: CGFloat = -0.24
    static let firstSideDarkening: Double = 0.16
    static let additionalSideDarkening: Double = 0.05
    static let maxDarkening: Double = 0.60
    static let maxCoversPerSide = 4

    static func centerSide(landscapeWidth: CGFloat, landscapeHeight: CGFloat) -> CGFloat {
        max(1, min(landscapeHeight * centerHeightFraction, landscapeWidth * centerWidthFraction))
    }

    static func reflectionHeight(coverSide: CGFloat) -> CGFloat {
        coverSide * reflectionHeightFraction
    }

    static func transitionDistance(coverSide: CGFloat) -> CGFloat {
        max(1, coverSide * transitionRatio)
    }

    static func offset(distance: CGFloat, coverSide: CGFloat) -> CGFloat {
        let magnitude = abs(distance)
        guard magnitude > 0 else { return 0 }
        let ratio: CGFloat
        if magnitude <= 1 {
            ratio = firstSideOffsetRatio * magnitude
        } else {
            ratio = firstSideOffsetRatio + nextSideOffsetIncrement * (magnitude - 1)
        }
        return (distance >= 0 ? 1 : -1) * ratio * coverSide
    }

    static func rotationDegrees(distance: CGFloat) -> Double {
        Double(max(-1, min(1, distance))) * sideRotationDegrees
    }

    static func scale(distance: CGFloat) -> CGFloat {
        1 - (1 - sideScale) * min(abs(distance), 1)
    }

    static func darkening(distance: CGFloat) -> Double {
        let magnitude = abs(distance)
        guard magnitude > 0.001 else { return 0 }
        let first = firstSideDarkening * Double(min(magnitude, 1))
        let extra = additionalSideDarkening * max(0, Double(magnitude) - 1)
        return min(maxDarkening, first + extra)
    }
}

struct CodaCoverCardProjection: GeometryEffect {
    var angleDegrees: Double
    var m34: CGFloat
    var scale: CGFloat

    var animatableData: AnimatablePair<Double, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(angleDegrees, AnimatablePair(m34, scale)) }
        set {
            angleDegrees = newValue.first
            m34 = newValue.second.first
            scale = newValue.second.second
        }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        var transform = CATransform3DIdentity
        transform.m34 = m34
        let centerX = size.width / 2
        let centerY = size.height / 2
        transform = CATransform3DTranslate(transform, centerX, centerY, 0)
        transform = CATransform3DRotate(transform, CGFloat(angleDegrees * .pi / 180), 0, 1, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        transform = CATransform3DTranslate(transform, -centerX, -centerY, 0)
        return ProjectionTransform(transform)
    }
}

struct CodaCoverFlowView: View {
    let items: [CodaCoverFlowItem]
    let emptyText: String
    let screen: String?
    let focusID: String?
    let transparentBackground: Bool
    let captionBottomPadding: CGFloat
    let onActivate: (Int) -> Void

    init(
        items: [CodaCoverFlowItem],
        emptyText: String,
        screen: String? = nil,
        focusID: String? = nil,
        transparentBackground: Bool = false,
        captionBottomPadding: CGFloat = 8,
        onActivate: @escaping (Int) -> Void
    ) {
        self.items = items
        self.emptyText = emptyText
        self.screen = screen
        self.focusID = focusID
        self.transparentBackground = transparentBackground
        self.captionBottomPadding = captionBottomPadding
        self.onActivate = onActivate
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var dragTranslation: CGFloat = 0
    @State private var feedbackIndex = 0
    @State private var tracker = CodaCoverFlowTracker(count: 0)

    private var snapAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.38, dampingFraction: 1.0)
    }

    var body: some View {
        GeometryReader { proxy in
            let screenSize = UIScreen.main.bounds.size
            let landscapeWidth = max(screenSize.width, screenSize.height)
            let landscapeHeight = min(screenSize.width, screenSize.height)
            let side = CodaCoverFlowSpec.centerSide(landscapeWidth: landscapeWidth, landscapeHeight: landscapeHeight)
            let reflection = CodaCoverFlowSpec.reflectionHeight(coverSide: side)
            let transition = CodaCoverFlowSpec.transitionDistance(coverSide: side)
            let displayPosition = CGFloat(currentIndex) - (transition > 0 ? dragTranslation / transition : 0)
            let centerX = proxy.size.width / 2
            let centerY = proxy.size.height * CodaCoverFlowSpec.centerYFraction

            let backdrop: Color = transparentBackground ? .clear : .black
            ZStack {
                backdrop
                if items.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ZStack {
                        ForEach(Array(items.indices), id: \.self) { index in
                            let distance = CGFloat(index) - displayPosition
                            if abs(distance) <= CGFloat(CodaCoverFlowSpec.maxCoversPerSide) + 0.05 {
                                coverCard(
                                    index: index,
                                    side: side,
                                    reflection: reflection,
                                    distance: distance
                                )
                                .frame(width: side, height: side + reflection)
                                .modifier(CodaCoverCardProjection(
                                    angleDegrees: CodaCoverFlowSpec.rotationDegrees(distance: distance),
                                    m34: CodaCoverFlowSpec.m34Factor / max(side, 1),
                                    scale: CodaCoverFlowSpec.scale(distance: distance)
                                ))
                                .position(
                                    x: centerX + CodaCoverFlowSpec.offset(distance: distance, coverSide: side),
                                    y: centerY + reflection / 2
                                )
                                .zIndex(-Double(abs(distance)))
                                .onTapGesture {
                                    if index == currentIndex && abs(dragTranslation) < 0.5 {
                                        onActivate(currentIndex)
                                    } else {
                                        select(index)
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(items[index].title)
                                .accessibilityIdentifier("封面流封面-\(items[index].id)")
                                .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                guard !items.isEmpty, transition > 0 else { return }
                                if feedbackIndex != currentIndex { feedbackIndex = currentIndex }
                                let resisted = tracker.resistedTranslation(
                                    value.translation.width,
                                    base: currentIndex,
                                    spacing: transition
                                )
                                dragTranslation = resisted
                                let next = tracker.nearestIndex(
                                    base: currentIndex,
                                    translation: resisted,
                                    spacing: transition
                                )
                                if next != feedbackIndex {
                                    feedbackIndex = next
                                    playSelectionFeedback()
                                }
                            }
                            .onEnded { value in
                                guard !items.isEmpty, transition > 0 else {
                                    dragTranslation = 0
                                    return
                                }
                                let target = tracker.nearestIndex(
                                    base: currentIndex,
                                    translation: value.predictedEndTranslation.width,
                                    spacing: transition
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
                if !items.isEmpty {
                    let captionIndex = focusID.flatMap { id in items.firstIndex(where: { $0.id == id }) }
                        ?? min(max(0, currentIndex), items.count - 1)
                    caption(for: items[captionIndex])
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { logAppearance(size: proxy.size) }
        }
        .background(transparentBackground ? Color.clear : Color.black)
        .accessibilityIdentifier("CodaCoverFlow")
        .onAppear { syncTracker() }
        .onChange(of: items.count) { _ in syncTracker(animated: focusID != nil && !reduceMotion) }
        .onChange(of: items.map(\.id)) { _ in syncTracker(animated: focusID != nil && !reduceMotion) }
        .onChange(of: focusID) { newFocusID in
            syncTracker(focusID: newFocusID, animated: !reduceMotion)
        }
    }

    private func logAppearance(size: CGSize) {
        if let logScreen = screen {
            let index = LandscapeCoverFlowSupport.focusIndex(itemIDs: items.map(\.id), focusID: focusID)
            let line = LandscapeCoverFlowSupport.appearLog(screen: logScreen, items: items.count, index: index)
            CodaLog.logger.notice("\(line, privacy: .public)")
        } else {
            CodaLog.logger.notice("coverflow appear items=\(items.count, privacy: .public) size=\(size.width, privacy: .public)x\(size.height, privacy: .public)")
        }
    }

    private func caption(for item: CodaCoverFlowItem) -> some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityIdentifier("封面流标题")
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
                    .accessibilityIdentifier("封面流副标题")
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, captionBottomPadding)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func coverCard(index: Int, side: CGFloat, reflection: CGFloat, distance: CGFloat) -> some View {
        let item = items[index]
        let darkening = CodaCoverFlowSpec.darkening(distance: distance)
        return VStack(spacing: 0) {
            Artwork(
                url: item.artworkURL,
                fallbackURL: item.fallbackURL,
                size: side,
                track: nil
            )
            .frame(width: side, height: side)
            .clipped()
            .overlay(Color.black.opacity(darkening))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(abs(distance) < 0.5 ? 0.10 : 0.04), lineWidth: 0.5)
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
            .overlay(Color.black.opacity(darkening))
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(CodaCoverFlowSpec.reflectionTopOpacity), location: 0),
                        .init(color: Color.white.opacity(CodaCoverFlowSpec.reflectionBottomOpacity), location: 1)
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
        guard reduceMotion == false else {
            currentIndex = target
            dragTranslation = 0
            playSelectionFeedback()
            feedbackIndex = target
            tracker = CodaCoverFlowTracker(count: items.count, index: target)
            return
        }
        playSelectionFeedback()
        withAnimation(snapAnimation) {
            currentIndex = target
            dragTranslation = 0
        }
        feedbackIndex = target
        tracker = CodaCoverFlowTracker(count: items.count, index: target)
    }

    private func playSelectionFeedback() {
        let feedback = UISelectionFeedbackGenerator()
        feedback.prepare()
        feedback.selectionChanged()
    }

    private func syncTracker(animated: Bool = false) {
        syncTracker(focusID: focusID, animated: animated)
    }

    private func syncTracker(focusID: String?, animated: Bool = false) {
        if items.isEmpty {
            currentIndex = 0
            feedbackIndex = 0
            dragTranslation = 0
            tracker = CodaCoverFlowTracker(count: 0)
            return
        }
        let target: Int
        if let focusID, let index = items.firstIndex(where: { $0.id == focusID }) {
            target = index
        } else {
            target = min(max(0, currentIndex), items.count - 1)
        }
        if animated && target != currentIndex {
            withAnimation(snapAnimation) { currentIndex = target }
        } else {
            currentIndex = target
        }
        feedbackIndex = target
        dragTranslation = 0
        tracker = CodaCoverFlowTracker(count: items.count, index: target)
    }
}
