import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var stage: Stage?
    private var hotKeys: [EventHotKeyRef?] = []
    private var screensAsleep = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "Deskpet")
                ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Deskpet")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        rebuildStage()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensSlept),
            name: NSWorkspace.screensDidSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensWoke),
            name: NSWorkspace.screensDidWakeNotification, object: nil)
        registerHotKeys()

        VoiceListener.shared.commands.onCommand = { [weak self] cmd in self?.stage?.pet.hearVoice(cmd) }
        VoiceListener.shared.commands.onReminder = { [weak self] text, due in self?.stage?.pet.addReminder(text, due: due) }
        VoiceListener.shared.commands.onReminderUnclear = { [weak self] in
            self?.stage?.say("Mew? When should I remind you? Try “\(Settings.shared.name), remind me in ten minutes to…”")
        }
        VoiceListener.shared.commands.onAttention = { [weak self] in self?.stage?.pet.perkUp() }
        VoiceListener.shared.commands.onHeard = { [weak self] text in self?.stage?.showCaption(text) }
        VoiceListener.shared.onProblem = { [weak self] problem in self?.voiceProblem(problem) }
        updateVoice()
    }

    private func updateVoice() {
        let s = Settings.shared
        VoiceListener.shared.setEnabled(s.voice && !s.paused && !screensAsleep)
    }

    private func voiceProblem(_ p: VoiceListener.Problem) {
        Settings.shared.voice = false
        let alert = NSAlert()
        var pane: String?
        switch p {
        case .speechDenied:
            alert.messageText = "Deskpet can't use speech recognition"
            alert.informativeText = "Allow Deskpet in System Settings → Privacy & Security → Speech Recognition, then turn voice commands on again."
            pane = "Privacy_SpeechRecognition"
        case .micDenied:
            alert.messageText = "Deskpet can't hear you"
            alert.informativeText = "Allow Deskpet in System Settings → Privacy & Security → Microphone, then turn voice commands on again."
            pane = "Privacy_Microphone"
        case .noOnDevice:
            alert.messageText = "On-device speech recognition isn't available"
            alert.informativeText = "Deskpet only uses speech recognition that runs on your Mac, so nothing you say is sent anywhere. Make sure Siri or Dictation's English (US) language is downloaded in System Settings → Keyboard → Dictation, then try again."
        case .noMic:
            alert.messageText = "No microphone found"
            alert.informativeText = "Connect a microphone, or check System Settings → Sound → Input, then turn voice commands on again."
        }
        alert.addButton(withTitle: "OK")
        if pane != nil { alert.addButton(withTitle: "Open System Settings") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn, let pane,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Stage (the pet lives on the main display)

    @objc private func screensChanged() { rebuildStage() }

    private func rebuildStage() {
        guard let main = NSScreen.screens.first else { return }
        if let s = stage {
            s.updateScreen(main)
        } else {
            stage = Stage(screen: main)
        }
        applyPause()
    }

    @objc private func settingsChanged() {
        stage?.applySettings()
        applyPause()
        updateVoice()
    }

    @objc private func screensSlept() { screensAsleep = true; applyPause(); updateVoice() }
    @objc private func screensWoke() { screensAsleep = false; applyPause(); updateVoice() }

    private func applyPause() {
        stage?.setPaused(Settings.shared.paused || screensAsleep)
        statusItem?.button?.appearsDisabled = Settings.shared.paused
    }

    // MARK: Actions

    func giveTreat(atCursor: Bool) {
        guard let stage else { return }
        let f = stage.world.screen
        var p = NSEvent.mouseLocation
        if !atCursor || !f.contains(p) || p.y > stage.world.visibleTop - 10 {
            // From the menu the cursor is up in the menu bar: drop it somewhere in view instead.
            p = CGPoint(x: CGFloat.random(in: f.minX + f.width * 0.2...f.maxX - f.width * 0.2), y: stage.world.visibleTop - 20)
        }
        stage.pet.dropTreat(at: p)
    }

    func togglePause() { Settings.shared.paused.toggle() }

    private func addReminderDialog() {
        let alert = NSAlert()
        alert.messageText = "New reminder"
        alert.informativeText = "\(Settings.shared.name) will keep jumping and meowing for your attention until you pet the cat."
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 82))
        let l1 = NSTextField(labelWithString: "Remind me to:")
        l1.frame = NSRect(x: 0, y: 62, width: 300, height: 16)
        let field = NSTextField(frame: NSRect(x: 0, y: 36, width: 300, height: 24))
        field.placeholderString = "Drink water"
        let l2 = NSTextField(labelWithString: "When:")
        l2.frame = NSRect(x: 0, y: 14, width: 44, height: 16)
        let picker = NSDatePicker(frame: NSRect(x: 48, y: 8, width: 252, height: 28))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(10 * 60)
        picker.minDate = Date()
        [l1, field, l2, picker].forEach(box.addSubview)
        alert.accessoryView = box
        alert.addButton(withTitle: "Set Reminder")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = "Reminder" }
        // Reminders sit on whole minutes.
        let due = Date(timeIntervalSince1970: (picker.dateValue.timeIntervalSince1970 / 60).rounded(.down) * 60)
        stage?.pet.addReminder(String(text.prefix(100)), due: due)
    }

    private func remindersItem() -> NSMenuItem {
        let list = Reminders.shared.items
        let active = stage?.pet.activeReminder
        let item = NSMenuItem(title: list.isEmpty ? "Reminders" : "Reminders (\(list.count))", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.addItem(action("Add Reminder…") { [weak self] in self?.addReminderDialog() })
        sub.addItem(.separator())
        if list.isEmpty {
            for line in ["No reminders yet", "Say “\(Settings.shared.name), remind me in", "ten minutes to drink water”"] {
                let it = NSMenuItem(title: line, action: nil, keyEquivalent: "")
                it.isEnabled = false
                sub.addItem(it)
            }
        }
        for r in list {
            let text = r.text.count > 38 ? String(r.text.prefix(37)) + "…" : r.text
            let it = NSMenuItem(title: "\(r.id == active?.id ? "🔔 " : "")\(Reminders.clock(r.due))  ·  \(text)", action: nil, keyEquivalent: "")
            let del = NSMenu()
            del.addItem(action(r.id == active?.id ? "Dismiss (or just pet the cat)" : "Delete Reminder") { Reminders.shared.remove(r.id) })
            it.submenu = del
            sub.addItem(it)
        }
        item.submenu = sub
        return item
    }

    private func sayCustom() {
        let alert = NSAlert()
        alert.messageText = "What should \(Settings.shared.name) say?"
        alert.informativeText = "It appears in a speech bubble above the pet."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Meow! Feed me…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Say It")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { stage?.say(String(text.prefix(120))) }
        }
    }

    private func rename() {
        let alert = NSAlert()
        alert.messageText = "Rename your pet"
        alert.informativeText = "The name goes on the house."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = Settings.shared.name
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { Settings.shared.name = String(name.prefix(16)) }
        }
    }

    // MARK: Global hot keys (Carbon – no Accessibility permission required)

    private func registerHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            DispatchQueue.main.async {
                guard let app = NSApp.delegate as? AppDelegate else { return }
                switch hk.id {
                case 1: app.giveTreat(atCursor: true)
                case 2: app.stage?.pet.call()
                case 3: app.stage?.pet.goHome(rest: true)
                case 4: app.togglePause()
                default: break
                }
            }
            return noErr
        }, 1, &spec, nil, nil)

        let mods = UInt32(controlKey | optionKey | cmdKey)
        let sig = OSType(0x50455453) // 'PETS'
        for (id, key) in [(UInt32(1), kVK_ANSI_T), (2, kVK_ANSI_M), (3, kVK_ANSI_H), (4, kVK_ANSI_P)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), mods, EventHotKeyID(signature: sig, id: id),
                                GetApplicationEventTarget(), 0, &ref)
            hotKeys.append(ref)
        }
    }

    // MARK: Menu

    private func statusLine() -> String {
        let s = Settings.shared
        guard let pet = stage?.pet else { return s.name }
        if pet.activeReminder != nil { return "🔔 \(s.name) is reminding you! Pet the cat to stop" }
        let doing: String
        switch pet.mode {
        case .inHouse: doing = pet.asleepInHouse ? "is napping in the house" : "is hiding in the house"
        case .entering: doing = "is going home"
        case .emerging: doing = "is coming out"
        case .carried: doing = "is being carried"
        case .airborne: doing = "is in the air!"
        case .climbing: doing = "is climbing"
        case .grounded:
            switch pet.act {
            case .sleep: doing = "is asleep"
            case .walk: doing = "is out for a stroll"
            case .run, .chase: doing = "has the zoomies"
            case .groom: doing = "is grooming"
            case .eat: doing = "is eating a treat"
            case .petted: doing = "is purring"
            case .hiss, .swat: doing = "is grumpy"
            case .watch: doing = "is watching you"
            case .play: doing = "is playing with your cursor"
            default: doing = pet.annoyance > 0.5 ? "is in a mood" : "is relaxing"
            }
        }
        return "\(s.name) \(doing)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        handlers.removeAll()
        let s = Settings.shared

        let header = NSMenuItem(title: statusLine(), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if let pet = stage?.pet {
            let mood = NSMenuItem(title: moodLine(pet), action: nil, keyEquivalent: "")
            mood.isEnabled = false
            menu.addItem(mood)
        }
        menu.addItem(.separator())

        let treat = action("Give a Treat 🐟") { [weak self] in self?.giveTreat(atCursor: false) }
        treat.keyEquivalent = "t"; treat.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(treat)
        let call = action("Call \(s.name) Over") { [weak self] in self?.stage?.pet.call() }
        call.keyEquivalent = "m"; call.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(call)
        let home = action("Send Home") { [weak self] in self?.stage?.pet.goHome(rest: true) }
        home.keyEquivalent = "h"; home.keyEquivalentModifierMask = [.control, .option, .command]
        home.isEnabled = s.houseSide != .hidden
        menu.addItem(home)
        let knock = action("Knock on the House") { [weak self] in self?.stage?.pet.knock() }
        knock.isEnabled = s.houseSide != .hidden
        menu.addItem(knock)
        menu.addItem(remindersItem())
        menu.addItem(.separator())

        // Species: only the cat for now.
        let speciesItem = NSMenuItem(title: "Pet", action: nil, keyEquivalent: "")
        let speciesMenu = NSMenu()
        for sp in Settings.Species.allCases {
            if sp.available {
                speciesMenu.addItem(toggle(sp.title, sp == s.species) { Settings.shared.species = sp })
            } else {
                let item = NSMenuItem(title: "\(sp.title) (Coming Soon)", action: nil, keyEquivalent: "")
                item.isEnabled = false
                speciesMenu.addItem(item)
            }
        }
        speciesItem.submenu = speciesMenu
        menu.addItem(speciesItem)
        menu.addItem(submenu("Breed", Breed.allCases, s.breed, { $0.title }) { Settings.shared.breed = $0 })
        menu.addItem(submenu("Fur Color", FurColor.allCases, s.furColor, { $0.title }) { Settings.shared.furColor = $0 })
        menu.addItem(submenu("Size", Settings.Size.allCases, s.size, { $0.title }) { Settings.shared.size = $0 })
        menu.addItem(submenu("Activity", Settings.Activity.allCases, s.activity, { $0.title }) { Settings.shared.activity = $0 })
        menu.addItem(action("Rename…") { [weak self] in self?.rename() })
        menu.addItem(.separator())

        menu.addItem(submenu("House", Settings.HouseSide.allCases, s.houseSide, { $0.title }) { Settings.shared.houseSide = $0 })
        menu.addItem(toggle("Click to Pet, Drag to Carry", s.petting) { Settings.shared.petting.toggle() })
        menu.addItem(toggle("Speech Bubbles", s.speech) { Settings.shared.speech.toggle() })
        menu.addItem(action("Make \(s.name) Say…") { [weak self] in self?.sayCustom() })
        menu.addItem(toggle("Listen for Voice Commands", s.voice) { Settings.shared.voice.toggle() })
        let voiceHelp = NSMenuItem(title: "Voice Commands", action: nil, keyEquivalent: "")
        let help = NSMenu()
        let n = s.name
        for line in ["Start every command with “\(n)”:", "", "“\(n)!”  ·  looks at you and mews", "“\(n), come here”  ·  follows the cursor",
                     "“\(n), go back” / “go home”  ·  goes home", "“\(n), sit” / “stay” / “stop”  ·  sits", "“\(n), sleep” / “nap”  ·  curls up",
                     "“\(n), play” / “zoomies”  ·  zoomies", "“\(n), jump”  ·  jumps onto a window", "“\(n), good kitty” / “I love you”  ·  purrs",
                     "“\(n), no” / “bad cat”  ·  sulks", "“\(n), treat” / “dinner”  ·  comes running",
                     "“\(n), remind me in ten minutes to…”  ·  sets a reminder", "“\(n), remind me at 5:30 pm to…”  ·  sets a reminder", "",
                     VoiceListener.shared.listening ? "🎙 Listening now (on this Mac only)" : "Speech is recognised on this Mac only."] {
            if line.isEmpty { help.addItem(.separator()); continue }
            let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            item.isEnabled = false
            help.addItem(item)
        }
        voiceHelp.submenu = help
        menu.addItem(voiceHelp)
        menu.addItem(toggle("Sounds", s.sounds) { Settings.shared.sounds.toggle() })
        menu.addItem(volumeItem())
        let pause = toggle("Pause", s.paused) { Settings.shared.paused.toggle() }
        pause.keyEquivalent = "p"; pause.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(pause)
        menu.addItem(.separator())
        // Opens the page in the browser; the app itself makes no network connections.
        menu.addItem(action("☕ Buy Me a Coffee…") {
            if let url = URL(string: "https://rjdas.com/coffee?app=deskpet") { NSWorkspace.shared.open(url) }
        })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Deskpet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func moodLine(_ pet: Pet) -> String {
        let mood: String
        if pet.annoyance > 0.6 { mood = "😾 Grumpy" }
        else if pet.affection > 0.75 { mood = "😻 Loves you" }
        else if pet.energy < 0.3 { mood = "😴 Sleepy" }
        else if pet.energy > 0.75 { mood = "😸 Playful" }
        else { mood = "😺 Content" }
        return "Mood: \(mood)"
    }

    // MARK: Menu helpers

    private var handlers: [Int: () -> Void] = [:]
    private var nextTag = 1

    private func volumeItem() -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 30))
        let label = NSTextField(labelWithString: "Volume")
        label.font = NSFont.menuFont(ofSize: 0)
        label.frame = NSRect(x: 20, y: 6, width: 60, height: 18)
        view.addSubview(label)
        let quiet = NSImageView(image: NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: nil)!)
        quiet.frame = NSRect(x: 80, y: 7, width: 14, height: 16)
        quiet.contentTintColor = .secondaryLabelColor
        view.addSubview(quiet)
        let slider = NSSlider(value: Double(Settings.shared.volume), minValue: 0, maxValue: 1,
                              target: self, action: #selector(volumeChanged(_:)))
        slider.isContinuous = true
        slider.controlSize = .small
        slider.frame = NSRect(x: 98, y: 5, width: 120, height: 20)
        view.addSubview(slider)
        let loud = NSImageView(image: NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: nil)!)
        loud.frame = NSRect(x: 222, y: 7, width: 20, height: 16)
        loud.contentTintColor = .secondaryLabelColor
        view.addSubview(loud)
        let item = NSMenuItem()
        item.view = view
        return item
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        Settings.shared.volume = Float(sender.doubleValue)
    }

    private func action(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
        item.target = self
        item.tag = nextTag
        handlers[nextTag] = handler
        nextTag += 1
        return item
    }

    private func toggle(_ title: String, _ on: Bool, _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = action(title, handler)
        item.state = on ? .on : .off
        return item
    }

    private func submenu<T: Equatable>(_ title: String, _ values: [T], _ current: T,
                                       _ name: (T) -> String, _ set: @escaping (T) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in values {
            sub.addItem(toggle(name(v), v == current) { set(v) })
        }
        item.submenu = sub
        return item
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        handlers[sender.tag]?()
    }
}
