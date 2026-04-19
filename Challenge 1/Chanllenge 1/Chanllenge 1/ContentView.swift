import SwiftUI

struct ContentView: View {
    var body: some View {
        Color.white
            .ignoresSafeArea()
            .overlay {
                Text("Hello World")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.black)
            }
    }
}

#Preview {
    ContentView()
}
