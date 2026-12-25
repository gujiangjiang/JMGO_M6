import SwiftUI

struct ProjectorCard: View {
    static let cornerRadius: CGFloat = 22
    let model: String
    let state: String
    let start: () -> Void

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                Canvas { c, size in
                    let scale = min(size.width / 240, size.height / 180)
                    c.translateBy(x: (size.width - 240 * scale) / 2, y: (size.height - 180 * scale) / 2)
                    c.scaleBy(x: scale, y: scale)
                    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                        Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
                    }
                    c.fill(oval(60, 131, 166, 24), with: .color(.black.opacity(0.32)))
                    var body = Path()
                    body.move(to: CGPoint(x: 62, y: 64))
                    body.addLine(to: CGPoint(x: 62, y: 116))
                    body.addCurve(to: CGPoint(x: 218, y: 116), control1: CGPoint(x: 62, y: 153), control2: CGPoint(x: 218, y: 153))
                    body.addLine(to: CGPoint(x: 218, y: 64))
                    c.fill(body, with: .linearGradient(Gradient(colors: [.gray, .black, Color(white: 0.23), .black]), startPoint: CGPoint(x: 62,y: 0), endPoint: CGPoint(x: 218,y: 0)))
                    let top = oval(62, 36, 156, 56)
                    c.fill(top, with: .linearGradient(Gradient(colors: [.white, .gray, Color(white: 0.24)]), startPoint: CGPoint(x: 72,y: 36), endPoint: CGPoint(x: 199,y: 92)))
                    c.stroke(top, with: .color(.white.opacity(0.65)), lineWidth: 1)
                    c.stroke(oval(128, 59, 24, 9), with: .color(.white.opacity(0.6)), lineWidth: 1)
                    for i in 0..<12 {
                        for j in 0..<5 {
                            c.fill(oval(143 + CGFloat(i)*5, 100 + CGFloat(j)*6 - CGFloat(i*i)/13, 2, 3), with: .color(.black))
                        }
                    }
                    c.fill(oval(85, 89, 40, 42), with: .color(.black))
                    let lens = CGPoint(x: 105, y: 110)
                    c.fill(oval(89, 93, 32, 34), with: .radialGradient(Gradient(colors: [.white, .cyan, .indigo, .black]), center: lens, startRadius: 4, endRadius: 17))
                    var beam = Path()
                    beam.addLines([CGPoint(x: 105,y: 101), CGPoint(x: 0,y: 41), CGPoint(x: 0,y: 174), CGPoint(x: 105,y: 119)])
                    c.fill(beam, with: .linearGradient(Gradient(colors: [.white, .cyan.opacity(0.45), .clear]), startPoint: lens, endPoint: CGPoint(x: 0,y: 110)))
                    c.fill(oval(53, 58, 104, 104), with: .radialGradient(Gradient(colors: [.white, .cyan.opacity(0.4), .clear]), center: lens, startRadius: 6, endRadius: 52))
                }.accessibilityHidden(true)
                VStack(spacing: 0) {
                    VStack {
                        Text(model).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                        Text(state).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }.multilineTextAlignment(.center).frame(maxHeight: .infinity)
                    Button(L("live_title"), action: start).buttonStyle(.glassProminent).tint(Design.accent)
                        .foregroundStyle(Design.onAccent).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(height: g.size.height / 3)
                }.frame(width: g.size.width * 0.42).padding(.trailing, Design.padSmall)
            }
        }.background(.thinMaterial, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
    }
}
