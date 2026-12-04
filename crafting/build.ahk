#Requires AutoHotkey v2.0
; ================================================================ crafting: in which order to build a layout
; Part of crafting.ahk: the window's "Build order" tab. First one of every machine, each as
; soon as the ones before it can make its parts, then the rest of them. "Built" is kept per
; layout, so the list gets shorter as your base grows.

bo := {rows: [], built: CiMap(), name: "", undo: []}

; ---------------------------------------------------------------- the order

; A plan for something else than your queue, as if your bag were empty (or with `have`).
CraftPlanFor(goals, have := "") {
    was := [craft.goals, craft.have, craft.jobs]
    craft.goals := goals, craft.have := IsObject(have) ? have : CiMap()
    if !IsObject(have)
        craft.jobs := []
    try
        return CraftPlan()
    finally
        craft.goals := was[1], craft.have := was[2], craft.jobs := was[3]
}

; The stations and machines a machine's parts go through, and the plan for one ("" = from the shop).
BoNeeds(kind) {
    need := CiMap()
    if !craft.by.Has(kind) || DZ_KIND[kind].shop
        return {need: need, plan: ""}
    p := CraftPlanFor([{name: kind, n: 1}])
    for m in p.mach
        if m.name != kind
            need[m.name] := true
    return {need: need, plan: p}
}

