#!/usr/bin/env swift
// Run with: swift ig_debug.swift
import Foundation

let targetURL = "https://www.instagram.com/reel/DVbkh1_DSNY/"
let embedURL  = "https://www.instagram.com/reel/DVbkh1_DSNY/embed/captioned/"
let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

func fetch(_ urlString: String) -> String {
    guard let url = URL(string: urlString) else { return "" }
    var request = URLRequest(url: url)
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,application/xhtml+xml,*/*;q=0.9", forHTTPHeaderField: "Accept")
    request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
    request.timeoutInterval = 30

    let sem = DispatchSemaphore(value: 0)
    var result = ""
    URLSession.shared.dataTask(with: request) { data, response, error in
        if let e = error { print("  ERROR: \(e)") }
        if let http = response as? HTTPURLResponse { print("  HTTP \(http.statusCode)") }
        result = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        sem.signal()
    }.resume()
    sem.wait()
    return result
}

func allMatches(in text: String, pattern: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return regex.matches(in: text, range: range).compactMap { match -> String? in
        guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}

func decodeURL(_ raw: String) -> String {
    var v = raw
        .replacingOccurrences(of: "\\u0026", with: "&")
        .replacingOccurrences(of: "\\u002F", with: "/")
        .replacingOccurrences(of: "\\/", with: "/")
        .replacingOccurrences(of: "&amp;", with: "&")
        .replacingOccurrences(of: "\\x26", with: "&")
    if (v.hasPrefix("http%3A") || v.hasPrefix("https%3A")),
       let decoded = v.removingPercentEncoding, decoded.hasPrefix("http") { v = decoded }
    return v
}

// ── Fetch both pages ──────────────────────────────────────────────────────────
print("\n=== Fetching main page ===")
let mainHTML = fetch(targetURL)
print("  chars: \(mainHTML.count)")

print("\n=== Fetching embed page ===")
let embedHTML = fetch(embedURL)
print("  chars: \(embedHTML.count)")

let combined = mainHTML + embedHTML

// ── Save HTML to disk for manual inspection ───────────────────────────────────
let dir = URL(fileURLWithPath: "/Volumes/Samsung T5/IOS/Challenge 5/")
try? mainHTML.write(to: dir.appendingPathComponent("ig_main.html"),  atomically: true, encoding: .utf8)
try? embedHTML.write(to: dir.appendingPathComponent("ig_embed.html"), atomically: true, encoding: .utf8)
print("\n  Saved ig_main.html and ig_embed.html for manual inspection")

// ── Pattern tests ─────────────────────────────────────────────────────────────
let patterns: [(label: String, pattern: String, strict: Bool)] = [
    ("og:video (any)",           #"property="og:video" content="([^"]+)""#,                          false),
    ("og:video (mp4 only)",      #"property="og:video" content="([^"]+\.mp4[^"]*)""#,                false),
    ("og:video:secure_url",      #"property="og:video:secure_url" content="([^"]+)""#,               false),
    ("<video src= double-quote", #"<video[^>]+\ssrc="([^"]+)""#,                                     false),
    ("<video src= single-quote", #"<video[^>]+\ssrc='([^']+)'"#,                                     false),
    ("<source src= double-quote",#"<source[^>]+\ssrc="([^"]+)""#,                                    false),
    ("<source src= single-quote",#"<source[^>]+\ssrc='([^']+)'"#,                                    false),
    ("video_url JSON",           #""video_url"\s*:\s*"([^"]+)""#,                                    false),
    ("playback_url JSON",        #""playback_url"\s*:\s*"([^"]+)""#,                                 false),
    ("contentUrl JSON",          #""contentUrl"\s*:\s*"([^"]+)""#,                                   false),
    ("baseUrl JSON",             #""baseUrl"\s*:\s*"([^"]+)""#,                                      false),
    ("mp4 in any url field",     #""url"\s*:\s*"([^"]+\.mp4[^"]*)""#,                               false),
    ("mp4 in src field",         #""src"\s*:\s*"([^"]+\.mp4[^"]*)""#,                               false),
    ("og:image",                 #"property="og:image" content="([^"]+)""#,                          false),
    // Broad sweep — anything that looks like a CDN video URL
    ("any cdninstagram URL",     #"(https://[^\s"'<>]+cdninstagram[^\s"'<>]+)"#,                    false),
    ("any fbcdn URL",            #"(https://[^\s"'<>]+fbcdn[^\s"'<>]+)"#,                           false),
    ("any scontent URL",         #"(https://[^\s"'<>]+scontent[^\s"'<>]+)"#,                        false),
]

print("\n=== Pattern results (on combined HTML) ===")
for p in patterns {
    let raw = allMatches(in: combined, pattern: p.pattern)
    let decoded = raw.map(decodeURL)
    if decoded.isEmpty {
        print("  [\(p.label)]: NO MATCH")
    } else {
        print("  [\(p.label)]: \(decoded.count) match(es)")
        for u in decoded.prefix(3) { print("    → \(u.prefix(120))") }
    }
}
