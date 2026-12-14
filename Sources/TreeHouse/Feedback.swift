import AppKit
import SwiftUI

/// What a user wants to tell us. It ends up as a filled-in issue on GitHub, which they post themselves.
@MainActor
final class Feedback: ObservableObject {
    static let shared = Feedback()
    static let page = URL(string: "https://github.com/wmk2114/tree-house/issues/new")!
    /// GitHub refuses links much longer than this.
    static let limit = 7500

    enum Kind: String, CaseIterable { case problem = "A problem", idea = "An idea", other = "Something else" }

    @Published var isOpen = false
    /// Kept when the window closes, so a half-written note is not lost.
    @Published var kind = Kind.idea
    @Published var text = ""
    @Published var sharesVersions = true
    /// The app's checks swap this out, so they never open a browser.
    var open: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static var versions: String {
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let mac = ProcessInfo.processInfo.operatingSystemVersion
        return "Tree House \(app), macOS \(mac.majorVersion).\(mac.minorVersion).\(mac.patchVersion)"
    }

    var body: String { trimmed + (sharesVersions ? "\n\n\(Self.versions)" : "") }

    var link: URL {
        let first = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let short = first.count > 70 ? first.prefix(69).trimmingCharacters(in: .whitespaces) + "…" : first
        // URLComponents leaves "+" alone, but servers read it as a space.
        func safe(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        return URL(string: Self.page.absoluteString + "?title=" + safe((kind == .problem ? "Problem: " : kind == .idea ? "Idea: " : "") + short) + "&body=" + safe(body))!
    }

    var fits: Bool { link.absoluteString.utf8.count <= Self.limit }

    func send() -> Bool {
        guard !trimmed.isEmpty, fits, open(link) else { return false }
        text = ""
        return true
    }
}

struct FeedbackSheet: View {
    @ObservedObject private var feedback = Feedback.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var writing: Bool
    @State private var copied = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Send feedback").font(Theme.font(17, .semibold))
            Choices(options: Feedback.Kind.allCases.map { ($0.rawValue, $0) }, selection: $feedback.kind)
            TextEditor(text: $feedback.text).font(Theme.font(13.5)).scrollContentBackground(.hidden).focused($writing)
                .padding(.horizontal, 6).padding(.vertical, 9).frame(height: 150)
                .overlay(alignment: .topLeading) {
                    if feedback.text.isEmpty {
                        Text(feedback.kind == .problem ? "What happened, and what did you expect?" : "What would make Tree House better?")
                            .font(Theme.font(13.5)).foregroundStyle(Theme.muted).padding(.horizontal, 11).padding(.vertical, 9).allowsHitTesting(false)
                    }
                }
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line) }
                .accessibilityLabel("Your feedback").uiCheck("feedback text")
            Toggle("Include app and macOS version", isOn: $feedback.sharesVersions).toggleStyle(CheckStyle()).help(Feedback.versions)
            Text(failed ? "Your browser could not be opened. Copy the text and post it at github.com/wmk2114/tree-house/issues."
                 : "This opens a filled-in page on GitHub, where you can check it and post it. Posts there are public, and you need a free GitHub account.")
                .font(Theme.font(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if !feedback.fits {
                Text("This is too long to hand over in one go. Shorten it, or copy the text and post it at github.com/wmk2114/tree-house/issues.")
                    .font(Theme.font(12, .medium)).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(copied ? "Copied" : "Copy text") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(feedback.body, forType: .string); copied = true
                }
                .buttonStyle(QuietButton()).disabled(feedback.trimmed.isEmpty)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Continue on GitHub") { if feedback.send() { dismiss() } else { failed = true } }
                    .buttonStyle(MainButton()).keyboardShortcut(.return, modifiers: .command).disabled(feedback.trimmed.isEmpty || !feedback.fits)
            }
        }
        .padding(24).frame(width: 440)
        .background(Theme.background).foregroundStyle(Theme.ink).font(Theme.font(12.5)).tint(Theme.accent)
        .onAppear { writing = true }
        .onChange(of: feedback.text) { copied = false }
    }
}
