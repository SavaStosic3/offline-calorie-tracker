import SwiftUI

extension Color {
    /// The icon's orange, deep enough for white text. The welcome and trial pages keep it whatever the highlight color is.
    static let brand = Color(red: 0.8, green: 0.28, blue: 0.03)
}

/// The first page of the App Store version: a table seen from above, then the trial.
struct WelcomeView: View {
    let next: () -> Void
    @State private var set = false
    @ScaledMetric(relativeTo: .largeTitle) private var title = 42
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        TableTop(set: set)
                        HStack(spacing: 16) {
                            Cutlery(knife: false).fill(.white).frame(width: 36, height: 166)
                            Macros(progress: set ? 1 : 0).frame(width: 236, height: 236)
                            Cutlery(knife: true).fill(.white).frame(width: 36, height: 166)
                        }
                        .scaleEffect(set ? 1 : 0.85).opacity(set ? 1 : 0)
                    }
                    .frame(minHeight: 330, maxHeight: .infinity)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Know what's on your plate").font(.system(size: title, weight: .bold)).kerning(-0.8)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("Calories, macros, vitamins and minerals, logged in seconds. No account, no ads, and it works offline.")
                            .font(.title3).fixedSize(horizontal: false, vertical: true)
                        Button(action: next) { Text("Get started").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16) }
                            .foregroundStyle(Color.brand).background(.white, in: .capsule)
                            .buttonStyle(.plain).padding(.top, 16)
                    }
                    .foregroundStyle(.white).frame(maxWidth: 500, alignment: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                }
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Tablecloth() }
        .onAppear { withAnimation(still ? nil : .spring(duration: 1.1, bounce: 0.2)) { set = true } }
    }
}

struct Tablecloth: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.96, green: 0.47, blue: 0.09), .brand], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

/// Bowls from the starter recipes, reaching in from the edges.
struct TableTop: View {
    var set = true

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Plate("Turkey Meatballs with Whole-Wheat Spaghetti", x: 0, y: 0, r: 0.49, size: 210).position(x: set ? 24 : -120, y: h * 0.08)
            Plate("Chicken Kimchi Fried Rice", x: 0.006, y: -0.008, r: 0.455, size: 190).position(x: set ? w - 22 : w + 110, y: h * 0.14)
            Plate("Peanut Tofu Noodle Bowls", x: -0.046, y: -0.058, r: 0.385, size: 140).position(x: set ? 2 : -90, y: h * 0.82)
            Plate("Chicken Burrito Bowls", x: -0.027, y: 0.046, r: 0.372, size: 168).position(x: set ? w - 2 : w + 100, y: h * 0.8)
        }
    }
}

/// One bowl cut out of its photo: how far its middle is from the photo's, and its radius, as parts of the photo's short side.
struct Plate: View {
    let photo: UIImage?
    let x, y, r, size: CGFloat
    init(_ name: String, x: CGFloat, y: CGFloat, r: CGFloat, size: CGFloat) {
        (photo, self.x, self.y, self.r, self.size) = (UIImage(named: name + ".jpg"), x, y, r, size)
    }

    var body: some View {
        if let photo {
            let short = size / 2 / r        // the photo's short side on screen
            Image(uiImage: photo).resizable().scaledToFill().frame(width: short, height: short).offset(x: -x * short, y: -y * short)
                .frame(width: size, height: size).clipShape(.circle).shadow(color: .black.opacity(0.3), radius: 12, y: 8)
        }
    }
}

/// An empty white plate.
struct Dish: View {
    var body: some View {
        Circle().fill(Color(red: 0.98, green: 0.96, blue: 0.92)).shadow(color: .black.opacity(0.25), radius: 14, y: 10)
            .overlay { GeometryReader { g in Circle().fill(.white).padding(g.size.width * 0.1) } }
    }
}

/// The plate from the App Store header: a day's protein, carbs and fat.
struct Macros: View, Animatable {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            Dish()
            ForEach([(0.0, 0.30, Color(red: 0.56, green: 0.78, blue: 0.71)), (0.30, 0.76, Color(red: 0.95, green: 0.72, blue: 0.29)),
                     (0.76, 1.0, Color(red: 0.17, green: 0.15, blue: 0.38))], id: \.0) { a, b, color in
                Circle().trim(from: min(a + 0.008, progress), to: min(b - 0.008, progress)).stroke(color, lineWidth: w * 0.115)
                    .rotationEffect(.degrees(-90)).padding(w * 0.25)
            }
        }
    }
}

/// The icon's fork or knife. Drawn here, as in scripts/icon.swift, because Apple's symbols may not stand in for a logo.
nonisolated struct Cutlery: Shape {
    let knife: Bool

    func path(in r: CGRect) -> Path {
        let w = r.width * 2, h = r.height, x0 = r.minX - (knife ? r.width : 0)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: r.minY + y * h) }
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            Path(roundedRect: CGRect(origin: at(x - width / 2, y), size: CGSize(width: width * w, height: height * h)), cornerRadius: width * w / 2)
        }
        if knife {
            var blade = Path()
            blade.move(to: at(0.86, 0.03))
            blade.addCurve(to: at(0.64, 0.56), control1: at(0.70, 0.06), control2: at(0.62, 0.30))
            blade.addLine(to: at(0.86, 0.56))
            blade.closeSubpath()
            return blade.union(bar(0.82, 0.4, 0.11, 0.6))
        }
        var head = Path()
        head.move(to: at(0.08, 0.27))
        head.addLine(to: at(0.44, 0.27))
        head.addLine(to: at(0.44, 0.34))
        head.addCurve(to: at(0.26, 0.54), control1: at(0.44, 0.46), control2: at(0.36, 0.54))
        head.addCurve(to: at(0.08, 0.34), control1: at(0.16, 0.54), control2: at(0.08, 0.46))
        return [0.12, 0.26, 0.40].reduce(head.union(bar(0.26, 0.4, 0.11, 0.6))) { $0.union(bar($1, 0, 0.08, 0.36)) }
    }
}
