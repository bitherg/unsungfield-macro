#Requires AutoHotkey v2.0
; ================================================================ crafting: the techs you have
; Part of crafting.ahk: the window's "Techs" tab, the game's TECH page drawn like the
; ascension tree's editor. Click a tech: you have it (and the ones before it). Click it again:
; you don't (nor the ones after it). With any set, the planner marks what's still locked and
; which techs to get first. Techs are never lost (the user, 12/03).

; name, x, y (from the user's screenshot, 12/03; the frame's six modules moved into a block), and
; what comes before it ("A|B" = both), as the game draws the lines.
TECHS := [
    ["Aesthetics of War", 732, 720, ""], ["Tosun's War Plans", 836, 601, "Aesthetics of War"], ["Notes of an Engineer", 836, 839, "Aesthetics of War"],
    ["Weaponsmithing Workbench", 732, 533, "Tosun's War Plans"], ["Common Weapons", 575, 533, "Weaponsmithing Workbench"], ["Unique Weapons", 575, 465, "Common Weapons"],
    ["Rare Weapons", 575, 397, "Unique Weapons"], ["Epic Weapons", 575, 329, "Rare Weapons"], ["Legendary Weapons", 575, 260, "Epic Weapons"],
    ["Turret Workbench", 941, 533, "Tosun's War Plans"], ["Advanced Assembly", 1045, 533, "Turret Workbench"], ["Common Turrets", 941, 431, "Turret Workbench"],
    ["Unique Turrets", 941, 363, "Common Turrets"], ["Rare Turrets", 941, 295, "Unique Turrets"], ["Epic Turrets", 941, 226, "Rare Turrets"], ["Legendary Turrets", 941, 158, "Epic Turrets"],
    ["Forged Turrets", 784, 431, "Common Turrets"], ["Deal Breaker Turrets", 784, 363, "Forged Turrets"], ["Masterwork Turrets", 784, 295, "Deal Breaker Turrets"],
    ["Turret Power", 1149, 601, "Tosun's War Plans"], ["War Profits", 1254, 533, "Turret Power"], ["Salvage", 1358, 533, "War Profits"],
    ["Rapid Fire", 1254, 601, "Turret Power"], ["Long Range", 1358, 601, "Rapid Fire"], ["Commander", 1462, 601, "Long Range"],
    ["Reinforced Turrets", 1149, 669, "Turret Power"], ["Turret Armor", 1254, 669, "Reinforced Turrets"], ["Quick Reload", 1358, 669, "Turret Armor"], ["Emergency Protocol", 1462, 669, "Quick Reload"],
    ["Engineer", 1254, 737, "Reinforced Turrets"], ["Shield Architect", 1358, 737, "Engineer"], ["Power Frame", 1671, 737, "Shield Architect"],
    ["Advanced Plating", 1788, 669, "Power Frame"], ["Advanced Rockets", 1892, 669, "Power Frame"], ["Aegis Shield", 1788, 737, "Power Frame"],
    ["Advanced Thrusters", 1892, 737, "Power Frame"], ["Servo Overdrive", 1788, 805, "Power Frame"], ["Nano Repair", 1892, 805, "Power Frame"],
    ["Masonry", 941, 839, "Notes of an Engineer"], ["Mortar Mend", 1045, 839, "Masonry"], ["Master Engineer", 1149, 839, "Mortar Mend"],
    ["Fragment Burner", 941, 907, "Notes of an Engineer"], ["Energy Storage", 1045, 907, "Fragment Burner"], ["Tesla Dispenser", 1149, 907, "Energy Storage"],
    ["Advanced Dispenser", 1254, 907, "Tesla Dispenser"], ["Advanced Battery", 1254, 839, "Tesla Dispenser"], ["Solar Panel", 1358, 839, "Advanced Battery"], ["Fragment Fuser", 1462, 839, "Solar Panel"],
    ["Basic Machinery", 941, 975, "Notes of an Engineer"], ["Ore Crushing", 889, 1043, "Basic Machinery"], ["Fine Grinding", 889, 1111, "Ore Crushing"],
    ["Plate Press", 993, 1043, "Basic Machinery"], ["Heavy Plates", 993, 1111, "Plate Press"],
    ["Advanced Machinery", 1149, 975, "Basic Machinery|Fragment Burner"], ["Basic Refining", 1097, 1043, "Advanced Machinery"], ["Rare Metals", 1097, 1111, "Basic Refining"],
    ["Exotic Metals", 1097, 1179, "Rare Metals"], ["Advanced Drill", 1097, 1247, "Exotic Metals"],
    ["Gears and Rods", 1202, 1043, "Advanced Machinery"], ["Fasteners and Pipes", 1202, 1111, "Gears and Rods"], ["Hydraulics", 1202, 1179, "Fasteners and Pipes"],
    ["Electronics", 1358, 1043, "Advanced Machinery"], ["Circuits and Lenses", 1306, 1145, "Electronics"], ["Microchips", 1306, 1213, "Circuits and Lenses"], ["Crystal Circuit", 1306, 1281, "Microchips"],
    ["Batteries", 1410, 1145, "Electronics"], ["Electric Motor", 1410, 1213, "Batteries"], ["Power Cells", 1410, 1281, "Electric Motor"],
    ["Alloys", 1567, 975, "Advanced Machinery"], ["Hardened Steels", 1515, 1043, "Alloys"], ["Duralumin", 1515, 1111, "Hardened Steels"], ["Tungsten Carbide", 1515, 1179, "Duralumin"],
    ["Light Alloys", 1619, 1043, "Alloys"], ["Superalloys", 1619, 1111, "Light Alloys"], ["Staballoy", 1619, 1179, "Superalloys"],
    ["Advanced Engineering", 1880, 975, "Alloys"], ["Atomus", 1880, 1043, "Advanced Engineering"], ["Steam Turbine", 1723, 1145, "Atomus"], ["Fission Reactor", 1880, 1145, "Atomus"], ["Nuclear Fuel", 1984, 1145, "Atomus"]
]
; what the shop only sells with a tech (the recipes name theirs themselves)
TECH_SHOP := Map("Fragment Burner", "Fragment Burner", "Energy Battery", "Energy Storage", "Energy Dispenser", "Tesla Dispenser")

