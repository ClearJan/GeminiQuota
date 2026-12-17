import SwiftUI
import WebKit

enum LoginSheetMode: Identifiable {
    case add
    case replace(AccountRecord)
    case reauth(AccountRecord)

    var id: String {
        switch self {
        case .add: return "add"
        case .replace(let acc): return "replace-\(acc.id.uuidString)"
        case .reauth(let acc): return "reauth-\(acc.id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case .add: return "添加新的 Gemini 账号"
        case .replace(let acc): return "替换账号：\(acc.alias)"
        case .reauth(let acc): return "重新验证账号：\(acc.alias)"
        }
    }

    var subtitle: String {
        switch self {
        case .add: return "在下方独立隔离容器中登录 Google 账号，登录后会自动识别邮箱与 5h/周额度。"
        case .replace: return "将分配全新的独立容器登录新号，保存后自动清除旧账号会话并保留当前槽位。"
        case .reauth: return "请在该账号原有容器中完成 Google 登录或安全验证，完成后点击保存。"
        }
    }
}

private final class LoginSheetFormState: ObservableObject {
    let sessionContainerID: UUID
    @Published var emailInput: String
    @Published var aliasInput: String
    @Published var tagInput: String
    @Published var capturedQuota: QuotaSnapshot?
    @Published var isOnUsagePage: Bool = false
    @Published var statusHint: String = "正在打开 gemini.google.com/usage ..."

    init(mode: LoginSheetMode) {
        switch mode {
        case .add:
            self.sessionContainerID = UUID()
            self.emailInput = ""
            self.aliasInput = ""
            self.tagInput = "主力组"
        case .replace(let acc):
            self.sessionContainerID = UUID()
            self.emailInput = ""
            self.aliasInput = ""
            self.tagInput = acc.tag
        case .reauth(let acc):
            self.sessionContainerID = acc.containerID
            self.emailInput = acc.email
            self.aliasInput = acc.alias
            self.tagInput = acc.tag
        }
    }
}

struct AccountLoginSheet: View {
    let mode: LoginSheetMode
    @ObservedObject var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var form: LoginSheetFormState

    private let tagPresets = ["主力组", "备用组", "Ultra"]

    init(mode: LoginSheetMode, store: AccountStore) {
        self.mode = mode
        self.store = store
        _form = StateObject(wrappedValue: LoginSheetFormState(mode: mode))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.title)
                        .font(.system(size: 16, weight: .semibold))
                    Text(mode.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            HStack(spacing: 10) {
                Circle()
                    .fill(form.capturedQuota != nil ? QuotaColor.macGreen : (form.isOnUsagePage ? QuotaColor.geminiBlue : QuotaColor.warningAmber))
                    .frame(width: 8, height: 8)
                Text(form.statusHint)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                if let q = form.capturedQuota {
                    Text("已捕获：5h \(q.fiveHourRemainingPct.map { "\($0)%" } ?? "--") · 周 \(q.weeklyRemainingPct.map { "\($0)%" } ?? "--")")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(QuotaColor.macGreen.opacity(0.18), in: Capsule())
                        .foregroundStyle(QuotaColor.macGreen)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.04))

            IsolatedGoogleLoginWebView(
                containerID: form.sessionContainerID,
                onEmailDetected: { detected in
                    if form.emailInput.isEmpty || form.emailInput.hasPrefix("account-") {
                        form.emailInput = detected
                    }
                    if form.aliasInput.isEmpty {
                        form.aliasInput = AccountRecord.defaultAlias(from: detected)
                    }
                },
                onQuotaCaptured: { snapshot in
                    form.capturedQuota = snapshot
                    form.statusHint = "已成功读取该账号的实时 5h / 周额度，点击右下角保存即可！"
                },
                onPageStateChanged: { onUsage, urlText in
                    form.isOnUsagePage = onUsage
                    if form.capturedQuota == nil {
                        if onUsage {
                            form.statusHint = "已进入 Gemini 额度页，正在自动捕获额度（也可直接点保存）"
                        } else if urlText.contains("accounts.google.com") {
                            form.statusHint = "请在下方完成 Google 账号登录..."
                        } else {
                            form.statusHint = "正在加载页面..."
                        }
                    }
                }
            )
            .frame(minHeight: 430)

            Divider()

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("账号邮箱")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("登录后自动识别，或手动填写", text: $form.emailInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("显示别名")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("例如：主力1号", text: $form.aliasInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 130)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("分组标签")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $form.tagInput) {
                        ForEach(tagPresets, id: \.self) { t in
                            Text(t).tag(t)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                }

                Spacer()

                Button("完成并保存") {
                    saveAndDismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(form.emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !form.isOnUsagePage && form.capturedQuota == nil)
            }
            .padding(16)
        }
        .frame(width: 780, height: 640)
    }

