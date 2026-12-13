import SwiftUI

struct Sky: View {
    // This resource is copied as a standalone PNG into both bundles.
    private static let mist = Bundle.main.path(forResource:"Mist",ofType:"png").flatMap { UIImage(contentsOfFile:$0) }
    var reading: Reading?
    var compact = false
    var widget = false
    var body: some View {
        let sun = reading?.sky == "晴", rain = reading?.sky == "雨"
        let colors: [Color] = widget && !sun ? [Color(red:0.4,green:0.47,blue:0.56), Color(red:0.22,green:0.28,blue:0.36)] :
            sun ? [Color(red:0.09,green:0.41,blue:0.73), Color(red:0.24,green:0.6,blue:0.9), Color(red:0.09,green:0.32,blue:0.6)] :
            rain ? [Color(red:0.13,green:0.24,blue:0.38), Color(red:0.29,green:0.43,blue:0.59), Color(red:0.11,green:0.2,blue:0.34)] :
            [Color(red:0.28,green:0.42,blue:0.6), Color(red:0.47,green:0.58,blue:0.7), Color(red:0.16,green:0.28,blue:0.46)]
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                if let mist = Self.mist {
                    Image(uiImage:mist).resizable()
                    .blendMode(.screen)
                    .accessibilityHidden(true)
                    .frame(width: geo.size.width, height: geo.size.height * (compact ? 1.45 : 0.36))
                    .opacity(widget ? 0.21 : compact ? 0.29 : sun ? 0.68 : 0.31)
                    .position(x: geo.size.width/2, y: geo.size.height * (compact ? 0.42 : 0.20))
                }
                if compact { Color.black.opacity(widget ? 0.16 : 0.09) }
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
    }
}

struct Trace: View {
    let reading: Reading
    let style: LineStyle
    var faint = false
    var body: some View {
        Canvas { context, size in
            let graph = reading.graph()
            guard graph.points.count > 1, style != .hidden else { return }
            let w = size.width - (faint ? 0 : 30)
            do {
                let y = graph.zero * size.height
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0,y: y))
                baseline.addLine(to: CGPoint(x: w,y: y))
                context.stroke(baseline, with: .color(.white.opacity(0.42)), style: StrokeStyle(lineWidth: 0.7,dash: [3,3]))
                if !faint { context.draw(Text("0%").font(.caption2).foregroundColor(.white), at: CGPoint(x: w+16,y: y)) }
            }
            var path = Path()
            var last: CGPoint?
            for s in graph.points {
                let p = CGPoint(x: s.x*w,y: s.value*size.height)
                if let q = last {
                    if style == .smooth {
                        let mid = (p.x+q.x)/2
                        path.addCurve(to: p, control1: CGPoint(x: mid,y: q.y), control2: CGPoint(x: mid,y: p.y))
                    } else { path.addLine(to: p) }
                } else { path.move(to: p) }
                last = p
            }
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.25,lineJoin: .round))
            if let p = last {
                context.fill(Path(ellipseIn: CGRect(x:p.x-2.6,y:p.y-2.6,width:5.2,height:5.2)),with:.color(.white))
            }
        }.accessibilityHidden(true)
    }
}
