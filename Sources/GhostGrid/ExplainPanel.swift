import AppKit
import GhostGridCore
import SwiftUI

/// Asks the local model (LM Studio's OpenAI-style server by default) why a
/// command failed, or what selected text means, streaming the answer as it
/// comes.
@MainActor
enum LocalModel {
    struct Failure: Error { var message: String }

    /// Calls `thinking` while the model thinks before answering, `update`
    /// with the answer so far, then `finish` with nil, or with what went
    /// wrong. Cancel the task to stop.
    static func explain(
        _ messages: [ChatMessage],
        thinking: @escaping @MainActor () -> Void,
        update: @escaping @MainActor (Explanation) -> Void,
        finish: @escaping @MainActor (String?) -> Void,
    ) -> Task<Void, Never> {
        let settings = GhostGridSettings.shared
        let endpoint = settings.modelEndpoint.trimmingCharacters(in: .whitespaces)
        let configuredModel = settings.modelName.trimmingCharacters(in: .whitespaces)
        return Task {
            do {
                guard let base = URL(string: endpoint.hasSuffix("/") ? String(endpoint.dropLast()) : endpoint) else {
                    throw Failure(message: "the model endpoint \"\(endpoint)\" is not a URL")
                }
                let model = configuredModel.isEmpty ? try await firstModel(at: base) : configuredModel
                var request = URLRequest(url: base.appendingPathComponent("chat/completions"), timeoutInterval: 300)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try ChatStream.requestBody(model: model, messages: messages)
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    var body = Data()
                    for try await byte in bytes where body.count < 16384 { body.append(byte) }
                    let reason = ChatStream.serverError(body).map { ": \($0)" } ?? ""
                    throw Failure(message: "the model server (\(model)) answered HTTP \(http.statusCode)\(reason)")
                }
                var text = ""
                for try await line in bytes.lines {
                    switch ChatStream.event(line) {
                    case let .content(piece):
                        text += piece
                        update(Explanation.parse(text))
                    case .done:
                        finish(nil)
                        return
                    case let .failure(message):
                        throw Failure(message: message)
                    case .thinking:
                        if text.isEmpty { thinking() }
                    case .ignore:
                        break
                    }
                }
                finish(nil)
            } catch is CancellationError {
                return
            } catch let failure as Failure {
                finish(failure.message)
            } catch {
                if (error as? URLError)?.code == .cancelled { return }
                finish("could not reach the model at \(endpoint) (\(error.localizedDescription))")
            }
        }
    }

    /// The model the server at `endpoint` would be asked (the footer shows
    /// it when Settings names none).
    static func firstModel(endpoint: String) async throws -> String {
        guard let base = URL(string: endpoint.hasSuffix("/") ? String(endpoint.dropLast()) : endpoint) else {
            throw Failure(message: "the model endpoint \"\(endpoint)\" is not a URL")
        }
        return try await firstModel(at: base)
    }

    /// The model to ask when Settings names none: with LM Studio, a loaded
    /// one (see ModelChoice); with another OpenAI-style server, its first
    /// chat model.
    private static func firstModel(at base: URL) async throws -> String {
        // LM Studio's own listing says which models are loaded; it is
        // served beside /v1, at /api/v1/models.
        if base.lastPathComponent == "v1",
           let (data, response) = try? await URLSession.shared.data(
               from: base.deletingLastPathComponent().appendingPathComponent("api/v1/models")),
           (response as? HTTPURLResponse)?.statusCode == 200,
           String(decoding: data, as: UTF8.self).contains("\"models\"") {
            guard let model = ModelChoice.pick(lmStudio: data) else {
                throw Failure(message: "LM Studio has no chat model loaded; load one, or name one in Settings > LLM integration")
            }
            return model
        }
        let (data, _) = try await URLSession.shared.data(from: base.appendingPathComponent("models"))
        guard let model = ModelChoice.pick(openAI: data) else {
            throw Failure(message: "the model server has no chat model loaded")
        }
        return model
    }
}

/// What the explain panel shows.
@MainActor
final class ExplainModel: ObservableObject {
    enum Status: Equatable { case working, done, failed(String) }

    /// The panel's title ("Why it failed", "Explain this").
    let title: String
    /// What is explained, in one line: the command and its exit status,
    /// or the start of the selected text.
    let subject: String
    @Published var explanation = Explanation(why: "", fix: nil)
    @Published var status = Status.working
    /// The model is thinking before it answers.
    @Published var isThinking = false
    @Published var isFocused = false
    /// The fix was just copied (the Copy button says so for a moment).
    @Published var copied = false
    /// Runs the fix in the pane (the Run button, like Return).
    var run: ((String) -> Void)?

