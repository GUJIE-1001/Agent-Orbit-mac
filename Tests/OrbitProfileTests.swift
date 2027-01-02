import AppKit

func orbitProfileTests(_ check:(Bool,String)->Void) {
    typealias Identity=OrbitProfile.Identity
    let suite="local.orbit.profile-fixture."+UUID().uuidString
    let isolated=UserDefaults(suiteName:suite)!
    defer {isolated.removePersistentDomain(forName:suite)}
    let editor=OrbitProfile(store:isolated)
    let key=OrbitProfile.key
    check(editor.current==nil && !editor.save(Identity("Nova",nil)) &&
          !editor.save(Identity("Nova",.chart)) && !editor.save(Identity("   ",.gpt)) &&
          isolated.object(forKey:key)==nil && OrbitProfile(store:isolated).current==nil,
          "First launch stays incomplete until an avatar and a valid nickname are both confirmed")
    let invalid=[""," \n ","\u{200B}","\u{200D}","\u{2800}","\u{3164}","\u{0301}","A\nB","A\tB",
                 "A\u{202E}B",String(repeating:"星",count:21),String(repeating:"\u{200D}",count:120)]
    check(invalid.allSatisfy{OrbitProfile.nickname($0)==nil} &&
          OrbitProfile.nickname("  星 野  ")=="星 野" && OrbitProfile.nickname("A🌙")=="A🌙" &&
          OrbitProfile.nickname("👩🏽‍🚀")=="👩🏽‍🚀" && OrbitProfile.nickname(String(repeating:"星",count:20)) != nil,
          "Nicknames accept visible Unicode and joined emoji, filtering blank, multiline and overlong entries")
    let first=Identity("  星野  ",.gpt),next=Identity("Nova",.gemini)
    check(editor.save(first) && OrbitProfile(store:isolated).current==first &&
          !editor.save(nil) && OrbitProfile(store:isolated).current==first &&
          editor.save(next) && OrbitProfile(store:isolated).current==next &&
          isolated.dictionary(forKey:key) as? [String:String]==["nickname":"Nova","avatar":"gemini"],
          "An edit replaces only the local avatar and nickname. Cancelling leaves the last profile intact")
    for record in [["nickname":"Nova"],["nickname":" ","avatar":"claude"],["nickname":"Nova","avatar":"unknown"]] {
        isolated.set(record,forKey:key)
        check(OrbitProfile(store:isolated).current==nil,"Partial or stale profile data reopens setup")
    }
    let choices=OrbitProfile.choices
    check(choices.count==13 && RecapArt.chart.avatar==nil && choices.allSatisfy{art in
        guard let image=art.avatar,let rep=image.representations.first else {return false}
        return min(rep.pixelsHigh,rep.pixelsWide)>0 && max(rep.pixelsHigh,rep.pixelsWide)<=160
    },"All 13 bundled profile avatars use bounded thumbnails independent of poster images")
    let demo=OrbitProfile.local()
    check(demo.current?.nickname=="Nova" && demo.current?.art == .gpt,
          "VERIFY uses only an in-memory sample profile")
    demo.preview { view in
        let buttons=view.subviews.compactMap{$0 as? NSButton}
        let avatars=buttons.filter{button in choices.contains{$0.name==button.title}}
        guard let input=view.subviews.compactMap({$0 as? NSTextField}).first(where:{$0.isEditable}),
              let save=buttons.first(where:{$0.keyEquivalent=="\r"}),let another=avatars.last else {
            check(false,"Profile preview includes editable native controls");return
        }
        check(avatars.count==13 && avatars.filter{$0.state == .on}.count==1 && save.isEnabled,
              "Profile preview has one selected face and valid sample data")
        another.performClick(nil)
        check(another.state == .on && avatars.filter{$0.state == .on}.count==1,
              "Picking another avatar replaces the prior selection")
        input.stringValue=" "
        input.delegate?.controlTextDidChange?(Notification(name:NSControl.textDidChangeNotification,object:input))
        check(!save.isEnabled && demo.current?.nickname=="Nova" && demo.current?.art == .gpt,
              "An incomplete editor disables confirmation without changing the saved profile")
    }
}
