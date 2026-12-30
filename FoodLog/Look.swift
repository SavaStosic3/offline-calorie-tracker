import SwiftUI

/// How the app looks now: the theme, and the highlight color Standard has. A view that uses one of its colors or fonts is
/// drawn again when it changes.
@Observable
final class Look {
    static let shared = Look()
    var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .standard {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme"); dress() }
    }
    var highlight = Highlight(rawValue: UserDefaults.standard.string(forKey: "highlight") ?? "") ?? .orange {
        didSet { UserDefaults.standard.set(highlight.rawValue, forKey: "highlight") }
    }

    /// UIKit draws the pages' titles and the segmented controls, and gets the theme's colors and font for them here: new ones
    /// from `appearance()`, and the bars on screen one by one. Segmented controls are made anew, by `segmented()`.
    func dress() {
        let bar = UINavigationBar.appearance(), segments = UISegmentedControl.appearance()
        let roots = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).compactMap(\.rootViewController)
        for b in [bar] + roots.flatMap(bars) { b.titleTextAttributes = text(17, .semibold, title: true, \.ink) }
        segments.selectedSegmentTintColor = color(\.accent)
        segments.backgroundColor = color(\.line)
        segments.setTitleTextAttributes(text(13, .medium, title: false, \.ink), for: .normal)
        segments.setTitleTextAttributes(text(13, .semibold, title: false, \.onAccent), for: .selected)
    }

    private func color(_ pick: (Palette) -> Int) -> UIColor? {
        theme.palettes.map { sided(light: pick($0.light), dark: pick($0.dark)) }
    }

    private func text(_ size: CGFloat, _ weight: UIFont.Weight, title: Bool, _ pick: (Palette) -> Int) -> [NSAttributedString.Key: Any]? {
        guard let color = color(pick) else { return nil }
        let plain = UIFont.systemFont(ofSize: size, weight: weight)
        let weight = theme == .citrus && !title ? .regular : weight     // Futura's bold is too wide for a segment
        let font = if let name = theme.font(title: title) {
            UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: name, .traits: [UIFontDescriptor.TraitKey.weight: weight]]), size: size)
        } else {
            plain.fontDescriptor.withDesign(theme.design(title: title) == .serif ? .serif : theme.design(title: title) == .rounded ? .rounded : .default)
                .map { UIFont(descriptor: $0, size: size) } ?? plain
        }
        return [.font: font, .foregroundColor: color]
    }

    /// By way of the controllers, because the bar of a tab that isn't showing is in no window.
    private func bars(in c: UIViewController) -> [UINavigationBar] {
        ((c as? UINavigationController).map { [$0.navigationBar] } ?? []) + (c.children + [c.presentedViewController].compactMap { $0 }).flatMap(bars)
    }
}

/// The theme's colors, by the names they have in `Palette`.
extension ShapeStyle where Self == Color {
    static var page: Color { Look.shared.theme.page }
    static var card: Color { Look.shared.theme.card }
    static var ink: Color { Look.shared.theme.ink }
    static var sub: Color { Look.shared.theme.sub }
    static var line: Color { Look.shared.theme.line }
    static var accent: Color { Look.shared.theme.accent(Look.shared.highlight) }
    static var onAccent: Color { Look.shared.theme.onAccent }
    /// For what iOS puts white on: switches and the calendar's chosen day.
    static var track: Color { Look.shared.theme.color(\.track, or: Look.shared.highlight.color) }
}

func hue(_ key: String, text: Bool = false) -> Color { Look.shared.theme.hue(key, text: text) }

/// The system's text sizes in the theme's font. They stand in for SwiftUI's own of the same names, so `.font(.headline)` follows the theme.
extension Font {
    static var title: Font { themed(.title, 28) }
    static var title2: Font { themed(.title2, 22) }
    static var title3: Font { themed(.title3, 20) }
    static var headline: Font { themed(.headline, 17).weight(.semibold) }
    static var body: Font { themed(.body, 17) }
    static var subheadline: Font { themed(.subheadline, 15) }
    static var footnote: Font { themed(.footnote, 13) }
    static var caption: Font { themed(.caption, 12) }
    static var caption2: Font { themed(.caption2, 11) }

