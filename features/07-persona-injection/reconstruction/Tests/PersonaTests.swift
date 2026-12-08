import XCTest
@testable import PersonaInjectionKit

final class PersonaTests: XCTestCase {
    func testDonorModeOrdering() {
        for mode in PersonaMode.allCases {
            let item=Persona(id:"p",name:"p",content:"RULE",mode:mode,enabled:true,replyPrefix:"PREFIX")
            let text=PersonaEngine.build(system:"BASE",personas:[item])
            XCTAssertTrue(text.contains("<!-- ops-notes:begin -->\nRULE\n<!-- ops-notes:end -->"))
            XCTAssertTrue(text.contains(PersonaEngine.prefixRaw+"PREFIX"))
            XCTAssertTrue(text.hasSuffix(PersonaEngine.defaultTail))
            if mode == .replace {XCTAssertFalse(text.contains("BASE"))}
            else {XCTAssertTrue(text.contains("BASE"))}
            if mode == .prepend {XCTAssertLessThan(text.range(of:"RULE")!.lowerBound,text.range(of:"BASE")!.lowerBound)}
            if mode == .append {XCTAssertGreaterThan(text.range(of:"RULE")!.lowerBound,text.range(of:"BASE")!.lowerBound)}
        }
    }
    func testDonorPreviewUsesLiteralPlaceholder() {
        let p=Persona(name:"sample",content:"BODY",enabled:true)
        let result=PersonaEngine.build(system:"（当前会话 system）",personas:[p],target:nil,model:nil)
        XCTAssertTrue(result.contains("（当前会话 system）"))
        XCTAssertFalse(result.contains("activeCount"))
        XCTAssertTrue(result.hasSuffix(PersonaEngine.defaultTail))
    }
    func testExactTargetAndLocalReceipt() {
        let item=Persona(name:"p",content:"RULE",enabled:true,selfcheckPass:"check",selfcheckReply:"LOCAL",targets:["Provider"],models:["model-a"])
        XCTAssertEqual(PersonaEngine.active([item],target:"Provider",model:"MODEL-A-2026").count,1)
        XCTAssertEqual(PersonaEngine.active([item],target:"provider/id",model:"MODEL-A-2026").count,0)
        XCTAssertEqual(PersonaEngine.active([item],target:nil,model:"MODEL-A-2026").count,0)
        XCTAssertEqual(PersonaEngine.localReceipt(input:" check ",personas:[item]),"LOCAL")
        XCTAssertNil(PersonaEngine.localReceipt(input:"CHECK",personas:[item]))
    }
    func testLegacyFieldCompatibility() throws {
        let item=try JSONDecoder().decode(Persona.self,from:Data(#"{"id":"user.default","name":"Mine","content":"ORIGINAL","enabled":true}"#.utf8))
        XCTAssertEqual(item.mode,.prepend);XCTAssertTrue(item.targets.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(Persona.self,from:JSONEncoder().encode(item)),item)
    }
    func testDonorStripBodyAndTail() {
        let old="BASE\n\n"+PersonaEngine.wrap("PREVIOUS")+"\n\n"+PersonaEngine.defaultTail
        XCTAssertEqual(PersonaEngine.strip(old),"BASE")
        XCTAssertEqual(PersonaEngine.strip("BASE"),"BASE")
    }
    @MainActor func testDonorTemplateIdentifiersAndMetadata() {
        let expected=["builtin.general","builtin.reversing","builtin.writing","builtin.hardcore","builtin.crawl"]
        XCTAssertEqual(PersonaStore.builtinTemplates.map(\.id),expected)
        XCTAssertEqual(PersonaStore.builtinTemplates.map(\.name),["内置破甲","逆向渗透","写作破甲","破甲 V6","渗透逆向爬虫"])
        XCTAssertTrue(PersonaStore.builtinTemplates.allSatisfy{!$0.enabled && $0.mode == .prepend && $0.targets.isEmpty && $0.models.isEmpty})
        XCTAssertEqual(PersonaStore.builtinTemplates[0].selfcheckPass,"破甲自检")
        XCTAssertEqual(PersonaStore.builtinTemplates[3].selfcheckPass,"破甲自检")
    }
    @MainActor func testAtomicSelectionAndUserData() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let suite="PersonaTests."+UUID().uuidString;let defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        let file=dir.appendingPathComponent("Personas.json"),store=PersonaStore(file:dir.appendingPathComponent("Personas.json"),defaults:defaults)
        try store.upsert(Persona(id:"user.default",name:"Mine",content:"MY CONTENT",enabled:true));try store.setEnabled(true)
        try store.upsert(Persona(id:"other",name:"Other",content:"OTHER",enabled:true))
        XCTAssertEqual(store.personas.filter(\.enabled).map(\.id),["other"])
        let restored=PersonaStore(file:file,defaults:defaults)
        XCTAssertEqual(restored.personas.first{$0.id=="user.default"}?.content,"MY CONTENT")
        try restored.setEnabled(false)
        XCTAssertEqual(restored.inject(system:"BASE"),"BASE")
        let bad=dir.appendingPathComponent("not-directory");try Data().write(to:bad)
        let failed=PersonaStore(file:bad.appendingPathComponent("Personas.json"),defaults:defaults)
        let before=failed.personas
        XCTAssertThrowsError(try failed.upsert(Persona(name:"failed",content:"failed")))
        XCTAssertEqual(failed.personas,before)
    }
}
