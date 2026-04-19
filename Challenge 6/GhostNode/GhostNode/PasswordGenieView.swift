import SwiftUI
import UIKit

struct PasswordGenieView: View {
    @State private var generatedPassword = ""
    @State private var stepCount = 8
    @State private var copied = false

    var body: some View {
        Form {
            Section("Generator") {
                Stepper("Complexity steps: \(stepCount)", value: $stepCount, in: 4...16)

                Button("Generate New Password") {
                    generatedPassword = PasswordGenie.generate(steps: stepCount)
                    copied = false
                }
                .buttonStyle(.borderedProminent)
            }

            Section("Result") {
                Text(generatedPassword.isEmpty ? "Tap generate to create a password" : generatedPassword)
                    .textSelection(.enabled)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button("Copy Password") {
                    UIPasteboard.general.string = generatedPassword
                    copied = true
                }
                .disabled(generatedPassword.isEmpty)

                if copied {
                    Text("Password copied to clipboard")
                        .foregroundStyle(.green)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Password Genie")
        .onAppear {
            if generatedPassword.isEmpty {
                generatedPassword = PasswordGenie.generate(steps: stepCount)
            }
        }
    }
}

enum PasswordGenie {
    private static let words = [
        "Troy", "Hunt", "Alpha", "Charley", "Beta", "Cyber", "Eagle", "Black", "Cyberstorm",
        "Byte", "Hero", "Serpent", "Ghost", "Digital", "Code", "Code", "Binary", "Binary",
        "Ninja", "Viper", "Phoenix"
    ]

    private static let numbers = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
    private static let characters = ["@", "#", "$", "%", "&"]

    static func generate(steps: Int) -> String {
        let startingWord = words.randomElement()?.uppercased() ?? "GHOST"
        var password = "\(startingWord)\(numbers.randomElement() ?? "0")\(characters.randomElement() ?? "@")"

        for _ in 1...(steps - 3) {
            let bucket = Int.random(in: 0...2)
            switch bucket {
            case 0:
                password += words.randomElement() ?? "Ghost"
            case 1:
                password += numbers.randomElement() ?? "0"
            default:
                password += characters.randomElement() ?? "@"
            }
        }

        return password
    }
}

#Preview {
    NavigationStack {
        PasswordGenieView()
    }
}
