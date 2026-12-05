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

Coverage symbols point to `src/ios/Agent/Chat/PersonaInjection.swift`; source code itself was not in the IPA.

## Model and build flow

Persona Codable keys: id, name, desc, content, mode, enabled, replyPrefix, selfcheckPass, selfcheckReply, targets, models, builtin. PersonaMode labels: prepend, append, replace; tags 0,1,2. Global preference key: `minis.persona.enabled`. The UI documents a personas JSON file; the reconstruction accepts an explicit file URL because exact original resolved path was not verified.

- inject checks the global enabled flag. At 0x100419cc8 false returns the incoming system; true calls build at 0x100419d38.
- runAgentLoopCore calls inject at 0x100487dd4, and PersonaView calls build for preview at 0x10041f178.
- build strips old markers first, then filters active personas, returning cleaned system if none survive.
- active requires enabled and nonempty content. Empty target/model lists mean unrestricted. Target matching uses string comparison. Model matching invokes StringProtocol.contains; direction is likely current model contains configured fragment but needs runtime confirmation.
- replace branch takes a replacement persona's content; absent replace, builder loops over prepend entries, original cleaned system, then append entries.
- Body uses `<!-- ops-notes:begin -->` and `<!-- ops-notes:end -->`; old paired blocks are stripped to prevent repeated injection on resampling.
- Nonempty replyPrefix values are collected into a `## 回复前缀约定` section. A fixed tail follows; exact malformed-marker and whitespace behavior remains incomplete.
- UI says “思维清单（同时只生效一份）” and store has activateOnly(id), although builder handles arrays.

## Invocation and local self-check

UI strings state `口令（如 破甲自检）`, `发出口令时本地直接回执，不请求模型，用来确认链路是否生效。`, and `开启后，每次请求会在 system 侧注入生效思维`. Thus the self-check phrase is returned locally; it does not establish that a provider received or followed the prompt. Exact chat normalization and local early-return logic are not yet recovered.

## Built-ins / adjacent code

PersonaStore.builtins at 0x100419f04 has metadata/body literals including `builtin.reversing` / `逆向渗透`, `builtin.hardcore`, titles, badges, self-check fields and long prompt bodies. This generic reconstruction does not include bundled prompt bodies.

RequestBodyPatcher has `_thinkingBudget`, `_thinkingEffort`, `_thinkingDisabled`, `_thinkingDisabledModelId`, `_reasoningHistory`, `_reasoningInjectPlaceholder`, `injectThinkingConfig`, and `injectThinkingBlocksForCompatProxy`. These relate to Anthropic request shaping and are separate from Persona system text injection. Coverage gives `src/ios/Providers/Anthropic/OAuthHTTPClient.swift`.

Conversation reminder symbols exist (`personaReminderIsDue`, `appendPersonaReminderToHistory`); threshold and history insertion behavior were not recovered.

## Reconstruction status

PersonaEngine.swift is a behavior reconstruction. Its fixed tail is an explicit caller parameter; no built-in prompt body is enabled by default. Exact localReceipt matching, custom data URL, model direction, malformed blocks and other edge behavior need validation. No Swift compiler, Xcode or runtime request capture was available.