    /// Puts the fix on the pasteboard.
    func copyFix() {
        guard let fix = explanation.fix else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fix, forType: .string)
        copied = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            self?.copied = false
        }
    }

    init(title: String, subject: String) {
        self.title = title
        self.subject = subject
    }
}

/// The panel at the bottom of a pane after a command fails (why it failed
/// and a fix), or after right-click > Explain This on selected text. It does not take the keyboard by itself, so typing goes on in
/// the shell and a reflexive Return never runs a suggested command. Once
/// focused (Pane > Explain Last Failure, or a click): Return runs the fix,
/// Cmd+C copies it, Escape dismisses, any other key dismisses and goes to the
/// shell.
@MainActor
final class ExplainPanelView: NSView {
    let model: ExplainModel
    var onRun: ((String) -> Void)?
    var onDismiss: (() -> Void)?
    /// A key that is not the panel's, for the terminal.
    var onForward: ((NSEvent) -> Void)?
    private let content: NSHostingView<ExplainContent>

    init(model: ExplainModel) {
        self.model = model
        content = NSHostingView(rootView: ExplainContent(model: model))
        super.init(frame: .zero)
        model.run = { [weak self] fix in self?.onRun?(fix) }
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var fittingHeight: CGFloat { content.fittingSize.height }

    override func layout() {
        super.layout()
        content.frame = bounds
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        model.isFocused = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        model.isFocused = false
        return true
    }

    override func mouseDown(with _: NSEvent) {
        window?.makeFirstResponder(self)
    }

    /// Cmd+C while focused: copies the suggested command (it is not a menu
    /// item, so it would otherwise reach keyDown as a plain key).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self, isCopy(event) else {
            return super.performKeyEquivalent(with: event)
        }
        copyOrBeep()
        return true
    }

    private func isCopy(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            && event.charactersIgnoringModifiers?.lowercased() == "c"
    }

    private func copyOrBeep() {
        if model.explanation.fix != nil { model.copyFix() } else { NSSound.beep() }
    }

    override func keyDown(with event: NSEvent) {
        if isCopy(event) { return copyOrBeep() }
        switch event.keyCode {
        case 36, 76: // Return, keypad Enter
            if model.status == .done, let fix = model.explanation.fix { onRun?(fix) } else { NSSound.beep() }
        case 53: // Escape
            onDismiss?()
        default:
            onDismiss?()
            onForward?(event)
        }
    }
}

struct ExplainContent: View {
    @ObservedObject var model: ExplainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(model.title).font(.system(size: 12, weight: .semibold))
                Text(model.subject)
                    .font(Font(Palette.mono(11)))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if model.status == .working { ProgressView().controlSize(.small) }
            }
            switch model.status {
            case let .failed(message):
                Text("Could not explain it: \(message). Start LM Studio's local server, or set the endpoint and model in Settings > LLM integration.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: Palette.failure))
                    .fixedSize(horizontal: false, vertical: true)
            default:
                Text(model.explanation.why.isEmpty
                    ? (model.isThinking ? "The model is thinking before it answers..." : "Asking the local model...")
                    : model.explanation.why)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let fix = model.explanation.fix {
                    HStack(alignment: .center, spacing: 6) {
                        Text(fix)
                            .font(Font(Palette.mono(12)))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
                        Button {
                            model.copyFix()
                        } label: {
                            Label(model.copied ? "Copied" : "Copy", systemImage: model.copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(FixButtonStyle())
                        .help("Copy the command")
                        Button {
                            model.run?(fix)
                        } label: {
                            Label("Run", systemImage: "play.fill")
                        }
                        .buttonStyle(FixButtonStyle())
                        .help("Run the command in this pane (Return)")
                        .disabled(model.status != .done)
                    }
                    .controlSize(.small)
                } else if model.status == .done {
                    Text("No command fix suggested.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Text(hint).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(12)
        .foregroundStyle(Color(nsColor: Palette.text))
        .background(Color(nsColor: Palette.card).opacity(0.97))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color(nsColor: model.isFocused ? Palette.focus : Palette.idle), lineWidth: model.isFocused ? 2 : 1))
    }

    private var hint: String {
        if model.isFocused {
            return model.explanation.fix == nil ? "esc  dismiss" : "return  run the fix     cmd+c  copy it     esc  dismiss     any other key  back to the shell"
        }
        return "Cmd+Shift+E  to act on it     (keys keep going to the shell)"
    }
}

/// Copy and Run beside a suggested command: one explicit look, so neither
/// reads as disabled against the dark panel (the system bordered style
/// drew Copy greyed out). Dimmed only when actually disabled.
struct FixButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color(nsColor: Palette.text))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(Color.white.opacity(configuration.isPressed ? 0.22 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.18)))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}
