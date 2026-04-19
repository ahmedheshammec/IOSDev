import SwiftUI
import UIKit

struct VideoNameGenView: View {
    @State private var generatedName = ""
    @State private var copied = false

    var body: some View {
        Form {
            Section("Generator") {
                Button("Generate Video Name") {
                    generateName()
                }
                .buttonStyle(.borderedProminent)
            }

            Section("Result") {
                Text(generatedName.isEmpty ? "Tap generate to create a video name" : generatedName)
                    .textSelection(.enabled)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button("Copy Name") {
                    UIPasteboard.general.string = generatedName
                    copied = true
                }
                .disabled(generatedName.isEmpty)

                if copied {
                    Text("Video name copied to clipboard")
                        .foregroundStyle(.green)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Video Name Gen")
        .onAppear {
            if generatedName.isEmpty {
                generateName()
            }
        }
    }

    private func generateName() {
        generatedName = VideoNameGenerator.generate()
        UIPasteboard.general.string = generatedName
        copied = true
    }
}

enum VideoNameGenerator {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "ddMMyyyyHHmmssSSS"
        return formatter
    }()

    static func generate(date: Date = Date()) -> String {
        "video_\(formatter.string(from: date))"
    }
}

#Preview {
    NavigationStack {
        VideoNameGenView()
    }
}
