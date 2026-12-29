//
//  HapticsTabController.swift
//  Mac Mouse Fix
//
//  Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
//  Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
//

import Cocoa
import ReactiveSwift
import ReactiveCocoa

class HapticsTabController: NSViewController {

    /// Config

    var hapticsEnabled = ConfigValue<Bool>(configPath: "Haptics.enabled")
    var intensity = ConfigValue<Int>(configPath: "Haptics.intensity")
    var waveform = ConfigValue<Int>(configPath: "Haptics.waveform")

    var spacesHaptics = ConfigValue<Bool>(configPath: "Haptics.gestures.spaces")
    var missionControlHaptics = ConfigValue<Bool>(configPath: "Haptics.gestures.missionControl")
    var twoFingerSwipeHaptics = ConfigValue<Bool>(configPath: "Haptics.gestures.twoFingerSwipe")
    var fakeDragHaptics = ConfigValue<Bool>(configPath: "Haptics.gestures.fakeDrag")

    var spacesWaveform = ConfigValue<Int>(configPath: "Haptics.gestureWaveforms.spaces")
    var missionControlWaveform = ConfigValue<Int>(configPath: "Haptics.gestureWaveforms.missionControl")
    var twoFingerSwipeWaveform = ConfigValue<Int>(configPath: "Haptics.gestureWaveforms.twoFingerSwipe")
    var fakeDragWaveform = ConfigValue<Int>(configPath: "Haptics.gestureWaveforms.fakeDrag")

    /// Views

    let masterStack = NSStackView()
    let enabledLabel = NSTextField(labelWithString: "")
    let enabledToggle = NSSwitch()
    let enabledHint = CoolNSTextField(hintWithString: "")
    let intensityLabel = NSTextField(labelWithString: "")
    let intensitySlider = NSSlider(value: 50, minValue: 0, maxValue: 100, target: nil, action: nil)
    let intensityValue = NSTextField(labelWithString: "50")
    let waveformLabel = NSTextField(labelWithString: "")
    let waveformPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let spacesToggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let missionControlToggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let twoFingerSwipeToggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let fakeDragToggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let spacesWaveformPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let missionControlWaveformPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let twoFingerSwipeWaveformPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let fakeDragWaveformPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let supportHint = CoolNSTextField(hintWithString: "")

