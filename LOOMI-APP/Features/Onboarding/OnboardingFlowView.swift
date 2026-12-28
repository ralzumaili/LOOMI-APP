import SwiftUI

/// The start of setup, then ONB-02 to ONB-06. ONB-01 is the first page of the introduction.
struct OnboardingFlowView: View {
    @State var model: OnboardingViewModel

    var body: some View {
        NavigationStack(path: $model.path) {
            PicturePage(imageAsset: "loomi_waving", imageLabel: "a11y.loomi.waving", title: "onboarding.start.title", text: "onboarding.start.text",
                        button: "onboarding.start.button", buttonID: "setup.start", action: model.start)
                .loomiCanvas()
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: OnboardingRoute.self) { route in
                    page(route)
                        .toolbarVisibility(.hidden, for: .navigationBar)
                        .navigationBarBackButtonHidden()
                }
        }
        .alert("report.error.note", isPresented: $model.savingFailed) { Button("common.try_again") {} }
    }

    @ViewBuilder private func page(_ route: OnboardingRoute) -> some View {
        switch route {
        case .name: NamePage(model: model)
        case .address: AddressPage(model: model)
        case .voice: VoicePage(model: model)
        case .createPIN:
            SetupPage(route: route, model: model) {
                PINEntryView(title: "onboarding.pin.create.title", message: L10n.string("onboarding.pin.create.note"),
                             helper: "onboarding.pin.create.helper", count: model.firstPIN.count) { model.press($0, on: route) }
            }
        case .confirmPIN:
            SetupPage(route: route, model: model) {
                PINEntryView(title: "onboarding.pin.confirm.title", message: L10n.string(model.pinsDiffer ? "pin.mismatch" : "onboarding.pin.confirm.note"),
                             isError: model.pinsDiffer, isBusy: model.isSaving, count: model.secondPIN.count) { model.press($0, on: route) }
            }
            .task(id: model.secondPIN) { await model.secondPINChanged() }
        }
    }
}

/// Back, progress, title, content, and Next where the page has it.
private struct SetupPage<Content: View>: View {
    let route: OnboardingRoute
    @Bindable var model: OnboardingViewModel
    var title: LocalizedStringKey?
    @ViewBuilder let content: Content
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let title {
                    Text(title)
                        .font(.largeTitle.bold())
                        .foregroundStyle(LoomiColor.textPrimary)
                        .padding(.horizontal, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { if title != nil { next } }
        .loomiCanvas()
    }

    private var header: some View {
        HStack {
            RoundIconButton(systemImage: "chevron.backward", label: "a11y.back", size: isPad ? 48 : 44, action: model.back)
            Spacer()
        }
        .overlay {
            Text(L10n.string("onboarding.progress", route.rawValue, OnboardingRoute.allCases.count))
                .font(.subheadline)
                .foregroundStyle(LoomiColor.textSecondary)
        }
        .padding(.horizontal, isPad ? 32 : 16)
        .padding(.vertical, 4)
        .background(LoomiColor.canvas)
    }

    private var next: some View {
        Button("common.next") { model.next(from: route) }
            .buttonStyle(LoomiPrimaryButtonStyle())
            .disabled(!model.canContinue(from: route))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("setup.next")
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(LoomiColor.canvas)
    }
}

private struct NamePage: View {
    @Bindable var model: OnboardingViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        SetupPage(route: .name, model: model, title: "onboarding.name.title") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("", text: $model.name, prompt: Text("onboarding.name.placeholder").foregroundStyle(LoomiColor.textSecondary))
                    .font(.title3)
                    .foregroundStyle(LoomiColor.textPrimary)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($isFocused)
                    .onSubmit { model.next(from: .name) }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
                    .accessibilityLabel(Text("onboarding.name.placeholder"))
                    .accessibilityIdentifier("setup.name")
                SectionNote("onboarding.name.note")
            }
        }
        .onAppear { isFocused = true }
    }
}

private struct AddressPage: View {
    @Bindable var model: OnboardingViewModel
    var body: some View {
        SetupPage(route: .address, model: model, title: "onboarding.address.title") {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    ForEach(AddressForm.allCases, id: \.self) { form in
                        ChoiceRow(title: "address.\(form.rawValue)", subtitle: "onboarding.address.example.\(form.rawValue)",
                                  isChosen: model.addressForm == form, minHeight: 68) { model.addressForm = form }
                            .padding(.leading, 16)
                        if form != AddressForm.allCases.last { RowLine().padding(.leading, 16) }
                    }
                }
                .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
                SectionNote("onboarding.address.note")
            }
        }
    }
}

private struct VoicePage: View {
    @Bindable var model: OnboardingViewModel
    var body: some View {
        SetupPage(route: .voice, model: model, title: "onboarding.voice.title") {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    ForEach(VoiceOption.allCases, id: \.self) { voice in
                        VoiceChoiceRow(voice: voice, isChosen: model.voice == voice, choose: { model.choose(voice) }, listen: { model.preview(voice) })
                        if voice != VoiceOption.allCases.last { RowLine().padding(.leading, 68) }
                    }
                }
                .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
                SectionNote("onboarding.voice.note")
                SpokenLanguageNote()
            }
        }
    }
}
