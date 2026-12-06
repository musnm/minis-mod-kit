# Verified static excerpts

Source: unencrypted Minis ARM64 in uploaded AzTuT 1.14 IPA. VAs have no ASLR slide.

Field descriptor 0x1024927e4: offloadThreshold, offloadTarget, compactThreshold, exhaustedOnly, manualCompactAllowed. Enum field descriptor 0x1024928c0: ok, needsCompact, exhausted.

## Check ABI and branches

Swift explicit arguments are x0=estimatedTokens, x1=contextWindow. Aggregate self occupies x2=offloadThreshold, x3=offloadTarget, x4=compactThreshold, x5=packed Booleans. Do not mistake x1 for the first policy field.

```text
1001a0ad8: cmp x4,#1
1001a0adc: b.lt 0x1001a0b00
1001a0ae0: cmp x0,x4
1001a0ae4: b.lt 0x1001a0b00
1001a0af8: mov w0,#1      ; needsCompact
1001a0b00: cmp x1,#1
1001a0b08: cmp x0,x1
1001a0b20: tbz w5,#8,0x1001a0bdc ; false manualCompactAllowed -> exhausted
1001a0b34: mov w0,#1
1001a0b3c: tbz w5,#0,0x1001a0b70 ; exhaustedOnly
1001a0b50: cmp x2,#1
1001a0b68: cmp x0,x2
1001a0b78: scvtf d0,x1
1001a0b80: ldr d1,[...0x10210d2e8] ; Double 0.9
1001a0b84: fmul d0,d0,d1
1001a0bdc: mov w0,#2      ; exhausted
```

## Initializer constants

0x1001a1098 is initializer. User cap branch uses immediate doubles 0x3fe6666666666666=0.7, 0x3feb333333333333=0.85 and static 0x10210d2f0=0.55; converted with fcvtzs (truncation for positive inputs). Other branch compares window to 0x7cff=31999, then shifted boundaries to select <64000 and <128000; subtracts 10000/15000, 20000/30000/10000 or 40000/60000/20000.

## Session store

0x100176564 set: inherit removes key; custom stores max(1,tokens); unlimited stores 0. Dictionary persisted under context.sessionOverrides at 0x1001766c0. Global mode uses context.globalMode. Resolver at 0x10063c4bc consults session first, then global mode and model group; custom lower than native window sets isUserCap=true. Unlimited retains native window and returns isUserCap=false. Automatic compaction opt-out is separate from enlarging any model limit.

Full local dumps in /var/minis/workspace/terminal-context/. Reconstruction has not been compiled or tested against the original process.
