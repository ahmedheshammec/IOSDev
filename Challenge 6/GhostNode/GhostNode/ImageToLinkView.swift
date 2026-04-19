import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImageToLinkView: View {
    @State private var photosItem: PhotosPickerItem?
    @State private var isFileImporterPresented = false
    @State private var imageURL = ""
    @State private var isUploading = false
    @State private var errorMessage = ""
    @State private var didCopyLink = false

    var body: some View {
        Form {
            Section("Source") {
                PhotosPicker(selection: $photosItem, matching: .images) {
                    Label("Pick from Photos", systemImage: "photo")
                }

                Button {
                    isFileImporterPresented = true
                } label: {
                    Label("Pick from Files", systemImage: "folder")
                }
            }

            Section("Uploaded Link") {
                Text(imageURL.isEmpty ? "No uploaded image yet" : imageURL)
                    .textSelection(.enabled)
                    .font(.footnote)

                Button("Copy Link") {
                    UIPasteboard.general.string = imageURL
                    didCopyLink = true
                }
                .disabled(imageURL.isEmpty)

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
                        Text("Uploading image...")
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
        .navigationTitle("IMG to Link")
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.image]) { result in
            handleFileSelection(result)
        }
        .onChange(of: photosItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await uploadSelectedPhoto(item: newItem)
            }
        }
    }

    private func handleFileSelection(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            guard let data = readFileData(from: url) else {
                errorMessage = "Could not read the selected image file."
                return
            }
            Task {
                await uploadImage(data: data, filename: url.lastPathComponent)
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

    private func uploadSelectedPhoto(item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "Could not load selected photo data."
                return
            }

            // Normalize PhotosPicker data to JPEG to avoid MIME/format mismatches during upload.
            if let image = UIImage(data: data), let jpegData = image.jpegData(compressionQuality: 0.9) {
                await uploadImage(data: jpegData, filename: "photo.jpg")
            } else {
                await uploadImage(data: data, filename: "photo.jpg")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func uploadImage(data: Data, filename: String) async {
        isUploading = true
        errorMessage = ""
        didCopyLink = false

        do {
            let uploadedURL = try await UploadService.uploadImageToIimg(data: data, filename: filename)
            imageURL = uploadedURL
            UIPasteboard.general.string = uploadedURL
        } catch {
            errorMessage = error.localizedDescription
        }

        isUploading = false
    }
}

private enum UploadService {
    static func uploadImageToIimg(data: Data, filename: String) async throws -> String {
        let endpoint = URL(string: "https://api.iimg.live/upload")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer pk_public_3db6884c9c2c6f089fdfb904", forHTTPHeaderField: "Authorization")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = multipartBody(fieldName: "image", filename: filename, mimeType: mimeType(for: filename), data: data, boundary: boundary)

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UploadError.invalidResponse("No HTTP response from server.")
        }

        let decoded = try JSONDecoder().decode(IimgResponse.self, from: responseData)
        guard 200..<300 ~= httpResponse.statusCode else {
            throw UploadError.requestFailed(decoded.error ?? "Upload failed with status \(httpResponse.statusCode).")
        }
        guard decoded.success == true, let url = decoded.url, !url.isEmpty else {
            throw UploadError.invalidResponse(decoded.error ?? "The upload service returned no URL.")
        }

        return url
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

private struct IimgResponse: Decodable {
    let success: Bool?
    let url: String?
    let error: String?
}

enum UploadError: LocalizedError {
    case requestFailed(String)
    case invalidResponse(String)

    var errorDescription: String? {
        switch self {
        case let .requestFailed(message):
            return message
        case let .invalidResponse(message):
            return message
        }
    }
}

#Preview {
    NavigationStack {
        ImageToLinkView()
    }
}