tc := {have: CiMap(), at: CiMap(), pic: "", w: 0, h: 0, sel: "", undo: []}
TcInit()
TcInit() {
    for t in TECHS
        tc.at[t[1]] := t
}

TcLoad() {
    tc.have := CiMap(), tc.undo := []
    for name in StrSplit(IniRead(CRAFT_INI, "Techs", "Have", ""), "|")
        if tc.at.Has(name)
            tc.have[name] := true
}

TcSave() {
    CraftIni(CraftTechs("|"), "Techs", "Have")
    if IsObject(craft.win)
        CraftShowItems()
    CraftShow()
}

CraftTechs(sep := ", ") {
    list := []
    for name in tc.have
        list.Push(name)
    return StrJoin(list, sep)
}

; ---------------------------------------------------------------- what's locked

TechBefore(name) => tc.at.Has(name) && tc.at[name][4] != "" ? StrSplit(tc.at[name][4], "|") : []

; A tech and everything before it that you don't have, in the order to get them.
TechPath(name, list := "") {
    if !IsObject(list)
        list := []
    if name = "" || !tc.at.Has(name) || tc.have.Has(name) || IndexOf(list, name)
        return list
    for b in TechBefore(name)
        TechPath(b, list)
    list.Push(name)
    return list
}

; The tech an item's recipe needs and you don't have ("" = none, or no techs are set).
TechLack(item, r := "") {
    if !tc.have.Count
        return ""
    t := IsObject(r) ? r.tech : TECH_SHOP.Has(item) ? TECH_SHOP[item] : craft.by.Has(item) ? craft.by[item][1].tech : ""
    return t = "" || tc.have.Has(t) || !tc.at.Has(t) ? "" : t
}

