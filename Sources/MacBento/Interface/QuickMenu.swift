/**
 * [INPUT]: Workspace 提供活动屏与模式试用。MenuLayout 确定可见行。ScaleLimits 只筛选缩放滑块。DisplayChoices 按屏装入输入源与色彩收藏。MenuReadings 按需访问电量、背光与声音。
 * [OUTPUT]: QuickMenu 展开或收起次要控件。组合亮度按已启用的范围复用背光读数。
 * [POS]: 关闭即释放。只探测当前屏幕，断开后不把未完成的调节交给另一台设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

struct MenuReadings {
    var battery: @MainActor () -> String? = { BatterySnapshot.current.menuTitle }
    var backlight: @MainActor (CGDirectDisplayID) async throws -> BacklightSample = { try await DisplayHardware.backlight(for: $0) }
    var audio: @MainActor (Bool) -> Void = { AudioController.shared.setVisible($0, for: .menu) }
}

@MainActor
final class QuickMenu: NSViewController {
    private let workspace: Workspace
    private let layout: MenuLayout
    private let readings: MenuReadings
    private var visible = false
    private var expanded = false
    private lazy var battery = NSButton(title: "所有工具", target: self, action: #selector(tools))
    private lazy var more = MenuControls.icon("chevron.down", "展开菜单", self, #selector(toggleExpanded))
    private lazy var toolsRow = NSStackView(views: [
        MenuControls.icon("rectangle.split.2x1", "快速分屏", self, #selector(tiling)),
        MenuControls.icon("camera.viewfinder", "截屏与录屏", self, #selector(captures)),
        MenuControls.icon("eyedropper", "屏幕取色", self, #selector(pixel)),
        MenuControls.icon("magnifyingglass", "快速启动", self, #selector(launcher))
    ])
    private lazy var resolutionRow = MenuControls.row(MenuControls.label("分辨率"), scales, star)
    private lazy var rateRow = MenuControls.row(MenuControls.label("刷新率"), rates)
    private let brightnessSeparator = MenuControls.separator()
    private let modeSeparator = MenuControls.separator()
    private lazy var deviceChoices = DisplayChoices(workspace: workspace)
    private let soundSeparator = MenuControls.separator()
    private lazy var audio = AudioController.shared
    private var audioChanges: AnyCancellable?
    private let color = ColorController.shared
    private let stack = NSStackView()
    private var subscriptions = Set<AnyCancellable>()
    private var readTask: Task<Void, Never>?
    private var screen: DisplayInfo?
    private var steps: [DisplayMode] = []
    private var favorites: [DisplayMode] = []
    private let backlight = MenuLevel("硬件亮度")
    private let combined = MenuLevel("组合亮度")
    private var sample: BacklightSample?
    private var options: BrightnessOptions?
    private let dimmer = MenuLevel("软件亮度")
    private let output = MenuControls.label("", small: true)
    private lazy var mute = MenuControls.icon("speaker.wave.2.fill", "静音", self, #selector(toggleMute))
    private lazy var volume = MenuLevel("输出音量", leading: mute)
    private let soundIssue = MenuControls.label("", small: true)
    private let lightIssue = MenuControls.label("", small: true)
    private lazy var screens = MenuControls.picker("显示器", target: self, action: #selector(selectScreen))
    private lazy var scales = MenuControls.picker("分辨率", target: self, action: #selector(selectScale))
    private lazy var rates = MenuControls.picker("刷新率", target: self, action: #selector(selectRate))
    private lazy var star = MenuControls.icon("star", "收藏当前模式", self, #selector(toggleFavorite))
    private lazy var saved = MenuControls.picker("收藏的模式", target: self, action: #selector(selectFavorite))
    private let scale = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let size = MenuControls.label("", small: true)
    private let leading = MenuControls.label("", small: true)
    private let trailing = MenuControls.label("", small: true)
    private lazy var scaleLabels = MenuControls.row(leading, size, trailing)
    private let trialStatus = MenuControls.label("")
    private lazy var keep = NSButton(title: "保留", target: self, action: #selector(confirm))
    private lazy var cancel = NSButton(title: "还原", target: self, action: #selector(revert))
    private lazy var banner = MenuControls.row(trialStatus, NSView(), cancel, keep)
    var onSizeChange: ((NSSize) -> Void)?
    var onSelection: ((String) -> Void)?
    var onTopologyChange: (() -> Void)?

    init(workspace: Workspace, preferred: String?, layout: MenuLayout = .load(), readings: MenuReadings = .init()) {
        self.layout = layout
        self.readings = readings
        self.workspace = workspace
        screen = workspace.screens.first { $0.uuid == preferred } ?? workspace.screens.first
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { readTask?.cancel() }

    override func loadView() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 11
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        view = stack
        battery.isBordered = false
        battery.alignment = .left
        battery.setContentHuggingPriority(.defaultLow, for: .horizontal)
        battery.lineBreakMode = .byTruncatingTail
        more.isHidden = !layout.hasMore
        toolsRow.spacing = 8
        append(MenuControls.row(battery, toolsRow, more), MenuControls.separator())
        if let panel = workspace.missingPanel {
            let angle = panel.lid.angle.map { " · \($0)°" } ?? ""
            let button = NSButton(title: panel.target.name + " · " + panel.state.rawValue + angle,
                                  target: self, action: #selector(recover))
            button.image = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.isBordered = false
            button.alignment = .left
            button.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let arrow = MenuControls.icon("chevron.right", "查看内建屏状态", self, #selector(recover))
            append(MenuControls.row(button, arrow), MenuControls.separator())
        }
        if screen != nil { buildDisplayRows() }
        volume.slider.target = self
        volume.slider.action = #selector(changeVolume)
        soundIssue.textColor = .systemOrange
        let open = NSButton(title: "打开控制窗口", target: self, action: #selector(openControls))
        let restore = NSButton(title: "恢复调光", target: self, action: #selector(resetDimming))
        let quit = NSButton(title: "退出", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.keyEquivalent = "q"
        append(banner, output, volume.row, soundIssue, soundSeparator,
               MenuControls.row(open, NSView(), restore, quit))
        soundIssue.isHidden = true
        applyLayout()
        updateTrial()
        observe()
        fit()
    }

    private func append(_ rows: NSView...) {
        for row in rows {
            stack.addArrangedSubview(row)
            if let label = row as? NSTextField {
                label.widthAnchor.constraint(equalToConstant: MenuControls.width).isActive = true
            }
        }
    }

    private func fit() {
        // NSStackView 在收起后仍会返回上次展开的高度。按本次可见行的原生尺寸计算。
        let rows = stack.arrangedSubviews.filter { !$0.isHidden }
        let edges = stack.edgeInsets
        let height = rows.reduce(edges.top + edges.bottom) { $0 + $1.fittingSize.height }
        let gaps = CGFloat(max(0, rows.count - 1)) * stack.spacing
        let next = NSSize(width: MenuControls.width + edges.left + edges.right, height: height + gaps)
        if next != preferredContentSize {
            preferredContentSize = next
            onSizeChange?(next)
        }
    }

    private func buildDisplayRows() {
        for display in workspace.screens {
            let item = NSMenuItem(title: display.name, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: display.symbol, accessibilityDescription: nil)
            item.representedObject = display.uuid
            screens.menu?.addItem(item)
        }
        backlight.slider.target = self
        backlight.slider.action = #selector(setBacklight)
        backlight.slider.isContinuous = false
        combined.slider.target = self
        combined.slider.action = #selector(setCombined)
        combined.slider.isContinuous = false
        dimmer.slider.target = self
        dimmer.slider.action = #selector(setDimming)
        lightIssue.textColor = .systemOrange
        lightIssue.isHidden = true
        scale.target = self
        scale.action = #selector(changeScale)
        scale.isContinuous = false
        scale.setAccessibilityLabel("显示缩放")
        scale.widthAnchor.constraint(equalToConstant: MenuControls.width).isActive = true
        size.alignment = .center
        size.setContentHuggingPriority(.defaultLow, for: .horizontal)
        saved.pullsDown = true
        saved.widthAnchor.constraint(equalToConstant: MenuControls.width).isActive = true
        append(MenuControls.row(MenuControls.label("显示器"), screens),
               backlight.row, combined.row, lightIssue, dimmer.row, brightnessSeparator,
               scale, scaleLabels, resolutionRow, rateRow, saved, deviceChoices.row, modeSeparator)
    }

    // MARK: - 只在选屏或系统模式变化后重建列表。读数与倒计时只更新各自所在行。
    private func observe() {
        workspace.$screens.dropFirst().receive(on: RunLoop.main).sink { [weak self] all in
            guard let self else { return }
            let next = all.first { $0.uuid == self.screen?.uuid && $0.id == self.screen?.id }
            let identifiers = self.screens.itemArray.compactMap { $0.representedObject as? String }
            guard let next, identifiers == all.map(\.uuid) else { self.onTopologyChange?(); return }
            self.show(next)
            self.fit()
        }.store(in: &subscriptions)
        workspace.$missingPanel.map { $0?.state }.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.onTopologyChange?()
        }.store(in: &subscriptions)
        workspace.backlightChanges.sink { [weak self] id in
            if let self, self.screen?.id == id { self.readBrightness() }
        }.store(in: &subscriptions)
        workspace.$favorites.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateFavorites()
            self?.fit()
        }.store(in: &subscriptions)
        workspace.trial.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateTrial()
            self?.fit()
        }.store(in: &subscriptions)
        color.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            if let self, self.visible, let screen = self.screen {
                if self.shows(.dimmer) { self.dimmer.display(self.color.brightness(for: screen.id)) }
                self.updateCombined()
            }
        }.store(in: &subscriptions)
    }

    // MARK: - 只在控件可见时读取系统数据。隐藏电量后保留“所有工具”入口。
    private func shows(_ item: QuickItem) -> Bool { layout.shows(item, expanded: expanded) }

    @objc private func toggleExpanded() {
        expanded.toggle()
        let title = expanded ? "收起菜单" : "展开菜单"
        more.image = NSImage(systemSymbolName: expanded ? "chevron.up" : "chevron.down", accessibilityDescription: title)
        more.toolTip = title
        more.setAccessibilityLabel(title)
        applyLayout()
        fit()
    }

    private func updateBattery() {
        let summary = visible && shows(.battery) ? readings.battery() : nil
        battery.title = summary ?? "所有工具"
        battery.action = summary == nil ? #selector(tools) : #selector(power)
    }

    private func applyLayout() {
        toolsRow.isHidden = !shows(.tools)
        updateBattery()
        if let screen { show(screen) }
        output.isHidden = !shows(.volume)
        volume.row.isHidden = output.isHidden
        soundSeparator.isHidden = output.isHidden
        if output.isHidden { soundIssue.isHidden = true }
        setAudioVisible(visible && shows(.volume))
    }

    private func show(_ display: DisplayInfo) {
        screen = display
        options = shows(.combined) ? BrightnessOptions.saved(display.uuid) : nil
        backlight.row.isHidden = !shows(.hardware)
        dimmer.row.isHidden = !shows(.dimmer)
        resolutionRow.isHidden = !shows(.resolution)
        rateRow.isHidden = !shows(.rate)
        scale.isHidden = !shows(.scale)
        scaleLabels.isHidden = scale.isHidden
        screens.selectItem(at: screens.indexOfItem(withRepresentedObject: display.uuid))
        if shows(.dimmer) { dimmer.display(color.brightness(for: display.id)) }
        if shows(.scale) {
            let presentation = ScalePresentation(display, unit: .load(display.uuid), limits: .load(display.uuid))
            steps = presentation.modes
            scale.isHidden = steps.count < 2
            scaleLabels.isHidden = scale.isHidden
            scale.maxValue = Double(max(1, steps.count - 1))
            // 密集模式不绘制挤在一起的刻度，松手时仍取最近的真实档位。
            scale.numberOfTickMarks = steps.count <= 24 ? steps.count : 0
            scale.allowsTickMarkValuesOnly = scale.numberOfTickMarks > 1
            scale.integerValue = steps.firstIndex(of: display.current) ?? 0
            leading.stringValue = presentation.leading
            trailing.stringValue = presentation.trailing
            size.stringValue = presentation.label(display.current)
            scale.setAccessibilityValue(size.stringValue)
        } else {
            steps.removeAll()
        }
        func fill(_ picker: NSPopUpButton, _ modes: [DisplayMode], _ title: (DisplayMode) -> String) {
            picker.removeAllItems()
            for mode in modes { picker.menu?.addItem(withTitle: title(mode), action: nil, keyEquivalent: "") }
            picker.selectItem(at: modes.firstIndex(of: display.current) ?? 0)
            picker.isEnabled = modes.count > 1
        }
        if shows(.resolution) { fill(scales, display.choices, { $0.title }) } else { scales.removeAllItems() }
        if shows(.rate) { fill(rates, display.rates, { $0.rate }) } else { rates.removeAllItems() }
        deviceChoices.update(display, profiles: shows(.profiles), inputs: shows(.inputs))
        updateFavorites()
        readBrightness()
    }

    private func updateFavorites() {
        guard let screen else { return }
        defer {
            modeSeparator.isHidden = scale.isHidden && resolutionRow.isHidden && rateRow.isHidden
                && saved.isHidden && deviceChoices.row.isHidden
        }
        let ids = workspace.favorites[screen.uuid] ?? []
        let selected = ids.contains(screen.current.id)
        star.image = NSImage(systemSymbolName: selected ? "star.fill" : "star", accessibilityDescription: nil)
        star.contentTintColor = selected ? .systemOrange : .secondaryLabelColor
        star.toolTip = selected ? "取消收藏当前模式" : "收藏当前模式"
        star.setAccessibilityLabel(star.toolTip)
        favorites = shows(.favorites) && !ids.isEmpty ? screen.modes.filter { ids.contains($0.id) } : []
        saved.removeAllItems()
        saved.isHidden = favorites.isEmpty
        if !favorites.isEmpty {
            saved.addItem(withTitle: "收藏的模式")
            for mode in favorites {
                saved.menu?.addItem(withTitle: mode.title + " · " + mode.rate, action: nil, keyEquivalent: "")
            }
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        visible = true
        updateBattery()
        setAudioVisible(shows(.volume))
        readBrightness()
        fit()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        visible = false
        readTask?.cancel()
        setAudioVisible(false)
    }

    private func setAudioVisible(_ visible: Bool) {
        guard visible != (audioChanges != nil) else { return }
        if visible {
            readings.audio(true)
            updateAudio()
            audioChanges = audio.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self, self.audioChanges != nil else { return }
                self.updateAudio()
                self.fit()
            }
        } else {
            audioChanges = nil
            readings.audio(false)
        }
    }

    private func updateAudio() {
        let label = audio.route.volume.label
        output.stringValue = audio.outputName + "  ·  " + label
        volume.slider.setAccessibilityLabel(label)
        let muted = audio.muted == true
        mute.image = NSImage(systemSymbolName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                             accessibilityDescription: nil)
        mute.toolTip = (muted ? "取消" : "") + (audio.route.softwareMute ? "软件静音" : "硬件静音")
        mute.setAccessibilityLabel(mute.toolTip)
        mute.isEnabled = audio.canMute
        if audio.volume == nil, audio.canSetVolume, audio.route.volume == .combined {
            volume.showManualLevel()
        } else {
            volume.display(audio.volume, writable: audio.canSetVolume, missing: "音量不可用")
        }
        soundIssue.stringValue = audio.warning ?? ""
        soundIssue.toolTip = audio.warning
        soundIssue.isHidden = audio.warning == nil
    }

    private func updateTrial() {
        let trial = workspace.trial
        banner.isHidden = !trial.pending && trial.error == nil
        keep.isHidden = !trial.pending
        cancel.title = trial.pending ? (trial.automatic ? "还原并停用" : "还原") : "关闭"
        trialStatus.stringValue = trial.pending ? "\(trial.remaining) 秒后还原" : (trial.error ?? "")
        trialStatus.toolTip = trial.error
        trialStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func readBrightness() {
        guard let screen else { return }
        readTask?.cancel()
        sample = nil
        combined.row.isHidden = true
        brightnessSeparator.isHidden = backlight.row.isHidden && dimmer.row.isHidden
        guard visible, shows(.hardware) || options?.enabled == true else {
            lightIssue.isHidden = true
            return
        }
        backlight.display(nil, missing: "正在读取…")
        readTask = Task { [weak self, read = readings.backlight] in
            guard !Task.isCancelled else { return }
            let sample = try? await read(screen.id)
            guard !Task.isCancelled, let self, self.screen?.uuid == screen.uuid else { return }
            self.sample = sample
            self.backlight.display(sample?.level, missing: "设备未返回亮度")
            self.updateCombined()
            self.fit()
        }
    }

    private func updateCombined() {
        guard shows(.combined), let screen, let options, options.enabled, let sample else {
            combined.row.isHidden = true
            return
        }
        combined.row.isHidden = false
        brightnessSeparator.isHidden = false
        if let position = sample.position(on: options.mapping, software: color.brightness(for: screen.id)) {
            combined.display(position)
        } else {
            combined.showManualLevel(at: options.mapping.switchover, description: "移动滑块同步两路亮度")
        }
    }

    // MARK: - 写入前同时核对快照和设备身份。选屏使用 UUID，避免重复名称混淆。
    private var target: DisplayInfo? {
        guard let screen, DisplayCatalog.isOnline(screen.id), DisplayCatalog.identity(screen.id) == screen.uuid,
              workspace.screens.contains(where: {
                  $0.uuid == screen.uuid && $0.id == screen.id && $0.current == screen.current
              }) else { return nil }
        return screen
    }

    @objc private func selectScreen() {
        guard let uuid = screens.selectedItem?.representedObject as? String,
              let display = workspace.screens.first(where: { $0.uuid == uuid }) else { return }
        lightIssue.isHidden = true
        onSelection?(uuid)
        show(display)
        fit()
    }

    @objc private func setBacklight() { saveBrightness(backlight, combinedOptions: nil) }

    @objc private func setCombined() {
        guard let options, options.enabled else { return }
        saveBrightness(combined, combinedOptions: options)
    }

    private func saveBrightness(_ control: MenuLevel, combinedOptions: BrightnessOptions?) {
        guard let display = target else { return }
        let level = control.slider.doubleValue
        lightIssue.isHidden = true
        backlight.slider.isEnabled = false
        combined.slider.isEnabled = false
        control.display(level, writable: false)
        Task { [weak self, workspace] in
            do {
                guard DisplayCatalog.identity(display.id) == display.uuid else { throw HardwareError.noDevice }
                if let combinedOptions {
                    try await workspace.setCombined(level, on: display, options: combinedOptions)
                } else {
                    try await workspace.setLevel(level, feature: .brightness, on: display.id)
                }
            } catch {
                guard let self, self.screen?.uuid == display.uuid else { return }
                guard self.visible, self.shows(.hardware) || self.options?.enabled == true else { return }
                self.lightIssue.stringValue = error.localizedDescription
                self.lightIssue.toolTip = error.localizedDescription
                self.lightIssue.isHidden = false
                self.readBrightness()
                self.fit()
            }
        }
    }

    @objc private func setDimming() {
        if let target { workspace.dim(target, to: dimmer.slider.doubleValue) }
    }

    @objc private func changeScale() { preview(steps, index: Int(scale.doubleValue.rounded())) }
    @objc private func selectScale() { preview(screen?.choices ?? [], index: scales.indexOfSelectedItem) }
    @objc private func selectRate() { preview(screen?.rates ?? [], index: rates.indexOfSelectedItem) }
    @objc private func selectFavorite() { preview(favorites, index: saved.indexOfSelectedItem - 1) }

    private func preview(_ modes: [DisplayMode], index: Int) {
        guard let target, modes.indices.contains(index), !workspace.previewingSettings else { return }
        workspace.trial.preview(modes[index], on: target)
        if target.current != modes[index] { show(target) }
    }

    @objc private func toggleFavorite() {
        if let target { workspace.toggleFavorite(target) }
    }

    @objc private func confirm() { workspace.trial.keep() }
    @objc private func revert() {
        if workspace.trial.pending { workspace.trial.revert() }
        else { workspace.trial.error = nil }
    }
    @objc private func toggleMute() { audio.toggleMute() }
    @objc private func changeVolume() { audio.setVolume(volume.slider.doubleValue) }
    @objc private func resetDimming() { workspace.restoreBrightness() }
    @objc private func tools() { workspace.show(.tools) }
    @objc private func power() { workspace.show(.battery) }
    @objc private func tiling() { workspace.show(.tiling) }
    @objc private func captures() { workspace.show(.capture) }
    @objc private func pixel() { workspace.show(.pixel) }
    @objc private func launcher() { workspace.show(.launcher) }
    @objc private func recover() {
        guard let panel = workspace.missingPanel else { return }
        workspace.page = .screen(panel.target.id)
        workspace.openWindow?()
    }
    @objc private func openControls() {
        if let target { workspace.page = .screen(target.id) }
        workspace.openWindow?()
    }
}
