#Requires AutoHotkey v2.0
; ================================================================ crafting: what a layout makes an hour
; Part of crafting.ahk: the window's tab about the drawn base. It only calculates.
;
; Every drill and machine in the layout runs all the time. The drills dig their mix of ores,
; the machines take what they need as long as it lasts, and whoever wants the same thing gets
; a fair share of it. Two answers next to each other (the user's wish, 12/03):
;   AFK        = nobody helps: only what the drills dig
;   Safes full = you keep the Safes filled with everything the base can't make or dig enough of
; Counted as limits: the machines' speed, the ore, Coal to burn, power, and the drones' circles.
; Not counted: how fast the drones carry (the user says they keep up).

OUT_KINDS := ["Furnace", "Crusher", "Refinery Machine", "Metallurgic Infuser"]
OUT_DRILLS := ["Mine Drill", "Advanced Drill"]
OUT_SEC := Map("Mine Drill", 6, "Advanced Drill", 3)     ; seconds for one find (the Codex: 3 s, "twice as fast as the Mine Drill")
; day, night = how many seconds they last, for solar power (a night grows up to 180 s; with AUTO SKIP a day is shorter)
out := {target: "", rate: 10, day: 90, night: 180}

; What each drill digs: kind -> item -> chance in %, from the raw lines of recipes.txt.
DrillFinds() {
    f := Map("Mine Drill", CiMap(), "Advanced Drill", CiMap())
    for item, where in craft.raw
        for kind, list in f
            if RegExMatch(where, kind " ([\d.]+)%", &m)
                list[item] := Number(m[1])
    return f
}

; A number an hour, short: 0.42, 7.5, 1,204.
PerHour(v) => v < 0.005 ? "0" : v >= 100 ? FmtInt(Round(v)) : RegExReplace(Format(v >= 10 ? "{:.1f}" : "{:.2f}", v), "\.?0+$")

; ---------------------------------------------------------------- the layout as a model

; gs = machines that are the same in every way (kind, recipe, power, drones around them),
; counted: {kind, short, r, n, net, sig, why}; nets = power networks.
OutModel() {
    md := {gs: [], nets: [], finds: DrillFinds(), drones: 0, safes: [], unset: CiMap(), dark: CiMap(), outside: CiMap()}
    pw := DzPower()
    for v in pw.info {
        v.i := A_Index
        md.nets.Push({v: v, free: v.burners > 0, sec: 0, use: 0})
    }
    drones := []
    for m in dz.ms
        if m.k.fly
            drones.Push(m)
    md.drones := drones.Length
    Sig(m) {                                  ; the drones it's in the circle of
        s := ""
        for i, d in drones
            if DzDist(d, m) <= d.k.reach
                s .= i "|"
        return s
    }
    have := Map(), at := Map()
    for m in dz.ms
        if m.k.name = "Small Safe" && (s := Sig(m)) != "" && !have.Has(s)
            have[s] := true, md.safes.Push(s)
    for m in dz.ms {
        drill := IndexOf(OUT_DRILLS, m.k.name) > 0
        if !drill && !IndexOf(OUT_KINDS, m.k.name)
            continue
        r := drill ? "" : DzRecipe(m)
        if !drill && !IsObject(r) {
            md.unset[m.k.short] := md.unset.Get(m.k.short, 0) + 1
            continue
        }
        net := pw.fed.Has(ObjPtr(m)) ? pw.fed[ObjPtr(m)].i : 0, sig_ := Sig(m)
        if m.k.must && !net
            md.dark[m.k.short] := md.dark.Get(m.k.short, 0) + 1
        if drones.Length && sig_ = ""
            md.outside[m.k.short] := md.outside.Get(m.k.short, 0) + 1
        key := m.k.name "/" (drill ? "" : r.id) "/" net "/" sig_
        if at.Has(key)
            at[key].n += 1
        else {
            at[key] := {kind: m.k.name, short: m.k.short, k: m.k, r: r, n: 1, net: net, sig: sig_}
            md.gs.Push(at[key])
        }
    }
    return md
}

; Can an item get from one to the other? Both in one drone's circle, or with a Safe in
; between. ("*" = anywhere; without drones you carry it.)
OutReach(md, a, b) {
    Share(x, y) {
        for i in StrSplit(RTrim(x, "|"), "|")
            if i != "" && InStr("|" y, "|" i "|")
                return true
        return false
    }
    if !md.drones || a = "*" || b = "*" || Share(a, b)
        return true
    for s in md.safes
        if Share(a, s) && Share(s, b)
            return true
    return false
}

; Can you feed it from a Safe?
OutFed(md, sig) {
    if !md.drones || sig = "*"
        return true
    for s in md.safes
        if OutReach({drones: 1, safes: []}, s, sig)
            return true
    return false
}

; ---------------------------------------------------------------- the calculation

; Everything turned up together, a 40th of full speed at a time, until what a machine needs
; runs out; what's left over then goes to whoever can still use it. Gives each group's jobs
; an hour (x, of cap) and what holds it back, and per item {made, used, left}.
OutSolve(md, full) {
    static STEPS := 40
    src := [], by := CiMap(), jobs := [], nets := [], res := {gs: [], items: CiMap(), bring: CiMap(), nets: nets}
    Source(item, made, sig) {
        s := {item: item, left: made, made: made, sig: sig, req: 0, old: 0, f: 1}
        src.Push(s)
        if !by.Has(item)
            by[item] := []
        by[item].Push(s)
        return s
    }
    for t in md.nets
        nets.Push({free: t.free, left: 0, use: 0, req: 0, f: 1, most: 0})
    for g in md.gs {
        o := {g: g, x: 0, cap: 0, ins: [], en: 0, to: "", why: "", act: false}
        res.gs.Push(o)
        if IndexOf(OUT_DRILLS, g.kind) {
            o.cap := o.x := g.n * 3600 / OUT_SEC[g.kind]
            for item, p in md.finds[g.kind]
                Source(item, o.cap * p / 100, g.sig)
            if g.net
                nets[g.net].use += g.n * g.k.use * 3600, nets[g.net].most += g.n * g.k.use
            continue
        }
        o.to := Source(g.r.item, 0, g.sig)
        if g.k.must && !g.net {
            o.why := "no power"
            continue
        }
        o.cap := g.n * 3600 / Max(1, g.r.sec), o.act := true
        for i in g.r.ings
            o.ins.Push({name: i.name, n: i.n, srcs: [], safe: false, a: 0})
        if g.net
            o.en := g.r.en, nets[g.net].most += o.cap * o.en / 3600
        else
            o.ins.Push({name: "Coal", n: 0.5, srcs: [], safe: false, a: 0, fuel: true})      ; 1 Coal = 2 jobs
        jobs.Push(o)
    }
    for i, t in nets
        t.left := t.free ? 0 : OutPower(md.nets[i].v, t.most) * 3600 - t.use, t.left := Max(0, t.left)
    for o in jobs
        for q in o.ins {
            for s in by.Get(q.name, [])
                if OutReach(md, s.sig, o.g.sig)
                    q.srcs.Push(s)
            q.safe := full && (craft.raw.Has(q.name) || !q.srcs.Length) && OutFed(md, o.g.sig)
        }
    loop STEPS + 80 {
        fine := A_Index > STEPS, moved := 0
        for s in src
            s.req := 0, s.old := s.left
        for t in nets
            t.req := 0
        for o in jobs {                       ; who wants how much of what there is
            o.w := fine ? o.cap - o.x : Min(o.cap / STEPS, o.cap - o.x)
            if o.w <= o.cap * 1e-6 {
                o.w := 0
                continue
            }
            for q in o.ins {
                q.a := 0
                for s in q.srcs
                    q.a += s.old
                if q.a > 0
                    for s in q.srcs
                        s.req += Min(1, o.w * q.n / q.a) * s.old
            }
            if o.en
                nets[o.g.net].req += o.w * o.en
        }
        for s in src
            s.f := s.req > s.old ? s.old / s.req : 1
        for t in nets
            t.f := t.free || t.req <= t.left ? 1 : t.left / t.req
        for o in jobs {                       ; and what everyone gets
            if !o.w
                continue
            f := o.en ? nets[o.g.net].f : 1
            for q in o.ins {
                q.got := 0
                if q.a > 0
                    for s in q.srcs
                        q.got += Min(1, o.w * q.n / q.a) * s.old * s.f
                if !q.safe
                    f := Min(f, q.got / (o.w * q.n))
            }
            if f <= 1e-9
                continue
            x := o.w * f
            for q in o.ins {
                take := Min(q.got, x * q.n)
                if take > 0
                    for s in q.srcs
                        s.left := Max(0, s.left - take * Min(1, o.w * q.n / q.a) * s.old * s.f / q.got)
                if q.safe && x * q.n > take
                    res.bring[q.name] := res.bring.Get(q.name, 0) + x * q.n - take
            }
            if o.en
                nets[o.g.net].use += x * o.en, nets[o.g.net].left := Max(0, nets[o.g.net].left - x * o.en)
            o.x += x, o.to.left += x * o.g.r.n, o.to.made += x * o.g.r.n, moved := Max(moved, x / o.cap)
        }
        if fine && moved < 1e-4
            break
    }
    for o in jobs                             ; what holds each one back
        if o.x < o.cap * 0.985 {
            none := "", short := ""
            for q in o.ins {
                a := 0
                for s in q.srcs
                    a += s.left
                t := q.HasProp("fuel") ? "Coal to burn" : q.name
                if !q.safe && !q.srcs.Length
                    none .= (none = "" ? "" : ", ") t
                else if !q.safe && a < Max(0.02, (o.cap - o.x) * q.n * 0.02)
                    short .= (short = "" ? "" : ", ") t
            }
            t := o.en ? nets[o.g.net] : ""
            o.why := none != "" ? "nothing brings " none : short != "" ? "not enough " short
                   : IsObject(t) && !t.free && t.left < t.most * 36 ? "not enough power" : "its ingredients"
        }
    for s in src {
        if !res.items.Has(s.item)
            res.items[s.item] := {made: 0, left: 0}
        res.items[s.item].made += s.made, res.items[s.item].left += s.left
    }
    return res
}

; The energy a second a network gives over a day and a night, when `most` is all it could
; use: solar only by day, a battery saves what's over (as far as it holds).
OutPower(v, most) {
    if v.burners
        return most
    day := Min(most, v.day), saved := v.store ? Min(v.store, (v.day - day) * out.day) : 0
    night := Min(most, v.night + saved / out.night)
    return (day * out.day + night * out.night) / (out.day + out.night)
}

; What the base is there for: made here, and nothing here uses it up.
OutEnds(md) {
    used := CiMap(), ends := [], seen := CiMap()
    for g in md.gs
        if IsObject(g.r)
            for i in g.r.ings
                used[i.name] := true
    for g in md.gs
        if IsObject(g.r) && !used.Has(g.r.item) && !seen.Has(g.r.item)
            seen[g.r.item] := true, ends.Push(g.r.item)
    return ends
}

; What one more of each thing would bring: [{what, afk, full}], the best first. One more of
; what isn't busy anyway brings nothing (it would only take a bigger share from others).
OutMore(md, target, afk, full) {
    list := [], seen := CiMap()
    Was(res) => res.items.Has(target) ? res.items[target].made : 0
    a0 := Was(afk), f0 := Was(full)
    Busy(res, key) {
        x := 0, cap := 0
        for o in res.gs
            if o.g.kind "/" (IsObject(o.g.r) ? o.g.r.id : "") = key
                x += o.x, cap += o.cap
        return x >= cap * 0.97
    }
    Try_(what, kind, key := "") {
        a := key = "" || Busy(afk, key) ? Was(OutSolve(md, false)) - a0 : 0
        f := key = "" || Busy(full, key) ? Was(OutSolve(md, true)) - f0 : 0
        if a > Max(0.05, a0 * 0.02) || f > Max(0.05, f0 * 0.02)
            list.Push({what: what, afk: Max(0, a), full: Max(0, f), limit: kind != "" && DzMax(DZ_KIND[kind]) && DzCount(kind) >= DzMax(DZ_KIND[kind])})
    }
    for g in md.gs.Clone() {
        key := g.kind "/" (IsObject(g.r) ? g.r.id : "")
        if seen.Has(key) || (g.k.must && !g.net)
            continue
        seen[key] := true, best := g
        for o in md.gs                        ; (where most of them stand)
            if o.kind "/" (IsObject(o.r) ? o.r.id : "") = key && o.n > best.n
                best := o
        best.n += 1
        Try_(g.kind (IsObject(g.r) ? ": " g.r.item : ""), g.kind, key)
        best.n -= 1
    }
    for kind in OUT_DRILLS
        if !seen.Has(kind "/") {
            md.gs.Push({kind: kind, short: DZ_KIND[kind].short, k: DZ_KIND[kind], r: "", n: 1, net: 0, sig: "*"})
            Try_(kind, kind)
            md.gs.Pop()
        }
    for t in md.nets
        if !t.free && t.v.on {
            t.v.day += DZ_KIND["Solar Panel"].make
            Try_("Solar Panel (power " t.v.no ")", "Solar Panel")
            t.v.day -= DZ_KIND["Solar Panel"].make
            t.v.burners += 1, t.free := true
            Try_("Fragment Burner (power " t.v.no ")", "Fragment Burner")
            t.v.burners -= 1, t.free := false
        }
    return OutSort(list, (o) => o.afk * 1000 + o.full)
}

; A list by a number, the highest first (equal ones stay in their order).
OutSort(list, key) {
    s := ""
    for i, o in list
        s .= Format("{:020.4f}|{:06}`n", key(o), 999999 - i)
    sorted := []
    for line in StrSplit(Sort(RTrim(s, "`n"), "R"), "`n")
        if line != ""
            sorted.Push(list[999999 - Integer(StrSplit(line, "|")[2])])
    return sorted
}

; What `rate` of an item an hour takes, machine by machine: {mach: [{kind, item, need}],
; raw: item -> an hour, power: E/s}. With the recipes the layout uses where it has them.
OutNeeds(md, item, rate) {
    mine := CiMap(), mach := CiMap(), raw := CiMap(), o := {power: 0}
    for g in md.gs
        if IsObject(g.r)
            mine[g.r.item] := g
    Walk(item, rate, depth) {
        g := mine.Get(item, ""), r := IsObject(g) ? g.r : CraftRecipe(item)
        if !IsObject(r) || depth > 30 {
            raw[item] := raw.Get(item, 0) + rate
            return
        }
        jobs := rate / r.n, key := r.mach "|" item
        mach[key] := mach.Get(key, 0) + jobs * r.sec / 3600
        if r.mach = "Furnace" || (r.mach = "Crusher" && !(IsObject(g) ? g.net : craft.cables))
            raw["Coal"] := raw.Get("Coal", 0) + jobs / 2
        else
            o.power += jobs * r.en / 3600
        for i in r.ings
            Walk(i.name, i.n * jobs, depth + 1)
    }
    Walk(item, rate, 0)
    o.mach := [], o.raw := raw
    for kind in CRAFT_LINE
        for key, n in mach
            if (c := StrSplit(key, "|"))[1] = kind
                o.mach.Push({kind: kind, item: c[2], need: n})
    return o
}

; The drills that dig these amounts an hour: kind -> how many (a fraction), and what no
; drill digs. What both dig goes to the Advanced Drills, if there have to be any.
OutDrills(finds, raw, advToo := false) {
    need := Map("Mine Drill", 0, "Advanced Drill", 0), rest := CiMap(), both := []
    Rate(kind, item) => finds[kind].Get(item, 0) / 100 * 3600 / OUT_SEC[kind]
    for item, n in raw {
        a := Rate("Mine Drill", item), b := Rate("Advanced Drill", item)
        if !a && !b
            rest[item] := n
        else if !b
            need["Mine Drill"] := Max(need["Mine Drill"], n / a)
        else if !a
            need["Advanced Drill"] := Max(need["Advanced Drill"], n / b)
        else
            both.Push({item: item, n: n})
    }
    for o in both {
        a := Rate("Mine Drill", o.item), b := Rate("Advanced Drill", o.item)
        left := o.n - need["Mine Drill"] * a - need["Advanced Drill"] * b
        if left > 0 {
            kind := (advToo || need["Advanced Drill"]) && b >= a ? "Advanced Drill" : "Mine Drill"
            need[kind] += left / Rate(kind, o.item)
        }
    }
    return {need: need, rest: rest}
}

; ---------------------------------------------------------------- the tab

OutBuild(g, L) {
    out.title := CraftHead(L, 20, 62, 540, "")
    CraftCols(L, 20, 82, [["An hour", 196], ["AFK", 76], ["left over", 76], ["Safes full", 76], ["left over", 80]])
    out.lvItems := CraftList(L, 20, 100, 540, 252, [196, 76, 76, 76, 94])
    CraftHead(L, 20, 366, 540, "TO KEEP THE SAFES FULL, BRING AN HOUR")
    out.lvBring := CraftList(L, 20, 386, 540, 160, [196, 76, 246])
    CraftHead(L, 20, 560, 540, "POWER, AND WHAT'S LEFT OUT")
    out.notes := CraftBox(L, 20, 580, 540, 148)

    CraftHead(L, 580, 62, 560, "HOW BUSY EVERY MACHINE IS")
    CraftCols(L, 580, 82, [["Machine", 206], ["AFK", 52], ["Safes full", 62], ["Held back by (AFK)", 220]])
    out.lvBusy := CraftList(L, 580, 100, 560, 252, [206, 52, 62, 218])
    CraftHead(L, 580, 366, 190, "WHAT ONE MORE WOULD ADD")
    out.pick := g.Add("DropDownList", "x780 y360 w360 r16")
    out.pick.OnEvent("Change", (*) => (out.target := out.pick.Text, OutShow()))
    L.Push(out.pick)
    out.lvMore := CraftList(L, 580, 386, 560, 160, [290, 110, 138])
    CraftHead(L, 580, 560, 62, "TO MAKE")
    L.Push(g.Add("Text", "x642 y554 w64 h24 Background" TH.field))
    out.edit := g.Add("Edit", "x648 y557 w52 r1 -E0x200 Number Center Limit5 Background" TH.field " c" TH.text, out.rate)
    out.edit.OnEvent("Change", (*) => SetTimer(OutRate, -400))
    L.Push(out.edit)
    out.needHead := CraftHead(L, 716, 560, 424, "")
    out.lvNeed := CraftList(L, 580, 580, 560, 148, [290, 110, 138])
    out.help := g.Add("Text", "x20 y738 w1120 h38 Background" TH.bg, "For the layout drawn under Machine layout, with every machine running the recipe picked there. AFK: only what your drills dig. Safes full: you bring what's short.`n"
        . "On average, with drills and burners never out of Fragmentums. When two machines want the same thing, each gets a fair share.")
    out.help.SetFont("s9 c" TH.dim)
    L.Push(out.help)
}

OutLoad() {
    v := IniRead(CRAFT_INI, "Layout", "PerHour", "")
    out.rate := IsInteger(v) && v >= 1 && v <= 99999 ? Integer(v) : 10
}

OutRate() {
    if IsInteger(out.edit.Value) && out.edit.Value >= 1 && out.edit.Value != out.rate {
        out.rate := Integer(out.edit.Value)
        CraftIni(out.rate, "Layout", "PerHour")
        OutShow()
    }
}

; Everything in the tab as rows: {items, bring, busy, more, need, notes, ends, target}.
OutReport() {
    md := OutModel(), afk := OutSolve(md, false), full := OutSolve(md, true)
    o := {ends: OutEnds(md), items: [], bring: [], busy: [], more: [], need: [], notes: "", md: md}
    o.target := IndexOf(o.ends, out.target) ? out.target : o.ends.Length ? o.ends[1] : ""
    made := CiMap()
    for g in md.gs
        if IsObject(g.r)
            made[g.r.item] := true
    for pass in [1, 2, 3] {                   ; end products, parts, ores
        list := []
        for item, v in full.items
            if (IndexOf(o.ends, item) ? 1 : made.Has(item) ? 2 : 3) = pass
                list.Push({name: item, a: afk.items[item], f: v, end: pass = 1})
        for v in OutSort(list, (v) => v.a.made * 1000 + v.f.made)
            o.items.Push(v)
    }
    list := []
    for item, n in full.bring
        list.Push({name: item, n: n})
    o.bring := OutSort(list, (v) => v.n)
    for i, a in afk.gs {
        f := full.gs[i], g := a.g
        o.busy.Push({name: (g.n > 1 ? g.n " x " : "") g.short (IsObject(g.r) ? ": " g.r.item : "")
            , a: a.cap ? a.x / a.cap : 0, f: f.cap ? f.x / f.cap : 0, why: a.why})
    }
    if o.target != "" {
        o.more := OutMore(md, o.target, afk, full)
        n := OutNeeds(md, o.target, out.rate), have := CiMap()
        for g in md.gs
            if IsObject(g.r)
                have[g.kind "|" g.r.item] := have.Get(g.kind "|" g.r.item, 0) + g.n
        Row(name, need, has) {
            c := Ceil(need - 0.01), o.need.Push({name: name, need: PerHour(need), has: has >= c ? "have " has : "have " has ", add " (c - has)})
        }
        for v in n.mach
            Row(v.kind ": " v.item, v.need, have.Get(v.kind "|" v.item, 0))
        d := OutDrills(md.finds, n.raw, DzCount("Advanced Drill") > 0)
        for kind in OUT_DRILLS
            if d.need[kind]
                Row(kind, d.need[kind], DzCount(kind))
        for item, v in d.rest
            o.need.Push({name: "Bring: " item, need: PerHour(v) "/h", has: ""})
        if n.power
            o.need.Push({name: "Power for those machines", need: PerHour(n.power) " E/s", has: ""})
    }
    t := []
    for i, v in md.nets {
        a := afk.nets[i], f := full.nets[i], v := v.v
        if !a.most
            continue
        s := "Power " v.no ": uses " PerHour(a.use / 3600) " E/s AFK, " PerHour(f.use / 3600) " with the Safes full, " PerHour(a.most) " when everything runs. "
        if v.burners
            s .= v.burners " burner" (v.burners > 1 ? "s" : "") ": " FmtInt(Round(a.use)) " energy an hour to burn AFK (their speed isn't known: taken as enough)."
        else
            s .= "It gives " PerHour(v.day) " E/s by day, " PerHour(v.night) " at night" (v.store ? ", and the battery saves " FmtInt(v.store) : "") ": "
               . PerHour(OutPower(v, a.most)) " on average (" out.day " s of day, " out.night " s of night)."
        t.Push(s)
    }
    Names(list) {
        s := ""
        for name, n in list
            s .= (s = "" ? "" : ", ") (n > 1 ? n " x " : "") name
        return s
    }
    if md.unset.Count
        t.Push("Not counted, nothing picked under 'Makes': " Names(md.unset))
    if md.dark.Count
        t.Push("No power, so they stand still: " Names(md.dark))
    if md.outside.Count
        t.Push("Outside every drone's circle, so nothing gets there: " Names(md.outside))
    if !md.drones && md.gs.Length
        t.Push("No Carrier Drone: this counts on you carrying everything in time.")
    for s in t
        o.notes .= (A_Index > 1 ? "`r`n`r`n" : "") s
    if o.notes = ""
        o.notes := md.gs.Length ? "Nothing here needs power." : "No drills or machines that make something in this layout yet. Place some under Machine layout and pick what each one makes."
    return o
}

OutShow() {
    if !IsObject(craft.win) || craft.tab != "output"
        return
    o := OutReport()
    Pct(v) => Round(v * 100) "%"
    SetText(out.title, "WHAT '" StrUpper(dz.name) "' MAKES AN HOUR")
    CraftFill(out.lvItems, o.items, 1, (v) => [(v.end ? Chr(0x2605) " " : "") v.name, PerHour(v.a.made), PerHour(v.a.left), PerHour(v.f.made), PerHour(v.f.left)])
    CraftFill(out.lvBring, o.bring, 1, (v) => [v.name, PerHour(v.n), WhereFrom(v.name)])
    CraftFill(out.lvBusy, o.busy, 1, (v) => [v.name, Pct(v.a), Pct(v.f), v.why])
    out.pick.Delete(), out.pick.Add(o.ends), out.pick.Enabled := o.ends.Length > 1
    if o.target != ""
        out.pick.Choose(IndexOf(o.ends, o.target))
    CraftFill(out.lvMore, o.more.Length || o.target = "" ? o.more : [{what: "Nothing on its own: two things are short at once. See below.", afk: 0, full: 0, limit: false}], 1
        , (v) => ["+1 " v.what, v.afk ? "+" PerHour(v.afk) " AFK" : "", (v.full ? "+" PerHour(v.full) " full" : "") (v.limit ? " (limit)" : "")])
    SetText(out.needHead, o.target = "" ? "" : StrUpper(o.target) " AN HOUR YOU NEED")
    CraftFill(out.lvNeed, o.need, 1, (v) => [v.name, v.need, v.has])
    SetText(out.notes, o.notes)
}

; ---------------------------------------------------------------- self test

OutSelfTest(Say) {
    Show(what, text) {
        DzParse(text)
        o := OutReport()
        Say("output " what ":")
        for v in o.items
            if v.end || v.a.made != v.a.left || v.f.made != v.f.left
                Say("  " v.name ": AFK " PerHour(v.a.made) " (" PerHour(v.a.left) " left), full " PerHour(v.f.made) " (" PerHour(v.f.left) " left)")
        for v in o.busy
            Say("  " v.name " " Round(v.a * 100) "% / " Round(v.f * 100) "%" (v.why = "" ? "" : ", " v.why))
        for v in o.bring
            Say("  bring " PerHour(v.n) " " v.name)
        for v in o.more
            Say("  +1 " v.what ": " PerHour(v.afk) " / " PerHour(v.full) (v.limit ? " (limit)" : ""))
        for v in o.need
            Say("  need " v.name " " v.need " " v.has)
        Say("  " StrReplace(o.notes, "`r`n`r`n", "`n  "))
    }
    dz.extra := 0, out.rate := 60, out.target := "", craft.dust := 0, craft.cables := 0
    ; 4 Mine Drills find 2400 things an hour: 360 Ferrite Ore, 312 Coal. A Furnace does 720 jobs an hour.
    Show("4 drills, a furnace", "u,1;m,Mine Drill,0,0,0,;m,Mine Drill,8,0,0,;m,Mine Drill,16,0,0,;m,Mine Drill,24,0,0,;m,Furnace,0,10,0,Ferrite Ingot;m,Small Safe,10,10,0,;m,Carrier Drone,10,10,0,")
    Show("crushed first, steel and plates from the same ingots", "u,1;m,Mine Drill,0,0,0,;m,Mine Drill,8,0,0,;m,Crusher,0,10,0,Ferrite Dust;m,Furnace,10,10,0,Ferrite Ingot;m,Furnace,20,10,0,Steel Ingot;m,Crusher,30,10,0,Ferrite Plate;m,Small Safe,40,10,0,;m,Carrier Drone,20,10,0,")
    Show("two circles, a Safe in both", "u,1;m,Mine Drill,0,0,0,;m,Furnace,120,0,0,Ferrite Ingot;m,Small Safe,62,0,0,;m,Carrier Drone,10,0,0,;m,Carrier Drone,115,0,0,")
    Show("two circles, no Safe in both", "u,1;m,Mine Drill,0,0,0,;m,Furnace,160,0,0,Ferrite Ingot;m,Small Safe,0,10,0,;m,Carrier Drone,10,0,0,;m,Carrier Drone,155,0,0,")
    Show("solar power, no drills", "u,1;m,Solar Panel,0,0,0,;m,Solar Panel,8,0,0,;m,Refinery Machine,20,0,0,Titanium Ingot;m,Refinery Machine,60,60,0,Zinc Ingot;m,Energy Battery,30,0,0,;w,1,2,c;w,2,3,c;w,3,5,c")
    DzParse(""), out.target := ""
}
