import AppKit
import SwiftUI

struct RGB: Codable, Equatable {
    let r, g, b: Double

    init(_ value: Int) {
        r = Double((value >> 16) & 255) / 255
        g = Double((value >> 8) & 255) / 255
        b = Double(value & 255) / 255
    }

    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        r = c.redComponent
        g = c.greenComponent
        b = c.blueComponent
    }

    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var color: Color {
        get { Color(nsColor: ns) }
        set { self = RGB(newValue) }
    }
}

struct ReadingStyle: Codable, Equatable {
    var paper = RGB(0xFAF8F1)
    var ink = RGB(0x242D2A)
    var transparency = 0.0
    var size = 20.0
    var serif = false
    var pinned = false

    var background: NSColor { paper.ns.withAlphaComponent(1 - transparency / 100) }

    func font(scale: Double = 1, bold: Bool = false) -> NSFont {
        let points = (size * scale).rounded()
        if serif, let font = NSFont(name: bold ? "Songti SC Bold" : "Songti SC", size: points) {
            return font
        }
        return NSFont.systemFont(ofSize: points, weight: bold ? .semibold : .regular)
    }
}

@MainActor
final class ReadingSettings: ObservableObject {
    static let key = "ReadingStyle-v1"
    private let defaults: UserDefaults
    var onChange: ((ReadingStyle) -> Void)?
    @Published var style: ReadingStyle {
        didSet {
            guard style != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(style), forKey: Self.key)
            onChange?(style)
        }
    }

    init(defaults: UserDefaults = BrowserProfile.defaults) {
        self.defaults = defaults
        var data = defaults.data(forKey: Self.key)
        let importAppearance = data == nil && BrowserProfile.identifier == "local.zichuang.reader.v13"
        if importAppearance {
            data = UserDefaults(suiteName: "local.zichuang.reader")?.data(forKey: Self.key)
                ?? UserDefaults(suiteName: "local.zichuang.browser")?.data(forKey: Self.key)
        }
        if let data,
           let saved = try? JSONDecoder().decode(ReadingStyle.self, from: data),
           (0...100).contains(saved.transparency), (12...48).contains(saved.size) {
            style = saved
        } else {
            style = ReadingStyle()
        }
        if importAppearance { defaults.set(try? JSONEncoder().encode(style), forKey: Self.key) }
    }
}

struct AppearanceView: View {
    @ObservedObject var settings: ReadingSettings
    let done: () -> Void
    private var style: ReadingStyle { settings.style }
    private let themes = [
        ("明亮", 0xFFFFFF, 0x202529), ("暖纸", 0xFAF8F1, 0x242D2A),
        ("青瓷", 0xDCEDE6, 0x173E36), ("夜读", 0x1B252C, 0xE6ECEB)
    ]
    private let teal = Color(red: 0.03, green: 0.49, blue: 0.48)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                // An opaque grid behind the sample makes even 100% transparency visible.
                Canvas { context, size in
                    for y in 0...Int(size.height / 10) {
                        for x in 0...Int(size.width / 10) {
                            let shade = (x + y).isMultiple(of: 2) ? 0.73 : 0.86
                            context.fill(Path(CGRect(x: 10*x, y: 10*y, width: 10, height: 10)),
                                         with: .color(Color(white: shade)))
                        }
                    }
                }
                Color(nsColor: style.background)
                Text("山色入窗，风过书页。")
                    .font(Font(style.font())).foregroundStyle(style.ink.color)
                    .lineLimit(1).minimumScaleFactor(0.50).padding(.horizontal, 14)
            }
            .frame(height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.10)))

            HStack(spacing: 10) {
                ForEach(themes, id: \.0) { theme in
                    let paper = RGB(theme.1), ink = RGB(theme.2)
                    let active = style.paper == paper && style.ink == ink
                    Button {
                        settings.style.paper = paper
                        settings.style.ink = ink
                    } label: {
                        Text(theme.0).fontWeight(.medium).foregroundStyle(ink.color)
                            .frame(maxWidth: .infinity).frame(height: 33)
                            .background(paper.color, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9)
                                .stroke(active ? teal : .primary.opacity(0.15), lineWidth: active ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                ColorPicker("文字颜色", selection: $settings.style.ink.color, supportsOpacity: false)
                Spacer()
                ColorPicker("背景颜色", selection: $settings.style.paper.color, supportsOpacity: false)
            }
            VStack(spacing: 7) {
                HStack {
                    Text("背景透明度")
                    Spacer()
                    Text("\(Int(style.transparency))%").monospacedDigit().foregroundStyle(.secondary)
                    Button(style.transparency == 100 ? "不透明" : "全透明") {
                        settings.style.transparency = style.transparency == 100 ? 0 : 100
                    }.controlSize(.small)
                }
                Slider(value: Binding(get: { style.transparency },
                                      set: { settings.style.transparency = $0.rounded() }), in: 0...100)
                    .accessibilityLabel("背景透明度")
            }
            Divider()
            HStack {
                Text("字体")
                Spacer()
                Picker("字体", selection: $settings.style.serif) {
                    Text("黑体").tag(false)
                    Text("宋体").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 176)
            }
            HStack(spacing: 12) {
                Text("字号")
                Slider(value: Binding(get: { style.size }, set: { settings.style.size = $0.rounded() }),
                       in: 12...48).accessibilityLabel("字号")
                Text("\(Int(style.size))").monospacedDigit()
                Stepper("字号", value: $settings.style.size, in: 12...48, step: 1).labelsHidden()
            }
            Toggle("纯文字模式下窗口置顶", isOn: $settings.style.pinned)
                .toggleStyle(.switch).controlSize(.small)
            Divider()
            HStack {
                Button("恢复默认") { settings.style = ReadingStyle() }
                Spacer()
                Button("完成", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 350)
        .tint(teal)
    }
}

@MainActor
final class AppearancePanel: NSPanel {
    init(settings: ReadingSettings) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 350, height: 440),
                   styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        title = "纯文字外观"
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = true
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        let view = NSHostingView(rootView: AppearanceView(settings: settings) { [weak self] in
            self?.close()
        })
        contentView = view
        setContentSize(view.fittingSize)
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func orderOut(_ sender: Any?) {
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        super.orderOut(sender)
    }
}
