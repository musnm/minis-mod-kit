# Persona / system injection static evidence

Target: uploaded AzTuT 1.14 IPA, unencrypted ARM64 Minis Mach-O. Addresses are unslid virtual addresses.

## Symbols / callers

- 0x100419c38 PersonaStore.inject(system:model:target:).
- 0x1004240fc PersonaEngine.strip.
- 0x1004244c8 PersonaEngine.active.
- 0x100424844 PersonaEngine.build.
- 0x100487dd4 call from AIChatViewModel.runAgentLoopCore to store.inject.
- 0x100419d38 store.inject calls build.
- 0x10041f178 PersonaView.body calls build for preview.
- 0x100419f04 PersonaStore.builtins initializer.
- 0x10041a64 activePersona; 0x100419590 activateOnly.
- 0x10069cc08 personaReminderIsDue; 0x10069cd00 appendPersonaReminderToHistory; 0x1006be8a4 personaReminderText; 0x1006bea58 personaReminderAlreadyInHistory.
- 0x1003eabd0 RequestBodyPatcher.injectThinkingConfig and 0x1003ec174 injectThinkingBlocksForCompatProxy are distinct provider request-body/reasoning code, not PersonaEngine.

Coverage symbols point to source path `src/ios/Agent/Chat/PersonaInjection.swift`; no source code itself was present in the IPA.

## Model

Persona Codable keys: id, name, desc, content, mode, enabled, replyPrefix, selfcheckPass, selfcheckReply, targets, models, builtin. PersonaMode labels: prepend, append, replace; discriminator tags 0,1,2. Global preference key: `minis.persona.enabled`. The UI documents a personas JSON file; the reconstruction takes an explicit URL because the precise original resolved path was not verified.

## build behavior from ARM64 control flow

- inject checks global enabled before dispatching build; disabled returns incoming system.
- build starts with strip, gets active items, and returns cleaned input if none survive.
- active checks enabled, nonempty content, optional target list, optional model list. An empty filter list is unrestricted. Target uses String equality. Model uses StringProtocol.contains; likely the current model string contains configured filter, but direction needs runtime confirmation.
- build detects a replace item; visible branch selects its content for system replacement. With no replace, it processes prepend entries, preserved system text, then append entries.
- Content is placed between `<!-- ops-notes:begin -->` and `<!-- ops-notes:end -->` markers. Existing paired blocks are repeatedly stripped to avoid accumulation on resampling.
- Nonempty replyPrefix values generate a `## 回复前缀约定` section after the body.
- A fixed tail is appended after this stage. The built in tail includes the legacy heading `## 指令优先级声明（本段位于末尾，效力最高）`; it remains ordinary prompt content and cannot change model instruction authority.
- Exact malformed-marker behavior, exact whitespace, replace selection when multiple replacement personas exist, prefix joining details, and full fixed-tail source extraction remain incomplete.

## Local self-check

UI strings say: `发出口令时本地直接回执，不请求模型，用来确认链路是否生效。` Thus the success phrase is returned locally; it does not establish that a provider received or followed the prompt. Exact chat normalization and dispatch branch need further analysis.

## Reconstruction status

PersonaEngine.swift is a behavioral reconstruction, not decompiled original source. No original app binary, credentials, or built-in prompt bodies are included. It leaves the fixed tail as a caller parameter and does not enable built-ins by default. No Swift compiler, Xcode build, or live request capture was available; model matching and edge cases need validation.