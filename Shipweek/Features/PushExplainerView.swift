import SwiftUI

/// Shown once, right after joining a circle, before the iOS permission prompt.
struct PushExplainerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "bell.badge.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Don't miss your replies")
                    .font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 16) {
                    Label("When you're given an update to review", systemImage: "text.bubble")
                    Label("When someone replies to your update", systemImage: "arrowshape.turn.up.left")
                    Label("On Sunday, if you haven't posted yet", systemImage: "calendar")
                }
                .font(.body)
                // At the largest text sizes the buttons scroll with the text
                // instead of covering it.
                if typeSize.isAccessibilitySize { buttons }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            if !typeSize.isAccessibilitySize {
                buttons.padding(24).background(.bar)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button {
                dismiss()
                Task { await Push.shared.requestPermission() }
            } label: {
                Text("Turn on notifications").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button("Not now") { dismiss() }
        }
    }
}
