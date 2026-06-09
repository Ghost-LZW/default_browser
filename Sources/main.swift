import AppKit
import CoreServices
import UserNotifications

// MARK: - Model

/// A link that was handed to us by the system but deliberately NOT opened.
struct CapturedLink: Codable {
    let id: UUID
    let url: String
    let date: Date
    let sourceApp: String?

    init(url: String, sourceApp: String?) {
        self.id = UUID()
        self.url = url
        self.date = Date()
        self.sourceApp = sourceApp
    }
}

// MARK: - Store

/// Persists captured links to UserDefaults so history survives relaunch.
final class Store {
    static let shared = Store()
    private let key = "captured_links"
    private let maxCount = 300

    private(set) var links: [CapturedLink] = []

    private init() { load() }

    func add(_ link: CapturedLink) {
        links.insert(link, at: 0)
        if links.count > maxCount { links.removeLast(links.count - maxCount) }
        save()
    }

    func remove(id: UUID) {
        links.removeAll { $0.id == id }
        save()
    }

    func clear() {
        links.removeAll()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(links) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([CapturedLink].self, from: data) else { return }
        links = decoded
    }
}

// MARK: - Preferences

enum Prefs {
    private static let autoCopyKey = "auto_copy"
    private static let notifyKey = "notify"

    static var autoCopy: Bool {
        get { UserDefaults.standard.object(forKey: autoCopyKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoCopyKey) }
    }
    static var notify: Bool {
        get { UserDefaults.standard.object(forKey: notifyKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: notifyKey) }
    }
}

// MARK: - representedObject payloads

/// "Open this URL in this browser" — the only path that ever touches the network,
/// and only ever triggered by an explicit click from the user.
final class OpenAction: NSObject {
    let url: String
    let app: URL
    init(url: String, app: URL) { self.url = url; self.app = app }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let bundleID = Bundle.main.bundleIdentifier ?? "com.linkcatcher.app"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Receive GURL Apple Events — the classic, reliable way a default browser
        // is handed URLs by other apps. We register a handler that captures only.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )

        setupStatusItem()
        requestNotificationAuth()
    }

    // MARK: Status item / menu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "link.badge.plus", accessibilityDescription: "Link Catcher")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let links = Store.shared.links
        let header = NSMenuItem(title: links.isEmpty ? "尚未捕获链接" : "已捕获 \(links.count) 条 · 均未访问", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let browsers = installedBrowsers()

        if links.isEmpty {
            let empty = NSMenuItem(title: "把我设为默认浏览器后，外部链接会落在这里", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for link in links.prefix(20) {
                let item = NSMenuItem(title: shortTitle(link), action: nil, keyEquivalent: "")
                item.toolTip = link.url
                item.submenu = submenu(for: link, browsers: browsers)
                menu.addItem(item)
            }
            if links.count > 20 {
                let more = NSMenuItem(title: "… 其余 \(links.count - 20) 条见历史", action: nil, keyEquivalent: "")
                more.isEnabled = false
                menu.addItem(more)
            }
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "清空历史", action: #selector(clearHistory), keyEquivalent: ""))
        }

        menu.addItem(.separator())

        let autoCopy = NSMenuItem(title: "捕获后自动复制到剪贴板", action: #selector(toggleAutoCopy), keyEquivalent: "")
        autoCopy.state = Prefs.autoCopy ? .on : .off
        menu.addItem(autoCopy)

        let notify = NSMenuItem(title: "捕获时发送通知", action: #selector(toggleNotify), keyEquivalent: "")
        notify.state = Prefs.notify ? .on : .off
        menu.addItem(notify)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: isDefaultBrowser() ? "✓ 已是默认浏览器" : "设为默认浏览器…", action: #selector(makeDefault), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))

        // wire targets
        for item in menu.items { item.target = self }
    }

    private func submenu(for link: CapturedLink, browsers: [URL]) -> NSMenu {
        let sub = NSMenu()

        let urlItem = NSMenuItem(title: link.url, action: nil, keyEquivalent: "")
        urlItem.isEnabled = false
        sub.addItem(urlItem)

        if let src = link.sourceApp {
            let info = NSMenuItem(title: "来自：\(src) · \(timeString(link.date))", action: nil, keyEquivalent: "")
            info.isEnabled = false
            sub.addItem(info)
        }
        sub.addItem(.separator())

        let copy = NSMenuItem(title: "复制完整链接", action: #selector(copyLink(_:)), keyEquivalent: "")
        copy.representedObject = link.url
        copy.target = self
        sub.addItem(copy)

        sub.addItem(.separator())
        let openHeader = NSMenuItem(title: "放行并在浏览器打开：", action: nil, keyEquivalent: "")
        openHeader.isEnabled = false
        sub.addItem(openHeader)

        for app in browsers {
            let name = appName(app)
            let item = NSMenuItem(title: name, action: #selector(openLink(_:)), keyEquivalent: "")
            item.image = appIcon(app)
            item.representedObject = OpenAction(url: link.url, app: app)
            item.target = self
            sub.addItem(item)
        }

        sub.addItem(.separator())
        let del = NSMenuItem(title: "从历史删除", action: #selector(deleteLink(_:)), keyEquivalent: "")
        del.representedObject = link.id.uuidString
        del.target = self
        sub.addItem(del)

        return sub
    }

    // MARK: Capture (NEVER opens the URL)

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent: NSAppleEventDescriptor) {
        guard let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue else { return }
        capture(urlString)
    }

    // Modern fallback path; also capture-only.
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { capture(u.absoluteString) }
    }

    private func capture(_ urlString: String) {
        let source = NSWorkspace.shared.frontmostApplication?.localizedName
        let link = CapturedLink(url: urlString, sourceApp: source)
        Store.shared.add(link)

        if Prefs.autoCopy {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(urlString, forType: .string)
        }
        if Prefs.notify { sendNotification(urlString, source: source) }
        flashStatusItem()
    }

    private func flashStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "link.badge.plus", accessibilityDescription: nil)
        button.image?.isTemplate = true
        let original = button.contentTintColor
        button.contentTintColor = .systemRed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            button.contentTintColor = original
        }
    }

    // MARK: Notifications

    private func requestNotificationAuth() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(_ urlString: String, source: String?) {
        let content = UNMutableNotificationContent()
        content.title = "已拦截链接（未访问）"
        content.subtitle = source.map { "来自 \($0)" } ?? ""
        content.body = urlString
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    // MARK: Actions

    @objc private func copyLink(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? OpenAction,
              let url = URL(string: action.url) else { return }
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: action.app, configuration: config)
    }

    @objc private func deleteLink(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String, let id = UUID(uuidString: idString) else { return }
        Store.shared.remove(id: id)
    }

    @objc private func clearHistory() { Store.shared.clear() }

    @objc private func toggleAutoCopy() { Prefs.autoCopy.toggle() }
    @objc private func toggleNotify() {
        Prefs.notify.toggle()
        if Prefs.notify { requestNotificationAuth() }
    }

    @objc private func makeDefault() {
        // Ask LaunchServices to make us the default for the https scheme.
        // The system shows the user a confirmation dialog.
        guard let appURL = Bundle.main.bundleURL as URL? else { return }
        if #available(macOS 12.0, *) {
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { _ in }
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "https") { _ in }
        } else {
            LSSetDefaultHandlerForURLScheme("http" as CFString, bundleID as CFString)
            LSSetDefaultHandlerForURLScheme("https" as CFString, bundleID as CFString)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Browser discovery / helpers

    private func installedBrowsers() -> [URL] {
        guard let sample = URL(string: "https://example.com") else { return [] }
        let urls = NSWorkspace.shared.urlsForApplications(toOpen: sample)
        return urls.filter { Bundle(url: $0)?.bundleIdentifier != bundleID }
    }

    private func isDefaultBrowser() -> Bool {
        guard let sample = URL(string: "https://example.com"),
              let handlerURL = NSWorkspace.shared.urlForApplication(toOpen: sample) else { return false }
        return Bundle(url: handlerURL)?.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame
    }

    private func appName(_ url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func appIcon(_ url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    private func shortTitle(_ link: CapturedLink) -> String {
        let display = link.url.count > 70 ? String(link.url.prefix(67)) + "…" : link.url
        return display
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }
}

// MARK: - Bootstrap

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
app.run()
