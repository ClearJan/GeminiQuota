import Foundation
import WebKit

@MainActor
final class QuotaFetcher {
    static let usageURL = URL(string: "https://gemini.google.com/usage")!
    private static let persistedQueryID = "2/5lDNmBrHIZkSoin7wYb4bP/STTnKMgWgTsrorauoKeg="
    private static let queryVariables = #"{"g1Request":{"entrypoints":["GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"]},"workspaceRequest":{"recommendationsForSurfaceRequests":[]},"includeUsageLimits":true}"#

    /// Fetches quota for an isolated account container.
    /// Strategy 1: Direct GraphQL GET using cookies from the account's WKWebsiteDataStore.
    /// Strategy 2: Hidden WKWebView self-healing fallback if Google rotates the query signature.
    func fetchQuota(for containerID: UUID) async throws -> QuotaSnapshot {
        let store = WKWebsiteDataStore(forIdentifier: containerID)
        let cookies = await store.httpCookieStore.allCookies()

        let relevantCookies = cookies.filter { cookie in
            let d = cookie.domain.lowercased()
            return d.contains("google.com") || d.contains("gemini.google.com")
        }

        guard !relevantCookies.isEmpty else {
            throw QuotaParseError.authRequired
        }

        // Strategy 1: Lightweight direct HTTP GET
        do {
            return try await fetchViaDirectGraphQL(cookies: relevantCookies)
        } catch QuotaParseError.verificationChallenge {
            throw QuotaParseError.verificationChallenge
        } catch {
            // Strategy 2: Self-healing hidden WKWebView fallback
            return try await fetchViaHiddenWebView(dataStore: store)
        }
    }

    private func fetchViaDirectGraphQL(cookies: [HTTPCookie]) async throws -> QuotaSnapshot {
        var components = URLComponents(string: "https://gemini.google.com/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery")!
        components.queryItems = [
            URLQueryItem(name: "doc_id", value: Self.persistedQueryID),
            URLQueryItem(name: "variables", value: Self.queryVariables)
        ]

        guard let url = components.url else {
            throw QuotaParseError.invalidJSON
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 18
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue("https://gemini.google.com/usage", forHTTPHeaderField: "Referer")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let (data, response) = try await session.data(for: request)

        if let http = response as? HTTPURLResponse {
            if let finalURL = http.url?.absoluteString {
                if finalURL.contains("accounts.google.com") {
                    throw QuotaParseError.authRequired
                }
                if finalURL.contains("/sorry/") {
                    throw QuotaParseError.verificationChallenge
                }
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                throw QuotaParseError.authRequired
            }
            if http.statusCode == 429 {
                throw NSError(domain: "GeminiQuota", code: 429, userInfo: [NSLocalizedDescriptionKey: "触发频率限制 (429)，已自动延后轮询"])
            }
        }

        guard let rawText = String(data: data, encoding: .utf8), !rawText.isEmpty else {
            throw QuotaParseError.invalidJSON
        }

        return try QuotaParser.parseGraphQLResponse(rawText: rawText)
    }

    private func fetchViaHiddenWebView(dataStore: WKWebsiteDataStore) async throws -> QuotaSnapshot {
        let probe = HiddenUsageWebViewProbe(dataStore: dataStore)
        return try await probe.run(timeoutSeconds: 20)
    }
}

/// Injects a lightweight fetch/XHR listener into a hidden WKWebView to intercept `getUsageInfo`
/// directly from `gemini.google.com/usage`, with DOM text parsing as a last resort.
@MainActor
private final class HiddenUsageWebViewProbe: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private let dataStore: WKWebsiteDataStore
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<QuotaSnapshot, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var isFinished = false

    static let interceptorScript = """
    (function() {
      if (window.__geminiQuotaHooked) return;
      window.__geminiQuotaHooked = true;

      function emit(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.quotaHook) {
            window.webkit.messageHandlers.quotaHook.postMessage(payload);
          }
        } catch (e) {}
      }

      const origFetch = window.fetch;
      window.fetch = async function(...args) {
        const res = await origFetch.apply(this, args);
        try {
          const url = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || '';
          if (url.includes('executeQuery') || url.includes('GEMINI_WEB_GRAPHQL') || url.includes('Usage')) {
            const clone = res.clone();
            clone.text().then(text => {
              if (text && (text.includes('getUsageInfo') || text.includes('GXU_FIVE_HOURLY'))) {
                emit({ type: 'graphql', body: text });
              }
            }).catch(() => {});
          }
        } catch (e) {}
        return res;
      };

      const origOpen = XMLHttpRequest.prototype.open;
      const origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(method, url) {
        this.__gqUrl = url || '';
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        this.addEventListener('load', function() {
          try {
            const u = String(this.__gqUrl || '');
            if (u.includes('executeQuery') || u.includes('GEMINI_WEB_GRAPHQL')) {
              const txt = this.responseText || '';
              if (txt.includes('getUsageInfo') || txt.includes('GXU_FIVE_HOURLY')) {
                emit({ type: 'graphql', body: txt });
              }
            }
          } catch (e) {}
        });
        return origSend.apply(this, arguments);
      };
    })();
    """

    init(dataStore: WKWebsiteDataStore) {
        self.dataStore = dataStore
    }

    func run(timeoutSeconds: UInt64) async throws -> QuotaSnapshot {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont

            let config = WKWebViewConfiguration()
            config.websiteDataStore = dataStore
            let controller = WKUserContentController()
            controller.add(self, name: "quotaHook")
            controller.addUserScript(WKUserScript(source: Self.interceptorScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            config.userContentController = controller

            let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
            wv.navigationDelegate = self
            self.webView = wv

            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                guard let self, !self.isFinished else { return }
                await self.attemptDOMFallbackAndFinish()
            }

            wv.load(URLRequest(url: QuotaFetcher.usageURL))
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !isFinished,
              let dict = message.body as? [String: Any],
              let body = dict["body"] as? String else { return }
        if let snapshot = try? QuotaParser.parseGraphQLResponse(rawText: body) {
            finish(with: .success(snapshot))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !isFinished else { return }
        if let urlStr = webView.url?.absoluteString {
            if urlStr.contains("accounts.google.com") {
                finish(with: .failure(QuotaParseError.authRequired))
                return
            }
            if urlStr.contains("/sorry/") {
                finish(with: .failure(QuotaParseError.verificationChallenge))
                return
            }
        }
        // Give SPA a moment to execute UsagePageQuery, then try DOM fallback
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard let self, !self.isFinished else { return }
            await self.attemptDOMFallbackAndFinish()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(with: .failure(error))
    }

    private func attemptDOMFallbackAndFinish() async {
        guard !isFinished, let wv = webView else { return }
        do {
            let result = try await wv.evaluateJavaScript("document.body ? document.body.innerText : ''")
            if let text = result as? String,
               let snapshot = QuotaParser.parseDOMFallback(pageText: text) {
                finish(with: .success(snapshot))
                return
            }
        } catch {}
        finish(with: .failure(QuotaParseError.noQuotaData))
    }

    private func finish(with result: Result<QuotaSnapshot, Error>) {
        guard !isFinished else { return }
        isFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "quotaHook")
        webView?.stopLoading()
        webView = nil
        continuation?.resume(with: result)
        continuation = nil
    }
}