    override func viewDidLoad() {
        super.viewDidLoad()

        buildUserInterface()

        /// Use the storyboard root view, like the other tabs. The tab controller owns its frame.
        let rootView = self.view
        rootView.addSubview(masterStack)
        NSLayoutConstraint.activate([
            masterStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 30),
            rootView.trailingAnchor.constraint(equalTo: masterStack.trailingAnchor, constant: 30),
            masterStack.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 20),
            rootView.bottomAnchor.constraint(equalTo: masterStack.bottomAnchor, constant: 20),
        ])

        applyHardcodedTabWidth("haptics", self, widthControllingTextFields: [enabledHint, supportHint])

        setUpBindings()
    }

    // MARK: UI construction

    private func buildUserInterface() {

        /// Master layout

        masterStack.orientation = .vertical
        masterStack.alignment = .leading
        masterStack.distribution = .fill
        masterStack.spacing = 20
        masterStack.detachesHiddenViews = true
        masterStack.translatesAutoresizingMaskIntoConstraints = false

        /// Match the priorities used by the storyboard master stacks.
        masterStack.setContentHuggingPriority(.required, for: .horizontal)
        masterStack.setContentHuggingPriority(.required, for: .vertical)
        masterStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        masterStack.setContentCompressionResistancePriority(.required, for: .vertical)

        /// Enable section

        enabledLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        enabledLabel.stringValue = MFLocalizedString("haptics-enabled.label", comment: "Title for the haptic feedback switch")
        enabledToggle.setAccessibilityIdentifier("axHapticsToggle")

        let enabledRow = NSStackView(views: [enabledLabel, makeSpacer(), enabledToggle])
        enabledRow.orientation = .horizontal
        enabledRow.alignment = .centerY

        enabledHint.stringValue = MFLocalizedString("haptics-enabled-hint", comment: "Explains that haptic feedback stays off until the switch above is turned on")
        enabledHint.cell?.wraps = true
        enabledHint.lineBreakMode = .byWordWrapping

        /// Intensity section

        intensityLabel.stringValue = MFLocalizedString("haptics-intensity.label", comment: "Title for the haptic feedback strength slider")
        intensityLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        intensitySlider.isContinuous = true
        intensitySlider.numberOfTickMarks = 5
        intensitySlider.minValue = 0
        intensitySlider.maxValue = 100
        intensitySlider.allowsTickMarkValuesOnly = false
        /// NSSlider has no intrinsic width when created programmatically; without an explicit width it
        /// collapses to 0pt at the right edge of the row. Keep a preferred width that can shrink for
        /// longer localized labels.
        intensitySlider.setContentHuggingPriority(.init(1), for: .horizontal)
        intensitySlider.setContentCompressionResistancePriority(.init(750), for: .horizontal)
        let sliderWidth = intensitySlider.widthAnchor.constraint(equalToConstant: 160)
        sliderWidth.priority = .init(750)
        sliderWidth.isActive = true
        intensityValue.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        intensityValue.textColor = .secondaryLabelColor
        intensityValue.setContentHuggingPriority(.required, for: .horizontal)
        intensityValue.setContentCompressionResistancePriority(.required, for: .horizontal)

        let intensityRow = NSStackView(views: [intensityLabel, makeSpacer(), intensitySlider, intensityValue])
        intensityRow.orientation = .horizontal
        intensityRow.alignment = .centerY

        /// Waveform section

        waveformLabel.stringValue = MFLocalizedString("haptics-waveform.label", comment: "Title for the haptic feedback waveform popup")
        fillWaveformMenu()

        let waveformRow = NSStackView(views: [waveformLabel, makeSpacer(), waveformPicker])
        waveformRow.orientation = .horizontal
        waveformRow.alignment = .centerY

        /// Gesture section

        let gesturesTitle = NSTextField(labelWithString: MFLocalizedString("haptics-gestures.label", comment: "Title for the section that selects which gestures trigger haptic feedback"))
        gesturesTitle.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)

        spacesToggle.title = MFLocalizedString("haptics-gesture.spaces", comment: "Checkbox for haptic feedback after switching Spaces")
        missionControlToggle.title = MFLocalizedString("haptics-gesture.missionControl", comment: "Checkbox for haptic feedback after opening Mission Control")
        twoFingerSwipeToggle.title = MFLocalizedString("haptics-gesture.twoFingerSwipe", comment: "Checkbox for haptic feedback after Scroll & Navigate gestures")
        fakeDragToggle.title = MFLocalizedString("haptics-gesture.fakeDrag", comment: "Checkbox for haptic feedback after Click & Drag gestures")

        let gesturePickers = [spacesWaveformPicker, missionControlWaveformPicker, twoFingerSwipeWaveformPicker, fakeDragWaveformPicker]
        for picker in gesturePickers {
            configureGestureWaveformPicker(picker)
        }

        let gestureRows = [
            makeGestureRow(toggle: spacesToggle, picker: spacesWaveformPicker),
            makeGestureRow(toggle: missionControlToggle, picker: missionControlWaveformPicker),
            makeGestureRow(toggle: twoFingerSwipeToggle, picker: twoFingerSwipeWaveformPicker),
            makeGestureRow(toggle: fakeDragToggle, picker: fakeDragWaveformPicker),
        ]
        let gestureStack = NSStackView(views: gestureRows)
        gestureStack.orientation = .vertical
        gestureStack.alignment = .leading
        gestureStack.spacing = 4
        for row in gestureRows {
            row.widthAnchor.constraint(equalTo: gestureStack.widthAnchor).isActive = true
        }

        /// Hint

        supportHint.stringValue = MFLocalizedString("haptics-support-hint", comment: "Explains that haptic feedback needs a supported mouse and that unsupported waveforms are replaced")
        supportHint.cell?.wraps = true
        supportHint.lineBreakMode = .byWordWrapping

        masterStack.addArrangedSubview(enabledRow)
        masterStack.addArrangedSubview(enabledHint)
        masterStack.addArrangedSubview(gesturesTitle)
        masterStack.addArrangedSubview(gestureStack)
        masterStack.addArrangedSubview(intensityRow)
        masterStack.addArrangedSubview(waveformRow)
        masterStack.addArrangedSubview(supportHint)

        /// Fill the width of the tab so rows and wrapping hints use the full content width, while
        /// the checkbox stack keeps its own leading alignment inside that width.
        for view in masterStack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: masterStack.widthAnchor).isActive = true
        }

        for row in [enabledRow, intensityRow, waveformRow, gesturesTitle] {
            row.setContentHuggingPriority(.required, for: .vertical)
            row.setContentCompressionResistancePriority(.required, for: .vertical)
        }

        gestureStack.setContentHuggingPriority(.required, for: .vertical)
        gestureStack.setContentCompressionResistancePriority(.required, for: .vertical)

        masterStack.setCustomSpacing(4, after: enabledRow)
        masterStack.setCustomSpacing(14, after: enabledHint)
        masterStack.setCustomSpacing(6, after: gesturesTitle)
        masterStack.setCustomSpacing(14, after: gestureStack)
        masterStack.setCustomSpacing(14, after: intensityRow)
        masterStack.setCustomSpacing(4, after: waveformRow)
    }

    private func makeSpacer() -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return spacer
    }

    /// Keep this in sync with `MFHapticsWaveform` in `HIDPPProtocol.h`.
    ///     The feel descriptions come from the community waveform catalog and are documented in
    ///     `Haptics.md`; they are not verified by us on real hardware.
    private let waveformEntries: [(Int, String)] = [
        (0x00, "haptics-waveform.sharpStateChange"),
        (0x01, "haptics-waveform.dampStateChange"),
        (0x02, "haptics-waveform.sharpCollision"),
        (0x03, "haptics-waveform.dampCollision"),
        (0x04, "haptics-waveform.subtleCollision"),
        (0x05, "haptics-waveform.happyAlert"),
        (0x06, "haptics-waveform.angryAlert"),
        (0x07, "haptics-waveform.completed"),
        (0x08, "haptics-waveform.square"),
        (0x09, "haptics-waveform.wave"),
        (0x0A, "haptics-waveform.firework"),
        (0x0B, "haptics-waveform.mad"),
        (0x0C, "haptics-waveform.knock"),
        (0x0D, "haptics-waveform.jingle"),
        (0x0E, "haptics-waveform.ringing"),
        (0x1B, "haptics-waveform.whisperCollision"),
    ]

    private func addWaveformItems(to picker: NSPopUpButton) {
        for (waveformID, key) in waveformEntries {
            let title = MFLocalizedString(key, comment: "Name of a haptic waveform from the HID++ community catalog")
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.tag = waveformID
            picker.menu?.addItem(item)
        }
    }

    private func fillWaveformMenu() {
        waveformPicker.removeAllItems()
        addWaveformItems(to: waveformPicker)
    }

    private func configureGestureWaveformPicker(_ picker: NSPopUpButton) {
        picker.controlSize = .small
        picker.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let defaultItem = NSMenuItem(title: MFLocalizedString("haptics-waveform.useDefault", comment: "Dropdown option that makes a gesture use the global waveform"), action: nil, keyEquivalent: "")
        defaultItem.tag = -1
        picker.menu?.addItem(defaultItem)
        addWaveformItems(to: picker)
        picker.selectItem(withTag: -1)
        picker.widthAnchor.constraint(equalToConstant: 120).isActive = true
        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func makeGestureRow(toggle: NSButton, picker: NSPopUpButton) -> NSStackView {
        toggle.setContentCompressionResistancePriority(.init(750), for: .horizontal)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [toggle, makeSpacer(), picker])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    // MARK: Bindings

    private func setUpBindings() {

        /// Two-way bindings

        hapticsEnabled <~ enabledToggle.reactive.boolValues
        enabledToggle.reactive.boolValue <~ hapticsEnabled.producer

        intensity <~ intensitySlider.reactive.doubleValues.map { Int(round($0)) }
        intensitySlider.reactive.doubleValue <~ intensity.producer.map { Double($0) }

        intensityValue.reactive.stringValue <~ intensity.producer.map { String($0) }

        waveform <~ waveformPicker.reactive.selectedTags
        waveformPicker.reactive.selectedTag <~ waveform.producer

        spacesHaptics <~ spacesToggle.reactive.boolValues
        spacesToggle.reactive.boolValue <~ spacesHaptics.producer
        spacesWaveform <~ spacesWaveformPicker.reactive.selectedTags
        spacesWaveformPicker.reactive.selectedTag <~ spacesWaveform.producer

        missionControlHaptics <~ missionControlToggle.reactive.boolValues
        missionControlToggle.reactive.boolValue <~ missionControlHaptics.producer
        missionControlWaveform <~ missionControlWaveformPicker.reactive.selectedTags
        missionControlWaveformPicker.reactive.selectedTag <~ missionControlWaveform.producer

        twoFingerSwipeHaptics <~ twoFingerSwipeToggle.reactive.boolValues
        twoFingerSwipeToggle.reactive.boolValue <~ twoFingerSwipeHaptics.producer
        twoFingerSwipeWaveform <~ twoFingerSwipeWaveformPicker.reactive.selectedTags
        twoFingerSwipeWaveformPicker.reactive.selectedTag <~ twoFingerSwipeWaveform.producer

        fakeDragHaptics <~ fakeDragToggle.reactive.boolValues
        fakeDragToggle.reactive.boolValue <~ fakeDragHaptics.producer
        fakeDragWaveform <~ fakeDragWaveformPicker.reactive.selectedTags
        fakeDragWaveformPicker.reactive.selectedTag <~ fakeDragWaveform.producer

        /// The controls remain editable while haptics are globally off. This avoids a confusing
        ///     state where checked options appear disabled before the user turns the feature on.
    }
}
