#Requires AutoHotkey v2.0
; ================================================================ crafting: what's still to gather, and how long that takes
; Part of crafting.ahk: the window's "Gather" tab, for what the queue is missing (or one of
; everything while it's empty). Left: ores, with the drills you have. Right: what creatures
; drop, with how many to kill and from which night they come (creatures.txt).

MOB_FILE := A_ScriptDir "\crafting\creatures.txt"
ga := {mine: "", adv: "", min: 60, ores: [], drops: [], mobs: CiMap(), fams: CiMap()}

GaLoad() {
    ga.mobs := CiMap(), ga.fams := CiMap(), text := ""
    try text := FileRead(MOB_FILE, "UTF-8")
    for line in StrSplit(text, "`n", "`r") {
        c := StrSplit(line, "|", " ")
        if SubStr(line, 1, 1) = "#" || c.Length < 3
            continue
        if c[1] = "family"
            ga.fams[c[2]] := {night: IsInteger(c[3]) ? Integer(c[3]) : 0, note: c.Length > 3 ? c[4] : ""}
        else if c[1] = "creature"
            ga.mobs[c[2]] := {fam: c[3], note: c.Length > 3 ? c[4] : ""}
    }
    for k in ["mine", "adv"] {                ; "" = as many as the layout has
        v := IniRead(CRAFT_INI, "Gather", k, "")
        ga.%k% := IsInteger(v) && v >= 0 && v <= 99 ? Integer(v) : ""
    }
    v := IniRead(CRAFT_INI, "Gather", "minutes", "")
    ga.min := IsInteger(v) && v >= 1 && v <= 9999 ? Integer(v) : 60
}

; ---------------------------------------------------------------- creatures

; From which night a creature comes: {night (0 = not known), fam, note}.
MobNight(name) {
    name := Trim(RegExReplace(name, "^other (.+) creatures$", "$1"))
    if ga.fams.Has(name)
        return {night: ga.fams[name].night, fam: name, note: ga.fams[name].note}
    if !ga.mobs.Has(name)
        return {night: 0, fam: "", note: ""}
    m := ga.mobs[name]
    if IsInteger(m.fam)
        return {night: Integer(m.fam), fam: "", note: m.note}
    f := ga.fams.Get(m.fam, {night: 0, note: ""})
    return {night: f.night, fam: m.fam, note: m.note != "" ? m.note : f.note}
}

NightShort(m) => m.night ? "night " m.night "+" : m.fam = "Darkest Night" ? "Darkest Night" : "not known"

; "Blue, night 11+ (after the night 10 boss)"
NightLong(name, m) => (m.fam != "" && m.fam != name && m.fam != "Darkest Night" ? m.fam ", " : "") NightShort(m) (m.note = "" ? "" : " (" m.note ")")

; Who drops an item: [{name, p (%), m (MobNight)}], the best chance first, then the earliest
; night. more = creatures the game's tooltip only counts ("+2 more").
DropsFrom(item, &more := 0) {
    s := craft.raw.Get(item, ""), list := [], more := 0
    if InStr(s, "drops: ") != 1
        return list
    for part in StrSplit(SubStr(s, 8), ";", " ") {
        if !RegExMatch(part, "^(.+?)(?: and (\d+) more)? ([\d.]+)%", &m)
            continue
        more += m[2] = "" ? 0 : Integer(m[2])
        for who in StrSplit(m[1], ",", " ")
            list.Push({name: who, p: Number(m[3]), m: MobNight(who)})
    }
    return OutSort(list, (v) => v.p * 1000 + (v.m.night ? 200 - v.m.night : 0))
}

; "Red War Walker 12%: Elite Reinforced, ...", those with the same chance and night together.
DropText(item, sep := "   ·   ") {
    t := "", names := "", last := ""
    Put() {
        if names != ""
            t .= (t = "" ? "" : sep) names " " last
    }
    for v in DropsFrom(item, &more) {
        s := v.p "%: " NightLong(v.name, v.m)
        if s = last
            names .= ", " v.name
        else
            Put(), names := v.name, last := s
    }
    Put()
    return t (more ? sep "and " more " more the game's tooltip doesn't name" : "")
}

