import FrndstrAPI
import SwiftUI

// Report and block (M11.2, App Store guideline 1.2). A screen keeps two optional states, sets one from a
// menu (`SafetyMenuItems`), and `.safetyDialogs(reporting:blocking:)` asks why / asks to confirm and sends it.

/// Something someone wants the admins to look at.
struct ReportSubject: Identifiable {
    let request: ReportRequest
    /// Whose it is; the thank-you offers to block them too.
    let person: UserDTO

    var id: UUID { request.targetID }

    static func moment(_ id: UUID, by owner: UserDTO) -> Self {
        Self(request: ReportRequest(kind: .moment, targetID: id), person: owner)
    }

    static func comment(_ comment: CommentDTO, on momentID: UUID) -> Self {
        Self(request: ReportRequest(kind: .comment, targetID: comment.id, momentID: momentID), person: comment.author)
    }

    static func user(_ user: UserDTO) -> Self {
        Self(request: ReportRequest(kind: .user, targetID: user.id), person: user)
    }
}

/// "Report…" and "Block …" for a menu. Nothing for your own things.
struct SafetyMenuItems: View {
    let subject: ReportSubject?
    let person: UserDTO
    @Binding var reporting: ReportSubject?
    @Binding var blocking: UserDTO?

    @Environment(AppModel.self) private var app

    var body: some View {
        if person.id != app.currentUser?.id {
            if let subject {
                Button("Report…", systemImage: "flag") { reporting = subject }
            }
            Button("Block \(person.displayName)", systemImage: "hand.raised", role: .destructive) { blocking = person }
        }
    }
}

extension View {
    func safetyDialogs(reporting: Binding<ReportSubject?>, blocking: Binding<UserDTO?>) -> some View {
        modifier(SafetyDialogs(reporting: reporting, blocking: blocking))
    }
}

private struct SafetyDialogs: ViewModifier {
    @Binding var reporting: ReportSubject?
    @Binding var blocking: UserDTO?

    @Environment(AppModel.self) private var app
    /// Sent; shows the thank-you.
    @State private var reported: ReportSubject?
    @State private var errorMessage: String?

    /// Sent as English text, so every admin can read it.
    private enum Reason: String, CaseIterable {
        case spam = "Spam"
        case nudity = "Nudity or sexual content"
        case harassment = "Harassment or bullying"
        case violence = "Violence or threats"
        case other = "Something else"

        var label: LocalizedStringResource {
            switch self {
            case .spam: "Spam"
            case .nudity: "Nudity or sexual content"
            case .harassment: "Harassment or bullying"
            case .violence: "Violence or threats"
            case .other: "Something else"
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Why are you reporting this?", isPresented: isPresent($reporting),
                                titleVisibility: .visible, presenting: reporting) { subject in
                ForEach(Reason.allCases, id: \.self) { reason in
                    Button(String(localized: reason.label)) { send(subject, reason: reason) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The admins of \(app.instanceName) will see your report. \(app.instanceName) doesn't tell anyone who reported it.")
            }
            .confirmationDialog("Block \(blocking?.displayName ?? "")?", isPresented: isPresent($blocking),
                                titleVisibility: .visible, presenting: blocking) { user in
                Button("Block", role: .destructive) { block(user) }
                Button("Cancel", role: .cancel) {}
            } message: { user in
                Text("You won't be friends anymore, and neither of you will see the other's moments, comments or reactions. You can unblock \(user.displayName) in Settings.")
            }
            .alert("Thanks for reporting", isPresented: isPresent($reported), presenting: reported) { subject in
                Button("Block \(subject.person.displayName)", role: .destructive) { block(subject.person) }
                Button("OK", role: .cancel) {}
            } message: { _ in
                Text("The admins of \(app.instanceName) will take a look.")
            }
            .alert("Something went wrong", isPresented: isPresent($errorMessage)) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func send(_ subject: ReportSubject, reason: Reason) {
        var request = subject.request
        request.reason = reason.rawValue
        Task {
            do {
                try await app.client?.report(request)
                reported = subject
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func block(_ user: UserDTO) {
        Task {
            do {
                try await app.client?.block(user.id)
                app.didChangeBlocks()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}
