//  SettingsView.swift
//  SubEthaEdit-iOS

import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var hue: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                } header: {
                    Text("Name")
                } footer: {
                    Text("Shown to the people you edit with.")
                }
                Section("Color") {
                    HStack {
                        ForEach(SEEUserHuePalette, id: \.self) { candidate in
                            Button {
                                hue = candidate
                            } label: {
                                Circle()
                                    .fill(Color(UIColor.see_userColor(hue: candidate)))
                                    .frame(width: 30, height: 30)
                                    .overlay {
                                        if candidate == hue {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Color \(Int(candidate))")
                            .accessibilityAddTraits(candidate == hue ? .isSelected : [])
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.myName = name
                        model.myHue = hue
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = model.myName
                hue = model.myHue
            }
        }
    }
}
