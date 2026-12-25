// Local display only. Render the existing helper's QR modules in memory.
import AppKit

final class CodeView: NSView {
    let size: Int
    let modules: [(Int,Int)]
    override var isFlipped: Bool { true }
    init?(_ svg: String, side: CGFloat) {
        guard let edge = svg.firstMatch(of: /viewBox="0 0 (\d+) (\d+)"/),
              let count = Int(edge.1), (29...185).contains(count), edge.1 == edge.2 else { return nil }
        let cells = svg.matches(of: /M(\d+) (\d+)h1v1h-1z/).compactMap { m -> (Int,Int)? in
            guard let x = Int(m.1), let y = Int(m.2), x < count, y < count else { return nil }
            return (x,y)
        }
        guard cells.count > 100 else {return nil}
        size = count
        modules = cells
        super.init(frame: NSRect(x:0,y:0,width:side,height:side))
    }
    required init?(coder: NSCoder) {fatalError()}
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        NSGraphicsContext.current?.shouldAntialias = false
        NSColor.black.setFill()
        let scale = window?.backingScaleFactor ?? 1
        let unit = floor(bounds.width * scale / CGFloat(size)) / scale
        let pad = floor((bounds.width - CGFloat(size)*unit)*scale/2)/scale
        for (x,y) in modules {
            NSRect(x:pad+CGFloat(x)*unit,y:pad+CGFloat(y)*unit,width:unit,height:unit).fill()
        }
    }
}
final class ScanDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var panel: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        let side = min(450, max(215, (NSScreen.main?.visibleFrame.height ?? 800) - 270))
        guard let data = String(data:FileHandle.standardInput.readDataToEndOfFile(),encoding:.utf8),
              let code = CodeView(data,side:side) else { exit(1) }
        let height = side+200
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:540,height:height),styleMask:[.titled,.closable,.miniaturizable], backing:.buffered, defer:false)
        panel = window
        window.title = "无敌布丁 · 百度网盘"
        window.delegate = self
        window.sharingType = .none
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        func label(_ text:String,_ top:CGFloat,_ size:CGFloat,_ bold:Bool=false) {
            let l = NSTextField(labelWithString:text)
            l.font = .systemFont(ofSize:size,weight:bold ? .semibold : .regular)
            l.alignment = .center
            l.frame = NSRect(x:5,y:height-top-30,width:530,height:30)
            window.contentView!.addSubview(l)
        }
        label("用手机上的「无敌布丁」扫码",14,23,true)
        label("点右上角 ⚙ 设置 → 百度网盘 → 扫码连接百度网盘",51,16)
        label("如果首页有「扫码连接百度网盘」，直接点它就行",77,14)
        code.setFrameOrigin(NSPoint(x:(540-side)/2,y:91))
        window.contentView!.addSubview(code)
        label("仅限本人扫码，请勿截图或转发。此窗口将在 10 分钟后关闭。",side+116,13)
        let button = NSButton(title:"已扫码，关闭窗口",target:self,action:#selector(finish))
        button.bezelStyle = .rounded
        button.frame = NSRect(x:170,y:11,width:200,height:36)
        window.contentView!.addSubview(button)
        window.center()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        Timer.scheduledTimer(withTimeInterval:1,repeats:false){ _ in
            print("Local QR visible: \(window.isVisible), front: \(window.isKeyWindow)")
            fflush(stdout)
        }
        Timer.scheduledTimer(withTimeInterval:600,repeats:false){ _ in NSApp.terminate(nil) }
    }
    @objc func finish(){ NSApp.terminate(nil) }
    func windowWillClose(_ n:Notification){ NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = ScanDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
