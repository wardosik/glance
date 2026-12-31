import AppKit
let source = try Data(contentsOf: URL(fileURLWithPath:"site/glance.svg"))
let folder = URL(fileURLWithPath:"build/Glance.iconset")
try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for factor in 1...2 {
        let px = size * factor
        // Keep through 512 physical pixels for a menu-bar app.
        let name = "icon_\(size)x\(size)"+(factor == 2 ? "@2x" : "")+".png"
        if px > 512 {
            let prior = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:prior.path) { try FileManager.default.removeItem(at:prior) }
            continue
        }
        let image = NSImage(data:source)!
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let edge = CGFloat(px)*0.049
        image.draw(in:CGRect(x:edge,y:edge,width:CGFloat(px)-2*edge,height:CGFloat(px)-2*edge))
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
