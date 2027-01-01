import SuisuiCore
import SwiftUI

struct OnboardingWelcomeView: View {
    @ObservedObject var settingsViewModel: AppSettingsViewModel
    private let permissionSnapshotProvider: @Sendable () -> PermissionSnapshot
    private let sampleProjectAction: OnboardingSampleProjectAction?
    private let requestCurrentLocationAuthorization: @MainActor () -> Void
    let onCaptureToSecretary: (String) -> Bool
    let onOpenCalendarSettings: () -> Void
    let onTrySuisui: (OnboardingSampleProjectEnsureResult) -> Void
    let onFinish: () -> Void

    @State private var flow = FirstRunOnboardingFlow()
    @State private var permissionSnapshot: PermissionSnapshot
    @State private var isRefreshingReadiness: Bool = false
    @State private var isCreatingSampleProject = false
    @State private var sampleProjectErrorMessage: String?
    @State private var todayPreferences: OnboardingTodayPreferences
    @State private var firstCaptureTitle = ""
    @State private var firstCaptureErrorMessage: String?
    @State private var todayPreferencesSaveError: String?
    @State private var manualLatitudeText: String
    @State private var manualLongitudeText: String
    @State private var isPersonalizingToday = false
    @Environment(\.openWindow) private var openWindow

    init(
        settingsViewModel: AppSettingsViewModel,
        permissionSnapshot: PermissionSnapshot,
        permissionSnapshotProvider: @escaping @Sendable () -> PermissionSnapshot,
        sampleProjectAction: OnboardingSampleProjectAction? = OnboardingSampleProjectFactory.makeAction(),
        requestCurrentLocationAuthorization: @escaping @MainActor () -> Void = {},
        onCaptureToSecretary: @escaping (String) -> Bool = { _ in false },
        onOpenCalendarSettings: @escaping () -> Void = {},
        onTrySuisui: @escaping (OnboardingSampleProjectEnsureResult) -> Void,
        onFinish: @escaping () -> Void
    ) {
        self.settingsViewModel = settingsViewModel
        self.permissionSnapshotProvider = permissionSnapshotProvider
        self.sampleProjectAction = sampleProjectAction
        self.requestCurrentLocationAuthorization = requestCurrentLocationAuthorization
        self.onCaptureToSecretary = onCaptureToSecretary
        self.onOpenCalendarSettings = onOpenCalendarSettings
        self.onTrySuisui = onTrySuisui
        self.onFinish = onFinish
        _permissionSnapshot = State(initialValue: permissionSnapshot)
        _todayPreferences = State(initialValue: OnboardingTodayPreferences(settings: settingsViewModel.settings))
        if case let .manual(_, latitude, longitude) = settingsViewModel.settings.weatherLocationPreference {
            _manualLatitudeText = State(initialValue: String(latitude))
            _manualLongitudeText = State(initialValue: String(longitude))
        } else {
            _manualLatitudeText = State(initialValue: "35.681236")
            _manualLongitudeText = State(initialValue: "139.767125")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, SuisuiSpacing.xl)
                .padding(.vertical, SuisuiSpacing.lg)

            Divider()

            footer
                .padding(.horizontal, SuisuiSpacing.xl)
                .padding(.vertical, SuisuiSpacing.md)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 460, idealHeight: 500)
        .background(SuisuiSurface.canvas)
        .accessibilityIdentifier("onboarding-welcome")
    }

    @ViewBuilder
    private var stepContent: some View {
        switch flow.step {
        case .welcome:
            // With the first-capture card and the Today form, this step is taller
            // than the space above the footer at the 520×460 pt minimum window.
            // Only this step scrolls, so the footer stays put. The minimum height
            // keeps the centred layout when the window is tall enough.
            GeometryReader { proxy in
                ScrollView(.vertical) {
                    welcomeStep
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
            }
        case .aiProvider:
            aiProviderStep
        case .finish:
            finishStep
        }
    }

    /// One question first. Name, working hours and weather stay folded so a new
    /// user can start without reading a form.
    private var welcomeStep: some View {
        onboardingStep(
            systemImage: "waveform.badge.mic",
            title: "Welcome to Suisui"
        ) {
            Text("Talk to Suisui. Review the draft, then move your work forward.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            firstCaptureSection

            if let sampleProjectErrorMessage {
                Text(verbatim: sampleProjectErrorMessage)
                    .font(.body)
                    .foregroundStyle(SuisuiTone.danger.color)
                    .accessibilityIdentifier("onboarding-create-sample-error")
            }

            if todayPreferences.shouldAsk {
                todayPreferencesSection
            }
        }
    }

    private var hasFirstCapture: Bool {
        !firstCaptureTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var firstCaptureSection: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("Start with one request")
                .font(.title3.weight(.semibold))
            Text("Tell Secretary one thing to handle. You review before anything changes.")
                .font(.body)
                .foregroundStyle(.secondary)
            TextField("What should Suisui remember?", text: $firstCaptureTitle)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .accessibilityIdentifier("onboarding-first-capture-input")
            Button("Open as Draft in Secretary", action: sendFirstCaptureToSecretary)
                .onboardingAction(isMain: hasFirstCapture)
                .disabled(!hasFirstCapture)
                .accessibilityIdentifier("onboarding-first-capture-send")
                .accessibilityHint("Opens Secretary with this text as a draft. Nothing is sent until you choose Send for review.")
            if let firstCaptureErrorMessage {
                Text(verbatim: firstCaptureErrorMessage)
                    .font(.body)
                    .foregroundStyle(SuisuiTone.danger.color)
                    .accessibilityIdentifier("onboarding-first-capture-error")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityIdentifier("onboarding-first-capture")
    }

    private var todayPreferencesSection: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            Button {
                isPersonalizingToday.toggle()
            } label: {
                HStack(spacing: SuisuiSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Make Today yours")
                            .font(.title3.weight(.semibold))
                        Text("You can change these later in Settings.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: SuisuiSpacing.sm)
                    Image(systemName: isPersonalizingToday ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(localizedDisplay(isPersonalizingToday ? "Expanded" : "Collapsed"))
            .accessibilityIdentifier("onboarding-today-preferences-toggle")

            if isPersonalizingToday {
                todayPreferencesForm
            }

            if let todayPreferencesSaveError {
                Text(todayPreferencesSaveError)
                    .font(.body)
                    .foregroundStyle(SuisuiTone.danger.color)
                    .accessibilityIdentifier("onboarding-today-preferences-error")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityIdentifier("onboarding-today-preferences")
    }

    private var todayPreferencesForm: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            TextField("What should Suisui call you?", text: $todayPreferences.displayName)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("onboarding-profile-display-name")
            Picker("Daily capacity", selection: $todayPreferences.dailyWorkCapacityMinutes) {
                ForEach(
                    Array(stride(
                        from: AppSettings.minimumDailyWorkCapacityMinutes,
                        through: AppSettings.maximumDailyWorkCapacityMinutes,
                        by: AppSettings.dailyWorkCapacityStepMinutes
                    )),
                    id: \.self
                ) { minutes in
                    Text(localizedDurationMinutes(minutes)).tag(minutes)
                }
            }
            .accessibilityIdentifier("onboarding-daily-work-capacity")
            Picker("Weather location", selection: weatherLocationModeBinding) {
                Text("Not now").tag("unset")
                Text("Use current location").tag("current")
                Text("Choose a city").tag("manual")
            }
            .accessibilityIdentifier("onboarding-weather-location")
            if weatherLocationMode == "manual" {
                TextField("City name", text: manualCityLabelBinding)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("onboarding-weather-city")
                HStack(spacing: SuisuiSpacing.sm) {
                    TextField("Latitude", text: manualLatitudeBinding)
                        .textFieldStyle(.roundedBorder)
                    TextField("Longitude", text: manualLongitudeBinding)
                        .textFieldStyle(.roundedBorder)
                }
                .accessibilityIdentifier("onboarding-weather-coordinates")
            }
            Text("Weather uses your choice only while showing Today and does not keep a location history.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var aiProviderStep: some View {
        onboardingStep(
            systemImage: "brain",
            title: "Set up your AI"
        ) {
            Text("Suisui plans with the AI provider you choose. Add an API key in Settings, or pick a local model that needs no key.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            if let row = selectedProviderRow {
                VStack(spacing: SuisuiSpacing.xs) {
                    Text(localizedDisplay("Selected provider: %@", row.provider.displayName))
                        .font(.title3.weight(.semibold))
                    Text(localizedSettingsDisplay(row.statusLabel))
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .soloCard()
                .accessibilityIdentifier("onboarding-provider-status")
            }

            Button {
                ProjectBoardSceneCoordinator.shared.openInActiveSceneOrRequestNew(route: .settings) {
                    openWindow(id: "project-board")
                }
            } label: {
                Label("Open Settings", systemImage: "gearshape")
            }
            .buttonStyle(.suisuiSecondary)
            .accessibilityIdentifier("onboarding-open-settings")
            .accessibilityHint("Opens Settings to choose an AI provider and store its API key in Keychain.")
        }
    }

    private var finishStep: some View {
        onboardingStep(
            systemImage: displayedPlanningState.isReady ? "checkmark.circle" : "exclamationmark.circle",
            title: displayedPlanningState.isReady ? "You're ready" : "Setup needs attention"
        ) {
            Text(
                displayedPlanningState.isReady
                    ? "Try saying: \"Plan a release checklist due next Friday.\" Review the plan, then approve it."
                    : "Suisui can open now, but planning is not ready yet. Review the required item below or finish setup later from Settings."
            )
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            readinessList

            Button("Review Calendar (Optional)", action: openCalendarSettings)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("onboarding-open-calendar-settings")
                .accessibilityHint("Opens Settings to review optional Calendar access.")
        }
    }

    private var readinessSnapshot: OnboardingReadinessSnapshot {
        settingsViewModel.onboardingReadinessSnapshot(permissionSnapshot: permissionSnapshot)
    }

    /// While a refresh is in flight, force the displayed planning state to
    /// `.checking` so the sheet never shows a stale "ready" answer before the
    /// Keychain / endpoint / permission reads actually finish.
    private var displayedPlanningState: OnboardingReadinessState {
        if isRefreshingReadiness { return .checking }
        return readinessSnapshot.planningState
    }

    private var readinessList: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            ForEach(Array(readinessSnapshot.items.prefix(1))) { item in
                HStack(alignment: .top, spacing: SuisuiSpacing.sm) {
                    Image(systemName: readinessSystemImage(for: item.state))
                        .foregroundStyle(readinessColor(for: item.state))
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: SuisuiSpacing.xs) {
                            Text(localizedSettingsDisplay(item.title))
                                .font(.body.weight(.medium))
                            Text(localizedSettingsDisplay(item.requirement == .required ? "Required" : "Optional"))
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        Text(readinessLabel(for: item.state))
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("onboarding-readiness-\(item.id)")
            }

            Button("Refresh readiness") {
                Task { @MainActor in
                    await refreshReadinessAsync()
                }
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("onboarding-refresh-readiness")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityIdentifier("onboarding-readiness-list")
    }

    private func readinessSystemImage(for state: OnboardingReadinessState) -> String {
        switch state {
        case .ready:
            "checkmark.circle.fill"
        case .needsAction:
            "exclamationmark.triangle.fill"
        case .unavailable:
            "xmark.octagon.fill"
        case .unknown, .checking:
            "circle.dashed"
        }
    }

    private func readinessColor(for state: OnboardingReadinessState) -> Color {
        switch state {
        case .ready:
            SuisuiTone.positive.color
        case .needsAction:
            SuisuiTone.attention.color
        case .unavailable:
            SuisuiTone.danger.color
        case .unknown, .checking:
            .secondary
        }
    }

    private func readinessLabel(for state: OnboardingReadinessState) -> String {
        switch state {
        case .ready:
            localizedSettingsDisplay("Ready")
        case .checking:
            localizedSettingsDisplay("Checking…")
        case .unknown:
            localizedSettingsDisplay("Status unknown")
        case let .needsAction(reason):
            localizedDisplay("Action needed: %@", localizedSettingsDisplay(reason))
        case let .unavailable(reason):
            localizedDisplay("Unavailable: %@", localizedSettingsDisplay(reason))
        }
    }

    @MainActor
    private func refreshReadinessAsync() async {
        isRefreshingReadiness = true
        defer { isRefreshingReadiness = false }

        // Provider Keychain reads block on TCC/semaphore calls; resolve them
        // off MainActor before we touch the published state.
        let resolvedSnapshot: PermissionSnapshot = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: permissionSnapshotProvider())
            }
        }

        await settingsViewModel.refreshProviderReadiness()

        permissionSnapshot = resolvedSnapshot
    }

    private func onboardingStep(
        systemImage: String,
        title: LocalizedStringKey,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(spacing: SuisuiSpacing.lg) {
            Spacer(minLength: 0)
            Image(systemName: systemImage)
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(SuisuiBrand.soloBlue)
                .accessibilityHidden(true)
            Text(title)
                .font(.title.weight(.semibold))
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            // The last step already closes setup with its main button.
            if !flow.isLastStep {
                Button("Skip Setup") {
                    completeOnboarding()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("onboarding-skip")
                .accessibilityHint("Closes setup. You can configure everything later in Settings.")
            }

            Spacer()

            if flow.step == .welcome {
                Button("Set up AI first") {
                    saveTodayPreferencesThen {
                        flow.advance()
                        Task { @MainActor in
                            await refreshReadinessAsync()
                        }
                    }
                }
                .buttonStyle(.suisuiSecondary)
                .accessibilityIdentifier("onboarding-set-up-ai")

                Button("Try Suisui now") {
                    saveTodayPreferencesThen(createSampleProject)
                }
                .onboardingAction(isMain: !hasFirstCapture)
                .disabled(isCreatingSampleProject || sampleProjectAction == nil)
                .accessibilityIdentifier("onboarding-try-suisui")
                .accessibilityHint("Creates or reuses Learn Suisui, opens Today, and selects the first lesson.")
            } else {
                Button("Back") {
                    flow.goBack()
                }
                .buttonStyle(.suisuiSecondary)
                .accessibilityIdentifier("onboarding-back")

                if flow.isLastStep {
                    Button(displayedPlanningState.isReady ? "Open Secretary" : "Finish Setup Later") {
                        let opensSecretary = displayedPlanningState.isReady
                        completeOnboarding()
                        if opensSecretary {
                            ProjectBoardSceneCoordinator.shared.openInActiveSceneOrRequestNew(route: .voiceCommand) {
                                openWindow(id: "project-board")
                            }
                        }
                    }
                    .onboardingAction(isMain: true)
                    .accessibilityIdentifier("onboarding-open-secretary")
                    .accessibilityHint(
                        displayedPlanningState.isReady
                            ? "Finishes setup and opens Secretary."
                            : "Closes setup. You can run setup again from Settings."
                    )
                } else {
                    Button("Continue") {
                        flow.advance()
                    }
                    .onboardingAction(isMain: true)
                    .accessibilityIdentifier("onboarding-continue")
                }
            }
        }
    }

    private var selectedProviderRow: AIProviderReadinessRow? {
        settingsViewModel.providerReadinessRows.first(where: { $0.isSelected })
    }

    private var weatherLocationMode: String {
        switch todayPreferences.weatherLocationPreference {
        case .unset: "unset"
        case .currentLocation: "current"
        case .manual: "manual"
        }
    }

    private var weatherLocationModeBinding: Binding<String> {
        Binding(
            get: { weatherLocationMode },
            set: { mode in
                switch mode {
                case "current":
                    todayPreferences.weatherLocationPreference = .currentLocation
                    requestCurrentLocationAuthorization()
                case "manual":
                    let current = manualCoordinateValues
                    todayPreferences.weatherLocationPreference = .manual(
                        cityLabel: current.label,
                        latitude: current.latitude,
                        longitude: current.longitude
                    ).normalized
                default:
                    todayPreferences.weatherLocationPreference = .unset
                }
            }
        )
    }

    private var manualCoordinateValues: (label: String, latitude: Double, longitude: Double) {
        if case let .manual(label, latitude, longitude) = todayPreferences.weatherLocationPreference {
            return (label, latitude, longitude)
        }
        return ("Tokyo", 35.681236, 139.767125)
    }

    private var manualCityLabelBinding: Binding<String> {
        Binding(
            get: { manualCoordinateValues.label },
            set: { updateManualPreference(label: $0, latitude: manualCoordinateValues.latitude, longitude: manualCoordinateValues.longitude) }
        )
    }

    private var manualLatitudeBinding: Binding<String> {
        Binding(
            get: { manualLatitudeText },
            set: {
                manualLatitudeText = $0
                guard let latitude = Double($0) else { return }
                updateManualPreference(label: manualCoordinateValues.label, latitude: latitude, longitude: manualCoordinateValues.longitude)
            }
        )
    }

    private var manualLongitudeBinding: Binding<String> {
        Binding(
            get: { manualLongitudeText },
            set: {
                manualLongitudeText = $0
                guard let longitude = Double($0) else { return }
                updateManualPreference(label: manualCoordinateValues.label, latitude: manualCoordinateValues.latitude, longitude: longitude)
            }
        )
    }

    private func updateManualPreference(label: String, latitude: Double, longitude: Double) {
        todayPreferences.weatherLocationPreference = .manual(
            cityLabel: label,
            latitude: latitude,
            longitude: longitude
        )
    }

    private func createSampleProject() {
        guard let sampleProjectAction, !isCreatingSampleProject else {
            return
        }
        isCreatingSampleProject = true
        defer { isCreatingSampleProject = false }
        do {
            let outcome = try sampleProjectAction.run()
            sampleProjectErrorMessage = nil
            onTrySuisui(outcome)
        } catch {
            sampleProjectErrorMessage = localizedDisplay("Could not create the sample project.")
        }
    }

    private func saveTodayPreferencesThen(_ action: () -> Void) {
        guard todayPreferences.shouldAsk else {
            action()
            return
        }
        guard settingsViewModel.saveOnboardingTodayPreferences(todayPreferences) else {
            todayPreferencesSaveError = localizedDisplay("Could not save your Today preferences.")
            return
        }
        todayPreferencesSaveError = nil
        action()
    }

    private func sendFirstCaptureToSecretary() {
        let title = firstCaptureTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return
        }
        saveTodayPreferencesThen {
            guard onCaptureToSecretary(title) else {
                firstCaptureErrorMessage = localizedDisplay("Couldn't open this in Secretary. Try again.")
                return
            }
            firstCaptureErrorMessage = nil
            completeOnboarding()
        }
    }

    private func openCalendarSettings() {
        completeOnboarding()
        onOpenCalendarSettings()
    }

    private func completeOnboarding() {
        onFinish()
    }
}

private extension View {
    /// Each step has one main button, and Return always presses that one.
    @ViewBuilder
    func onboardingAction(isMain: Bool) -> some View {
        if isMain {
            buttonStyle(.suisuiPrimary).keyboardShortcut(.defaultAction)
        } else {
            buttonStyle(.suisuiSecondary)
        }
    }
}