; [{kind, n, plan (for one), lacks, total ($ so far)}] for what the layout has and you
; haven't built yet.
BoOrder() {
    left := CiMap(), own := CiMap(), info := CiMap(), rows := [], total := 0, why := ""
    for k in DZ_KINDS
        if n := DzCount(k.name) {
            b := Min(n, bo.built.Get(k.name, 0))
            if b
                own[k.name] := true
            if n > b
                left[k.name] := n - b
            info[k.name] := BoNeeds(k.name)
        }
    power := ""                               ; what the first wired machine runs on
    for kind in ["Fragment Burner", "Solar Panel"]
        if power = "" && info.Has(kind)
            power := kind
    if power != "" && !info[power].need.Has("Refinery Machine") && !info[power].need.Has("Metallurgic Infuser")
        for kind, v in info
            if DZ_KIND[kind].must
                v.need[power] := true
    Helps(kind) {                             ; for how many others it has to be there first
        c := 0
        for o in left
            c += o != kind && !own.Has(o) && info[o].need.Has(kind)
        return c
    }
    Push(kind, n, lacks) {
        p := info[kind].plan, total += IsObject(p) ? n * p.price : 0
        rows.Push({kind: kind, n: n, plan: p, lacks: lacks, total: total})
        left[kind] -= n
        if !left[kind]
            left.Delete(kind)
        own[kind] := true
    }
    loop {
        best := "", top := -1, stuck := "", few := 99
        for k in DZ_KINDS {                   ; (ties: in the order of the list)
            if !left.Has(k.name) || own.Has(k.name)
                continue
            miss := []
            for m in info[k.name].need
                if !own.Has(m)
                    miss.Push(m)
            v := Helps(k.name) + (k.name = "Crafting Station" ? 100 : k.name = "Mine Drill" ? 1.5 : 0)      ; (a first drill digs for all the rest)
            if !miss.Length && v > top
                best := k.name, top := v
            if miss.Length && miss.Length < few
                stuck := k.name, few := miss.Length, why := StrJoin(miss, ", ")
        }
        if best != ""
            Push(best, 1, "")
        else if stuck != ""                   ; (something it needs isn't in this layout)
            Push(stuck, 1, why)
        else
            break
    }
    for kind in ["Mine Drill", "Advanced Drill", "Small Safe", "Furnace", "Crusher", "Refinery Machine", "Metallurgic Infuser", "Carrier Drone"]
        if left.Has(kind)                     ; the rest: what brings and makes materials first
            Push(kind, left[kind], "")
    for k in DZ_KINDS
        if left.Has(k.name)
            Push(k.name, left[k.name], "")
    return rows
}

BoMats(p, n := 1) {                           ; "15 Stone, 8 Ferrite Ore"
    t := ""
    for m in p.mats
        if m.raw
            t .= (t = "" ? "" : ", ") FmtInt(m.need * n) " " m.name
    return t
}

; ---------------------------------------------------------------- what's built

BoLoad() {
    bo.built := CiMap(), bo.name := dz.name
    for part in StrSplit(IniRead(CRAFT_INI, "Built", dz.name, ""), "|")
        if RegExMatch(part, "^(.+):(\d+)$", &m) && DZ_KIND.Has(m[1])
            bo.built[m[1]] := Integer(m[2])
}

BoBuilt(all, *) {
    if !IsObject(r := CraftPicked(bo.lv, bo.rows))
        return DzTip("Select what you've built in the list first")
    BoRemember()
    bo.built[r.kind] := Min(DzCount(r.kind), bo.built.Get(r.kind, 0)) + (all ? r.n : 1)
    BoSave()
}

BoRemember() => bo.undo.Push({name: dz.name, built: bo.built.Clone()})

BoUndo(*) {
    while bo.undo.Length {
        u := bo.undo.Pop()
        if u.name = dz.name {
            bo.built := u.built
            return BoSave()
        }
    }
}

BoReset(*) {
    BoRemember()
    bo.built := CiMap()
    BoSave()
}

BoSave() {
    CraftIni(CraftText(bo.built), "Built", dz.name)
    BoShow()
}

; ---------------------------------------------------------------- the tab

BoBuild(g, L) {
    bo.head := CraftHead(L, 20, 62, 900, "")
    CraftCols(L, 20, 82, [["", 34], ["Build", 210], ["Price", 78], ["Out of, down to what you gather", 470], ["Machine time", 96], ["All so far", 100], ["Tech missing", 110]])
    bo.lv := CraftList(L, 20, 100, 1120, 400, [34, 210, 78, 470, 96, 100, 110])
    bo.lv.OnEvent("ItemFocus", BoPick)
    CraftBtn(L, "x20 y510 w120 h32", "I built one", BoBuilt.Bind(false), true)
    CraftBtn(L, "x148 y510 w120 h32", "All of that line", BoBuilt.Bind(true))
    CraftBtn(L, "x276 y510 w80 h32", "Undo", BoUndo)
    CraftBtn(L, "x364 y510 w120 h32", "Nothing built yet", BoReset)
    CraftBtn(L, "x836 y510 w148 h32", "Queue that line", BoQueue.Bind(false))
    CraftBtn(L, "x992 y510 w148 h32", "Queue all of them", BoQueue.Bind(true))
    bo.text := CraftBox(L, 20, 554, 1120, 174)
    t := g.Add("Text", "x20 y738 w1120 h38 Background" TH.bg, "The order for the layout drawn under Machine layout: one of everything first, each as soon as the machines before it can make its parts, then the rest.`n"
        . "'All so far' is the money up to that line, without what comes from the shop.")
    t.SetFont("s9 c" TH.dim), L.Push(t)
}

BoShow() {
    if !IsObject(craft.win) || craft.tab != "build"
        return
    if bo.name != dz.name
        BoLoad()
    bo.rows := BoOrder(), all := 0, done := 0
    for k in DZ_KINDS
        n := DzCount(k.name), all += n, done += Min(n, bo.built.Get(k.name, 0))
    SetText(bo.head, "HOW TO BUILD '" StrUpper(dz.name) "': " done " OF " all " BUILT" (bo.rows.Length && bo.rows[-1].total ? ", $" FmtInt(bo.rows[-1].total) " TO GO" : ""))
    for i, r in bo.rows
        r.i := i
    CraftFill(bo.lv, bo.rows, 2, BoCells)
    if bo.rows.Length && !bo.lv.GetNext()
        bo.lv.Modify(1, "Select Focus")
    BoPick()
}

BoCells(r) {
    p := r.plan, sec := 0
    if IsObject(p)
        for s in p.steps
            sec += s.sec
    return [r.i, (r.n > 1 ? r.n " x " : "") r.kind, IsObject(p) ? "$" FmtInt(p.price * r.n) : "shop", IsObject(p) ? BoMats(p, r.n) : "from the shop"
        , sec ? FmtDuration(sec * r.n) : "-", r.total ? "$" FmtInt(r.total) : "-", TechLack(r.kind)]
}

BoPick(*) {
    if !IsObject(r := CraftPicked(bo.lv, bo.rows))
        return SetText(bo.text, dz.ms.Length ? "All of it is built." : "This layout is empty. Draw one under Machine layout first.")
    SetText(bo.text, BoText(r))
}

BoText(r) {
    t := (r.n > 1 ? r.n " x " : "") r.kind, warn := Chr(0x26A0) " "
    if (v := TechLack(r.kind)) != ""
        t .= "`r`n" warn "It needs a tech first: " v
    if !IsObject(r.plan)
        return t "`r`nBuy it in the shop, under Construction."
    if r.lacks != ""
        t .= "`r`n" warn "Its parts go through a machine this layout doesn't have before it: " r.lacks
    p := CraftPlanFor([{name: r.kind, n: r.n}], craft.have), miss := ""
    for m in p.mats
        if m.raw && m.miss
            miss .= (miss = "" ? "" : ", ") FmtInt(m.miss) " " m.name
    t .= "`r`nStill to gather, with what you have: " (miss = "" ? "nothing" : miss) "`r`n"
    for s in p.steps
        t .= "`r`n" A_Index ". " FmtInt(s.out) " " s.item " at the " s.r.mach ", out of " CraftOutOf(s) (s.sec ? " (" FmtDuration(s.sec) ")" : "")
    return t
}

BoQueue(all, *) {
    rows := bo.rows, n := 0
    if !all
        rows := IsObject(r := CraftPicked(bo.lv, bo.rows)) ? [r] : []
    for r in rows
        if IsObject(r.plan) {
            if !n
                CraftRemember()
            CraftAddGoal(r.kind, r.n), n += r.n
        }
    if !n
        return DzTip("Nothing to craft there")
    CraftChanged()
    DzTip("Queued " n " machine" (n > 1 ? "s" : "") " in the planner")
}

BoSelfTest(Say) {
    Show(what, text) {
        DzParse(text)
        Say("build " what ":")
        for r in BoOrder()
            Say("  " r.n " " r.kind (IsObject(r.plan) ? " $" r.plan.price * r.n ", so far $" r.total ": " BoMats(r.plan, r.n) : " (shop)") (r.lacks = "" ? "" : " ! lacks " r.lacks))
    }
    craft.have := CiMap(), craft.dust := 0, craft.cables := 0, bo.built := CiMap()
    base := "u,1;m,Metallurgic Infuser,0,0,0,;m,Refinery Machine,20,0,0,;m,Furnace,40,0,0,;m,Furnace,50,0,0,;m,Crusher,60,0,0,;m,Carrier Drone,0,0,0,;m,Small Safe,70,0,0,"
          . ";m,Fragment Burner,80,0,0,;m,Mine Drill,100,0,0,;m,Mine Drill,110,0,0,;m,Mine Drill,120,0,0,;m,Advanced Drill,130,0,0,;m,Crafting Station,150,0,0,"
    Show("a whole base", base)
    bo.built["Crafting Station"] := 1, bo.built["Furnace"] := 1, bo.built["Mine Drill"] := 2
    Show("with a station, a furnace and two drills there", base)
    bo.built := CiMap()
    Show("an Advanced Drill without the machines for its parts", "u,1;m,Advanced Drill,0,0,0,")
    DzParse("")
}
