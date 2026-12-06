//
//  PlugDescribeSession.swift
//  Harness Builder
//
//  One "Describe it" exchange in the wizard. Sends what the user typed (and,
//  in pins mode, the plug as it is in the wizard), and ends with either a
//  question for the user or a checked result. A result the app can't use goes
//  back to the assistant once with the exact complaint. Nothing is saved here:
//  the wizard decides what to do with the result.
//

import Foundation
import Observation

@Observable
final class PlugDescribeSession {
    enum Outcome: Equatable {
        case question(String)
        case result(DescribeResult)
    }

    let mode: DescribeMode
    /// The draft in the wizard (pins mode only).
    let draft: PlugDraft?
    var makeClient: () -> AnthropicClient?

    /// What the user said and what the assistant asked, in order.
    private(set) var history: [AIMessage] = []
    private(set) var busy = false
    private(set) var errorText: String?
    private(set) var outcome: Outcome?
    /// True when both of Haiku's answers were rejected, so the same request
    /// can be tried again with Sonnet.
    private(set) var canRetryWithSonnet = false

    init(mode: DescribeMode, draft: PlugDraft?, makeClient: @escaping () -> AnthropicClient?) {
        self.mode = mode
        self.draft = draft
        self.makeClient = makeClient
    }

    /// The assistant's open question, if it asked one.
    var question: String? {
        if case .question(let q) = outcome { return q }
        return nil
    }

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !busy else { return }
        guard let client = makeClient() else {
            errorText = AIError.noKey.errorDescription
            return
        }

        errorText = nil
        canRetryWithSonnet = false
        outcome = nil
        history.append(AIMessage(role: .user, text: trimmed))
        await run(client)
    }

    /// Sends the request that failed again, once, with Sonnet. Settings are not changed.
    func retryWithSonnet() async {
        guard canRetryWithSonnet, !busy, let base = makeClient() else { return }
        canRetryWithSonnet = false
        errorText = nil
        await run(AnthropicClient(key: base.key, model: AIModels.sonnet.id, send: base.send))
    }

    /// Asks about the history as it is, with one retry if the app can't use the answer.
    private func run(_ client: AnthropicClient) async {
        busy = true
        defer { busy = false }

        let system = PlugDescriber.systemPrompt(mode: mode, draft: draft)
        var messages = history
        do {
            var step = try await ask(client, system, messages)
            if case .problem(let complaint, let said) = step {
                messages.append(AIMessage(role: .assistant, text: said.isEmpty ? "(filled the wizard)" : said))
                messages.append(AIMessage(role: .user, text: "The app could not use that: \(complaint) Fix it and call \(PlugDescriber.toolName) again, or ask me a question if something is unclear."))
                step = try await ask(client, system, messages)
                if case .problem(let still, _) = step {
                    errorText = "The assistant's answer didn't fit this plug. \(still) Try saying it a different way."
                    canRetryWithSonnet = client.model == AIModels.haiku.id
                    return
                }
            }
            switch step {
            case .question(let q):
                history.append(AIMessage(role: .assistant, text: q))
                outcome = .question(q)
            case .result(let r):
                outcome = .result(r)
            case .problem:
                break
            }
        } catch let e as AIError {
            errorText = e.errorDescription
        } catch {
            errorText = AIError.network.errorDescription
        }
    }

    // MARK: one request

    private enum Step {
        case question(String)
        case result(DescribeResult)
        /// The app's complaint, and what the assistant said alongside.
        case problem(String, String)
    }

    private func ask(_ client: AnthropicClient, _ system: String, _ messages: [AIMessage]) async throws -> Step {
        let reply: (text: String, input: Data?)
        do {
            reply = try await client.askTool(system: system, messages: messages,
                                             tool: PlugDescriber.tool, toolName: PlugDescriber.toolName)
        } catch AIError.unreadable(let detail) {
            return .problem("It didn't match the format (\(detail)).", "")
        }

        guard let input = reply.input else {
            // A plain-text reply is treated as a question.
            let t = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .problem("There was no answer. Call \(PlugDescriber.toolName).", "") : .question(t)
        }
        let d: PlugDescription
        do {
            d = try JSONDecoder().decode(PlugDescription.self, from: input)
        } catch {
            return .problem("It didn't match the format (\(error.localizedDescription)).", reply.text)
        }
        if let q = d.question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            return .question(q)
        }
        switch PlugDescriber.build(d, mode: mode, onto: draft) {
        case .success(let r): return .result(r)
        case .failure(let p): return .problem(p.text, reply.text)
        }
    }
}
