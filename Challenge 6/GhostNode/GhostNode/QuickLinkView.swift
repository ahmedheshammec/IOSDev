import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct QuickLinkView: View {
    @State private var isFileImporterPresented = false
    @State private var uploadedLink = ""
    @State private var isUploading = false
    @State private var errorMessage = ""
    @State private var didCopyLink = false

    var body: some View {
        Form {
            Section("Upload") {
                Button {
                    isFileImporterPresented = true
                } label: {
                    Label("Choose File", systemImage: "doc")
                }
            }

            Section("Download Page") {
                Text(uploadedLink.isEmpty ? "No uploaded file yet" : uploadedLink)
                    .textSelection(.enabled)
                    .font(.footnote)

                Button("Copy Link") {
                    UIPasteboard.general.string = uploadedLink
                    didCopyLink = true
                }
                .disabled(uploadedLink.isEmpty)

                if didCopyLink {
                    Text("Copied to Clipboard")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }

            if isUploading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Uploading file...")
                    }
                }
            }

            if !errorMessage.isEmpty {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Quick Link")
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.item]) { result in
            handleFileSelection(result)
        }
    }

    private func handleFileSelection(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            guard let data = readFileData(from: url) else {
                errorMessage = "Could not read the selected file."
                return
            }

            Task {
                await uploadFile(data: data, filename: url.lastPathComponent)
            }
        case let .failure(error):
            errorMessage = error.localizedDescription
        }
    }

    private func readFileData(from url: URL) -> Data? {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            return try Data(contentsOf: url)
        } catch {
            return nil
        }
    }

    @MainActor
    private func uploadFile(data: Data, filename: String) async {
        isUploading = true
        errorMessage = ""
        didCopyLink = false

        do {
            let link = try await QuickLinkUploadService.uploadToGoFile(data: data, filename: filename)
            uploadedLink = link
            UIPasteboard.general.string = link
            didCopyLink = true
        } catch {
            errorMessage = error.localizedDescription
        }

        isUploading = false
    }
}

private enum QuickLinkUploadService {
    static func uploadToGoFile(data: Data, filename: String) async throws -> String {
        let endpoint = URL(string: "https://store1.gofile.io/uploadFile")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = multipartBody(fieldName: "file", filename: filename, mimeType: mimeType(for: filename), data: data, boundary: boundary)

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, 200..<300 ~= httpResponse.statusCode else {
            throw UploadError.requestFailed("Upload failed. Please try again.")
        }

        let decoded = try JSONDecoder().decode(GoFileResponse.self, from: responseData)
        guard decoded.status == "ok", let downloadPage = decoded.data?.downloadPage else {
            throw UploadError.invalidResponse("The server returned an unexpected response.")
        }

        return downloadPage
    }

    private static func multipartBody(fieldName: String, filename: String, mimeType: String, data: Data, boundary: String) -> Data {
        var body = Data()

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        return body
    }

    private static func mimeType(for filename: String) -> String {
        let fileExtension = URL(fileURLWithPath: filename).pathExtension
        if let contentType = UTType(filenameExtension: fileExtension), let mimeType = contentType.preferredMIMEType {
            return mimeType
        }
        return "application/octet-stream"
    }
}

private struct GoFileResponse: Decodable {
    let status: String
    let data: GoFileData?
}

private struct GoFileData: Decodable {
    let downloadPage: String
}

#Preview {
    NavigationStack {
        QuickLinkView()
    }
}
