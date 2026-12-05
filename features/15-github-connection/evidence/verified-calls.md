# Verified ARM64 excerpts

Target: uploaded AzTuT 1.14 IPA / Payload/Minis.app/Minis, cryptid=0. Addresses are unslid. No user credentials were read.

## GitHub-specific Keychain identifiers

GitHubService.init has static string references:

- 0x10010c7c8 → com.aztut.app.github
- 0x10010c804 → personal-access-token
- 0x10010c838 → github.accountCache

0x10010cb68 calls Keychain.set (0x100134b88) from setToken.
0x10010cd9c calls Keychain.string (0x100133b4c) from verifyAndLoad.
0x10010dd08 calls Keychain.string when rawRequest has no explicit token.

## Keychain native API calls

Mach-O __stubs / LC_DYSYMTAB indirect symbol resolution:

```text
0x1020e78cc _SecItemAdd
0x1020e78d8 _SecItemCopyMatching
0x1020e78e4 _SecItemDelete
0x1020e78f0 _SecItemUpdate
```

Keychain helper instructions:

```text
100133d58: bl #0x1020e78d8 ; SecItemCopyMatching
100134ce8: bl #0x1020e78e4 ; SecItemDelete
100134e90: bl #0x1020e78cc ; SecItemAdd
```

This supports original read through CopyMatching and write through delete/add. Reconstruction uses update/add and explicitly chosen accessibility; it is not a byte-for-byte reproduction of the helper.

## HTTP evidence

```text
10010dd38: mov w0, #0x7468
10010dd3c: movk w0, #0x7074, lsl #16 ; inline string: http
10010dd44: bl #0x1020e5cf4 ; string prefix check
10010dd88: add x8, x8, #0x1e0 ; https://api.github.com static literal
10010dec8: mov x8, #0x404e000000000000 ; Double 60.0
10010def8: mov x8, #0x6542
10010defc: movk x8, #0x7261, lsl #16
10010df00: movk x8, #0x7265, lsl #32
10010df04: movk x8, #0x20, lsl #48 ; Bearer prefix
10010df54: bl #0x1020e1704 ; setValue:forHTTPHeaderField Swift API
10010dfa0: bl #0x1020e1704 ; User-Agent / KyTuT
10010dfc8: add x8, x8, #0x200 ; application/json literal
```

verifyAndLoad separately handles HTTP 401:

```text
10010d090: bl #0x1020f6ba0 ; objc_msgSend$statusCode
10010d098: cmp x0, #0x191 ; 401
10010d09c: b.ne #0x10010d2b0
```

Dispatcher static references include /user/repos?per_page= at 0x10018456c, /commits?per_page= at 0x100185644, missing content at 0x10018505c, invalid number at 0x10018630c, unavailable fine-grained scope header text at 0x100186e58, and file SHA failure at 0x100188c70.

Full local raw dumps: /var/minis/workspace/github-connection/{service.asm,dispatcher.asm,keychain-read.asm,keychain-write.asm,imports.json,symbols.txt}. Binary source paths in coverage/symbol data establish original Swift type names, not original source recovery.
