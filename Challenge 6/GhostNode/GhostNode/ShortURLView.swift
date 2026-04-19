import SwiftUI
import UIKit

struct ShortURLView: View {
    @State private var longURL = ""
    @State private var shortURL = ""
    @State private var isLoading = false
    @State private var errorMessage = ""
    @State private var didCopy = false
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        Form {
            Section("Long URL") {
                TextField("https://example.com/very/long/url...", text: $longURL, axis: .vertical)
                    .lineLimit(3...6)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isFieldFocused)

                Button {
                    if let clip = UIPasteboard.general.string, !clip.isEmpty {
                        longURL = clip
                        shortURL = ""
                        errorMessage = ""
                        didCopy = false
                    }
                } label: {
                    Label("Paste from Clipboard", systemImage: "clipboard")
                }
            }

            Section {
                Button {
                    isFieldFocused = false
                    Task { await shorten() }
                } label: {
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Shortening…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Label("Shorten URL", systemImage: "link.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(longURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }

            if !shortURL.isEmpty {
                Section("Shortened URL") {
                    Text(shortURL)
                        .textSelection(.enabled)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        UIPasteboard.general.string = shortURL
                        didCopy = true
                    } label: {
                        Label("Copy to Clipboard", systemImage: "doc.on.doc")
                    }

                    if didCopy {
                        Label("Copied!", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.footnote)
                    }
                }
            }

            if !errorMessage.isEmpty {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Short URL Node")
    }

    @MainActor
    private func shorten() async {
        let raw = longURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        isLoading = true
        shortURL = ""
        errorMessage = ""
        didCopy = false

        do {
            let result = try await ShortURLService.shorten(raw)
            shortURL = result
            UIPasteboard.general.string = result
            didCopy = true
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

// MARK: - Service

private enum ShortURLService {
    static func shorten(_ longURL: String) async throws -> String {
        // Encode the URL using only RFC 3986 unreserved characters as the safe set.
        // This mirrors curl's --data-urlencode behaviour, which encodes everything
        // except A-Z, a-z, 0-9, -, ., _, ~.  This ensures that characters that
        // appear in URLs but are special inside a query string — #, &, =, +, :, /
        // — are all percent-encoded so the is.gd server receives the exact URL
        // the user intended rather than a broken query string.
        var unreserved = CharacterSet.alphanumerics
        unreserved.insert(charactersIn: "-._~")

        guard
            let encodedURL = longURL.addingPercentEncoding(withAllowedCharacters: unreserved),
            let requestURL = URL(string: "https://is.gd/create.php?format=simple&url=\(encodedURL)")
        else {
            throw ShortURLError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: requestURL)

        guard let http = response as? HTTPURLResponse else {
            throw ShortURLError.requestFailed
        }

        guard 200 ..< 300 ~= http.statusCode else {
            throw ShortURLError.httpError(http.statusCode)
        }

        let body = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if body.hasPrefix("Error:") {
            throw ShortURLError.apiError(body)
        }

        guard !body.isEmpty else {
            throw ShortURLError.emptyResponse
        }

        return body
    }
}

// MARK: - Errors

private enum ShortURLError: LocalizedError {
    case invalidURL
    case requestFailed
    case httpError(Int)
    case apiError(String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The URL you entered is invalid or could not be encoded."
        case .requestFailed:
            return "Request failed. Check your internet connection."
        case .httpError(let code):
            return "is.gd returned HTTP \(code). The URL may be malformed or unsupported."
        case .apiError(let message):
            return message
        case .emptyResponse:
            return "The service returned an empty response."
        }
    }
}

#Preview {
    NavigationStack {
        ShortURLView()
    }
}
