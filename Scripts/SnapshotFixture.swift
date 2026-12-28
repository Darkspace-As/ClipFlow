// Appended only in a temporary simulator checkout by snapshot.sh.
#if targetEnvironment(simulator)
extension Store {
    func snapshot(_ page:String) throws {
        if page.hasPrefix("empty") { return }
        let titles = ["在山海之间，等一场日落","把灵感留给明天","手边的设计书单 · 冬日特辑","一条安静的海岸线","最喜欢的城市散步路线","咖啡与周末的 24 小时","窗前的光","阅读笔记｜看不见的城市","回到森林里"]
        let names = ["光影志","林野","小宇宙","Echo","远行者","月白","周末画室","阿川","岛屿"]
        let sources = ["小红书","本机","GitHub","哔哩哔哩","微博","Instagram","小红书","本机","微博"]
        let folders = ["灵感","稍后阅读","工作","收藏"]
        let bodies = ["沿着海岸走向灯塔，最后一束光越过了山脊。","留一点时间给自己，把今天的片段写下来。","关于版式、字体和阅读节奏的六本书。"]
        clips = try titles.indices.map { i -> Clip in
            var c = Clip()
            c.title = titles[i]; c.author = names[i]; c.platform = sources[i]; c.markdown = bodies[i%3]
            c.personal.collection = folders[i%4]; c.personal.tags = ["旅行","生活","设计"][i%3]
            c.captured = Date.now.addingTimeInterval(-Double(i/3)*86400 - Double(i)*1480)
            c.bodyResult = .saved
            let dir = library.saved(c.id)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            if i != 1 && i != 7 {
                let image = UIGraphicsImageRenderer(size:CGSize(width:360,height:400)).image { context in
                    let t = CGFloat(i) * 0.127
                    let g = context.cgContext
                    let colors = [UIColor(hue:0.56+t.truncatingRemainder(dividingBy:0.35),saturation:0.42,brightness:0.87,alpha:1).cgColor, UIColor(hue:t,saturation:0.41,brightness:1,alpha:1).cgColor]
                    if let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,1]) {
                        g.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:100,y:290),options:.drawsAfterEndLocation)
                    }
                    g.setFillColor(UIColor(white:1,alpha:0.87).cgColor)
                    g.fillEllipse(in:CGRect(x:(i%2 == 0 ? 210 : 50),y:70,width:75,height:75))
                    for n in 0..<5 {
                        g.setFillColor(UIColor(hue:(0.54+t).truncatingRemainder(dividingBy:1),saturation:0.52,brightness:0.87-CGFloat(n)*0.14,alpha:1).cgColor)
                        g.move(to:CGPoint(x:0,y:400))
                        for x in 0...360 {
                            let y = 181 + 39 * Double(n) + 33 * sin(Double(x)/83 + Double(n+i))
                            g.addLine(to:CGPoint(x:Double(x),y:y))
                        }
                        g.addLine(to:CGPoint(x:360,y:400)); g.fillPath()
                    }
                }
                try image.pngData()?.write(to:dir.appending(path:"sample.png"))
                let json = #"{"id":"\#(UUID().uuidString)","role":"image","order":0,"path":"sample.png","result":"已保存"}"#
                c.assets = [try JSONDecoder().decode(Asset.self,from:Data(json.utf8))]
            }
            return c
        }
        if page == "folders" { area = .categories }
        if page == "search" { area = .search }
        if page == "stats" { area = .statistics }
        if page == "sidebar" { sidebar = true }
        if page == "capture" { pastePanel = true }
        if page == "settings" { area = .settings }
        if page == "reader" { selected = clips.first?.id }
    }
}
#endif
