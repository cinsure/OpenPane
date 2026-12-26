import AppKit

enum AboutInfo {
    static let appName = "OpenPane"
    static let authorLine = "power by Cinsure"
    static let contactEmail = "Cinsure@126.com"
    static let fallbackVersion = "0.4.0"
    static let fallbackBuild = "4"

    static var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersion
    }

    static var buildVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? fallbackBuild
    }

    static var copyrightText: String {
        "Copyright © 2026 Cinsure · MIT License"
    }

    static func creditsAttributedString() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 4

        let result = NSMutableAttributedString()

        let authorAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]
        result.append(NSAttributedString(string: "\(authorLine)\n", attributes: authorAttrs))

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph
        ]
        result.append(NSAttributedString(string: "联系邮箱：", attributes: labelAttrs))

        var emailAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5),
            .foregroundColor: NSColor.linkColor,
            .paragraphStyle: paragraph
        ]
        if let mailURL = URL(string: "mailto:\(contactEmail)") {
            emailAttrs[.link] = mailURL
        }
        result.append(NSAttributedString(string: contactEmail, attributes: emailAttrs))

        return result
    }

    static func aboutPanelOptions() -> [NSApplication.AboutPanelOptionKey: Any] {
        [
            .applicationName: appName,
            .applicationVersion: shortVersion,
            .version: buildVersion,
            .credits: creditsAttributedString(),
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): copyrightText
        ]
    }

    @MainActor
    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: aboutPanelOptions())
    }
}
