import SwiftUI

struct SignInView: View {
    @Environment(CircleStore.self) private var store
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                } header: {
                    Text("10 mobile devs. One update a week. 2 real replies, guaranteed.")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .textCase(nil)
                }
                if !codeSent {
                    Section("Email") {
                        TextField("you@example.com", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Send code") {
                            Task {
                                working = true
                                codeSent = await store.sendCode(to: trimmedEmail)
                                working = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(working || !trimmedEmail.contains("@"))
                    }
                } else {
                    Section {
                        TextField("6-digit code", text: $code)
                            .textContentType(.oneTimeCode)
                            .keyboardType(.numberPad)
                        Button("Sign in") {
                            Task {
                                working = true
                                _ = await store.verify(email: trimmedEmail, code: code)
                                working = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(working || code.count != 6)
                        Button("Use a different email") {
                            codeSent = false
                            code = ""
                        }
                    } header: {
                        Text("Code")
                    } footer: {
                        Text("We sent a code to \(trimmedEmail).")
                    }
                }
            }
            .navigationTitle("Shipweek")
        }
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespaces).lowercased() }
}
