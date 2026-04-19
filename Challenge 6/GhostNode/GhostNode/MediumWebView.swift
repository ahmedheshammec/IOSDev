import SwiftUI
import WebKit

// MARK: - UIViewRepresentable

struct MediumWebView: UIViewRepresentable {

    enum Content {
        /// Loaded directly from a fetched HTML string (temp mode — images are remote)
        case htmlString(String)
        /// Loaded from a saved article folder; WKWebView gets file read access
        case localFile(folder: URL)
    }

    let content: Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()

        // Register copy-to-clipboard message handler
        cfg.userContentController.add(context.coordinator, name: "copyCode")

        // Inject our custom CSS at document end
        cfg.userContentController.addUserScript(
            WKUserScript(source: cssInjectionJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )

        // Inject copy buttons for code blocks
        cfg.userContentController.addUserScript(
            WKUserScript(source: copyButtonJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )

        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.scrollView.contentInsetAdjustmentBehavior = .always
        webView.isOpaque = false
        webView.backgroundColor = .clear

        loadContent(into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Guard against redundant reloads
        let key: String
        switch content {
        case .htmlString(let html):  key = "str:\(html.hashValue)"
        case .localFile(let folder): key = "file:\(folder.path)"
        }
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        loadContent(into: webView)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "copyCode")
    }

    // MARK: - Private

    private func loadContent(into webView: WKWebView) {
        switch content {
        case .htmlString(let html):
            webView.loadHTMLString(html, baseURL: nil)
        case .localFile(let folder):
            let indexURL = folder.appendingPathComponent("index.html")
            webView.loadFileURL(indexURL, allowingReadAccessTo: folder)
        }
    }

    // MARK: - Coordinator

    class Coordinator: NSObject, WKScriptMessageHandler {
        var lastKey: String = ""

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "copyCode", let text = message.body as? String else { return }
            UIPasteboard.general.string = text
        }
    }
}

// MARK: - CSS Injection JavaScript

/// Builds a JS snippet that appends our custom <style> tag to the document head.
private let cssInjectionJS: String = {
    // Escape for safe embedding inside a JS template literal
    var css = mediumReaderCSS
    css = css.replacingOccurrences(of: "\\",  with: "\\\\")
    css = css.replacingOccurrences(of: "`",   with: "\\`")
    css = css.replacingOccurrences(of: "${",  with: "\\${")
    return """
    (function() {
      if (document.getElementById('gn-medium-css')) return;
      var s = document.createElement('style');
      s.id = 'gn-medium-css';
      s.textContent = `\(css)`;
      document.head.appendChild(s);
    })();
    """
}()

// MARK: - Copy Button JavaScript

/// Replaces any existing .hljs-copy buttons (Freedium's own, which use
/// navigator.clipboard and fail in WKWebView's null-origin context) with
/// our native message-handler version that writes to UIPasteboard.
/// Runs immediately AND after window.load to catch dynamically rendered blocks.
private let copyButtonJS = """
(function() {
  function addCopyButtons() {
    document.querySelectorAll('pre').forEach(function(block) {
      // Always remove any pre-existing copy button (Freedium's or ours)
      // so we can install our native handler version.
      var existing = block.querySelector('.hljs-copy');
      if (existing) existing.remove();

      var btn = document.createElement('button');
      btn.className = 'hljs-copy';
      btn.textContent = 'Copy';
      btn.addEventListener('click', function(e) {
        e.stopPropagation();
        var code = block.querySelector('code');
        var text = (code ? code : block).innerText;
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyCode) {
            window.webkit.messageHandlers.copyCode.postMessage(text);
          }
        } catch(err) {}
        btn.textContent = 'Copied ✓';
        setTimeout(function() { btn.textContent = 'Copy'; }, 2000);
      });
      block.insertBefore(btn, block.firstChild);
    });
  }
  addCopyButtons();
  window.addEventListener('load', addCopyButtons);
})();
"""

// MARK: - Embedded CSS (from style.css)