    private static func themed(_ style: TextStyle, _ size: CGFloat) -> Font {
        let theme = Look.shared.theme, title = size > 17 || style == .headline
        return theme.font(title: title).map { .custom($0, size: size, relativeTo: style) } ?? .system(style, design: theme.design(title: title))
    }
}

extension View {
    /// A list or form's title and background. Its rows come from `Rows` or `Fields`.
    func page(_ title: String) -> some View { paper().navigationTitle(title).navigationBarTitleDisplayMode(.inline) }

    /// Only the background, which Standard leaves to iOS. The theme and accent are set here again because a page gets them from
    /// the row that opened it, and rows are made anew when the theme changes, which would leave an open page with the old ones.
    func paper() -> some View {
        let own = Look.shared.theme != .standard
        return scrollContentBackground(own ? .hidden : .automatic).background { if own { Color.page.ignoresSafeArea() } }
            .tint(.accent).environment(\.theme, Look.shared.theme)
    }

    /// A segmented picker. UIKit colors one only as it's made, so another theme makes another.
    func segmented() -> some View { pickerStyle(.segmented).id(Look.shared.theme) }

    /// A picker that iOS makes a menu, whose button is UIKit's too.
    func menu() -> some View { id(Color.accent) }
}

/// A list in the theme's colors.
struct Rows<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { List { content.modifier(Row()) } }
}

/// A form in the theme's colors.
struct Fields<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Form { content.modifier(Row()) }.closableKeyboard() }
}

extension View {
    func closableKeyboard() -> some View { modifier(ClosableKeyboard()) }
}

/// Number pads have no Return key, and in long texts Return starts a line. So the keyboard gets a Done button, and closes with a drag down.
/// Not in the keyboard's own toolbar: iOS 27 floats that over the text box, and here the page makes room for it.
private struct ClosableKeyboard: ViewModifier {
    @State private var typing = false

    func body(content: Content) -> some View {
        content.scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if typing {
                    Button(action: closeKeyboard) { Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule) }
                        .buttonStyle(.plain).foregroundStyle(.tint).background(.regularMaterial, in: .capsule)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16).padding(.vertical, 6)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}

/// Puts the keyboard away, whichever text box it's for.
func closeKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }

/// Standard's rows are left to iOS. A color set on a row is also given to its icon, value and button, so those get theirs back.
private struct Row: ViewModifier {
    func body(content: Content) -> some View {
        if Look.shared.theme == .standard { content } else {
            content.font(.body).foregroundStyle(.ink, .sub, .sub.opacity(0.6)).symbolRenderingMode(.monochrome)     // or a symbol takes all three
                .labelStyle(RowLabel()).labeledContentStyle(RowValue()).buttonStyle(RowButton())
                .listRowBackground(Look.shared.theme.edged ? AnyView(Edge()) : AnyView(Color.card)).listRowSeparatorTint(.line)
        }
    }
}

private struct RowLabel: LabelStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Label { configuration.title } icon: { configuration.icon.foregroundStyle(enabled ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.sub.opacity(0.6))) }
    }
}

private struct RowValue: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent { configuration.content.foregroundStyle(.sub) } label: { configuration.label.labelStyle(RowLabel()) }
    }
}

private struct RowButton: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let color = !enabled ? AnyShapeStyle(Color.sub.opacity(0.6)) : configuration.role == .destructive ? AnyShapeStyle(color(.over)) : AnyShapeStyle(.tint)
        Button(configuration).foregroundStyle(color, .sub, .sub.opacity(0.6)).symbolRenderingMode(.monochrome)
    }
}

/// SwiftUI's section, by the same name, with its header and footer in the theme's font and color too.
struct Section<Header: View, Content: View, Footer: View>: View {
    private let content: Content, header: Header, footer: Footer
    var body: some View { SwiftUI.Section { content } header: { header } footer: { footer } }