; The techs a plan still needs, with the ones before them, in the order to get them.
TechPlan(p) {
    list := []
    if tc.have.Count && IsObject(p)
        for st in p.steps {
            TechPath(TechLack(st.r.mach), list)         ; (the machine it's made in has one too)
            TechPath(TechLack(st.item, st.r), list)
        }
    return list
}

; ---------------------------------------------------------------- the tab

TcBuild(g, L) {
    s := A_ScreenDPI / 96
    tc.head := CraftHead(L, 20, 62, 700, "")
    CraftBtn(L, "x834 y54 w96 h28", "I have all", (*) => TcAll(true))
    CraftBtn(L, "x938 y54 w96 h28", "I have none", (*) => TcAll(false))
    CraftBtn(L, "x1042 y54 w98 h28", "Undo", TcUndo)
    tc.w := Round(1120 * s), tc.h := Round(600 * s)
    tc.pic := g.Add("Picture", "x20 y90 w1120 h600")
    tc.pic.OnEvent("Click", TcClick), tc.pic.OnEvent("DoubleClick", TcClick)
    L.Push(tc.pic)
    tc.text := g.Add("Text", "x20 y700 w1120 h76 Background" TH.bg)
    tc.text.SetFont("s9"), L.Push(tc.text)
}

; Where the techs are in the picture, and how big.
TcLayout() {
    x1 := y1 := 99999, x2 := y2 := 0
    for t in TECHS
        x1 := Min(x1, t[2]), x2 := Max(x2, t[2]), y1 := Min(y1, t[3]), y2 := Max(y2, t[3])
    sx := tc.w / (x2 - x1 + 108), sy := tc.h / (y2 - y1 + 68)
    return {x1: x1 - 54, y1: y1 - 34, sx: sx, sy: sy, w: Round(96 * sx), h: Round(54 * sy)}
}

TcShow() {
    if !IsObject(craft.win) || craft.tab != "techs"
        return
    SetText(tc.head, "THE TECHS YOU HAVE: " tc.have.Count " OF " TECHS.Length (tc.have.Count ? "" : " (NONE SET: NOTHING IS MARKED AS LOCKED)"))
    want := TechPlan(craft.plan)
    tc.pic.Value := "HBITMAP:" TcDraw(want)
    t := "Click a tech you have: the ones before it count too. Click it again to take it and the ones after it away. Orange: your queue needs it."
    if want.Length
        t .= "`nFor your queue, in this order: " StrJoin(want, ", ")
    if tc.sel != "" {
        u := []
        for r in craft.recs
            if r.tech = tc.sel && !IndexOf(u, r.item)
                u.Push(r.item)
        for item, v in TECH_SHOP
            if v = tc.sel
                u.Push(item " (in the shop)")
        t .= "`n" tc.sel (u.Length ? " unlocks: " StrJoin(u, ", ") : ": no recipes of its own")
    }
    SetText(tc.text, t)
}

TcClick(*) {
    pt := Buffer(8), L := TcLayout()
    DllCall("GetCursorPos", "ptr", pt)
    DllCall("ScreenToClient", "ptr", tc.pic.Hwnd, "ptr", pt)
    x := NumGet(pt, 0, "int") / L.sx + L.x1, y := NumGet(pt, 4, "int") / L.sy + L.y1
    for t in TECHS
        if Abs(x - t[2]) <= 48 && Abs(y - t[3]) <= 27 {
            tc.sel := t[1]
            TcRemember()
            TcToggle(t[1])
            return TcSave()
        }
}

TcToggle(name) {
    if !tc.have.Has(name) {
        for t in TechPath(name)
            tc.have[t] := true
        return
    }
    tc.have.Delete(name)
    loop {                                    ; and everything that came after it
        again := false
        for t in TECHS
            for b in TechBefore(t[1])
                if tc.have.Has(t[1]) && !tc.have.Has(b)
                    tc.have.Delete(t[1]), again := true
    } until !again
}

TcRemember() => tc.undo.Push(tc.have.Clone())

TcUndo(*) {
    if !tc.undo.Length
        return
    tc.have := tc.undo.Pop()
    TcSave()
}

TcAll(on) {
    TcRemember()
    tc.have := CiMap()
    if on
        for t in TECHS
            tc.have[t[1]] := true
    TcSave()
}

TcDraw(want) {
    L := TcLayout(), W := tc.w, H := tc.h
    sdc := DllCall("GetDC", "ptr", 0, "ptr")
    hdc := DllCall("CreateCompatibleDC", "ptr", sdc, "ptr")
    hbm := DllCall("CreateCompatibleBitmap", "ptr", sdc, "int", W, "int", H, "ptr")
    DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    DllCall("SetBkMode", "ptr", hdc, "int", 1)
    FillBox(hdc, 0, 0, W, H, 0x11151A)
    PX(v) => Round((v - L.x1) * L.sx)
    PY(v) => Round((v - L.y1) * L.sy)
    wide := Max(2, Round(3 * L.sx))
    for lit in [false, true]                  ; the lines, with corners like the game's, the lit ones on top
        for t in TECHS
            for b in TechBefore(t[1]) {
                color := IndexOf(want, t[1]) ? 0xE5A03C : tc.have.Has(t[1]) ? 0x4F86C6 : 0x34434E
                if (color != 0x34434E) != lit
                    continue
                p := tc.at[b], ax := PX(p[2]), ay := PY(p[3]), bx := PX(t[2]), by := PY(t[3])
                if Abs(t[2] - p[2]) <= 60     ; (below or above it: straight from its edge)
                    DzLine(hdc, bx, ay, bx, by, color, wide)
                else {
                    mx := ax + (bx > ax ? 1 : -1) * Round(52 * L.sx)
                    DzLine(hdc, ax, ay, mx, ay, color, wide), DzLine(hdc, mx, ay, mx, by, color, wide), DzLine(hdc, mx, by, bx, by, color, wide)
                }
            }
    unlocks := CiMap()
    for r in craft.recs
        unlocks[r.tech] := true
    for item, v in TECH_SHOP
        unlocks[v] := true
    for t in TECHS {
        x := PX(t[2]) - L.w // 2, y := PY(t[3]) - L.h // 2, on := tc.have.Has(t[1]), need := IndexOf(want, t[1]) > 0
        e := need || t[1] = tc.sel ? 3 : 1
        FillBox(hdc, x, y, L.w, L.h, need ? 0xE5A03C : t[1] = tc.sel ? 0xFFFFFF : on ? 0x9CC4F5 : 0x56636F)
        FillBox(hdc, x + e, y + e, L.w - 2 * e, L.h - 2 * e, on ? 0x3F78BE : unlocks.Has(t[1]) ? 0x27303A : 0x1B2128)
        long := 0
        for v in StrSplit(t[1], " ")
            long := Max(long, StrLen(v))
        f := MakeFont(Max(9, Min(Round(L.h * 0.36), Floor((L.w - 6) / long / 0.56))), 600)
        DrawLabel(hdc, f, t[1], x + L.w // 2, y + L.h // 2, L.w - 4, on ? 0xFFFFFF : unlocks.Has(t[1]) ? 0xC4CDD6 : 0x7D8794)
        DllCall("DeleteObject", "ptr", f)
    }
    DllCall("SelectObject", "ptr", hdc, "ptr", obm)
    DllCall("DeleteDC", "ptr", hdc)
    return hbm
}

TcSelfTest(Say) {
    bad := ""
    for t in TECHS
        for b in TechBefore(t[1])
            if !tc.at.Has(b)
                bad .= " " b
    for r in craft.recs
        if r.tech != "" && !tc.at.Has(r.tech)
            bad .= " recipe:" r.tech
    Say("techs: " TECHS.Length ", unknown names:" (bad = "" ? " none" : bad))
    craft.have := CiMap(), craft.goals := [{name: "Advanced Drill", n: 1}], craft.plan := CraftPlan(), tc.have := CiMap()
    Say("techs, none set: '" StrJoin(TechPlan(craft.plan), ", ") "', note " StrReplace(CraftNote(craft.plan), "`n", " / "))
    TcToggle("Basic Refining")
    Say("techs, Basic Refining clicked: " CraftTechs())
    Say("  an Advanced Drill needs: " StrJoin(TechPlan(craft.plan), ", ") " / itself " TechLack("Advanced Drill") " / a battery " TechLack("Energy Battery") " / a Furnace " TechLack("Furnace"))
    Say("  note: " StrReplace(CraftNote(craft.plan), "`n", " / "))
    TcSave(), TcLoad()
    TcToggle("Fragment Burner")
    Say("techs, saved, then Fragment Burner taken away: " CraftTechs())
    TcAll(true)
    Say("techs, all: " tc.have.Count ", note " StrReplace(CraftNote(craft.plan), "`n", " / "))
    TcAll(false), tc.undo := []
    craft.goals := [], craft.plan := CraftPlan()
}