private let mediumReaderCSS = """
:root {
  color-scheme: light dark;
  --bg: #f5f7fb;
  --surface: #ffffff;
  --surface-soft: #f8fafc;
  --text: #111827;
  --text-muted: #4b5563;
  --heading: #0f172a;
  --border: #dbe3ee;
  --border-strong: #c8d3e1;
  --link: #0f766e;
  --link-hover: #115e59;
  --code-bg: #f6f8fa;
  --inline-code-bg: #f0f3f6;
  --code-border: #d0d7de;
  --code-fg: #f5f5f5;
  --blockquote-bg: #f2f7f7;
  --shadow: 0 12px 36px rgba(15, 23, 42, 0.08);
  --radius: 14px;
}

@media (prefers-color-scheme: dark) {
  :root {
    --bg: #0b1220;
    --surface: #111827;
    --surface-soft: #1a2332;
    --text: #e5e7eb;
    --text-muted: #c1c8d3;
    --heading: #f8fafc;
    --border: #2b3648;
    --border-strong: #3a475e;
    --link: #5eead4;
    --link-hover: #99f6e4;
    --code-bg: #161b22;
    --inline-code-bg: #21262d;
    --code-border: #30363d;
    --code-fg: #f5f5f5;
    --blockquote-bg: #0f1d2d;
    --shadow: 0 16px 40px rgba(0, 0, 0, 0.35);
  }
}

* {
  box-sizing: border-box;
}

html {
  scroll-behavior: smooth;
}

body {
  margin: 0;
  background: radial-gradient(circle at top, color-mix(in oklab, var(--surface-soft) 65%, transparent), transparent 55%), var(--bg);
  color: var(--text);
  line-height: 1.65;
  text-rendering: optimizeLegibility;
  -webkit-font-smoothing: antialiased;
}

a {
  color: var(--link);
  text-decoration-thickness: 0.08em;
  text-underline-offset: 0.16em;
}

a:hover {
  color: var(--link-hover);
}

img,
video,
iframe {
  max-width: 100%;
}

body > .container.w-full.pt-20 {
  width: min(860px, calc(100vw - 2rem));
  max-width: 860px;
  background: color-mix(in oklab, var(--surface) 92%, transparent);
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: 22px;
  box-shadow: var(--shadow);
  margin: 1rem auto 2.5rem;
  padding-top: 1rem !important;
  padding-left: clamp(16px, 2vw, 28px);
  padding-right: clamp(16px, 2vw, 28px);
}

.main-content {
  letter-spacing: -0.01em;
  font-family: Georgia, Cambria, "Times New Roman", Times, serif;
  color: var(--text);
  font-size: clamp(1rem, 0.98rem + 0.15vw, 1.08rem);
}

.main-content > * {
  max-width: 100%;
}

.main-content p,
.main-content li {
  color: var(--text);
}

.main-content h1,
.main-content h2,
.main-content h3,
.main-content h4,
.main-content h5,
.main-content h6 {
  color: var(--heading);
  line-height: 1.2;
  letter-spacing: -0.02em;
  scroll-margin-top: 84px;
}

.main-content h2,
.main-content h3,
.main-content h4 {
  margin-top: 2.2rem;
}

.main-content p + p,
.main-content p + ul,
.main-content p + ol,
.main-content ul + p,
.main-content ol + p,
.main-content pre + p {
  margin-top: 1rem;
}

.main-content ul,
.main-content ol {
  padding-left: 1.35rem;
}

.main-content li + li {
  margin-top: 0.35rem;
}

.main-content blockquote {
  margin: 1.25rem 0;
  padding: 0.9rem 1rem;
  border-left: 4px solid var(--link);
  background: var(--blockquote-bg);
  border-radius: 10px;
  color: var(--text-muted);
}

.main-content hr {
  border: 0;
  border-top: 1px solid var(--border);
  margin: 2rem 0;
}

.main-content pre {
  font-size: 0.9rem;
  line-height: 1.5;
  background: var(--code-bg);
  border: 1px solid var(--code-border);
  border-radius: 12px;
  padding: 0;
  overflow: auto;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.02);
}

.main-content pre code {
  display: block;
  padding: 0.9rem 1rem;
  color: var(--code-fg);
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace;
  font-size: 0.86rem;
}

.main-content pre code.hljs,
.main-content .hljs {
  background: var(--code-bg) !important;
  color: var(--code-fg) !important;
  border-radius: 0 0 12px 12px;
}

.main-content pre code *,
.main-content pre code.hljs *,
.main-content .hljs * {
  color: inherit !important;
}

.main-content p code,
.main-content li code,
.main-content td code,
.main-content th code {
  font-size: 0.9em;
  padding: 0.12em 0.38em;
  border-radius: 6px;
  background: var(--inline-code-bg);
  border: 1px solid var(--code-border);
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace;
  word-break: break-word;
}

.main-content figure,
.main-content .responsive-object {
  margin: 1.25rem 0;
}

.main-content img {
  border-radius: 12px;
  height: auto;
}

.main-content figcaption {
  color: var(--text-muted);
  font-size: 0.9rem;
}

.main-content table {
  width: 100%;
  border-collapse: collapse;
  margin: 1rem 0;
  border: 1px solid var(--border);
  border-radius: 10px;
  overflow: hidden;
  display: block;
  overflow-x: auto;
}

.main-content thead {
  background: color-mix(in oklab, var(--surface-soft) 85%, transparent);
}

.main-content th,
.main-content td {
  border: 1px solid var(--border);
  padding: 0.65rem 0.75rem;
  text-align: left;
  vertical-align: top;
}

.main-content th {
  color: var(--heading);
}

.main-content .items-center.p-2.overflow-hidden.border {
  border: 1px solid var(--border-strong) !important;
  border-radius: var(--radius);
  background: color-mix(in oklab, var(--surface) 94%, transparent);
  box-shadow: 0 6px 24px rgba(15, 23, 42, 0.05);
}

.main-content .items-center.p-2.overflow-hidden.border a {
  color: inherit;
  text-decoration: none;
}

.main-content .items-center.p-2.overflow-hidden.border a:hover h2 {
  color: var(--link);
}

.main-content .items-center.p-2.overflow-hidden.border h2,
.main-content .items-center.p-2.overflow-hidden.border h3,
.main-content .items-center.p-2.overflow-hidden.border p {
  margin: 0;
}

.responsive-object {
  position: relative;
  height: 0;
  overflow: hidden;
  margin: 10px 0;
  border-radius: 12px;
}

.responsive-object iframe {
  position: absolute;
  top: 0;
  left: 0;
  width: 100%;
  height: 100%;
  border: 0;
}

.hljs-copy {
  float: right;
  cursor: pointer;
  border: 1px solid var(--code-border);
  border-radius: 8px;
  margin: 0.5rem 0.5rem 0 0;
  padding: 0.3rem 0.55rem;
  color: var(--text);
  background: color-mix(in oklab, var(--surface-soft) 90%, transparent);
  font-size: 0.75rem;
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
}

.hljs-copy:hover {
  background: color-mix(in oklab, var(--surface-soft) 75%, transparent);
}

::selection {
  background: color-mix(in oklab, var(--link) 22%, white);
  color: inherit;
}

body > div.fixed.bottom-4.left-4.hidden,
body > .storage-notification-container,
body > nav#header,
body > .container.w-full.pt-20 > .w-full > .font-sans > p:first-child {
  display: none !important;
}

.main-content > .items-center.p-2.overflow-hidden.border {
  display: none !important;
}

#problemModal,
#problemModal ~ * {
  display: none !important;
}

@media (max-width: 768px) {
  body > .container.w-full.pt-20 {
    border-radius: 16px;
    margin-left: 0.75rem;
    margin-right: 0.75rem;
    padding-left: 14px;
    padding-right: 14px;
  }

  .main-content pre code {
    font-size: 0.8rem;
  }
}
"""