    private func saveAndDismiss() {
        let finalEmail = form.emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .add:
            store.addAccount(
                containerID: form.sessionContainerID,
                email: finalEmail,
                alias: form.aliasInput,
                tag: form.tagInput,
                initialQuota: form.capturedQuota
            )
        case .replace(let target):
            store.replaceAccount(
                targetID: target.id,
                newContainerID: form.sessionContainerID,
                newEmail: finalEmail.isEmpty ? "replaced-\(Int.random(in: 100...999))@gmail.com" : finalEmail,
                newAlias: form.aliasInput,
                newTag: form.tagInput,
                initialQuota: form.capturedQuota
            )
        case .reauth(let target):
            store.finishReauth(
                accountID: target.id,
                detectedEmail: finalEmail.isEmpty ? nil : finalEmail,
                initialQuota: form.capturedQuota
            )
        }
        dismiss()
    }
}

private struct IsolatedGoogleLoginWebView: NSViewRepresentable {
    let containerID: UUID
    let onEmailDetected: (String) -> Void
    let onQuotaCaptured: (QuotaSnapshot) -> Void
    let onPageStateChanged: (Bool, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onEmailDetected: onEmailDetected,
            onQuotaCaptured: onQuotaCaptured,
            onPageStateChanged: onPageStateChanged
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: containerID)

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "loginHook")

        let script = """
        (function() {
          if (window.__geminiLoginHooked) return;
          window.__geminiLoginHooked = true;

          function post(obj) {
            try { window.webkit.messageHandlers.loginHook.postMessage(obj); } catch (e) {}
          }

          function scanEmail() {
            try {
              const emailRegex = /[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/;
              const candidates = document.querySelectorAll('[aria-label*="@"], [title*="@"], a[href*="SignOutOptions"]');
              for (const el of candidates) {
                const txt = (el.getAttribute('aria-label') || '') + ' ' + (el.getAttribute('title') || '') + ' ' + (el.innerText || '');
                const m = txt.match(emailRegex);
                if (m && m[0]) {
                  post({ type: 'email', value: m[0] });
                  return;
                }
              }
            } catch (e) {}
          }

          const origFetch = window.fetch;
          window.fetch = async function(...args) {
            const res = await origFetch.apply(this, args);
            try {
              const url = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || '';
              if (url.includes('executeQuery') || url.includes('GEMINI_WEB_GRAPHQL')) {
                res.clone().text().then(txt => {
                  if (txt && (txt.includes('getUsageInfo') || txt.includes('GXU_FIVE_HOURLY'))) {
                    post({ type: 'graphql', body: txt });
                  }
                }).catch(() => {});
              }
            } catch (e) {}
            return res;
          };

          const origOpen = XMLHttpRequest.prototype.open;
          const origSend = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.open = function(m, u) { this.__u = u || ''; return origOpen.apply(this, arguments); };
          XMLHttpRequest.prototype.send = function() {
            this.addEventListener('load', function() {
              try {
                if (String(this.__u || '').includes('executeQuery')) {
                  const txt = this.responseText || '';
                  if (txt.includes('getUsageInfo') || txt.includes('GXU_FIVE_HOURLY')) {
                    post({ type: 'graphql', body: txt });
                  }
                }
              } catch (e) {}
            });
            return origSend.apply(this, arguments);
          };

          setInterval(scanEmail, 2200);
        })();
        """

        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController = controller

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        wv.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        wv.load(URLRequest(url: QuotaFetcher.usageURL))
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "loginHook")
        nsView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let onEmailDetected: (String) -> Void
        let onQuotaCaptured: (QuotaSnapshot) -> Void
        let onPageStateChanged: (Bool, String) -> Void

        init(
            onEmailDetected: @escaping (String) -> Void,
            onQuotaCaptured: @escaping (QuotaSnapshot) -> Void,
            onPageStateChanged: @escaping (Bool, String) -> Void
        ) {
            self.onEmailDetected = onEmailDetected
            self.onQuotaCaptured = onQuotaCaptured
            self.onPageStateChanged = onPageStateChanged
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }

            if type == "email", let email = dict["value"] as? String {
                DispatchQueue.main.async { self.onEmailDetected(email) }
            } else if type == "graphql", let body = dict["body"] as? String {
                if let snap = try? QuotaParser.parseGraphQLResponse(rawText: body) {
                    DispatchQueue.main.async { self.onQuotaCaptured(snap) }
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let urlStr = webView.url?.absoluteString ?? ""
            let isUsage = urlStr.contains("gemini.google.com/usage")
            DispatchQueue.main.async {
                self.onPageStateChanged(isUsage, urlStr)
            }
        }
    }
}