    init<H: View, F: View>(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> H, @ViewBuilder footer: () -> F) where Header == Note<H>, Footer == Note<F> {
        self.content = content(); self.header = Note(title: true, content: header()); self.footer = Note(content: footer())
    }
    init<H: View>(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> H) where Header == Note<H>, Footer == EmptyView {
        self.content = content(); self.header = Note(title: true, content: header()); footer = EmptyView()
    }
    init<F: View>(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> F) where Header == EmptyView, Footer == Note<F> {
        self.content = content(); header = EmptyView(); self.footer = Note(content: footer())
    }
    init(@ViewBuilder content: () -> Content) where Header == EmptyView, Footer == EmptyView {
        self.content = content(); header = EmptyView(); footer = EmptyView()
    }
    init(_ title: String, @ViewBuilder content: () -> Content) where Header == Note<Text>, Footer == EmptyView {
        self.init(content: content) { Text(title) }
    }
}

struct Note<Content: View>: View {
    var title = false
    let content: Content
    var body: some View {
        if Look.shared.theme == .standard { content } else {
            content.font(title ? .subheadline.weight(.semibold) : .footnote).foregroundStyle(.sub)
        }
    }
}

extension Theme {
    /// Cards with a line around them, or over them.
    fileprivate var edged: Bool { self == .enamel || self == .salt }
}

/// A row's background with its part of the line around the card: Enamel's rim, or the rule on top of Salt & Pepper's.
private struct Edge: UIViewRepresentable {
    func makeUIView(context: Context) -> Lines { Lines() }
    func updateUIView(_ v: Lines, context: Context) {
        let t = Look.shared.theme
        v.backgroundColor = UIColor(t.card)
        let side = UITraitCollection(userInterfaceStyle: context.environment.colorScheme == .dark ? .dark : .light)
        v.line.strokeColor = UIColor(t.accent(.blue)).resolvedColor(with: side).cgColor
        v.around = t == .enamel
        v.setNeedsLayout()
    }

    final class Lines: UIView {
        let line = CAShapeLayer()
        var around = false
        private var watch: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            line.fillColor = nil
            layer.addSublayer(line)
        }
        required init?(coder: NSCoder) { fatalError() }

        /// SwiftUI doesn't say which row this is, so it asks the list. When rows come or go the list's height changes, and it asks again.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            watch = window == nil ? nil : enclosing(UICollectionView.self)?.observe(\.contentSize) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.setNeedsLayout() }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            line.frame = bounds
            guard let list = enclosing(UICollectionView.self), let cell = enclosing(UICollectionViewCell.self), let at = list.indexPath(for: cell),
                  at.section < list.numberOfSections else { return }
            let first = at.item == 0, last = at.item == list.numberOfItems(inSection: at.section) - 1
            line.lineWidth = around ? 4 : 2             // the outer half is cut off
            let w = bounds.width, h = bounds.height, r: CGFloat = if #available(iOS 26, *) { 26 } else { 10 }, p = UIBezierPath()
            clipsToBounds = around                      // iOS doesn't cut it on a row that's swiped aside
            layer.cornerRadius = first || last ? r : 0
            layer.maskedCorners = [first ? [.layerMinXMinYCorner, .layerMaxXMinYCorner] : [], last ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] : []]
            if around {
                p.move(to: CGPoint(x: 0, y: last ? h - r : h))
                p.addLine(to: CGPoint(x: 0, y: first ? r : 0))
                if first {
                    p.addArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
                    p.addLine(to: CGPoint(x: w - r, y: 0))
                    p.addArc(withCenter: CGPoint(x: w - r, y: r), radius: r, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
                } else { p.move(to: CGPoint(x: w, y: 0)) }
                p.addLine(to: CGPoint(x: w, y: last ? h - r : h))
                if last {
                    p.addArc(withCenter: CGPoint(x: w - r, y: h - r), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: true)
                    p.addLine(to: CGPoint(x: r, y: h))
                    p.addArc(withCenter: CGPoint(x: r, y: h - r), radius: r, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
                }
            } else if first {
                p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0))
            }
            line.path = p.cgPath
        }

        private func enclosing<V: UIView>(_ type: V.Type) -> V? { sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? V }.first }
    }
}