; How many kills it takes for n drops at p % with a chance of `sure`.
KillsFor(n, p, sure := 0.9) {
    p /= 100
    if p >= 1
        return n
    Got(k) {                                  ; the chance of at least n drops in k kills
        if n > 200 {                          ; (so many that a bell curve does)
            z := (k * p - n + 0.5) / Sqrt(k * p * (1 - p)), t := 1 / (1 + 0.2316419 * Abs(z))
            q := 0.3989423 * Exp(-z * z / 2) * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274))))
            return z > 0 ? 1 - q : q
        }
        term := Exp(k * Ln(1 - p)), sum := term
        loop n - 1
            term *= (k - A_Index + 1) / A_Index * p / (1 - p), sum += term
        return 1 - sum
    }
    lo := n, hi := Ceil(n / p * 2) + 10
    while Got(hi) < sure
        hi *= 2
    while lo < hi {
        mid := (lo + hi) // 2
        if Got(mid) >= sure
            hi := mid
        else
            lo := mid + 1
    }
    return lo
}

; ---------------------------------------------------------------- what's missing

; [{name, n}] of everything to gather. Nothing queued: one of each.
GaMissing(&all) {
    list := [], all := !craft.goals.Length
    if all {
        for item in craft.raw
            list.Push({name: item, n: 1})
        return list
    }
    for m in craft.plan.mats
        if m.raw && !m.hole && m.miss
            list.Push({name: m.name, n: m.miss})
    return list
}

; How many drills to count with: your own number, or what the layout has.
GaDrills(kind) => (v := kind = "Mine Drill" ? ga.mine : ga.adv) = "" ? DzCount(kind) : v

