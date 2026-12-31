import PageDisplay
import SwiftUI

/// Chooses a page zoom, as two rows of a form: a slider to get near it in one
/// drag, and a stepper to settle the last few percent.
struct PageZoomControls: View {
    let title: String
    @Binding var zoom: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Stepper {
            // Side by side, the largest text sizes leave the title a column
            // one character wide.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading) {
                    Text(title)
                    percentage.foregroundStyle(.secondary)
                }
            } else {
                LabeledContent(title) { percentage }
            }
        } onIncrement: {
            if let larger = SiteDisplay.zoom(above: zoom) { zoom = larger }
        } onDecrement: {
            if let smaller = SiteDisplay.zoom(below: zoom) { zoom = smaller }
        }
        .accessibilityValue(zoom.zoomPercent)

        // Rounded here rather than by the slider's own `step`, which would
        // also mark every one of its thirty steps along the track.
        Slider(
            value: Binding(get: { zoom }, set: { newValue in
                let nearest = SiteDisplay.nearestZoom(to: newValue)
                if nearest != zoom { zoom = nearest }
            }),
            in: SiteDisplay.zoomRange
        ) {
            Text(title)
        } minimumValueLabel: {
            rangeLabel(SiteDisplay.zoomRange.lowerBound)
        } maximumValueLabel: {
            rangeLabel(SiteDisplay.zoomRange.upperBound)
        }
        .sensoryFeedback(.selection, trigger: zoom)
        // VoiceOver has the stepper, which sets the same value step by step.
        .accessibilityHidden(true)
    }

    private var percentage: some View {
        Text(zoom.zoomPercent)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    private func rangeLabel(_ zoom: Double) -> some View {
        Text(zoom.zoomPercent)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            // Larger still, the two would leave the slider no room between
            // them. The zoom itself, in the row above, keeps growing.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The zoom of the site shown in the browser, in a sheet low enough to leave
/// the page in view above it, changing as the slider moves.
struct SiteZoomView: View {
    let model: ArticleBrowserModel
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric private var height = 240.0
    /// Where the sheet stops growing with the text, and its rows scroll: any
    /// higher, it would cover the page on iPhone Duo's low, wide screens.
    private static let maxHeight = 320.0

    var body: some View {
        Form {
            PageZoomControls(
                title: "表示倍率",
                zoom: Binding(get: { model.zoom }, set: { model.setZoom($0) })
            )
        }
        // The site, because the zoom is kept for all of its pages.
        .navigationTitle(SiteDisplayPreferences.siteKey(for: model.siteURL) ?? "表示倍率")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("リセット") { model.resetZoom() }
                    .accessibilityLabel("デフォルトの倍率に戻す")
                    .disabled(!model.hasOwnZoom)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("完了") { dismiss() }
            }
        }
        .presentationDetents([.height(min(height, Self.maxHeight))])
        // The page scrolls and stays undimmed, to judge the zoom by.
        .presentationBackgroundInteraction(.enabled)
        .centeredPresentation()
    }
}

/// Text at the size a page's body text has at `zoom`, on a line of its own
/// height, so that the rows around it stay put under the reader's finger.
struct PageZoomSample: View {
    let zoom: Double
    /// The size of body text most browsers start from, and many pages keep.
    private static let bodySize = 16.0

    var body: some View {
        Text("本文の文字の大きさ")
            .font(.system(size: Self.bodySize * zoom))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            .accessibilityHidden(true)
    }
}

extension Double {
    /// A page zoom as the reader sees it, such as "115%".
    var zoomPercent: String {
        formatted(.percent.precision(.fractionLength(0)))
    }
}
