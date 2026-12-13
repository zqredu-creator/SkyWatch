import SwiftUI

struct Detail: View {
    @EnvironmentObject var model: Model
    @Environment(\.dynamicTypeSize) var size
    let place: Place
    var body: some View {
        let r = place.reading
        let style = model.library.style
        ScrollView(showsIndicators:false) {
            VStack(spacing:12) {
                VStack(spacing:0) {
                    Text(place.alias).font(.title)
                    Text(r?.current.degrees ?? "—°").font(.largeTitle.weight(.light)).scaleEffect(1.42)
                        .lineLimit(1).minimumScaleFactor(0.42).frame(maxWidth: .infinity).padding(.horizontal,50).padding(.vertical,12)
                    Stamp(place:place)
                }.padding(.bottom,6).shadow(color:.black.opacity(0.15),radius:4)
                Tile(title:"今日温变", icon:r?.icon ?? "questionmark") {
                    ViewThatFits(in:.horizontal) {
                        HStack(alignment:.firstTextBaseline,spacing:18) { changes(r) }.fixedSize()
                        VStack(alignment:.leading) { changes(r) }
                    }
                    Text(r?.summary ?? "暂无温变记录。").font(.subheadline)
                    if let r, r.samples.count > 1, style != .hidden {
                        Trace(reading:r,style:style).frame(height:68).padding(.top,8)
                    }
                }
                Tile(title:"今日温度范围",icon:"thermometer.medium") {
                    if let r {
                        HStack {
                            Text(r.low.degrees)
                            GeometryReader { geo in
                                Capsule().fill(LinearGradient(colors:[.cyan,.white,.yellow.opacity(0.9)],startPoint:.leading,endPoint:.trailing)).frame(height:5)
                                    .overlay(alignment:.leading) {
                                        Circle().fill(.white).frame(width:10,height:10).shadow(radius:1)
                                            .offset(x:max(0,geo.size.width-10)*r.position)
                                    }
                            }.frame(minWidth:42).frame(height:5)
                            Text(r.high.degrees)
                        }.font(.title3).minimumScaleFactor(0.55).lineLimit(1)
                    }
                    Text(r?.rangeNote ?? "暂无温度记录。").font(.subheadline)
                }
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(alignment:.top,spacing:12))
                layout {
                    if let cost = place.cost {
                        Tile(title:"体感温度",icon:"wind") {
                            Text(cost.degrees).font(.title).lineLimit(1).minimumScaleFactor(0.45)
                            Text(r?.feeling(cost) ?? "已记录体感。").font(.footnote)
                        }
                    }
                    if let count = place.count {
                        Tile(title:"花粉计数",icon:"allergens") {
                            Text(count.amount).font(.title).lineLimit(1).minimumScaleFactor(0.45)
                            Text(count == 0 ? "当前计数为零。" : "已填写当前数量。").font(.footnote)
                        }
                    }
                }
            }.padding(.horizontal,18).padding(.bottom,36)
        }.foregroundStyle(.white).monospacedDigit()
    }
    @ViewBuilder func changes(_ r: Reading?) -> some View {
        Text(r.map { $0.change.signedDegrees } ?? "—°").font(.largeTitle)
        Text(r.map { $0.percent.signed + "%" } ?? "—%").font(.title2)
    }
}
struct Tile<Content: View>: View {
    let title, icon: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Label(title,systemImage:icon).font(.subheadline.weight(.medium)).opacity(0.9)
            content()
        }.frame(maxWidth:.infinity,alignment:.leading).padding(17)
            .background(.white.opacity(0.115),in:RoundedRectangle(cornerRadius:19))
    }
}
