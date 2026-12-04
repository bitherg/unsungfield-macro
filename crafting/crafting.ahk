; ================================================================ crafting: the planner
; Part of unsungfield_macro.ahk (it #Includes this file). Separate from the AFK
; run: the main loop never calls it. This file and the designer only calculate;
; station.ahk and machine.ahk click in the game, and only when you ask.
;   - planner: a queue of things to make -> what to gather, every job in order,
;     time / energy / coal / money, minus what you already have
;   - designer (designer.ahk): a top-down drawing of your machines and cables
;   - station (station.ahk): makes the queue's steps at the station you stand next to
;   - machine (machine.ahk): the same at a Furnace or Crusher, and reading your bag
;   - find (find.ahk): where every item comes from, to search
;   - output (output.ahk): what the drawn base makes an hour, and what holds it back
;   - build (build.ahk): in which order to build it
;   - gather (gather.ahk): how long your drills need, how many creatures to kill
;   - techs (techs.ahk): the techs you have, so the planner knows what's locked
;   - share (share.ahk): a layout or a queue as a code for a friend
;   - hud (hud.ahk): the next steps and what's still to gather, on a card over Roblox
; Recipes: recipes.txt beside this file. What you enter goes in
; data\unsungfield_crafting.ini.

#Include "designer.ahk"
#Include "station.ahk"
#Include "machine.ahk"
#Include "hud.ahk"
#Include "find.ahk"
#Include "output.ahk"
#Include "build.ahk"
#Include "gather.ahk"
#Include "techs.ahk"
#Include "share.ahk"
#Include "pages.ahk"

CRAFT_INI := DATA_DIR "\unsungfield_crafting.ini"
RECIPE_FILE := A_ScriptDir "\crafting\recipes.txt"
; the order machines come in along a production line (also how they're listed)
CRAFT_LINE := ["Furnace", "Crusher", "Refinery Machine", "Metallurgic Infuser", "Crafting Station"
             , "Turret Workbench", "Weaponsmithing Workbench", "Attachment Station"]
; the first machines to build, in the order the game's guide brings them in
CRAFT_STARTER := ["Furnace", "Crusher", "Small Safe", "Refinery Machine", "Metallurgic Infuser", "Carrier Drone"]

CRAFT_TABS := [["plan", "Planner"], ["gather", "Gather"], ["find", "Where to find"], ["techs", "Techs"], ["station", "Craft in the game"]
             , ["layout", "Machine layout"], ["output", "Output an hour"], ["build", "Build order"]]

; by = item -> its recipes, raw = item -> where it's found, holes = "Furnace:
; ingredient 1" -> the recipe it belongs to (the Codex shows only its icon),
; goals = the queue [{name, n}], have = item -> how many you have
craft := {scrap: 1, most: 0, hide: CiMap(), recs: [], by: CiMap(), raw: CiMap(), holes: CiMap(), goals: [], have: CiMap(), dust: 0, cables: 0
        , undo: [], jobs: [], extra: CiMap(), doneSteps: 0, plan: "", win: "", tab: "", lists: Map(), itemRows: [], matRows: [], stepRows: []}
LoadRecipes()
LoadCraft()

CiMap() {
    m := Map()
    m.CaseSense := "Off"
    return m
}

; ---------------------------------------------------------------- recipes

LoadRecipes() {
    craft.recs := [], craft.by := CiMap(), craft.raw := CiMap(), craft.holes := CiMap()
    try text := FileRead(RECIPE_FILE, "UTF-8")
    catch
        return                                ; (the page says it's missing)
    for line in StrSplit(text, "`n", "`r") {
        if line = "" || SubStr(line, 1, 1) = "#"
            continue
        c := StrSplit(line, "|", " ")
        if c[1] = "raw" {
            craft.raw[c[2]] := c[3]
            continue
        }
        if c.Length < 8
            continue
        r := {mach: c[1], item: c[2], n: Integer(c[3]), price: Integer(c[4]), sec: Integer(c[5]), en: Integer(c[6])
            , tech: c[7], ings: [], holes: 0, asked: SubStr(c[8], 1, 1) = "?" || craft.hide.Has(c[2])}     ; (hide: the self test's recipes without names)
        if !craft.by.Has(r.item)
            craft.by[r.item] := []
        same := 1
        for o in craft.by[r.item]
            same += o.mach = r.mach
        r.id := r.item " @ " r.mach (same > 1 ? " #" same : "")
        for part in StrSplit(LTrim(c[8], "? "), ",", " ") {
            if r.asked
                r.ings.Push({name: "", n: Integer(RegExReplace(part, "^(\d+).*", "$1"))})
            else if RegExMatch(part, "^(\d+) (.+)$", &m)
                r.ings.Push({name: m[2], n: Integer(m[1])})
        }
        if r.asked
            NameIngredients(r, [])
        craft.by[r.item].Push(r), craft.recs.Push(r)
    }
}

; Puts your names on a recipe the Codex shows only as icons. One without a name
; stands in as "Furnace: ingredient 1".
NameIngredients(r, names) {
    r.holes := 0
    for i, g in r.ings {
        given := i <= names.Length ? Trim(names[i]) : ""
        hole := r.item ": ingredient " i (InStr(r.id, "#") ? " (" SubStr(r.id, InStr(r.id, " @ ") + 3) ")" : "")
        if given = "" {
            g.name := hole, r.holes += 1
            craft.holes[hole] := r
        } else {
            g.name := given
            if craft.holes.Has(hole)
                craft.holes.Delete(hole)
        }
    }
}

; The recipe an item is made with ("" = it's gathered): the first one, or the one
; from dust with "Crush ore first" on.
CraftRecipe(item) {
    if craft.raw.Has(item) || !craft.by.Has(item)
        return ""
    list := craft.by[item]
    if craft.dust
        for r in list
            if r.ings.Length = 1 && RegExMatch(r.ings[1].name, " Dust$")
                return r
    return list[1]
}

; Its recipe from Scrap Metal, "" = none. The plan uses that first, as far as your scrap
; goes (the user's wish), and the usual recipe for the rest.
CraftScrap(item) {
    if !craft.scrap                           ; (switched off on the Planner page)
        return ""
    for r in craft.by.Get(item, [])
        if r.mach != "Refinery Machine" && r.ings.Length = 1 && r.ings[1].name = "Scrap Metal"
            return r
    return ""
}

; Does making `item` need `part` somewhere down the line?
CraftNeeds(item, part, depth := 0) {
    if item = part
        return true
    if depth > 30 || !(r := CraftRecipe(item))
        return false
    for g in r.ings
        if CraftNeeds(g.name, part, depth + 1)
            return true
    return false
}

WhereFrom(item) {
    if craft.raw.Has(item)
        return InStr(craft.raw[item], "drops: ") = 1 ? "Drops from: " SubStr(craft.raw[item], 8) : "Gather: " craft.raw[item]
    if craft.holes.Has(item)
        return "Not named yet: double-click"
    if r := CraftRecipe(item)
        return "Make: " r.mach
    return "Where it's found isn't known"
}

; ---------------------------------------------------------------- the plan

; Works out the queue. Amounts are whole crafts (3 cables come out of one ingot, so
; 4 cables take 2). The Codex's "raw materials for one" adds up fractions of a
; craft instead, so it can be a little lower.
CraftPlan() {
    p := {steps: [], mats: [], mach: [], price: 0, energy: 0, coal: 0, techs: [], loop: "", holes: 0}
    goal := CiMap(), need := CiMap(), seen := CiMap(), seq := []
    Visit(item) {                             ; ingredients before what they go into
        if seen.Has(item) {
            if seen[item] = 1 && p.loop = ""
                p.loop := item
            return
        }
        seen[item] := 1
        if r := CraftRecipe(item)
            for g in r.ings
                Visit(g.name)
        if !craft.raw.Has(item) && (r := CraftScrap(item))
            Visit(r.ings[1].name)
        seen[item] := 2
        seq.Push(item)
    }
    for g in craft.goals
        goal[g.name] := goal.Get(g.name, 0) + g.n
    for first in [true, false]                ; queued machines first: the other steps may need them
        for g in craft.goals
            if (IndexOf(CRAFT_LINE, g.name) > 0) = first
                Visit(g.name)
    scrap := craft.have.Get("Scrap Metal", 0)
    raws := [], parts := [], smelts := 0, crushes := 0, machs := CiMap(), techs := CiMap()
    i := seq.Length
    while i {                                 ; what needs an item before the item itself
        item := seq[i--], inner := need.Get(item, 0), want := goal.Get(item, 0), has := craft.have.Get(item, 0)
        if !(r := CraftRecipe(item)) {
            raws.Push(item)
            if want
                need[item] := inner + want
            continue
        }
        coming := McComing(item)              ; (in a machine already: not to be made again)
        make := Max(0, want + Max(0, inner - has) - coming)
        if inner
            parts.InsertAt(1, {name: item, need: inner, have: has, miss: Max(0, inner - has - coming), hole: false, raw: false})
        if !make
            continue
        times := Ceil(make / r.n)
        if (alt := CraftScrap(item)) && alt != r && (n := Min(Ceil(make / alt.n), scrap // alt.ings[1].n)) {
            scrap -= n * alt.ings[1].n, times := Ceil(Max(0, make - n * alt.n) / r.n)
            if times                          ; (the rest the usual way, after the scrap)
                Step(item, r, times)
            Step(item, alt, n)
        } else
            Step(item, r, times)
    }
    Step(item, r, times) {
        for g in r.ings
            need[g.name] := need.Get(g.name, 0) + g.n * times
        burns := r.mach = "Furnace" || (r.mach = "Crusher" && !craft.cables)
        if r.mach = "Furnace"
            smelts += times
        else if burns
            crushes += times
        st := {item: item, r: r, times: times, out: times * r.n, sec: times * r.sec
             , en: burns ? 0 : times * r.en, coal: burns ? Ceil(times / 2) : 0}
        p.steps.InsertAt(1, st)
        p.price += times * r.price, p.energy += st.en, p.holes += r.asked ? r.holes : 0
        if !machs.Has(r.mach)
            machs[r.mach] := {name: r.mach, jobs: 0, sec: 0, en: 0, n: Max(1, DzCount(r.mach)), drawn: DzCount(r.mach)}
        m := machs[r.mach], m.jobs += times, m.sec += st.sec, m.en += st.en
    }
    for st in p.steps
        if st.r.tech != "" && !techs.Has(st.r.tech)
            techs[st.r.tech] := true, p.techs.Push(st.r.tech)
    p.coal := Ceil(smelts / 2) + Ceil(crushes / 2)      ; 1 Coal = 2 jobs
    if p.coal {
        need["Coal"] := need.Get("Coal", 0) + p.coal
        if !seen.Has("Coal")
            raws.Push("Coal")
    }
    keys := ""                                ; by where they're found, the most first
    for k, item in raws {
        n := need.Get(item, 0), miss := Max(0, n - craft.have.Get(item, 0))
        if n
            keys .= Format("{}|{}|{:09}|{}`n", miss ? 0 : 1, craft.holes.Has(item) ? "~" : RegExReplace(craft.raw.Get(item, "}"), "[,;(|].*"), 999999999 - miss, k)
    }
    for line in StrSplit(Sort(RTrim(keys, "`n")), "`n")
        if line != "" {
            item := raws[Integer(StrSplit(line, "|")[4])], n := need[item], has := craft.have.Get(item, 0)
            p.mats.Push({name: item, need: n, have: has, miss: Max(0, n - has), hole: craft.holes.Has(item), raw: true})
        }
    for part in parts
        p.mats.Push(part)
    for name in CRAFT_LINE
        if machs.Has(name)
            p.mach.Push(machs[name])
    return p
}

; The machine that takes longest (its jobs shared over how many you drew): what
; one more of it would save. "" = nothing takes time.
CraftSlowest(p) {
    top := "", second := 0
    for m in p.mach {
        t := m.sec / m.n
        if !IsObject(top) || t > top.sec / top.n
            second := IsObject(top) ? top.sec / top.n : 0, top := m
        else
            second := Max(second, t)
    }
    if !IsObject(top) || !top.sec
        return ""
    return {name: top.name, sec: top.sec / top.n, more: Max(second, top.sec / (top.n + 1))}
}

; A step you've done: its ingredients and fuel come off what you have, what it
; made goes on, and the part you wanted leaves the queue.
CraftDone(st) {
    CraftRemember()
    Take(item, n) => CraftSetHave(item, craft.have.Get(item, 0) - n)
    for g in st.r.ings
        Take(g.name, g.n * st.times)
    if st.coal
        Take("Coal", st.coal)
    StGot(st.item, st.out)
}

; Steps done since the queue was last empty ("step 3 of 7" on the card over Roblox).
CraftCount(was) {
    n := craft.plan.steps.Length
    craft.doneSteps := n ? craft.doneSteps + (IsObject(was) ? Max(0, was.steps.Length - n) : 0) : 0
    HudShow()
}

CraftSetHave(item, n) {
    if n > 0
        craft.have[item] := n
    else if craft.have.Has(item)
        craft.have.Delete(item)
}

CraftAddGoal(item, n, atLeast := false) {
    for g in craft.goals
        if g.name = item {
            g.n := atLeast ? Max(g.n, n) : Min(99999, g.n + n)
            return
        }
    craft.goals.Push({name: item, n: n})
}

; ---------------------------------------------------------------- saved state

LoadCraft() {
    craft.goals := [], craft.have := CiMap()
    for part in StrSplit(IniRead(CRAFT_INI, "Plan", "Queue", ""), "|")
        if RegExMatch(part, "^(.+):(\d+)$", &m) && craft.by.Has(m[1]) && m[2] > 0
            craft.goals.Push({name: m[1], n: Integer(m[2])})
    for part in StrSplit(IniRead(CRAFT_INI, "Plan", "Have", ""), "|")
        if RegExMatch(part, "^(.+):(\d+)$", &m)
            CraftSetHave(m[1], Integer(m[2]))
    craft.jobs := McJobsLoad(IniRead(CRAFT_INI, "Plan", "InMachines", "")), craft.extra := CiMap()
    for name in StrSplit(IniRead(CRAFT_INI, "Plan", "OtherItems", ""), "|")
        if name != ""
            craft.extra[name] := true
    craft.dust := IniRead(CRAFT_INI, "Plan", "CrushOreFirst", 0) = 1
    craft.cables := IniRead(CRAFT_INI, "Plan", "CrusherOnCables", 0) = 1
    for r in craft.recs
        if r.asked && (v := IniRead(CRAFT_INI, "Names", r.id, "")) != ""
            NameIngredients(r, StrSplit(v, "|"))
    DzLoad()
    OutLoad()
    BoLoad()
    GaLoad()
    TcLoad()
    HudLoad()
    CraftOptsLoad()
}

CraftIni(value, section, key) {
    if !FileExist(CRAFT_INI)
        FileAppend("", CRAFT_INI, "UTF-16")
    IniWrite(value, CRAFT_INI, section, key)
}

CraftText(list) {                             ; "Furnace:1|Crusher:2"
    s := ""
    if list is Map {
        for name, n in list
            s .= "|" name ":" n
    } else
        for g in list
            s .= "|" g.name ":" g.n
    return SubStr(s, 2)
}

; Before a change: what Undo goes back to.
CraftRemember() {
    goals := []
    for g in craft.goals
        goals.Push({name: g.name, n: g.n})
    craft.undo.Push({goals: goals, have: craft.have.Clone(), jobs: McJobsLoad(McJobsText(craft.jobs))})
    if craft.undo.Length > 50
        craft.undo.RemoveAt(1)
}

CraftUndo(*) {
    if !craft.undo.Length
        return
    u := craft.undo.Pop()
    craft.goals := u.goals, craft.have := u.have, craft.jobs := u.jobs
    CraftChanged()
}

; The queue, the stock or an option changed: save, work it out again, show it.
CraftChanged() {
    CraftIni(CraftText(craft.goals), "Plan", "Queue")
    CraftIni(CraftText(craft.have), "Plan", "Have")
    CraftIni(McJobsText(craft.jobs), "Plan", "InMachines")
    CraftIni(craft.dust ? 1 : 0, "Plan", "CrushOreFirst")
    CraftIni(craft.cables ? 1 : 0, "Plan", "CrusherOnCables")
    CraftShow()
}

; ---------------------------------------------------------------- the settings window's Planner page

CraftPageText() {
    if !craft.recs.Length
        return "crafting\recipes.txt is missing: it belongs next to the macro, in its crafting folder."
    if !craft.goals.Length
        return "Nothing queued yet. Open the planner, pick what you want to make and add it. 'Starter machines' queues a first production line."
    p := craft.plan, s := ""
    for g in craft.goals
        s .= (A_Index > 1 ? ", " : "") g.n " " g.name
    s := "Queue: " s "`n"
    if p.steps.Length {
        st := p.steps[1]
        s .= "Next: " st.out " " st.item " at the " st.r.mach " (" p.steps.Length " step" (p.steps.Length = 1 ? "" : "s") " in all)`n"
    }
    miss := "", n := 0
    for m in p.mats
        if m.raw && !m.hole && m.miss && ++n <= 6
            miss .= (n > 1 ? ", " : "") m.miss " " m.name
    return s (n ? "Still to gather: " miss (n > 6 ? ", ..." : "") : "")
}

; ---------------------------------------------------------------- the window

OpenCraft(tab, *) {
    if !IsObject(craft.win)
        BuildCraft()
    CraftTab(tab)
    craft.win.Show()
}

; An ON/OFF switch that calls a function instead of saving the macro's settings.
class CraftToggle extends UiToggle {
    Flip() {
        this.on := !this.on
        this.Paint()
        this.fn.Call(this.on)
    }
}

BuildCraft() {
    g := Gui("-MaximizeBox", "Unsungfield crafting")
    g.BackColor := TH.bg
    g.MarginX := 0, g.MarginY := 0
    g.SetFont("s10 c" TH.text, "Segoe UI")
    g.OnEvent("Close", (*) => craft.win.Hide())
    g.OnEvent("Escape", CraftEscape)
    craft.win := g, craft.tabs := Map(), craft.lists := Map()
    x := 20
    for t in CRAFT_TABS {
        craft.lists[t[1]] := []
        b := g.Add("Text", Format("x{} y14 w133 h34 Center 0x200 Background{}", x, TH.line), t[2])
        b.SetFont("s10 norm c" TH.text)
        b.OnEvent("Click", CraftTab.Bind(t[1]))
        craft.tabs[t[1]] := {ctl: b, grp: Hoverable([b], TH.line, TH.lineHi)}
        x += 141
    }
    P := craft.lists["plan"]

    ; ---- left: what can be made, and the queue
    CraftHead(P, 20, 62, 300, "ADD TO THE QUEUE")
    P.Push(g.Add("Text", "x20 y82 w300 h30 Background" TH.field))
    craft.search := g.Add("Edit", "x30 y88 w280 r1 -E0x200 Background" TH.field " c" TH.text)
    SendMessage(0x1501, 1, StrPtr("Search"), craft.search)      ; EM_SETCUEBANNER
    craft.search.OnEvent("Change", (*) => CraftShowItems())
    P.Push(craft.search)
    craft.lvItems := CraftList(P, 20, 116, 300, 230, [150, 128])
    craft.lvItems.OnEvent("DoubleClick", (*) => CraftAdd())
    P.Push(g.Add("Text", "x20 y354 w64 h32 Background" TH.field))
    craft.amount := g.Add("Edit", "x28 y361 w48 r1 -E0x200 Number Center Limit5 Background" TH.field " c" TH.text, "1")
    P.Push(craft.amount)
    CraftBtn(P, "x92 y354 w124 h32", "Add to queue", CraftAdd, true)
    CraftBtn(P, "x224 y354 w96 h32", "I have...", (*) => CraftAskHave(CraftPicked(craft.lvItems, craft.itemRows)))

    CraftHead(P, 20, 402, 300, "QUEUE")
    craft.lvGoals := CraftList(P, 20, 422, 300, 132, [218, 60])
    craft.lvGoals.OnEvent("DoubleClick", CraftGoalAmount)
    CraftBtn(P, "x20 y562 w94 h30", "Amount", CraftGoalAmount)
    CraftBtn(P, "x123 y562 w94 h30", "Remove", CraftGoalRemove)
    CraftBtn(P, "x226 y562 w94 h30", "Clear", CraftGoalsClear)
    CraftBtn(P, "x20 y600 w118 h32", "Starter machines", CraftStarter)
    CraftBtn(P, "x146 y600 w82 h32", "Share it", ShareQueue)
    CraftBtn(P, "x236 y600 w84 h32", "Paste a code", SharePaste)
    P.Push(g.Add("Text", "x20 y644 w300 h84 Background" TH.card))
    craft.tDust := CraftToggle(g, 34, 650, 272, "Crush ore first (half the ore)", craft.dust, TH.card)
    craft.tDust.fn := (on) => (craft.dust := on, CraftChanged(), CraftOptsShow())
    craft.tCables := CraftToggle(g, 34, 688, 272, "Crusher runs on cables", craft.cables, TH.card)
    craft.tCables.fn := (on) => (craft.cables := on, CraftChanged(), CraftOptsShow())
    P.Push(craft.tDust.lbl, craft.tDust.pill, craft.tCables.lbl, craft.tCables.pill)

    ; ---- right: materials, steps, machines
    CraftHead(P, 340, 62, 300, "WHAT IT TAKES")
    CraftBtn(P, "x840 y52 w96 h30", "I have...", (*) => CraftMaterial(false))
    CraftBtn(P, "x944 y52 w196 h30", "Name its ingredients", (*) => CraftNameSelected())
    CraftCols(P, 340, 90, [["Item", 250], ["Need", 80], ["Have", 80], ["Missing", 90], ["From", 270]])
    craft.lvMats := CraftList(P, 340, 108, 800, 214, [250, 80, 80, 90, 278])
    craft.lvMats.OnEvent("DoubleClick", (*) => CraftMaterial(true))

    CraftHead(P, 340, 342, 300, "STEPS, IN ORDER")
    CraftBtn(P, "x840 y332 w196 h30", "Done: update what I have", CraftDoneSelected, true)
    CraftBtn(P, "x1044 y332 w96 h30", "Undo", CraftUndo)
    CraftCols(P, 340, 370, [["Make", 220], ["At", 170], ["Out of", 300], ["Time", 88]])
    craft.lvSteps := CraftList(P, 340, 388, 800, 196, [220, 170, 300, 88])
    craft.lvSteps.OnEvent("DoubleClick", CraftStepOpen)

    CraftHead(P, 340, 598, 300, "MACHINES")
    craft.lvMach := CraftList(P, 340, 618, 800, 110, [220, 90, 170, 110, 188])
    craft.note := g.Add("Text", "x20 y738 w1120 h38 Background" TH.bg)
    craft.note.SetFont("s9 c" TH.dim)
    P.Push(craft.note)

    DzBuild(g, craft.lists["layout"])
    StBuild(g, craft.lists["station"])
    FindBuild(g, craft.lists["find"])
    OutBuild(g, craft.lists["output"])
    BoBuild(g, craft.lists["build"])
    GaBuild(g, craft.lists["gather"])
    TcBuild(g, craft.lists["techs"])
    CraftShowItems()
    CraftShow()
    g.Show("w1160 h786 Hide")
}

CraftHead(list, x, y, w, text) {
    t := craft.win.Add("Text", Format("x{} y{} w{} h18 Background{}", x, y, w, TH.bg), text)
    t.SetFont("s8 bold c" TH.dim)
    list.Push(t)
    return t
}

; Column names over a list (a list's own header can't be dark).
CraftCols(list, x, y, cols) {
    x += 6
    for c in cols {
        t := craft.win.Add("Text", Format("x{} y{} w{} h16 Background{}", x, y, c[2] - 6, TH.bg), c[1])
        t.SetFont("s8 c" TH.dim)
        list.Push(t)
        x += c[2]
    }
}

CraftList(list, x, y, w, h, widths) {
    names := []
    for v in widths
        names.Push("")
    lv := craft.win.Add("ListView", Format("x{} y{} w{} h{} -Hdr -Multi -E0x200 +LV0x10000 Background{} c{}", x, y, w, h, TH.card, TH.text), names)
    lv.SetFont("s9")
    for i, v in widths
        lv.ModifyCol(i, v)
    try DllCall("uxtheme\SetWindowTheme", "ptr", lv.Hwnd, "str", "DarkMode_Explorer", "ptr", 0)   ; a dark scroll bar
    list.Push(lv)
    return lv
}

; A box of text to read, with a scroll bar when it's long.
CraftBox(list, x, y, w, h) {
    e := craft.win.Add("Edit", Format("x{} y{} w{} h{} +Multi ReadOnly -E0x200 -TabStop Background{} c{}", x, y, w, h, TH.card, TH.text))
    e.SetFont("s9")
    try DllCall("uxtheme\SetWindowTheme", "ptr", e.Hwnd, "str", "DarkMode_Explorer", "ptr", 0)
    list.Push(e)
    return e
}

CraftBtn(list, opts, text, fn, accent := false) {
    b := craft.win.Add("Text", opts " Center 0x200 Background" (accent ? TH.accent : TH.line), text)
    b.SetFont(accent ? "s9 bold c" TH.onAccent : "s9 norm c" TH.text)
    b.OnEvent("Click", fn)
    Hoverable([b], accent ? TH.accent : TH.line, accent ? TH.accentHi : TH.lineHi)
    list.Push(b)
    return b
}

CraftTab(name, *) {
    craft.tab := name
    for k, t in craft.tabs {
        on := k = name
        t.grp.normal := on ? TH.accent : TH.line, t.grp.hi := on ? TH.accentHi : TH.lineHi
        t.ctl.SetFont(on ? "bold c" TH.onAccent : "norm c" TH.text)
        PaintGroup(t.grp, false)
    }
    for k, list in craft.lists
        for c in list
            c.Visible := k = name
    if name = "layout"
        DzRefresh()
    else
        CraftShow()                           ; (machine counts come from the layout)
}

CraftEscape(*) {
    if craft.tab = "layout" && DzCancel()
        return
    craft.win.Hide()
}

; The selected row's entry in `rows` ("" = none).
CraftPicked(lv, rows) => (i := lv.GetNext()) && i <= rows.Length ? rows[i] : ""

; Fills a list again, keeping the place and the selected row (by its name).
CraftFill(lv, rows, key, cells) {
    sel := lv.GetNext(), was := sel ? lv.GetText(sel, key) : "", top := SendMessage(0x1027, 0, 0, lv)   ; LVM_GETTOPINDEX
    lv.Opt("-Redraw")
    lv.Delete()
    pick := 0
    for r in rows {
        c := cells(r)
        lv.Add(, c*)
        if was != "" && !pick && c[key] = was
            pick := A_Index
    }
    if rows.Length {
        lv.Modify(rows.Length, "Vis")         ; (down, then up: the old top row is on top again)
        lv.Modify(Min(top + 1, rows.Length), "Vis")
        if pick
            lv.Modify(pick, "Select Focus")
    }
    lv.Opt("+Redraw")
}

CraftShowItems() {
    q := Trim(craft.search.Value), rows := []
    for item, list in craft.by
        if q = "" || InStr(item, q) || InStr(list[1].mach, q)
            rows.Push(item)
    craft.itemRows := rows
    CraftFill(craft.lvItems, rows, 1, (item) => [item, (t := TechLack(item)) = "" ? craft.by[item][1].mach : "needs " t])
    if rows.Length && !craft.lvItems.GetNext()
        craft.lvItems.Modify(1, "Select")
}

CraftShow() {
    p := craft.plan := CraftPlan()
    if !p.steps.Length
        craft.doneSteps := 0
    HudShow()
    if ui.HasProp("craftText")
        SetText(ui.craftText, CraftPageText())
    if !IsObject(craft.win)
        return
    CraftFill(craft.lvGoals, craft.goals, 1, (g) => [g.name, "x " FmtInt(g.n)])
    craft.matRows := p.mats, craft.stepRows := p.steps
    CraftFill(craft.lvMats, p.mats, 1, (m) => [m.name, FmtInt(m.need), m.have ? FmtInt(m.have) : "-"
        , m.miss ? FmtInt(m.miss) : Chr(0x2713), WhereFrom(m.name)])
    CraftFill(craft.lvSteps, p.steps, 1, (s) => [FmtInt(s.out) " " s.item, s.r.mach (TechLack(s.item, s.r) = "" ? "" : " (locked)"), CraftOutOf(s), s.sec ? FmtDuration(s.sec) : "-"])
    CraftFill(craft.lvMach, p.mach, 1, (m) => [m.name, FmtInt(m.jobs) " job" (m.jobs = 1 ? "" : "s")
        , m.sec ? FmtDuration(m.sec / m.n) (m.n > 1 ? " with " m.n : "") : "time not known"
        , m.en ? FmtInt(m.en) " energy" : "", m.drawn ? m.drawn " in your layout" : "not in your layout"])
    craft.note.Value := CraftNote(p)
    StShow()
    switch craft.tab {
    case "gather": GaShow()
    case "build": BoShow()
    case "techs": TcShow()
    case "output": OutShow()
    }
}

CraftOutOf(s) {
    t := ""
    for g in s.r.ings
        t .= (A_Index > 1 ? ", " : "") FmtInt(g.n * s.times) " " (craft.holes.Has(g.name) ? "?" : g.name)
    return t (s.coal ? "  + " s.coal " Coal to burn" : "")
}

CraftNote(p) {
    if !craft.recs.Length
        return "crafting\recipes.txt is missing: it belongs next to the macro, in its crafting folder."
    if p.loop != ""
        return "These amounts are wrong: " p.loop " ends up being made from itself. Check the ingredient names you gave."
    if !p.steps.Length
        return "Double-click something on the left to queue it. 'I have...' takes off what's already in your bag or Safes."
    s := []
    if p.price
        s.Push("$" FmtInt(p.price))
    if p.energy
        s.Push(FmtInt(p.energy) " energy")
    if p.coal
        s.Push(FmtInt(p.coal) " Coal to burn (or twice as much Wood)")
    if slow := CraftSlowest(p)
        s.Push("slowest: " slow.name ", " FmtDuration(slow.sec) (slow.more < slow.sec ? " (one more: " FmtDuration(slow.more) ")" : ""))
    if p.holes
        s.Push("incomplete: " p.holes " ingredient" (p.holes = 1 ? " has" : "s have") " no name yet")
    t := ""
    for v in s
        t .= (A_Index > 1 ? "   ·   " : "") v
    if tc.have.Count {                        ; (you've said which techs you have)
        need := TechPlan(p), v := ""
        for name in need
            if A_Index <= 6
                v .= (v = "" ? "" : ", ") name
        return t "`n" (v = "" ? "You have every tech it uses" : "Techs to get first: " v (need.Length > 6 ? " and " need.Length - 6 " more, see Techs" : ""))
    }
    techs := StrJoin(p.techs, ", ")
    return t (techs = "" ? "" : "`nTechs it uses: " techs)
}

; ---------------------------------------------------------------- the window's buttons

CraftAdd(*) {
    if (item := CraftPicked(craft.lvItems, craft.itemRows)) = ""
        return
    n := craft.amount.Value
    CraftRemember()
    CraftAddGoal(item, IsInteger(n) && n > 0 ? Integer(n) : 1)
    CraftChanged()
}

CraftStarter(*) {
    CraftRemember()
    for item in CRAFT_STARTER
        if craft.by.Has(item)
            CraftAddGoal(item, 1, true)
    CraftChanged()
}

CraftGoalAmount(*) {
    if !IsObject(g := CraftPicked(craft.lvGoals, craft.goals))
        return
    if (n := CraftAskNumber("How many " g.name "?", g.n)) = ""
        return
    if !n
        return CraftGoalRemove()
    CraftRemember()
    g := CraftPicked(craft.lvGoals, craft.goals)
    g.n := n
    CraftChanged()
}

CraftGoalRemove(*) {
    if !(i := craft.lvGoals.GetNext())
        return
    CraftRemember()
    craft.goals.RemoveAt(i)
    CraftChanged()
}

CraftGoalsClear(*) {
    if !craft.goals.Length
        return
    CraftRemember()                           ; (Undo brings it back)
    craft.goals := []
    CraftChanged()
}

; A whole number from 0 up, "" = cancelled or not a number.
CraftAskNumber(text, def) {
    craft.win.Opt("+OwnDialogs")
    r := InputBox(text, "Unsungfield crafting", "w320 h130", def)
    v := Trim(StrReplace(r.Value, ","))
    return r.Result = "OK" && RegExMatch(v, "^\d{1,6}$") ? Integer(v) : ""
}

CraftAskHave(item) {
    if item = ""
        return
    if (n := CraftAskNumber("How many " item " do you have?", craft.have.Get(item, 0))) = ""
        return
    CraftRemember()
    CraftSetHave(item, n)
    CraftChanged()
}

; The selected material: how many you have, or (double-clicked, no name yet) its name.
CraftMaterial(opened) {
    if !IsObject(m := CraftPicked(craft.lvMats, craft.matRows))
        return
    if m.hole
        CraftNames(craft.holes[m.name])
    else
        CraftAskHave(m.name)
}

; "Name its ingredients": the selected material's recipe, or the selected step's.
CraftNameSelected() {
    m := CraftPicked(craft.lvMats, craft.matRows), s := CraftPicked(craft.lvSteps, craft.stepRows)
    r := IsObject(m) && m.hole ? craft.holes[m.name]
       : IsObject(s) && s.r.asked ? s.r
       : IsObject(m) ? CraftRecipe(m.name) : IsObject(s) ? s.r : ""
    if IsObject(r) && r.asked
        return CraftNames(r)
    craft.win.Opt("+OwnDialogs")
    MsgBox(IsObject(r) ? "The ingredients of " r.item " are already known from the Codex."
        : "Select a step or a material whose ingredients show as '?' first.", "Unsungfield crafting")
}

CraftStepOpen(*) {
    if IsObject(s := CraftPicked(craft.lvSteps, craft.stepRows)) && s.r.asked
        CraftNames(s.r)
}

CraftDoneSelected(*) {
    if !IsObject(s := CraftPicked(craft.lvSteps, craft.stepRows)) {
        craft.win.Opt("+OwnDialogs")
        MsgBox("Select the step you've done in the list first.", "Unsungfield crafting")
        return
    }
    CraftDone(s)
}

; Names for a recipe the Codex shows only as icons, in the card's order.
CraftNames(r) {
    names := ""
    for item in craft.by
        names .= item "`n"
    for item in craft.raw
        names .= item "`n"
    all := StrSplit(Sort(RTrim(names, "`n"), "U"), "`n")
    d := Gui("-MinimizeBox -MaximizeBox +Owner" craft.win.Hwnd, r.item)
    d.BackColor := TH.bg
    d.MarginX := 20, d.MarginY := 16
    d.SetFont("s10 c" TH.text, "Segoe UI")
    d.Add("Text", "xm w380 h54", "The Codex shows these only as icons. Point at each icon on the " r.item
        . " card in the game and pick its name here, left to right. Leave one empty if you don't know it.").SetFont("s9 c" TH.dim)
    boxes := []
    for g in r.ings {
        d.Add("Text", "xm y+10 w50 h26 0x200 Right", g.n " x")
        boxes.Push(d.Add("ComboBox", "x+10 yp w320 r14 c000000", all))
        if !craft.holes.Has(g.name)
            boxes[A_Index].Text := g.name
    }
    err := d.Add("Text", "xm y+12 w380 h36")
    err.SetFont("s9 c" TH.bad)
    Save(*) {
        given := []
        for b in boxes {
            v := Trim(RegExReplace(b.Text, "[|=\r\n]"))
            for item in all                   ; (the game's own capitals)
                if item = v
                    v := item
            if v != "" && CraftNeeds(v, r.item) {
                err.Value := v " is itself made from " r.item ", so it can't go into it."
                return
            }
            given.Push(v)
        }
        NameIngredients(r, given)
        line := ""
        for v in given
            line .= (A_Index > 1 ? "|" : "") v
        CraftIni(line, "Names", r.id)
        Shut()
        CraftShow()
    }
    Shut(*) {
        craft.win.Opt("-Disabled")
        d.Destroy()
    }
    ok := d.Add("Text", "xm y+4 w185 h34 Center 0x200 Background" TH.accent, "Save")
    ok.SetFont("s10 bold c" TH.onAccent)
    ok.OnEvent("Click", Save)
    no := d.Add("Text", "x+10 yp w185 h34 Center 0x200 Background" TH.line, "Cancel")
    no.OnEvent("Click", Shut)
    d.OnEvent("Close", Shut)
    d.OnEvent("Escape", Shut)
    craft.win.Opt("+Disabled")
    d.Show()
}

; ---------------------------------------------------------------- self test (RunSelfTest)

CraftSelfTest() {
    global CRAFT_INI := A_Temp "\unsungfield_selftest\crafting.ini"     ; never your real plan
    try FileDelete(CRAFT_INI)
    LoadRecipes(), LoadCraft()
    Say(text) => FileAppend(text "`n", "*")
    Plan(what, goals*) {
        craft.goals := []
        for g in goals
            craft.goals.Push({name: g[1], n: g[2]})
        p := CraftPlan(), mats := "", steps := ""
        for m in p.mats
            mats .= (A_Index > 1 ? ", " : "") m.need " " m.name (m.have ? " (have " m.have ")" : "")
        for s in p.steps
            steps .= (A_Index > 1 ? " > " : "") s.out " " s.item
        Say("craft " what ": " mats "`n  " steps "`n  " StrReplace(CraftNote(p), "`n", " / "))
        return p
    }
    Say("craft recipes: " craft.recs.Length ", items " craft.by.Count ", raw " craft.raw.Count)
    Plan("Crusher", ["Crusher", 1])
    p := Plan("2 motors", ["Electric Motor", 2])
    CraftDone(p.steps[1])
    Plan("...first step done", ["Electric Motor", 2])
    craft.undo := [], craft.have := CiMap(), craft.dust := 1, craft.cables := 1
    Plan("2 motors, dust + cables", ["Electric Motor", 2])
    craft.have["Steel Ingot"] := 3, craft.have["Coal"] := 2, craft.dust := 0
    Plan("steel in stock", ["Steel Sheet", 5], ["Steel Ingot", 1])
    craft.have := CiMap()
    craft.hide["Furnace"] := true
    LoadRecipes()
    Plan("Furnace, icons only", ["Furnace", 1])
    r := craft.by["Furnace"][1]
    NameIngredients(r, ["Stone", "", "Coal"])            ; (made-up names, only to test naming)
    Plan("Furnace, two named", ["Furnace", 1])
    craft.have := CiMap(), craft.have["Scrap Metal"] := 1225
    Plan("plates, plenty of scrap", ["Ferrite Plate", 100])
    craft.have["Scrap Metal"] := 61
    p := Plan("plates, scrap for 30", ["Ferrite Plate", 100])
    CraftDone(p.steps[1])
    Plan("...the first step done (" CraftText(craft.have) ")", craft.goals.Length ? ["Ferrite Plate", craft.goals[1].n] : ["Ferrite Plate", 0])
    craft.have := CiMap()
    Plan("a part before its machine in the queue", ["Copper Cable", 3], ["Metallurgic Infuser", 1])
    Say("craft loop: Steel Sheet needs Ferrite Ore " CraftNeeds("Steel Sheet", "Ferrite Ore") ", Coal needs Steel Sheet " CraftNeeds("Coal", "Steel Sheet"))
    craft.goals := [{name: "Electric Motor", n: 3}], craft.have["Coal"] := 7
    CraftChanged()
    craft.goals := [], craft.have := CiMap()
    LoadCraft()
    Say("craft saved: " CraftText(craft.goals) " / " CraftText(craft.have))
    DzSelfTest(Say)
    StSelfTest(Say)
    McSelfTest(Say)
    HudSelfTest(Say)
    craft.hide := CiMap()
    LoadRecipes()
    FindSelfTest(Say)
    OutSelfTest(Say)
    BoSelfTest(Say)
    GaSelfTest(Say)
    TcSelfTest(Say)
    ShareSelfTest(Say)
    PagesSelfTest(Say)
    try FileDelete(CRAFT_INI)
}