; The ores among it: {rows: [{name, n, a, b (chances), rate (an hour with your drills), sec}],
; all (seconds for everything), last (what takes that long), none (what your drills don't dig)}.
GaOres(list) {
    f := DrillFinds(), o := {rows: [], all: 0, last: "", none: ""}, mine := GaDrills("Mine Drill"), adv := GaDrills("Advanced Drill")
    for v in list {
        a := f["Mine Drill"].Get(v.name, 0), b := f["Advanced Drill"].Get(v.name, 0)
        if !a && !b
            continue
        rate := mine * 3600 / OUT_SEC["Mine Drill"] * a / 100 + adv * 3600 / OUT_SEC["Advanced Drill"] * b / 100
        o.rows.Push({name: v.name, n: v.n, a: a, b: b, rate: rate, sec: rate ? v.n / rate * 3600 : 0})
        if !rate
            o.none .= (o.none = "" ? "" : ", ") v.name
        else if v.n / rate * 3600 > o.all
            o.all := v.n / rate * 3600, o.last := v.name
    }
    o.rows := OutSort(o.rows, (v) => v.rate ? v.sec : 1e12)
    return o
}

; How many drills have it all in `min` minutes.
GaWant(rows, min) {
    raw := CiMap(), f := DrillFinds(), t := ""
    for v in rows
        raw[v.name] := v.n * 60 / min
    for advToo in [false, true] {
        d := OutDrills(f, raw, advToo).need, s := ""
        for kind in OUT_DRILLS
            if d[kind] > 0
                c := Ceil(d[kind] - 1e-9), s .= (s = "" ? "" : " + ") c " " kind (c > 1 ? "s" : "")
        if s != "" && s != t
            t .= (t = "" ? "" : "  or  ") s
    }
    return t
}

; The rest: [{name, n, best, p, night, kills, sure}].
GaDrops(list) {
    rows := [], f := DrillFinds()
    for v in list {
        if f["Mine Drill"].Has(v.name) || f["Advanced Drill"].Has(v.name)
            continue
        d := DropsFrom(v.name)
        if !d.Length
            rows.Push({name: v.name, n: v.n, best: craft.raw.Get(v.name, "not known"), p: 0, night: "", kills: 0, sure: 0})
        else
            rows.Push({name: v.name, n: v.n, best: d[1].name, p: d[1].p, night: NightShort(d[1].m), kills: Ceil(v.n * 100 / d[1].p - 1e-9), sure: KillsFor(v.n, d[1].p)})
    }
    return OutSort(rows, (v) => v.kills)
}

; ---------------------------------------------------------------- the tab

GaBuild(g, L) {
    ga.head := CraftHead(L, 20, 62, 1120, "")
    L.Push(g.Add("Text", "x20 y84 w540 h44 Background" TH.card))
    x := 32
    for t in ["mine", "adv"] {
        c := g.Add("Text", Format("x{} y92 w128 h28 0x200 Background{}", x, TH.card))
        c.SetFont("s9"), L.Push(c), ga.%t "Text"% := c
        CraftBtn(L, Format("x{} y94 w24 h24", x + 130), Chr(0x2212), GaStep.Bind(t, -1))
        CraftBtn(L, Format("x{} y94 w24 h24", x + 156), "+", GaStep.Bind(t, 1))
        x += 200
    }
    CraftBtn(L, "x436 y92 w114 h28", "As in my layout", (*) => (ga.mine := "", ga.adv := "", GaSave()))
    CraftCols(L, 20, 136, [["Ore", 150], ["Missing", 64], ["Mine Drill", 70], ["Advanced", 70], ["An hour", 70], ["Takes", 90]])
    ga.lvOres := CraftList(L, 20, 154, 540, 446, [150, 64, 70, 70, 70, 94])
    L.Push(g.Add("Text", "x20 y610 w540 h118 Background" TH.card))
    ga.sum := g.Add("Text", "x32 y618 w516 h56 Background" TH.card)
    ga.sum.SetFont("s9"), L.Push(ga.sum)
    t := g.Add("Text", "x32 y690 w92 h24 0x200 Background" TH.card, "All of it within")
    t.SetFont("s9"), L.Push(t)
    L.Push(g.Add("Text", "x126 y690 w54 h24 Background" TH.field))
    ga.edit := g.Add("Edit", "x131 y693 w44 r1 -E0x200 Number Center Limit4 Background" TH.field " c" TH.text, ga.min)
    ga.edit.OnEvent("Change", (*) => SetTimer(GaMinutes, -400))
    L.Push(ga.edit)
    ga.want := g.Add("Text", "x188 y694 w364 h32 Background" TH.card)
    ga.want.SetFont("s9"), L.Push(ga.want)

    CraftCols(L, 580, 136, [["Drop", 138], ["Missing", 54], ["Best from", 150], ["Chance", 52], ["Night", 88], ["Kills", 60]])
    ga.lvDrops := CraftList(L, 580, 154, 560, 446, [138, 54, 150, 52, 88, 56])
    ga.lvDrops.OnEvent("ItemFocus", GaPick)
    ga.text := CraftBox(L, 580, 610, 560, 118)
    t := g.Add("Text", "x20 y738 w1120 h38 Background" TH.bg, "Times and kills are averages: luck goes both ways. A drill digs all its ores at once, so you wait for the one that takes longest. A Mine Drill finds something every "
        . OUT_SEC["Mine Drill"] " s, an Advanced Drill every " OUT_SEC["Advanced Drill"] " s.`nKills: of the creature with the best chance. Click a drop to see who else has it.")
    t.SetFont("s9 c" TH.dim), L.Push(t)
}

GaStep(which, by, *) {
    ga.%which% := Max(0, Min(99, GaDrills(which = "mine" ? "Mine Drill" : "Advanced Drill") + by))
    GaSave()
}

GaSave() {
    for k in ["mine", "adv"]
        CraftIni(ga.%k%, "Gather", k)
    GaShow()
    CraftOptsShow()
}

GaMinutes() {
    if IsInteger(ga.edit.Value) && ga.edit.Value >= 1 && ga.edit.Value != ga.min {
        ga.min := Integer(ga.edit.Value)
        CraftIni(ga.min, "Gather", "minutes")
        GaShow()
    }
}

GaSummary(o) {
    if !o.rows.Length
        return "No ores to dig."
    if !GaDrills("Mine Drill") && !GaDrills("Advanced Drill")
        return "Set how many drills you have."
    t := o.last = "" ? "" : "With these drills you have it all in about " FmtDuration(o.all) ". " o.last " takes longest."
    return t (o.none = "" ? "" : (t = "" ? "" : "`n") "Your drills don't dig: " o.none)
}

GaShow() {
    if !IsObject(craft.win) || craft.tab != "gather"
        return
    list := GaMissing(&all), o := GaOres(list)
    SetText(ga.head, all ? "NOTHING QUEUED IN THE PLANNER: THIS IS FOR ONE OF EVERYTHING" : "WHAT YOUR QUEUE IS STILL MISSING")
    for k in [["mine", "Mine Drill"], ["adv", "Advanced Drill"]]
        SetText(ga.%k[1] "Text"%, k[2] "s: " GaDrills(k[2]))
    ga.ores := o.rows, ga.drops := GaDrops(list)
    Pct(v) => v ? v "%" : "-"
    CraftFill(ga.lvOres, o.rows, 1, (v) => [v.name, FmtInt(v.n), Pct(v.a), Pct(v.b), v.rate ? PerHour(v.rate) : "-", v.rate ? FmtDuration(v.sec) : "never"])
    CraftFill(ga.lvDrops, ga.drops, 1, (v) => [v.name, FmtInt(v.n), v.best, Pct(v.p), v.night, v.kills ? FmtInt(v.kills) : ""])
    SetText(ga.sum, GaSummary(o))
    SetText(ga.want, "minutes: " (o.rows.Length ? GaWant(o.rows, ga.min) : "-"))
    GaPick()
}

GaPick(*) {
    v := CraftPicked(ga.lvDrops, ga.drops)
    if !IsObject(v)
        return SetText(ga.text, ga.drops.Length ? "Click a drop to see who has it, from which night, and how many kills to plan for." : "Nothing to hunt for.")
    if !v.p
        return SetText(ga.text, v.name ": " v.best)
    t := v.name ": " FmtInt(v.n) " missing. About " FmtInt(v.kills) " kill" (v.kills = 1 ? "" : "s") " of " v.best ", or " FmtInt(v.sure) " to be 90% sure.`r`n"
    SetText(ga.text, t "`r`n" DropText(v.name, "`r`n"))
}

GaSelfTest(Say) {
    GaLoad(), craft.have := CiMap(), craft.dust := 0
    craft.goals := [{name: "Advanced Drill", n: 2}, {name: "PT-FMK1 Power Frame", n: 1}], craft.plan := CraftPlan()
    ga.mine := 4, ga.adv := 0
    for adv in [0, 3] {
        ga.adv := adv, list := GaMissing(&all), o := GaOres(list)
        Say("gather with " ga.mine " + " ga.adv " drills: " StrReplace(GaSummary(o), "`n", " / ") " / 60 min: " GaWant(o.rows, 60))
        for v in o.rows
            Say("  " v.name " " v.n ": " v.a "% / " v.b "%, " PerHour(v.rate) "/h, " FmtDuration(v.sec))
    }
    for v in GaDrops(list)
        Say("  " v.n " " v.name ": " v.best (v.p ? " " v.p "%, " v.night ", " v.kills " kills, sure " v.sure : ""))
    Say("kills: 1 at 5% " KillsFor(1, 5) ", 3 at 30% " KillsFor(3, 30) ", 300 at 5% " KillsFor(300, 5) ", 200 at 5% " KillsFor(200, 5) ", 2 at 100% " KillsFor(2, 100))
    for item in ["Armored Tread", "Golden Mucus", "Living Heart", "Grasping Sinew", "Coal"]
        Say("drops " item ": " DropText(item))
    s := ""
    for item in craft.raw
        for d in DropsFrom(item)
            if !d.m.night && d.m.fam = "" && !InStr(s, d.name)
                s .= ", " d.name
    Say("creatures without a night: " SubStr(s, 3))
    craft.goals := [], craft.plan := CraftPlan(), ga.mine := ga.adv := ""
}
