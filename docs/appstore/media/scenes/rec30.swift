import Cocoa
import ScreenCaptureKit
// rec30 SECONDS OUT.mp4 X Y W H [DISPLAY] [SCALE]: a part of a display (points) at a steady 30 frames a second, with the real pointer, through ffmpeg.
// OUT.mp4.log: the frame of every press of the mouse button or of a modifier key.
let a = CommandLine.arguments, span = Double(a[1])!, out = a[2], r = CGRect(x: Double(a[3])!, y: Double(a[4])!, width: Double(a[5])!, height: Double(a[6])!)
let dn = a.count > 7 ? Int(a[7])! : 0, k = a.count > 8 ? Double(a[8])! : 2, W = Int(r.width * k), H = Int(r.height * k)
signal(SIGPIPE, SIG_IGN)
let ff = Process(), pipe = Pipe(); ff.executableURL = URL(fileURLWithPath: NSHomeDirectory() + "/med/ffmpeg")
ff.arguments = ["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "nv12", "-s", "\(W)x\(H)", "-r", "30", "-color_range", "tv", "-colorspace", "bt709", "-i", "-", "-c:v", "libx264", "-preset", "ultrafast", "-qp", "8", "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", out]
ff.standardInput = pipe; try! ff.run(); let fd = pipe.fileHandleForWriting.fileDescriptor
let lock = NSLock(); var last: CVPixelBuffer?, real = 0
final class O: NSObject, SCStreamOutput {
  func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
    guard let i = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, let st = i[.status] as? Int, st == SCFrameStatus.complete.rawValue, let p = CMSampleBufferGetImageBuffer(b) else { return }
    lock.lock(); last = p; real += 1; lock.unlock() } }
func put(_ p: CVPixelBuffer) { CVPixelBufferLockBaseAddress(p, .readOnly)
  for (n, h) in [(0, H), (1, H / 2)] { let q = CVPixelBufferGetBaseAddressOfPlane(p, n)!, s = CVPixelBufferGetBytesPerRowOfPlane(p, n)
    var buf = Data(capacity: W * h); for y in 0..<h { buf.append(Data(bytesNoCopy: q + y * s, count: W, deallocator: .none)) }
    buf.withUnsafeBytes { b in var o = 0; while o < b.count { let w = write(fd, b.baseAddress! + o, b.count - o); if w <= 0 { exit(2) }; o += w } } }
  CVPixelBufferUnlockBaseAddress(p, .readOnly) }
let o = O(); var keep: SCStream?
SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { c, e in
  guard let ds = c?.displays.sorted(by: { $0.frame.minX < $1.frame.minX }), ds.count > dn else { print("no display", e as Any); exit(1) }
  let g = SCStreamConfiguration(); g.sourceRect = r; g.width = W; g.height = H; g.minimumFrameInterval = CMTime(value: 1, timescale: 60); g.queueDepth = 8
  g.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; g.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2; g.colorSpaceName = CGColorSpace.sRGB; g.showsCursor = true
  let s = SCStream(filter: SCContentFilter(display: ds[dn], excludingWindows: []), configuration: g, delegate: nil)
  keep = s; try! s.addStreamOutput(o, type: .screen, sampleHandlerQueue: DispatchQueue(label: "f"))
  s.startCapture { e in if let e = e { print("no capture", e); exit(1) }
    Thread.detachNewThread { while true { lock.lock(); let r = last != nil; lock.unlock(); if r { break }; usleep(1000) }
      let t0 = ProcessInfo.processInfo.systemUptime, n = Int(span * 30); var log = "t0 \(t0)\n", down = false, key = false, late = 0.0
      FileManager.default.createFile(atPath: out + ".on", contents: nil)
      for f in 0..<n { let due = t0 + Double(f) / 30, now = ProcessInfo.processInfo.systemUptime
        if now < due { usleep(useconds_t((due - now) * 1e6)) } else { late = max(late, now - due) }
        lock.lock(); let p = last!; lock.unlock(); put(p)
        let d = CGEventSource.buttonState(.hidSystemState, button: .left) || CGEventSource.buttonState(.hidSystemState, button: .right) || CGEventSource.buttonState(.combinedSessionState, button: .left) || CGEventSource.buttonState(.combinedSessionState, button: .right)
        let m = CGEventSource.flagsState(.combinedSessionState).contains(.maskControl)
        if d != down { log += "\(f) \(d ? "down" : "up")\n"; down = d }; if m != key { log += "\(f) key \(m ? "down" : "up")\n"; key = m } }
      try? pipe.fileHandleForWriting.close(); ff.waitUntilExit()
      print("frames \(n), new ones \(real), latest \(Int(late * 1000)) ms late"); try? log.write(toFile: out + ".log", atomically: true, encoding: .utf8); try? FileManager.default.removeItem(atPath: out + ".on"); exit(0) } } }
withExtendedLifetime(o) { RunLoop.main.run() }
