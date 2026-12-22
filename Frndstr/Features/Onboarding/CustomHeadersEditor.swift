import SwiftUI

/// The connect screen's list of extra headers (`CustomHeaders`): a name and a value each, a note under
/// any that can't be used, and "Add header".
struct CustomHeadersEditor: View {
    @Binding var headers: [CustomHeaders.Header]

    var body: some View {
        VStack(spacing: 12) {
            ForEach($headers) { $header in
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        field("Name", text: $header.name, prompt: "X-Api-Key", isSecret: false)
                            .accessibilityIdentifier("customHeaderName")
                        Button("Remove header", systemImage: "minus") { remove(header) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.large)
                            .foregroundStyle(Theme.ink)
                    }
                    field("Value", text: $header.value, prompt: String(localized: "Value"), isSecret: true)
                        .accessibilityIdentifier("customHeaderValue")
                    if let problem = CustomHeaders.problem(name: header.name, value: header.value) {
                        Text(problem)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                    }
                }
            }
            Button {
                withAnimation { headers.append(CustomHeaders.Header(name: "", value: "")) }
            } label: {
                Label("Add header", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.glass)
            .foregroundStyle(Theme.ink)
            .accessibilityIdentifier("addCustomHeaderButton")
        }
    }

    private func remove(_ header: CustomHeaders.Header) {
        withAnimation {
            headers.removeAll { $0.id == header.id }
            if headers.isEmpty { headers = [CustomHeaders.Header(name: "", value: "")] }
        }
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>, prompt: String, isSecret: Bool) -> some View {
        Group {
            if isSecret {
                SecureField(title, text: text, prompt: Text(verbatim: prompt).foregroundStyle(Theme.ink.opacity(0.55)))
            } else {
                TextField(title, text: text, prompt: Text(verbatim: prompt).foregroundStyle(Theme.ink.opacity(0.55)))
            }
        }
        .textContentType(.none)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 20)
        .frame(height: 54)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

#Preview {
    @Previewable @State var headers = [
        CustomHeaders.Header(name: "X-Api-Key", value: "abc123"),
        CustomHeaders.Header(name: "Authorization", value: "Basic xyz"),
    ]
    ZStack {
        BrandBackground()
        CustomHeadersEditor(headers: $headers).padding(24)
    }
}
