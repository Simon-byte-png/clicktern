import AppKit
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels=size*scale
        let image=NSImage(size:NSSize(width:pixels,height:pixels))
        image.lockFocus()
        let s=CGFloat(pixels)
        NSColor(calibratedRed:0.09,green:0.37,blue:0.28,alpha:1).setFill()
        NSBezierPath(roundedRect:NSRect(x:s*0.04,y:s*0.04,width:s*0.92,height:s*0.92),xRadius:s*0.22,yRadius:s*0.22).fill()
        NSColor.white.setStroke()
        let box=NSBezierPath(roundedRect:NSRect(x:s*0.23,y:s*0.28,width:s*0.54,height:s*0.44),xRadius:s*0.07,yRadius:s*0.07)
        box.lineWidth=s*0.045;box.stroke()
        NSColor(calibratedRed:0.70,green:0.96,blue:0.52,alpha:1).setFill()
        let pointer=NSBezierPath();pointer.move(to:NSPoint(x:s*0.46,y:s*0.61));pointer.line(to:NSPoint(x:s*0.48,y:s*0.32));pointer.line(to:NSPoint(x:s*0.56,y:s*0.41));pointer.line(to:NSPoint(x:s*0.67,y:s*0.43));pointer.close();pointer.fill()
        image.unlockFocus()
        let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
        let data=bitmap.representation(using:.png,properties:[:])!
        try data.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(scale==2 ? "@2x":"").png"))
    }
}
