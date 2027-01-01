import SwiftUI

/// CAR-02.
struct ProfileVoiceView: View {
    @State var model: ProfileViewModel
    let changed: () -> Void
    @AppStorage(AppLanguage.key) private var language = ""
    @FocusState private var isEditing: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        SettingsPage(title: "settings.profile", savingFailed: model.savingFailed) {
            SettingsSection(header: "profile.name.header", note: "profile.name.note") { nameRow }
            SettingsSection(header: "profile.address.header", note: "profile.address.note") {
                ForEach(AddressForm.allCases, id: \.self) { form in
                    ChoiceRow(title: "address.\(form.rawValue)", isChosen: model.addressForm == form) { model.choose(form) }.padding(.leading, 16)
                }
            }
            SettingsSection(header: "profile.voice.header", note: "profile.voice.note", lineInset: 68) {
                ForEach(VoiceOption.allCases, id: \.self) { voice in
                    VoiceChoiceRow(voice: voice, isChosen: model.voice == voice, choose: { model.choose(voice) }, listen: { model.preview(voice) })
                }
            }
            SettingsSection(header: "profile.language.header", note: "profile.language.note") {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    ChoiceRow(title: option == .ar ? "العربية" : "English",
                              isChosen: (AppLanguage(rawValue: language) ?? .current) == option) {
                        language = option.rawValue
                    }.padding(.leading, 16)
                }
            }
            SpokenLanguageNote()
        }
        .onChange(of: model.name) { changed() }
        .onChange(of: isEditing) { if !isEditing { model.saveName() } }
        .onDisappear { model.saveName(); model.stopPreview() }
    }

    private var nameRow: some View {
        let stack = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 16))
        return stack {
            Text("profile.name.label").font(.body).foregroundStyle(LoomiColor.textPrimary).accessibilityHidden(true)
            TextField("", text: $model.name)
                .font(.body)
                .foregroundStyle(isEditing ? LoomiColor.textPrimary : LoomiColor.textSecondary)
                .multilineTextAlignment(textSize.isAccessibilitySize ? .leading : .trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isEditing)
                .accessibilityLabel(Text("profile.name.label"))
                .accessibilityIdentifier("profile.name")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .onTapGesture { isEditing = true }
    }
}
