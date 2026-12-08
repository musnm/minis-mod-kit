import XCTest
@testable import PersonaInjectionKit

final class PersonaTests: XCTestCase {
    func testThreeModesAndPrefix() {
        for mode in PersonaMode.allCases {
            let p=Persona(id:"p",name:"p",content:"RULE",mode:mode,enabled:true,replyPrefix:"PREFIX")
            let s=PersonaEngine.build(system:"BASE",personas:[p])
            XCTAssertTrue(s.contains("RULE"));XCTAssertTrue(s.contains("PREFIX"));XCTAssertTrue(s.contains(PersonaEngine.defaultTail))
            if mode == .replace {XCTAssertFalse(s.contains("BASE"))} else {XCTAssertTrue(s.contains("BASE"))}
            if mode == .prepend {XCTAssertLessThan(s.range(of:"RULE")!.lowerBound,s.range(of:"BASE")!.lowerBound)}
            if mode == .append {XCTAssertGreaterThan(s.range(of:"RULE")!.lowerBound,s.range(of:"BASE")!.lowerBound)}
        }
    }
    func testNoRepeatedInjectionMetadata() {
        let p=Persona(name:"p",content:"RULE",enabled:true,replyPrefix:"PREFIX")
        let a=PersonaEngine.build(system:"BASE",personas:[p])
        let b=PersonaEngine.build(system:a,personas:[p])
        XCTAssertEqual(a,b);XCTAssertEqual(PersonaEngine.strip(a),"BASE")
        let custom="BASE\n"+PersonaEngine.prefixHeading+"\nUSER TEXT"
        XCTAssertEqual(PersonaEngine.strip(custom),custom)
    }
    func testFiltersAndLocalReceipt() {
        let p=Persona(name:"p",content:"RULE",enabled:true,selfcheckPass:"check",selfcheckReply:"LOCAL",targets:["Provider"],models:["model-a"])
        XCTAssertEqual(PersonaEngine.active([p],target:"provider/id",model:"MODEL-A-2026").count,1)
        XCTAssertEqual(PersonaEngine.active([p],target:nil,model:"MODEL-A").count,0)
        XCTAssertEqual(PersonaEngine.active([p],target:"other",model:"MODEL-A").count,0)
        XCTAssertEqual(PersonaEngine.active([p],target:"provider",model:"other").count,0)
        XCTAssertEqual(PersonaEngine.localReceipt(input:" check ",personas:[p]),"LOCAL")
        XCTAssertNil(PersonaEngine.localReceipt(input:"CHECK",personas:[p]))
    }
    func testLegacyJSONFields() throws {
        let p=try JSONDecoder().decode(Persona.self,from:Data(#"{"id":"user.default","name":"Mine","content":"ORIGINAL","enabled":true}"#.utf8))
        XCTAssertEqual(p.mode,.prepend);XCTAssertTrue(p.targets.isEmpty);XCTAssertNil(p.replyPrefix)
        let round=try JSONDecoder().decode(Persona.self,from:JSONEncoder().encode(p));XCTAssertEqual(p,round)
    }
    @MainActor func testAtomicSingleSelectionAndPreserveExisting() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let file=root.appendingPathComponent("Personas.json")
        let suite="PersonaTests."+UUID().uuidString;let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let s=PersonaStore(file:file,defaults:defaults)
        try s.upsert(Persona(id:"user.default",name:"Mine",content:"MY BODY",enabled:true));try s.setEnabled(true)
        try s.upsert(Persona(id:"second",name:"Second",content:"OTHER",enabled:true))
        XCTAssertEqual(s.personas.filter(\.enabled).map(\.id),["second"])
        let reopened=PersonaStore(file:file,defaults:defaults)
        XCTAssertTrue(reopened.enabled);XCTAssertEqual(reopened.personas.first{$0.id=="user.default"}?.content,"MY BODY")
        try reopened.resetBuiltins();XCTAssertEqual(reopened.personas.first{$0.id=="user.default"}?.content,"MY BODY")
        XCTAssertThrowsError(try reopened.importJSON(Data(#"[{"id":"same"},{"id":"same"}]"#.utf8)))
        let broken=root.appendingPathComponent("blocked");try Data("file".utf8).write(to:broken)
        let failing=PersonaStore(file:broken.appendingPathComponent("Persona.json"),defaults:defaults)
        let before=failing.personas
        XCTAssertThrowsError(try failing.upsert(Persona(name:"must not commit",content:"x")))
        XCTAssertEqual(failing.personas,before)
    }
    @MainActor func testCorruptFileNotOverwrittenOnOpen() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let file=root.appendingPathComponent("Personas.json");let raw=Data("bad json".utf8);try raw.write(to:file)
        let s=PersonaStore(file:file)
        XCTAssertNotNil(s.loadError);XCTAssertFalse(s.enabled)
        XCTAssertThrowsError(try s.upsert(Persona(name:"x",content:"x")))
        XCTAssertEqual(try Data(contentsOf:file),raw)
        try s.resetBuiltins();XCTAssertNil(s.loadError)
        let backups=try FileManager.default.contentsOfDirectory(atPath:root.path).filter{$0.contains("invalid-")}
        XCTAssertEqual(backups.count,1)
    }
}
