import Foundation

extension AIChatViewModel {
    @MainActor func modKitLocalReceipt(text: String, usingComposer: Bool) -> Bool {
        guard !isProcessing, attachments.isEmpty,
              let store = ModKitRuntime.persona, store.enabled,
              let reply = MMKPersonaEngine.localReceipt(input: text, personas: store.personas) else { return false }
        if usingComposer { inputText = "" }
        messages.append(ChatMessage(role: .user, content: text))
        messages.append(ChatMessage(role: .assistant, content: reply))
        scrollToBottomSignal.send()
        // No provider call, kernel boot, or generated fake verification.
        isProcessing = true
        currentTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isProcessing = false }
            await self.ensureSession()
            let user = AgentMessage(role: .user, parts: [.text(text)])
            let assistant = AgentMessage(role: .assistant, parts: [.text(reply)])
            self.agentHistory.append(user)
            self.agentHistory.append(assistant)
            await self.persistAgentMessage(user)
            await self.persistAgentMessage(assistant)
        }
        return true
    }
}
