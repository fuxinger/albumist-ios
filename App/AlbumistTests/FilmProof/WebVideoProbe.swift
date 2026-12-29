import Foundation
import Testing
import UIKit
import WebKit
@testable import Albumist

/// A263 (29.12.2026), Mac proof only: whether a web page inside the app may turn its drawn pictures into a video by itself
/// (WebCodecs), picture by picture and as slowly as it likes. Prints only, changes nothing in the app. Every step says at
/// once what it found and gives up after a while (the first try hung without a word, run 52577531505).
@Suite("A263: a web page writes a video (Mac proof only)", .enabled(if: FilmProofGate.isOn))
@MainActor
struct WebVideoProbe {
    final class Said: NSObject, WKScriptMessageHandler {
        var last = ""
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            last = "\(message.body)"
            print("A263_WEB \(last)")
        }
    }

    static let script = """
    const say = o => webkit.messageHandlers.said.postMessage(JSON.stringify(o));
    const within = (p, ms) => Promise.race([p, new Promise((_, no) => setTimeout(() => no('no answer in ' + ms + ' ms'), ms))]);
    async function make(codec, w, h, count) {
      const c = document.createElement('canvas'); c.width = w; c.height = h;
      const g = c.getContext('2d'); let n = 0, bytes = 0, bad = '';
      const e = new VideoEncoder({ output: k => { n++; bytes += k.byteLength; }, error: x => { bad = String(x).slice(0, 90); } });
      e.configure({ codec, width: w, height: h, bitrate: 1e7, framerate: 60 });
      const t = performance.now();
      try {
        for (let i = 0; i < count && !bad; i++) {
          g.fillStyle = `hsl(${i * 3} 60% 50%)`; g.fillRect(0, 0, w, h); g.fillStyle = '#fff'; g.fillRect(i * 8, 200, 90, 90);
          const f = new VideoFrame(c, { timestamp: i * 1e6 / 60, duration: 1e6 / 60 });
          e.encode(f, { keyFrame: i % 60 === 0 }); f.close();
          if (i % 10 === 9) await within(e.flush(), 8000);
        }
      } catch (x) { bad = bad || String(x).slice(0, 90); }
      say({ made: codec, w, h, asked: count, pictures: n, kb: Math.round(bytes / 1024), ms: Math.round(performance.now() - t), bad });
    }
    (async () => {
      say({ secure: isSecureContext, encoder: typeof VideoEncoder, recorder: typeof MediaRecorder, webgpu: 'gpu' in navigator,
            shown: document.visibilityState });
      if (typeof VideoEncoder === 'undefined') { say({ done: 1 }); return; }
      const all = ['avc1.42001f', 'avc1.640033', 'hvc1.1.6.L93.B0', 'hvc1.1.6.L150.B0', 'vp09.00.41.08', 'av01.0.08M.08'];
      const good = [];
      for (const codec of all) {
        try {
          const s = await within(VideoEncoder.isConfigSupported({ codec, width: 640, height: 1136, bitrate: 1e7, framerate: 60 }), 5000);
          if (s.supported) good.push(codec);
          say({ codec, supported: s.supported });
        } catch (x) { say({ codec, error: String(x).slice(0, 90) }); }
      }
      for (const codec of good) { await make(codec, 640, 1136, 60); }
      if (good.includes('avc1.640033')) await make('avc1.640033', 1080, 1920, 120);
      if (good.includes('hvc1.1.6.L150.B0')) await make('hvc1.1.6.L150.B0', 1080, 1920, 120);
      say({ done: 1 });
    })();
    """

    @Test(.timeLimit(.minutes(4)))
    func pageWritesVideo() async throws {
        let said = Said()
        let setup = WKWebViewConfiguration()
        setup.userContentController.add(said, name: "said")
        let view = WKWebView(frame: CGRect(x: 0, y: 100, width: 200, height: 300), configuration: setup)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        view.loadHTMLString("<!doctype html><title>x</title><body>x<script>\(Self.script)</script>", baseURL: URL(string: "https://localhost/"))
        for _ in 0..<200 where !said.last.contains("done") { try await Task.sleep(for: .seconds(1)) }
        #expect(said.last.contains("done"), "The page fell silent after: \(said.last)")
    }
}
