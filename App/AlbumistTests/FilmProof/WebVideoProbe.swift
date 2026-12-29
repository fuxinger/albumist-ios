import Foundation
import Testing
import WebKit
@testable import Albumist

/// A263 (29.12.2026), Mac proof only: whether a web page inside the app may turn its drawn pictures into a video by itself
/// (WebCodecs), picture by picture and as slowly as it likes. Prints only, changes nothing in the app.
@Suite("A263: a web page writes a video (Mac proof only)", .enabled(if: FilmProofGate.isOn))
@MainActor
struct WebVideoProbe {
    static let script = """
    const o = { secure: isSecureContext, encoder: typeof VideoEncoder, recorder: typeof MediaRecorder, webgpu: 'gpu' in navigator };
    if (typeof VideoEncoder === 'undefined') return JSON.stringify(o);
    for (const codec of ['avc1.640033', 'hvc1.1.6.L150.B0', 'vp09.00.41.08', 'av01.0.08M.08']) {
      try {
        const s = await VideoEncoder.isConfigSupported({ codec, width: 1080, height: 1920, bitrate: 1e7, framerate: 60 });
        o[codec] = s.supported;
      } catch (e) { o[codec] = String(e).slice(0, 60); }
    }
    for (const codec of ['avc1.640033', 'hvc1.1.6.L150.B0']) {
      if (o[codec] !== true) continue;
      const c = document.createElement('canvas'); c.width = 1080; c.height = 1920;
      const g = c.getContext('2d'); let n = 0, bytes = 0, bad = '';
      const e = new VideoEncoder({ output: k => { n++; bytes += k.byteLength; }, error: x => { bad = String(x).slice(0, 80); } });
      e.configure({ codec, width: 1080, height: 1920, bitrate: 1e7, framerate: 60 });
      const t = performance.now();
      for (let i = 0; i < 120 && !bad; i++) {
        g.fillStyle = `hsl(${i * 3} 60% 50%)`; g.fillRect(0, 0, 1080, 1920); g.fillStyle = '#fff'; g.fillRect(i * 8, 400, 90, 90);
        const f = new VideoFrame(c, { timestamp: i * 1e6 / 60, duration: 1e6 / 60 });
        e.encode(f, { keyFrame: i % 60 === 0 }); f.close();
        while (e.encodeQueueSize > 6) await new Promise(r => setTimeout(r, 2));
      }
      if (!bad) await e.flush();
      o['made_' + codec.slice(0, 4)] = { pictures: n, kb: Math.round(bytes / 1024), ms: Math.round(performance.now() - t), bad };
    }
    return JSON.stringify(o);
    """

    @Test(.timeLimit(.minutes(3)))
    func pageWritesVideo() async throws {
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 300))
        view.loadHTMLString("<!doctype html><title>x</title><body>", baseURL: URL(string: "https://albumist.invalid/"))
        for _ in 0..<100 where view.isLoading { try await Task.sleep(for: .milliseconds(100)) }
        let answer = try await view.callAsyncJavaScript(Self.script, contentWorld: .page)
        print("A263_WEB \(answer as? String ?? "nil")")
    }
}
