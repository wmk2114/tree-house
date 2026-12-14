import SwiftUI

/// The first thing a new user sees. It covers the whole window.
struct WelcomePage: View {
    @EnvironmentObject private var model: EditorModel
    @ObservedObject private var tour = Tour.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var drawn = false

    var body: some View {
        VStack(spacing: 0) {
            // The logo is one unbroken line, so it can draw itself.
            TreeMark().trim(from: 0, to: drawn || still ? 1 : 0)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: 150, height: 150)
                .accessibilityHidden(true)
            Text("Welcome to Tree House").font(Theme.font(32, .semibold)).padding(.top, 18).accessibilityAddTraits(.isHeader)
            Text("A photo editor for your Mac").font(Theme.font(15)).foregroundStyle(Theme.muted).padding(.top, 6)

            VStack(alignment: .leading, spacing: 18) {
                point("photo.on.rectangle", "Open almost any photo", "RAW files from your camera, plus JPEG, HEIC, PNG and TIFF.")
                point("lock", "Your originals stay as they are", "Edits are kept separately, so you can always go back.")
                point("arrow.clockwise", "Pick up where you stopped", "Your work saves by itself, ready for next time.")
            }
            .padding(.vertical, 34)

            HStack(spacing: 10) {
                Button("Open a photo") { tour.openPhotos() }.buttonStyle(QuietButton(outlined: true)).uiCheck("welcome open")
                Button(tour.isStarting ? "Getting ready…" : "Take the tour") { tour.start() }.buttonStyle(MainButton()).uiCheck("welcome tour")
            }
            .disabled(tour.isStarting)
            Button("Skip for now") { tour.closeWelcome() }.buttonStyle(QuietButton()).foregroundStyle(Theme.muted)
                .disabled(tour.isStarting).padding(.top, 10).uiCheck("welcome skip")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .foregroundStyle(Theme.ink)
        .contentShape(Rectangle())
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            model.add(files); tour.photoOpened()
            return true
        }
        .onAppear { withAnimation(still ? nil : .easeInOut(duration: 1.6)) { drawn = true } }
    }

    private func point(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Theme.accent).frame(width: 26, height: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(13.5, .medium))
                Text(text).font(Theme.font(12.5)).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
