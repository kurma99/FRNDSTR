import SwiftUI

/// First screen: enter the address of your Frndstr server (or try the built-in demo).
struct ConnectServerView: View {
    @Environment(AppModel.self) private var app
    @State private var address = ""
    @State private var usesCloudflareAccess = false
    @State private var accessClientID = ""
    @State private var accessClientSecret = ""
    @State private var usesCustomHeaders = false
    @State private var customHeaders = [CustomHeaders.Header(name: "", value: "")]
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        ZStack {
            BrandBackground()

            // Scrolls once Cloudflare Access or custom headers make it taller than the screen.
            GeometryReader { proxy in
                ScrollView {
                    content
                        .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .onAppear {
            if let url = app.serverURL { address = ServerAddress.displayString(for: url) }
            if let access = app.cloudflareAccess {
                usesCloudflareAccess = true
                accessClientID = access.clientID
                accessClientSecret = access.clientSecret
            }
            if let headers = app.customHeaders {
                usesCustomHeaders = true
                customHeaders = headers.headers
            }
        }
    }

    private var content: some View {
            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 6) {
                    Wordmark(size: 64)
                    Text("Your private moments with friends")
                        .font(.headline)
                        .opacity(0.9)
                }
                .foregroundStyle(Theme.ink)

                GlassEffectContainer(spacing: 12) {
                    VStack(spacing: 12) {
                        TextField("Server address", text: $address, prompt: Text(verbatim: "192.168.1.20:8080").foregroundStyle(Theme.ink.opacity(0.55)))
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .focused($fieldFocused)
                            .onSubmit(connect)
                            .padding(.horizontal, 20)
                            .frame(height: 54)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .accessibilityIdentifier("serverAddressField")

                        if usesCloudflareAccess {
                            credentialField("Client ID", text: $accessClientID, isSecret: false)
                                .accessibilityIdentifier("cfAccessClientIDField")
                            credentialField("Client Secret", text: $accessClientSecret, isSecret: true)
                                .accessibilityIdentifier("cfAccessClientSecretField")
                        }

                        Button(action: connect) {
                            Group {
                                if isConnecting {
                                    ProgressView()
                                } else {
                                    Text("Connect")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                        }
                        .primaryButtonStyle()
                        .controlSize(.large)
                        .disabled(!canConnect)
                        .accessibilityIdentifier("connectButton")
                    }
                }

                Toggle(isOn: $usesCloudflareAccess.animation()) {
                    Label("Cloudflare Access", systemImage: "lock.shield")
                        .font(.subheadline.weight(.medium))
                }
                .tint(Theme.ink.opacity(0.7))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 8)
                .accessibilityHint("Turn on if your server is published through a Cloudflare Tunnel protected by Cloudflare Access.")
                .accessibilityIdentifier("cfAccessToggle")

                VStack(spacing: 12) {
                    Toggle(isOn: $usesCustomHeaders.animation()) {
                        Label("Custom headers", systemImage: "list.bullet.rectangle")
                            .font(.subheadline.weight(.medium))
                    }
                    .tint(Theme.ink.opacity(0.7))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 8)
                    .accessibilityHint("Turn on if a proxy in front of your server needs its own headers, such as an API key.")
                    .accessibilityIdentifier("customHeadersToggle")

                    if usesCustomHeaders {
                        CustomHeadersEditor(headers: $customHeaders)
                            .transition(.blurReplace)
                    }
                }

                // No server yet? The whole app with sample friends, on this iPhone only (M11.3).
                Button {
                    app.startDemo()
                } label: {
                    Label("Try the demo", systemImage: "sparkles")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .foregroundStyle(Theme.ink)
                .accessibilityHint("Explore Frndstr with sample friends and moments. Nothing leaves this iPhone.")
                .accessibilityIdentifier("tryDemoButton")

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(.red.opacity(0.2)), in: .rect(cornerRadius: 16))
                        .foregroundStyle(Theme.ink)
                        .transition(.blurReplace)
                }

                Spacer()

                Text(usesCloudflareAccess
                     ? LocalizedStringKey("Enter your tunnel's address (e.g. frndstr.example.com) and a service token from Cloudflare Zero Trust › Access › Service Auth. Your Access policy needs a Service Auth rule for that token.")
                     : "Enter your server's address, like frndstr.example.com or 100.x.y.z:8080. No need for http:// or https://: Frndstr tries the secure connection first and falls back to plain http, which is fine on your home network or over Tailscale.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink.opacity(0.8))
            }
            .padding(24)
    }

    private var accessToken: CloudflareAccess? {
        usesCloudflareAccess ? CloudflareAccess(clientID: accessClientID, clientSecret: accessClientSecret) : nil
    }

    private var canConnect: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty && !isConnecting
            && (!usesCloudflareAccess || accessToken != nil)
            && (!usesCustomHeaders || headersToSend != nil)
    }

    private var headersToSend: CustomHeaders? {
        usesCustomHeaders ? CustomHeaders(customHeaders) : nil
    }

    private func credentialField(_ title: LocalizedStringKey, text: Binding<String>, isSecret: Bool) -> some View {
        Group {
            if isSecret {
                SecureField(title, text: text, prompt: Text(title).foregroundStyle(Theme.ink.opacity(0.55)))
            } else {
                TextField(title, text: text, prompt: Text(title).foregroundStyle(Theme.ink.opacity(0.55)))
            }
        }
        .textContentType(.none)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .focused($fieldFocused)
        .padding(.horizontal, 20)
        .frame(height: 54)
        .glassEffect(.regular.interactive(), in: .capsule)
        .transition(.blurReplace)
    }

    private func connect() {
        guard canConnect else { return }
        fieldFocused = false
        isConnecting = true
        Task {
            defer { isConnecting = false }
            do {
                try await app.connect(to: address, access: accessToken, headers: headersToSend)
                errorMessage = nil
            } catch {
                withAnimation { errorMessage = error.localizedDescription }
            }
        }
    }
}

#Preview {
    ConnectServerView()
        .environment(AppModel())
}
