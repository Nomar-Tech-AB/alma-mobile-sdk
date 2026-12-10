import AlmaSDK
import SwiftUI

@main
struct ExampleApp: App {
    init() {
        // Values come from Config.xcconfig through Info.plist.
        let info = Bundle.main.infoDictionary ?? [:]
        let baseURL = (info["AlmaBaseURL"] as? String).flatMap(URL.init(string:)) ?? Alma.defaultBaseURL
        Alma.configure(
            publicId: info["AlmaPublicId"] as? String ?? "",
            appKey: info["AlmaAppKey"] as? String ?? "",
            baseURL: baseURL
        )
        // Warm up the chat so it opens instantly.
        DispatchQueue.main.async { Alma.preload() }
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var name = ""
    @State private var email = ""
    @State private var showChat = false

    var body: some View {
        NavigationView {
            Form {
                Section("Signed-in user (optional)") {
                    TextField("Name", text: $name)
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Button("Support") {
                        Alma.setUser(name: name, email: email)
                        showChat = true
                    }
                    Button("Log out (new visitor)", role: .destructive) {
                        name = ""
                        email = ""
                        Alma.clearUser()
                    }
                }
            }
            .navigationTitle("Alma Example")
        }
        .navigationViewStyle(.stack)
        .almaChat(isPresented: $showChat)
        .onAppear {
            // `simctl launch ... --open-chat` opens the chat straight away (handy for checks).
            if ProcessInfo.processInfo.arguments.contains("--open-chat") { showChat = true }
        }
    }
}
