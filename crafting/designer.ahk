; ================================================================ crafting: the machine layout designer
; A drawing of your base from above, in the crafting window's second tab: place
; machines, wire them with cables and water pipes, pick what each one makes, and
; see what's wrong (no power, a cable too long, over a limit, parts nothing makes).
; It's only a drawing: nothing here touches the game.
;
; Everything is in studs (4 studs = 1 block), positions too: whole studs. Machine sizes
; aren't in the Codex: they were measured on screenshots, with the feet and whatever else
; sticks out at the bottom (+-1 stud). Nearly all came out at whole blocks. Distances
; are measured from middle to middle, so one that's just within reach here may need a step
; closer. (Layouts from before 12/03 counted in blocks: DzParse turns them into studs.)
;
; Carrier Drones take no room: a marker anywhere, also on a machine, with the circle
; they work in. An item only moves when one drone's circle holds both ends (user, 12/03).

DZ_BLOCK := 4                  ; studs in a block: the grid's brighter lines
DZ_WIRE := 60                  ; studs a cable or a pipe reaches
DZ_DRONE := 70                 ; studs a Carrier Drone reaches: measured on a photo (about +-5)
DZ_CARRY := ["Furnace", "Crusher", "Refinery Machine", "Metallurgic Infuser", "Mine Drill", "Advanced Drill", "Fragment Burner", "Fragmentum Purifier"]   ; have IN / OUT

; Every machine that can be placed. c = has cable ports, w = has water ports,
; use = energy a second, must = can't run without it, air = an Energy Dispenser
; can power it without a cable, make = energy a second it gives ("?" = not in the
; Codex), reach = a ring drawn around it (studs), max = how many you can place without any
; skills (0 = not known; DzMax adds yours, solo = nothing adds to it), shop = bought, not crafted, fly = takes no room (a drone), size = [wide, deep] in studs.
DZ_KINDS := []
DZ_KIND := CiMap()
DzKind(name, short, color, o := {}) {
    k := {name: name, short: short, color: color, c: 0, w: 0, use: 0, must: 0, air: 0, make: 0, reach: 0, max: 0, solo: 0, shop: 0, fly: 0, size: [8, 8]}
    for p, v in o.OwnProps()
        k.%p% := v
    DZ_KINDS.Push(k), DZ_KIND[name] := k
}
DzKind("Crafting Station", "Crafting", 0x2E7D57, {reach: 30, max: 1, shop: 1, size: [8, 4]})
DzKind("Furnace", "Furnace", 0xC2631F, {max: 3, size: [6, 6]})
DzKind("Crusher", "Crusher", 0x7A7166, {c: 1, use: 7.5, max: 3, size: [8, 8]})            ; 30 a job of 4 s; or fuel
DzKind("Refinery Machine", "Refinery", 0x2F66B5, {c: 1, use: 50 / 6, must: 1, air: 1, size: [8, 12]})
DzKind("Metallurgic Infuser", "Infuser", 0x7A42BD, {c: 1, use: 10, must: 1, air: 1, size: [16, 12]})
DzKind("Turret Workbench", "Turrets", 0x2E7D57, {reach: 30, max: 1, size: [8, 4]})
DzKind("Weaponsmithing Workbench", "Weapons", 0x2E7D57, {reach: 30, max: 1, size: [8, 4]})
DzKind("Attachment Station", "Attachments", 0x2E7D57, {reach: 30, max: 1, size: [8, 8]})
DzKind("Small Safe", "Safe", 0x8A7A33, {max: 3, size: [4, 4]})
DzKind("Carrier Drone", "Drone", 0x3E8C9C, {fly: 1, max: 3, reach: DZ_DRONE})
DzKind("Beacon", "Beacon", 0xA9B4C0, {reach: 250, max: 1, solo: 1, shop: 1, size: [20, 20]})      ; reach: its territory, a circle
DzKind("Mine Drill", "Drill", 0x6B5138, {max: 3, size: [8, 8]})
DzKind("Advanced Drill", "Adv. Drill", 0x84603A, {c: 1, use: 8, air: 1, max: 2, size: [20, 20]})   ; or it burns Fragmentums
DzKind("Fragment Burner", "Burner", 0xB23B53, {c: 1, make: "?", shop: 1, size: [12, 12]})
DzKind("Solar Panel", "Solar", 0x2C4A86, {c: 1, make: 3, max: 6, size: [8, 8]})
DzKind("Energy Battery", "Battery", 0xA88A1E, {c: 1, max: 4, shop: 1, size: [8, 8]})
DzKind("Advanced Energy Battery", "Adv. Battery", 0xC4A323, {c: 1, max: 2})
DzKind("Energy Dispenser", "Dispenser", 0x3C9AA8, {c: 1, reach: 60, max: 3, shop: 1, size: [12, 12]})
DzKind("Advanced Energy Dispenser", "Adv. Dispenser", 0x48B4C4, {c: 1, reach: 110, max: 2, size: [12, 12]})
DzKind("Fragmentum Purifier", "Purifier", 0x9C4F94, {size: [16, 16]})
DzKind("Fragment Fuser Furnace", "Fuser", 0xA3476A, {size: [16, 16]})
DzKind("Recycler", "Recycler", 0x5F7A3A, {c: 1, must: 1, air: 1, size: [12, 16]})
DzKind("Water Pump", "Pump", 0x2B6F9E, {c: 1, w: 1, use: 3, must: 1, air: 1, size: [20, 12]})
DzKind("Water Tank", "Tank", 0x35808F, {w: 1, size: [12, 12]})
DzKind("Compact Fission Reactor", "Reactor", 0x5C8F2E, {w: 1, size: [20, 20]})
DzKind("Steam Turbine", "Turbine", 0x7D8794, {c: 1, w: 1, make: 400, size: [20, 20]})

; ms = machines {k, x, y, rot, item} (x, y = the top-left corner), ws = wires
; {a, b, t} (t = "c" cable / "p" pipe). tool = select / place / c / p.
; vx, vy = the stud at the top-left corner of the view, cell = pixels a stud (a fraction).
dz := {ms: [], ws: [], name: "", tool: "select", kind: "", from: "", sel: "", selW: "", drag: "", undo: []
     , vx: -2, vy: -2, cell: 0, hover: "", pic: "", w: 0, h: 0, fitted: false, extra: 0}

; ---------------------------------------------------------------- the drawing as data

DzCount(kind) {
    n := 0
    for m in dz.ms
        n += m.k.name = kind
    return n
}

; How many you can place. Skills and passes raise every machine's limit by the same number
; (dz.extra, set in the tab): the user's list on 12/03 had all known limits 15 higher.
DzMax(k) => k.max ? k.max + (k.solo ? 0 : dz.extra) : 0

DzKindSize(name) => (k := DZ_KIND[name], k.fly ? {w: 4, h: 4} : {w: k.size[1], h: k.size[2]})

DzSize(m) {
    s := DzKindSize(m.k.name)
    return m.rot ? {w: s.h, h: s.w} : s
}

DzMid(m) => (s := DzSize(m), {x: m.x + s.w / 2, y: m.y + s.h / 2})

; Middle to middle, in studs.
DzDist(a, b) => (p := DzMid(a), q := DzMid(b), Sqrt((p.x - q.x) ** 2 + (p.y - q.y) ** 2))

; "u,1;m,Furnace,0,8,0,Steel Ingot;w,1,2,c" (wires: the machines' places in the list;
; u,1 = in studs, without it in blocks, as before)
DzText() {
    s := ""
    for m in dz.ms
        s .= ";m," m.k.name "," m.x "," m.y "," m.rot "," m.item
    for w in dz.ws
        s .= ";w," DzIndex(w.a) "," DzIndex(w.b) "," w.t
    return s = "" ? "" : "u,1" s
}

DzIndex(m) {
    for i, o in dz.ms
        if o == m
            return i
    return 0
}

DzParse(s) {
    dz.ms := [], dz.ws := [], dz.sel := "", dz.selW := "", dz.from := "", dz.drag := ""
    unit := InStr(s, "u,1") = 1 ? 1 : DZ_BLOCK
    at := []                                  ; (a machine it doesn't know keeps its number, so the wires stay right)
    for part in StrSplit(s, ";") {
        c := StrSplit(part, ",")
        if c.Length >= 6 && c[1] = "m" {
            ok := DZ_KIND.Has(c[2]) && IsInteger(c[3]) && IsInteger(c[4])
            m := ok ? {k: DZ_KIND[c[2]], x: Integer(c[3]) * unit, y: Integer(c[4]) * unit, rot: c[5] = 1 ? 1 : 0, item: c[6]} : ""
            at.Push(m)
            if ok
                dz.ms.Push(m)
        } else if c.Length >= 4 && c[1] = "w" && IsInteger(c[2]) && IsInteger(c[3]) {
            a := Integer(c[2]), b := Integer(c[3])
            if a >= 1 && b >= 1 && a <= at.Length && b <= at.Length && IsObject(at[a]) && IsObject(at[b]) && a != b
                dz.ws.Push({a: at[a], b: at[b], t: c[4] = "p" ? "p" : "c"})
        }
    }
}

DzLoad() {
    v := IniRead(CRAFT_INI, "Layout", "ExtraLimit", "")
    dz.extra := IsInteger(v) ? Max(0, Min(99, Integer(v))) : 0
    dz.name := IniRead(CRAFT_INI, "Layout", "Current", "")
    if dz.name = ""
        dz.name := "My base"
    DzParse(IniRead(CRAFT_INI, "Layouts", dz.name, ""))
    dz.undo := []
}

DzSave() {
    CraftIni(dz.name, "Layout", "Current")
    CraftIni(DzText(), "Layouts", dz.name)
}

DzRemember() {
    dz.undo.Push(DzText())
    if dz.undo.Length > 60
        dz.undo.RemoveAt(1)
}

DzUndo(*) {
    if !dz.undo.Length
        return
    DzParse(dz.undo.Pop())
    DzChanged()
}

DzChanged() {
    DzSave()
    DzRefresh()
    CraftOptsShow()
}

DzAdd(kind, x, y, item := "") {
    m := {k: DZ_KIND[kind], x: x, y: y, rot: 0, item: item}
    dz.ms.Push(m)
    return m
}

DzDelete(m) {
    i := dz.ws.Length
    while i {
        if dz.ws[i].a == m || dz.ws[i].b == m
            dz.ws.RemoveAt(i)
        i--
    }
    if i := DzIndex(m)
        dz.ms.RemoveAt(i)
    dz.sel := "", dz.selW := "", dz.from := ""
}

; A wire between two machines, or away with the one that's there. "" = done,
; otherwise why not.
DzWire(a, b, t) {
    for m in [a, b]
        if !(t = "c" ? m.k.c : m.k.w)
            return m.k.name " has no " (t = "c" ? "cable" : "water") " ports"
    for i, w in dz.ws
        if w.t = t && ((w.a == a && w.b == b) || (w.a == b && w.b == a)) {
            dz.ws.RemoveAt(i)
            return ""
        }
    dz.ws.Push({a: a, b: b, t: t})
    return ""
}

; Machines joined by wires of one kind: a list of groups, each a list of machines.
DzNets(t) {
    nets := [], done := Map()
    for m in dz.ms {
        if !(t = "c" ? m.k.c : m.k.w) || done.Has(ObjPtr(m))
            continue
        net := [m], done[ObjPtr(m)] := true, i := 1
        while i <= net.Length {
            for w in dz.ws
                if w.t = t && (w.a == net[i] || w.b == net[i]) {
                    o := w.a == net[i] ? w.b : w.a
                    if !done.Has(ObjPtr(o))
                        done[ObjPtr(o)] := true, net.Push(o)
                }
            i++
        }
        nets.Push(net)
    }
    return nets
}

; What a machine makes, as a recipe ("" = nothing picked).
DzRecipe(m) {
    if m.item = "" || !craft.by.Has(m.item)
        return ""
    for r in craft.by[m.item]                 ; (with several ways, e.g. ore or dust: the one another machine here makes the parts for)
        if r.mach = m.k.name && craft.by[m.item].Length > 1 {
            all := true
            for g in r.ings {
                made := false
                for a in dz.ms
                    made := made || a.item = g.name && !(a == m)
                all := all && made
            }
            if all
                return r
        }
    r := CraftRecipe(m.item)                  ; (the planner's pick, if this machine can do it)
    if IsObject(r) && r.mach = m.k.name
        return r
    for r in craft.by[m.item]
        if r.mach = m.k.name
            return r
    return ""
}

; Can this kind of machine make the item?
DzCan(kind, item) {
    if craft.by.Has(item)
        for r in craft.by[item]
            if r.mach = kind
                return true
    return false
}

; Who hands what to whom: [{a, b, item}] for every ingredient another machine makes.
DzFlows() {
    flows := []
    for b in dz.ms
        if IsObject(r := DzRecipe(b))
            for g in r.ings
                for a in dz.ms
                    if !(a == b) && a.item != "" && a.item = g.name
                        flows.Push({a: a, b: b, item: g.name})
    return flows
}

; Is there a drone whose circle holds all of these?
DzCarried(ms*) {
    for d in dz.ms {
        if !d.k.fly
            continue
        all := true
        for m in ms
            all := all && DzDist(d, m) <= d.k.reach
        if all
            return true
    }
    return false
}

; The cable networks with what they give and use: {info: [{net, day, night, burners, store, use,
; loads, on}], fed: machine (ObjPtr) -> its network}. Bad(text) gets what's wrong with the pipes.
DzPower(Bad := "") {
    if Bad = ""
        Bad := (t) => 0
    nets := DzNets("c"), info := [], fed := Map()
    reactor := Map()                          ; turbines on a water network with a reactor
    for net in DzNets("p") {
        n := Map("Compact Fission Reactor", 0, "Steam Turbine", 0, "Water Pump", 0, "Water Tank", 0)
        for m in net
            n[m.k.name] += 1
        rs := n["Compact Fission Reactor"]
        if rs {
            if !n["Water Pump"]
                Bad(n["Water Tank"] ? "Reactor: a tank but no pump. When the tank is empty it melts down." : "Reactor: no water on its pipes. It will melt down.")
            else if n["Water Pump"] * 6 < rs * 4
                Bad("Reactors need " rs * 4 " water/s, the pumps give " n["Water Pump"] * 6)
            if !n["Steam Turbine"]
                Bad("Reactor: no Steam Turbine on its pipes, so it makes no energy")
        }
        for m in net
            if m.k.name = "Steam Turbine" {
                if rs
                    reactor[ObjPtr(m)] := true
                else
                    Bad("Steam Turbine: not piped to a reactor")
            }
    }
    for net in nets {
        v := {net: net, day: 0, night: 0, burners: 0, store: 0, use: 0, loads: 0}
        for m in net {
            if m.k.name = "Fragment Burner"
                v.burners += 1
            else if m.k.name = "Solar Panel"
                v.day += m.k.make
            else if m.k.name = "Steam Turbine" && reactor.Has(ObjPtr(m))
                v.day += m.k.make, v.night += m.k.make
            v.store += m.k.name = "Energy Battery" ? 2500 : m.k.name = "Advanced Energy Battery" ? 10000 : 0
        }
        v.on := v.burners || v.day
        info.Push(v)
        for m in net
            if v.on && m.k.use
                v.use += m.k.use, v.loads += 1, fed[ObjPtr(m)] := v
            else if v.on
                fed[ObjPtr(m)] := v
    }
    for v in info                             ; dispensers that are charged power what's near them
        for d in v.net
            if v.on && InStr(d.k.name, "Dispenser")
                for m in dz.ms
                    if m.k.air && !fed.Has(ObjPtr(m)) && DzDist(d, m) <= d.k.reach
                        v.use += m.k.use, v.loads += 1, fed[ObjPtr(m)] := v
    no := 0
    for v in info                             ; (their number, as everything shows it)
        v.no := v.on ? ++no : 0
    return {info: info, fed: fed}
}

; What's right and wrong with the drawing: [{bad, text}], and the machines without
; power (by ObjPtr) for the drawing.
DzCheck() {
    out := [], dark := Map()
    Bad(t) => out.Push({bad: 1, text: t})
    Ok(t) => out.Push({bad: 0, text: t})
    E(v) => RegExReplace(Format("{:.1f}", v), "\.0$")
    if !dz.ms.Length
        return {list: [{bad: 0, text: "Nothing placed yet. Pick a machine on the left, then click on the grid."}], dark: dark}
    ; ---- power
    pw := DzPower(Bad), info := pw.info, fed := pw.fed
    none := CiMap()
    for m in dz.ms
        if m.k.must && !fed.Has(ObjPtr(m))
            dark[ObjPtr(m)] := true, none[m.k.name] := none.Get(m.k.name, 0) + 1
    for name, n in none
        Bad(name (n > 1 ? " x" n : "") ": no power. Wire it to a burner, solar panel or turbine, or put a charged dispenser near it.")
    for v in info {
        if !v.on {
            if v.store && v.net.Length > 1
                Bad("A battery with nothing that fills it: add a burner or solar panel")
            continue
        }
        src := (v.burners ? v.burners " burner" (v.burners > 1 ? "s" : "") : "") (v.burners && v.day ? " + " : "")
             . (v.day ? E(v.day) " E/s" (v.night < v.day ? " by day" (v.night ? ", " E(v.night) " at night" : "") : "") : "")
        t := "Power " v.no ": " src ", " (v.use ? "needs up to " E(v.use) " E/s" : "nothing uses it yet")
        if v.use && !v.burners && v.day < v.use
            Bad(t ". Short by " E(v.use - v.day) ": the machines will run slower.")
        else if v.use && !v.burners && v.night < v.use
            Bad(t (v.store ? ". At night only what the battery saved (" FmtInt(v.store) " at most)." : ". Nothing at night: add a battery or a burner."))
        else
            Ok(t (v.burners && v.use && v.day < v.use ? " (a burner's output isn't in the Codex)" : ""))
    }
    ; ---- wires and limits
    for w in dz.ws
        if (d := DzDist(w.a, w.b)) > DZ_WIRE
            Bad((w.t = "c" ? "Cable " : "Pipe ") w.a.k.short " - " w.b.k.short ": " Round(d) " studs, " DZ_WIRE " is the most")
    for k in DZ_KINDS
        if k.max && (n := DzCount(k.name)) > DzMax(k)
            Bad(k.name ": " n " placed, you can place " DzMax(k))
    if DzCount("Beacon") {
        n := 0
        for m in dz.ms {
            in_ := m.k.name = "Beacon" || m.k.fly
            for b in dz.ms
                in_ := in_ || b.k.name = "Beacon" && DzDist(b, m) <= b.k.reach
            n += !in_
        }
        if n
            Bad(n " machine" (n > 1 ? "s" : "") " outside your Beacon's territory: not in its schematic")
    }
    over := 0
    for i, a in dz.ms
        for j, b in dz.ms
            if j > i && !a.k.fly && !b.k.fly && DzOverlap(a, b)
                over++
    if over
        Bad(over " pair" (over > 1 ? "s" : "") " of machines on top of each other")
    ; ---- the line
    process := DzCount("Furnace") + DzCount("Crusher") + DzCount("Refinery Machine") + DzCount("Metallurgic Infuser")
    if process > 1 && !DzCount("Carrier Drone")
        Bad("No Carrier Drone: you carry everything between the machines yourself")
    else if DzCount("Carrier Drone") {
        if !DzCount("Small Safe")
            Bad("No Safe: the drone takes what no machine asks for to a Safe, and fetches from there")
        out_ := CiMap(), noSafe := CiMap()
        for m in dz.ms {
            if !IndexOf(DZ_CARRY, m.k.name)
                continue
            if !DzCarried(m) {
                out_[m.k.short] := out_.Get(m.k.short, 0) + 1
                continue
            }
            safe := !DzCount("Small Safe")    ; (said above)
            for s in dz.ms
                safe := safe || s.k.name = "Small Safe" && DzCarried(m, s)
            if !safe
                noSafe[m.k.short] := noSafe.Get(m.k.short, 0) + 1
        }
        Names(list) {
            t := ""
            for name, n in list
                t .= (t = "" ? "" : ", ") (n > 1 ? n " x " : "") name
            return t
        }
        if out_.Count
            Bad("Outside every drone's circle: " Names(out_))
        if noSafe.Count
            Bad("No Safe in the same drone's circle: " Names(noSafe))
        parts := CiMap()                      ; a part is fine as soon as one of its makers shares a drone with the taker
        for f in DzFlows() {
            key := DzIndex(f.b) "|" f.item
            if !parts.Has(key)
                parts[key] := {f: f, ok: false}
            parts[key].ok := parts[key].ok || DzCarried(f.a, f.b)
        }
        for key, v in parts
            if !v.ok && DzCarried(v.f.a) && DzCarried(v.f.b)
                Bad(v.f.item ": no drone reaches both the " v.f.a.k.short " and the " v.f.b.k.short)
        idle := 0
        for d in dz.ms
            if d.k.fly {
                n := 0
                for m in dz.ms
                    n += IndexOf(DZ_CARRY, m.k.name) && DzDist(d, m) <= d.k.reach
                idle += !n
            }
        if idle
            Ok(idle = 1 ? "A drone has no machine in its circle" : idle " drones have no machine in their circle")
    }
    for m in dz.ms
        if IsObject(r := DzRecipe(m)) {
            lacks := ""
            for g in r.ings {
                made := craft.raw.Has(g.name) || craft.holes.Has(g.name) || !craft.by.Has(g.name)
                for a in dz.ms
                    made := made || (!(a == m) && (a.item = "" ? DzCan(a.k.name, g.name) : a.item = g.name))
                if !made
                    lacks .= (lacks = "" ? "" : ", ") g.name
            }
            if lacks != ""
                Ok(m.k.short " (" m.item "): nothing here makes " lacks)
        }
    if craft.plan != "" {
        lacks := ""
        for p in craft.plan.mach
            if !p.drawn && DZ_KIND.Has(p.name) && !DzCount(p.name)
                lacks .= (lacks = "" ? "" : ", ") p.name
        if lacks != ""
            Ok("Your plan also uses: " lacks)
    }
    if DzCount("Water Pump")
        Ok("The Water Pump has to stand within 30 studs of the river (not on it)")
    return {list: out, dark: dark}
}

DzOverlap(a, b) {
    s := DzSize(a), t := DzSize(b)
    return a.x < b.x + t.w && b.x < a.x + s.w && a.y < b.y + t.h && b.y < a.y + s.h
}

; ---------------------------------------------------------------- from and to the planner

; Adds the machines the plan uses that aren't drawn yet, in production order, with
; power, a drone and a Safe if they're missing. Returns how many it added.
DzAddPlan() {
    items := CiMap()                          ; a machine with one job in the plan gets it picked
    for s in craft.plan.steps
        items[s.r.mach] := items.Has(s.r.mach) && items[s.r.mach] != s.item ? "" : s.item
    list := []
    for name in CRAFT_LINE
        if items.Has(name) && !DzCount(name)
            list.Push(name)
    if !list.Length
        return 0
    top := 0
    for m in dz.ms
        top := Max(top, m.y + DzSize(m).h + 8)
    size := (name) => DzKindSize(name)
    extra := []                               ; the row above: what serves the machines
    if !DzCount("Small Safe")
        extra.Push("Small Safe")
    wired := false
    for name in list
        wired := wired || DZ_KIND[name].must
    battery := ""
    for m in dz.ms
        if battery = "" && InStr(m.k.name, "Battery")
            battery := m
    if wired && !IsObject(battery)
        extra.Push("Fragment Burner", "Energy Battery")
    x := 0, deep := 0, added := [], burner := ""
    for name in extra {
        m := DzAdd(name, x, top), added.Push(m)
        x += size(name).w + 8, deep := Max(deep, size(name).h)
        if name = "Fragment Burner"
            burner := m
        else if name = "Energy Battery"
            battery := m
    }
    if IsObject(burner)
        DzWire(burner, battery, "c")
    y := top + (deep ? deep + 8 : 0), x := 0
    for name in list {
        m := DzAdd(name, x, y, items[name]), added.Push(m)
        x += size(name).w + 8
        if m.k.must || (name = "Crusher" && craft.cables)
            if IsObject(battery) && DzDist(battery, m) <= DZ_WIRE
                DzWire(battery, m, "c")
    }
    if !DzCount("Carrier Drone") {            ; in the middle of them all
        x1 := y1 := 99999, x2 := y2 := -99999
        for m in added
            q := DzMid(m), x1 := Min(x1, q.x), x2 := Max(x2, q.x), y1 := Min(y1, q.y), y2 := Max(y2, q.y)
        added.Push(DzAdd("Carrier Drone", Round((x1 + x2) / 2) - 2, Round((y1 + y2) / 2) - 2))
    }
    return added.Length
}

DzFromPlan(*) {
    was := DzText()
    if !craft.plan.steps.Length
        return DzTip("The planner's queue is empty: queue something there first")
    if !(n := DzAddPlan())
        return DzTip("Every machine your plan uses is already here")
    dz.undo.Push(was)
    dz.tool := "select", dz.sel := ""
    DzFit()
    DzChanged()
    DzTip("Added " n " machines. Drag them where you want them.")
}

; Queues the drawn machines in the planner (those you craft; the rest is bought).
DzQueue(*) {
    n := 0, shop := ""
    for k in DZ_KINDS
        if c := DzCount(k.name) {
            if k.shop || !craft.by.Has(k.name) {
                shop .= (shop = "" ? "" : ", ") c " " k.name
                continue
            }
            if !n
                CraftRemember()
            CraftAddGoal(k.name, c, true), n += c
        }
    if !n
        return DzTip(shop = "" ? "Nothing placed yet" : "Only things from the shop here: " shop)
    CraftChanged()
    DzRefresh()
    DzTip("Queued " n " machine" (n > 1 ? "s" : "") " in the planner" (shop = "" ? "" : ". From the shop: " shop))
}

; ---------------------------------------------------------------- the tab

DzBuild(g, L) {
    s := A_ScreenDPI / 96
    CraftHead(L, 20, 62, 200, "PLACE A MACHINE")
    dz.lvKinds := CraftList(L, 20, 82, 200, 534, [140, 42])
    dz.lvKinds.OnEvent("Click", DzPickKind)
    dz.extraText := g.Add("Text", "x20 y622 w142 h26 0x200 Background" TH.bg)
    dz.extraText.SetFont("s9 c" TH.dim)
    L.Push(dz.extraText)
    CraftBtn(L, "x166 y622 w26 h26", Chr(0x2212), DzExtra.Bind(-1))
    CraftBtn(L, "x194 y622 w26 h26", "+", DzExtra.Bind(1))
    CraftBtn(L, "x20 y656 w200 h32", "Add what my plan needs", DzFromPlan, true)
    CraftBtn(L, "x20 y696 w200 h32", "Queue these in the planner", DzQueue)

    dz.tools := Map(), x := 234
    for t in [["select", "Move", 70], ["c", "Cable", 70], ["p", "Water pipe", 92]] {
        b := CraftBtn(L, Format("x{} y56 w{} h30", x, t[3]), t[2], DzTool.Bind(t[1]))
        dz.tools[t[1]] := {ctl: b, grp: ui.hoverOf[b.Hwnd]}
        x += t[3] + 6
    }
    CraftBtn(L, "x490 y56 w60 h30", "Undo", DzUndo)
    CraftBtn(L, "x556 y56 w60 h30", "Fit", (*) => (DzFit(), DzRedraw()))
    dz.title := g.Add("Text", "x626 y56 w130 h30 0x200 0x4000 Right Background" TH.bg)     ; (SS_ENDELLIPSIS comes with 0x4000)
    dz.title.SetFont("s10 bold c" TH.text)
    L.Push(dz.title)
    CraftBtn(L, "x764 y56 w62 h30", "Switch", DzSwitchMenu)
    CraftBtn(L, "x832 y56 w54 h30", "New", (*) => DzNew(false))
    CraftBtn(L, "x892 y56 w54 h30", "Copy", (*) => DzNew(true))

    dz.w := Round(712 * s), dz.h := Round(634 * s), dz.cell := 5.5 * s
    dz.pic := g.Add("Picture", "x234 y94 w712 h634")
    L.Push(dz.pic)

    CraftHead(L, 960, 62, 180, "SELECTED")
    L.Push(g.Add("Text", "x960 y82 w180 h160 Background" TH.card))
    dz.selName := g.Add("Text", "x972 y90 w156 h38 Background" TH.card)
    dz.selName.SetFont("s10 bold c" TH.text)
    dz.selInfo := g.Add("Text", "x972 y130 w156 h34 Background" TH.card)
    dz.selInfo.SetFont("s8 c" TH.dim)
    dz.makes := g.Add("DropDownList", "x972 y168 w156 r16")
    dz.makes.OnEvent("Change", DzMakes)
    L.Push(dz.selName, dz.selInfo, dz.makes)
    CraftBtn(L, "x972 y204 w48 h28", "Turn", DzTurn)
    CraftBtn(L, "x1026 y204 w48 h28", "Copy", DzDuplicate)
    CraftBtn(L, "x1080 y204 w48 h28", "Delete", DzDeleteSel)

    CraftHead(L, 960, 256, 180, "CHECKS")
    dz.lvChecks := g.Add("Edit", "x960 y276 w180 h410 +Multi ReadOnly -E0x200 -TabStop Background" TH.card " c" TH.text)
    dz.lvChecks.SetFont("s9")
    try DllCall("uxtheme\SetWindowTheme", "ptr", dz.lvChecks.Hwnd, "str", "DarkMode_Explorer", "ptr", 0)
    L.Push(dz.lvChecks)
    CraftBtn(L, "x960 y696 w86 h32", "Share it", ShareLayout)
    CraftBtn(L, "x1054 y696 w86 h32", "Paste a code", SharePaste)
    dz.help := g.Add("Text", "x20 y738 w1120 h38 Background" TH.bg)
    dz.help.SetFont("s9 c" TH.dim)
    L.Push(dz.help)

    OnMessage(0x0201, DzMouseDown)            ; WM_LBUTTONDOWN
    OnMessage(0x0203, DzMouseDown)            ; WM_LBUTTONDBLCLK
    OnMessage(0x0204, DzRightDown)            ; WM_RBUTTONDOWN
    OnMessage(0x020A, DzWheel)                ; WM_MOUSEWHEEL
    OnMessage(0x0100, DzKey)                  ; WM_KEYDOWN
}

DzShown() => IsObject(craft.win) && craft.tab = "layout" && dz.pic != ""

; Everything in the tab, after a change.
DzRefresh() {
    if !DzShown()
        return
    if !dz.fitted
        dz.fitted := true, DzFit()
    CraftFill(dz.lvKinds, DZ_KINDS, 1, (k) => [k.name, (n := DzCount(k.name)) || k.max ? n (k.max ? "/" DzMax(k) : "") : ""])
    SetText(dz.title, dz.name)
    SetText(dz.extraText, "Extra placements: " dz.extra)
    for t, b in dz.tools {
        on := t = dz.tool
        b.grp.normal := on ? TH.accent : TH.line, b.grp.hi := on ? TH.accentHi : TH.lineHi
        b.ctl.SetFont(on ? "bold c" TH.onAccent : "norm c" TH.text)
        PaintGroup(b.grp, false)
    }
    DzShowSel()
    DzRedraw()
}

DzShowSel() {
    m := dz.sel, on := IsObject(m)
    dz.makes.Delete()
    if !on {
        SetText(dz.selName, dz.selW != "" ? (dz.selW.t = "c" ? "Cable" : "Water pipe") : "Nothing")
        SetText(dz.selInfo, dz.selW != "" ? dz.selW.a.k.short " - " dz.selW.b.k.short "`n" Round(DzDist(dz.selW.a, dz.selW.b)) " of " DZ_WIRE " studs" : "Click a machine or a wire on the grid.")
        dz.makes.Visible := false
        return
    }
    k := m.k
    SetText(dz.selName, k.name)
    SetText(dz.selInfo, k.use ? "Uses " RegExReplace(Format("{:.1f}", k.use), "\.0$") " E/s" (k.must ? "" : ", or burns fuel")
        : k.make = "?" ? "Makes energy from Fragmentums" : k.make ? "Makes " k.make " E/s" (k.name = "Solar Panel" ? " by day" : " with a reactor")
        : k.fly ? "Moves items inside its circle. Takes no room."
        : k.name = "Beacon" ? "Your territory: " k.reach " studs around it"
        : k.reach ? (InStr(k.name, "Dispenser") ? "Powers machines" : "Press G") " within " k.reach " studs" : k.shop ? "From the shop" : "")
    items := [], seen := CiMap(), pick := 1
    for r in craft.recs
        if r.mach = k.name && !seen.Has(r.item)
            seen[r.item] := true, items.Push(r.item)
    list := ["Makes: not set"]
    for item in items {
        list.Push(item)
        if item = m.item
            pick := list.Length
    }
    dz.makes.Add(list), dz.makes.Choose(pick), dz.makes.Visible := items.Length > 0
}

DzTip(text) {
    ToolTip(text)
    SetTimer(() => ToolTip(), -2800)
}

DzTool(tool, *) {
    dz.tool := tool, dz.kind := "", dz.from := "", dz.hover := ""
    if tool != "select"
        dz.sel := "", dz.selW := ""
    DzRefresh()
    if tool != "select"
        SetTimer(DzFollow, 30)
}

DzPickKind(lv, row) {
    if !row
        return
    dz.tool := "place", dz.kind := DZ_KINDS[row].name, dz.from := "", dz.sel := "", dz.selW := "", dz.hover := ""
    DzRefresh()
    SetTimer(DzFollow, 30)
}

; Esc, or a right-click: back to moving things. False = there was nothing to stop.
DzCancel() {
    if dz.tool = "select" && dz.sel = "" && dz.selW = ""
        return false
    if dz.from != ""                          ; (a wire half drawn: just that)
        dz.from := ""
    else
        dz.tool := "select", dz.kind := "", dz.sel := "", dz.selW := ""
    DzRefresh()
    return true
}

; ---- the selected machine

DzMakes(*) {
    if !IsObject(dz.sel)
        return
    DzRemember()
    dz.sel.item := dz.makes.Value > 1 ? dz.makes.Text : ""
    DzChanged()
}

; What your skills and passes add to every limit, for all layouts.
DzExtra(by, *) {
    dz.extra := Max(0, Min(99, dz.extra + by))
    CraftIni(dz.extra, "Layout", "ExtraLimit")
    DzRefresh()
    CraftOptsShow()
}

DzTurn(*) {
    if !IsObject(dz.sel)
        return
    DzRemember()
    dz.sel.rot := !dz.sel.rot
    DzChanged()
}

DzDuplicate(*) {
    if !IsObject(m := dz.sel)
        return
    DzRemember()
    n := DzAdd(m.k.name, m.x + DzSize(m).w + 2, m.y, m.item)
    n.rot := m.rot
    dz.sel := n
    DzChanged()
}

DzDeleteSel(*) {
    if !IsObject(dz.sel) && !IsObject(dz.selW)
        return
    DzRemember()
    if IsObject(dz.sel)
        DzDelete(dz.sel)
    else {
        for i, w in dz.ws
            if w == dz.selW {
                dz.ws.RemoveAt(i)
                break
            }
        dz.selW := ""
    }
    DzChanged()
}

; ---- layouts by name ([Layouts] in the ini; every change saves into the loaded one)

DzNames() {
    names := []
    for line in StrSplit(IniRead(CRAFT_INI, "Layouts", , ""), "`n")
        if (p := InStr(line, "=")) > 1
            names.Push(SubStr(line, 1, p - 1))
    return names
}

DzUse(name, *) {
    dz.name := name
    CraftIni(name, "Layout", "Current")
    DzParse(IniRead(CRAFT_INI, "Layouts", name, ""))
    dz.undo := [], dz.tool := "select"
    DzFit()
    DzRefresh()
    CraftOptsShow()
}

DzSwitchMenu(*) {
    m := Menu()
    for n in DzNames() {
        m.Add(n, DzUse.Bind(n))
        if n = dz.name
            m.Check(n)
    }
    if !DzNames().Length
        m.Add(dz.name, (*) => 0)
    m.Add()
    m.Add("Delete '" dz.name "'...", DzDeleteLayout)
    m.Show()
}

DzNew(copy) {
    craft.win.Opt("+OwnDialogs")
    r := InputBox(copy ? "A name for the copy of '" dz.name "':" : "A name for the new layout:", "Machine layout", "w340 h130")
    name := Trim(RegExReplace(r.Value, "[=\[\];\r\n]"))
    if r.Result != "OK" || name = ""
        return
    if IndexOf(DzNames(), name) || name = dz.name {
        MsgBox("There's already a layout called '" name "'.", "Machine layout")
        return
    }
    DzSave()
    dz.name := name
    if !copy
        DzParse("")
    dz.undo := [], dz.tool := "select"
    DzFit()
    DzChanged()
}

DzDeleteLayout(*) {
    craft.win.Opt("+OwnDialogs")
    if MsgBox("Delete the layout '" dz.name "'? This can't be undone.", "Machine layout", "YesNo Icon! Default2") != "Yes"
        return
    if FileExist(CRAFT_INI)
        IniDelete(CRAFT_INI, "Layouts", dz.name)
    names := DzNames()
    DzUse(names.Length ? names[1] : "My base")
}

; ---------------------------------------------------------------- mouse and keys

; The mouse on the grid: pixels, studs (as a fraction), and whether it's on it.
DzCursor() {
    pt := Buffer(8)
    DllCall("GetCursorPos", "ptr", pt)
    DllCall("ScreenToClient", "ptr", dz.pic.Hwnd, "ptr", pt)
    x := NumGet(pt, 0, "int"), y := NumGet(pt, 4, "int")
    return {x: x, y: y, cx: dz.vx + x / dz.cell, cy: dz.vy + y / dz.cell, on: x >= 0 && y >= 0 && x < dz.w && y < dz.h}
}

DzAt(p) {
    for fly in [1, 0] {                       ; (drones are above everything)
        i := dz.ms.Length                     ; (the last drawn is on top)
        while i {
            m := dz.ms[i], s := DzSize(m)
            if m.k.fly = fly && p.cx >= m.x && p.cx < m.x + s.w && p.cy >= m.y && p.cy < m.y + s.h
                return m
            i--
        }
    }
    return ""
}

DzWireAt(p) {
    for w in dz.ws {
        a := DzMid(w.a), b := DzMid(w.b), dx := b.x - a.x, dy := b.y - a.y, len := dx * dx + dy * dy
        t := len ? Max(0, Min(1, ((p.cx - a.x) * dx + (p.cy - a.y) * dy) / len)) : 0
        if Sqrt((p.cx - a.x - t * dx) ** 2 + (p.cy - a.y - t * dy) ** 2) * dz.cell <= 7
            return w
    }
    return ""
}

; Where a machine being placed goes: the mouse in its middle, on whole studs.
DzSpot(p, kind) {
    s := DzKindSize(kind)
    return {x: Round(p.cx - s.w / 2), y: Round(p.cy - s.h / 2)}
}

DzOurs(hwnd) => DzShown() && (hwnd = dz.pic.Hwnd || hwnd = craft.win.Hwnd)

DzMouseDown(wParam, lParam, msg, hwnd) {
    if !DzOurs(hwnd) || !(p := DzCursor()).on
        return
    dz.lvKinds.Focus()                        ; (so Del and R don't go to a list or box)
    if dz.tool = "place" {
        at := DzSpot(p, dz.kind)
        DzRemember()
        DzAdd(dz.kind, at.x, at.y)
        DzChanged()
        return 0
    }
    m := DzAt(p)
    if dz.tool = "c" || dz.tool = "p" {
        if m = ""
            dz.from := ""
        else if dz.from = "" {
            if dz.tool = "c" ? m.k.c : m.k.w
                dz.from := m
            else
                DzTip(m.k.name " has no " (dz.tool = "c" ? "cable" : "water") " ports")
        } else if !(m == dz.from) {
            was := DzText()
            if (why := DzWire(dz.from, m, dz.tool)) != ""
                DzTip(why)
            else {
                dz.undo.Push(was), dz.from := ""
                DzChanged()
                return 0
            }
        }
        DzRedraw()
        return 0
    }
    dz.sel := m, dz.selW := m = "" ? DzWireAt(p) : ""
    dz.drag := {m: m, x: p.x, y: p.y, cx: p.cx, cy: p.cy, vx: dz.vx, vy: dz.vy, mx: m = "" ? 0 : m.x, my: m = "" ? 0 : m.y, was: DzText(), moved: false}
    DzShowSel()
    DzRedraw()
    SetTimer(DzDrag, 20)
    return 0
}

; Follows the mouse until the button is let go: a machine moves, empty ground pans.
DzDrag() {
    d := dz.drag
    if !IsObject(d) || !DzShown() {
        SetTimer(DzDrag, 0)
        return
    }
    if !GetKeyState("LButton", "P") {
        SetTimer(DzDrag, 0)
        dz.drag := ""
        if d.moved && IsObject(d.m) {
            dz.undo.Push(d.was)
            DzChanged()
        }
        return
    }
    p := DzCursor()
    if !d.moved && Abs(p.x - d.x) + Abs(p.y - d.y) < 5
        return
    if IsObject(d.m) {
        x := Round(d.mx + p.cx - d.cx), y := Round(d.my + p.cy - d.cy)
        if x = d.m.x && y = d.m.y
            return
        d.m.x := x, d.m.y := y
    } else {
        x := d.vx - (p.x - d.x) / dz.cell, y := d.vy - (p.y - d.y) / dz.cell
        if x = dz.vx && y = dz.vy
            return
        dz.vx := x, dz.vy := y
    }
    d.moved := true
    DzRedraw()
}

; The machine being placed, or the wire being drawn, under the mouse.
DzFollow() {
    if !DzShown() || dz.tool = "select" || !DllCall("IsWindowVisible", "ptr", craft.win.Hwnd) {
        SetTimer(DzFollow, 0)
        dz.hover := ""
        return
    }
    p := DzCursor()
    if dz.tool = "place" {
        at := DzSpot(p, dz.kind)
        now := p.on ? at.x "," at.y : ""
    } else
        now := p.on && dz.from != "" ? p.x "," p.y : ""
    if now = dz.hover
        return
    dz.hover := now
    DzRedraw(false)
}

DzRightDown(wParam, lParam, msg, hwnd) {
    if !DzOurs(hwnd) || !(p := DzCursor()).on
        return
    if dz.tool != "select" {
        DzCancel()
        return 0
    }
    dz.sel := DzAt(p), dz.selW := dz.sel = "" ? DzWireAt(p) : ""
    DzShowSel()
    DzRedraw()
    if dz.sel != "" || dz.selW != ""
        SetTimer(DzMenu, -10)                 ; (a menu can't wait inside a message)
    return 0
}

DzMenu() {
    m := Menu()
    if IsObject(dz.sel) {
        a := dz.sel
        Start(t, *) {
            DzTool(t)
            dz.from := a
            DzRedraw()
        }
        if a.k.c
            m.Add("Cable from here", (*) => Start("c"))
        if a.k.w
            m.Add("Water pipe from here", (*) => Start("p"))
        m.Add("Turn (R)", DzTurn)
        m.Add("Copy", DzDuplicate)
    }
    m.Add("Delete (Del)", DzDeleteSel)
    m.Show()
}

; The wheel zooms, around the mouse.
DzWheel(wParam, lParam, msg, hwnd) {
    if !DzShown() || !WinActive("ahk_id " craft.win.Hwnd) || !(p := DzCursor()).on
        return
    up := !((wParam >> 16) & 0x8000)
    cell := Max(1.5, Min(24, dz.cell * (up ? 1.18 : 1 / 1.18)))
    dz.vx := p.cx - p.x / cell, dz.vy := p.cy - p.y / cell, dz.cell := cell
    DzRedraw()
    return 0
}

DzKey(wParam, lParam, msg, hwnd) {
    if !DzShown() || !WinActive("ahk_id " craft.win.Hwnd)
        return
    f := craft.win.FocusedCtrl
    if f is Gui.Edit || f is Gui.DDL
        return
    switch wParam {
    case 0x2E: DzDeleteSel()
    case 0x52: DzTurn()
    case 0x5A:
        if !GetKeyState("Ctrl", "P")
            return
        DzUndo()
    default: return
    }
    return 0
}

; The whole drawing in view.
DzFit() {
    if dz.pic = ""
        return
    x1 := 0, y1 := 0, x2 := 64, y2 := 48
    for i, m in dz.ms {
        s := DzSize(m)
        if i = 1
            x1 := m.x, y1 := m.y, x2 := m.x + s.w, y2 := m.y + s.h
        else
            x1 := Min(x1, m.x), y1 := Min(y1, m.y), x2 := Max(x2, m.x + s.w), y2 := Max(y2, m.y + s.h)
    }
    dz.cell := Max(1.5, Min(9.5 * A_ScreenDPI / 96, dz.w / (x2 - x1 + 16), dz.h / (y2 - y1 + 16)))
    dz.vx := (x1 + x2) / 2 - dz.w / dz.cell / 2, dz.vy := (y1 + y2) / 2 - dz.h / dz.cell / 2
}

; ---------------------------------------------------------------- drawing

DzRedraw(check := true) {
    static last := {list: [], dark: Map()}
    if !DzShown()
        return
    if check {
        last := DzCheck()
        t := ""
        for pass in [1, 0]                    ; the problems first
            for c in last.list
                if c.bad = pass
                    t .= (t = "" ? "" : "`r`n`r`n") (c.bad ? Chr(0x26A0) " " : "") c.text
        if t = ""
            t := "Nothing to say about this layout."
        SetText(dz.lvChecks, t)
        SetText(dz.help, dz.tool = "place" ? "Click on the grid to place a " dz.kind ", as many times as you like. Right-click or Esc stops."
            : dz.tool = "c" || dz.tool = "p" ? "Click two machines to join them with a " (dz.tool = "c" ? "cable" : "water pipe") " (again = takes it away). Right-click or Esc stops."
            : "Drag a machine to move it, empty ground to move the view. The wheel zooms. Right-click a machine or a wire for more. Dotted lines: who makes a part for whom (green: a drone takes it there).`n"
            . "In studs: a grid square is 4 (1 block). Green circle: a drone's reach, grey: your Beacon's territory.")
    }
    dz.pic.Value := "HBITMAP:" DzDraw(last.dark)
}

DzDraw(dark) {
    cw := dz.w, ch := dz.h, c := dz.cell
    sdc := DllCall("GetDC", "ptr", 0, "ptr")
    hdc := DllCall("CreateCompatibleDC", "ptr", sdc, "ptr")
    hbm := DllCall("CreateCompatibleBitmap", "ptr", sdc, "int", cw, "int", ch, "ptr")
    DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    DllCall("SetBkMode", "ptr", hdc, "int", 1)
    FillBox(hdc, 0, 0, cw, ch, 0x11151A)
    PX(v) => Round((v - dz.vx) * c)
    PY(v) => Round((v - dz.vy) * c)
    ; the grid: a line a block, a brighter one every 5 blocks, zoomed in also one a stud
    every := c >= 9 ? 1 : c * DZ_BLOCK >= 10 ? DZ_BLOCK : DZ_BLOCK * 5
    Shade(i) => Mod(i, DZ_BLOCK) ? 0x151A20 : Mod(i, DZ_BLOCK * 5) ? (every = 1 ? 0x222A33 : 0x1A2027) : (every = 1 ? 0x35414E : 0x28313B)
    loop Ceil(cw / c / every) + 2
        i := (Floor(dz.vx / every) + A_Index - 1) * every, FillBox(hdc, PX(i), 0, 1, ch, Shade(i))
    loop Ceil(ch / c / every) + 2
        i := (Floor(dz.vy / every) + A_Index - 1) * every, FillBox(hdc, 0, PY(i), cw, 1, Shade(i))
    ; how far things reach: drones, dispensers and the Beacon always, the stations' 30 studs when selected
    for m in dz.ms
        if m.k.reach && !m.k.fly && (m == dz.sel || InStr(m.k.name, "Dispenser") || m.k.name = "Beacon") {
            q := DzMid(m)
            DzRing(hdc, PX(q.x), PY(q.y), Round(m.k.reach * c), m.k.name = "Beacon" ? (m == dz.sel ? 0xFFFFFF : 0x8C97A3) : m == dz.sel ? 0x6CC6DC : 0x2F6673)
        }
    for m in dz.ms
        if m.k.fly
            DzDroneRing(hdc, PX(m.x + 2), PY(m.y + 2), m.k.reach, m == dz.sel)
    if IsObject(dz.from) {                    ; how far a wire from here goes
        q := DzMid(dz.from)
        DzRing(hdc, PX(q.x), PY(q.y), Round(DZ_WIRE * c), 0x5A6573)
    }
    for f in DzFlows() {
        a := DzMid(f.a), b := DzMid(f.b)
        DzLine(hdc, PX(a.x), PY(a.y), PX(b.x), PY(b.y), DzCarried(f.a, f.b) ? 0x5ED39A : 0x8C97A3, 1, 2)      ; green: a drone takes it there
    }
    thick := Max(2, Round(c / 2))
    for w in dz.ws {
        a := DzMid(w.a), b := DzMid(w.b)
        color := DzDist(w.a, w.b) > DZ_WIRE ? 0xFF6B6B : w.t = "c" ? 0xE5B84F : 0x3C8FD9
        if IsObject(dz.selW) && w == dz.selW
            DzLine(hdc, PX(a.x), PY(a.y), PX(b.x), PY(b.y), 0xFFFFFF, thick + 4)
        DzLine(hdc, PX(a.x), PY(a.y), PX(b.x), PY(b.y), color, thick)
    }
    for m in dz.ms
        if !m.k.fly
            DzTile(hdc, PX(m.x), PY(m.y), DzSize(m), m.k, m.item, m == dz.sel || (IsObject(dz.from) && m == dz.from), dark.Has(ObjPtr(m)))
    for m in dz.ms
        if m.k.fly
            DzDrone(hdc, PX(m.x + 2), PY(m.y + 2), m == dz.sel)
    if dz.hover != "" {                       ; what's under the mouse: a machine to place, or a wire's end
        at := StrSplit(dz.hover, ",")
        if dz.tool = "place" && DZ_KIND[dz.kind].fly {
            x := PX(Integer(at[1]) + 2), y := PY(Integer(at[2]) + 2)
            DzDroneRing(hdc, x, y, DZ_KIND[dz.kind].reach, true)
            DzDrone(hdc, x, y, true)
        } else if dz.tool = "place"
            DzTile(hdc, PX(Integer(at[1])), PY(Integer(at[2])), DzKindSize(dz.kind), DZ_KIND[dz.kind], "", true, false)
        else if IsObject(dz.from) {
            q := DzMid(dz.from)
            DzLine(hdc, PX(q.x), PY(q.y), Integer(at[1]), Integer(at[2]), dz.tool = "c" ? 0xE5B84F : 0x3C8FD9, thick)
        }
    }
    DllCall("SelectObject", "ptr", hdc, "ptr", obm)
    DllCall("DeleteDC", "ptr", hdc)
    return hbm
}

; One machine: white edge = selected, red edge = it needs power and has none.
DzTile(hdc, x, y, s, k, item, sel, dark) {
    c := dz.cell * DZ_BLOCK, w := Round(s.w * dz.cell), h := Round(s.h * dz.cell), e := Max(2, Floor(c / 12))      ; c = a block
    FillBox(hdc, x + 1, y + 1, w - 1, h - 1, sel ? 0xFFFFFF : dark ? 0xFF6B6B : 0x0B0E12)
    FillBox(hdc, x + 1 + e, y + 1 + e, w - 1 - 2 * e, h - 1 - 2 * e, k.color)
    if c < 12
        return
    cx := x + w // 2, room := w - 4 * e
    Label(text, cy, most, weight, color, high) {    ; as big as its longest word and its height allow
        long := 1, words := StrSplit(text, " ")
        for word in words
            long := Max(long, StrLen(word))
        f := MakeFont(Max(7, Min(Round(most), Floor(room / long / 0.6), Floor(high / words.Length / 1.35))), weight)
        DrawLabel(hdc, f, text, cx, cy, w - 2 * e, color)
        DllCall("DeleteObject", "ptr", f)
    }
    if item != "" && h >= c * 1.4 {
        Label(k.short, y + Round(h * 0.24), Min(c * 0.46, 24), 700, 0xFFFFFF, h * 0.36)
        Label(item, y + Round(h * 0.68), Min(c * 0.36, 18), 500, 0xE8EDF2, h * 0.56)
    } else
        Label(k.short, y + h // 2, Min(c * 0.46, 24), 700, 0xFFFFFF, h - 4 * e)
}

; A Carrier Drone: a round marker, and the circle it works in (green, like the game's).
DzDrone(hdc, x, y, sel) {
    r := Max(6, Min(16, Round(dz.cell * DZ_BLOCK * 0.45)))
    Circle(hdc, x, y, r, 0x2FA35A, sel ? 0xFFFFFF : 0x0B0E12, Max(2, r // 5))
    if r >= 8 {
        f := MakeFont(Round(r * 1.05), 700)
        DrawLabel(hdc, f, "D", x, y, r * 2, 0xFFFFFF)
        DllCall("DeleteObject", "ptr", f)
    }
}

DzDroneRing(hdc, x, y, studs, sel) {
    DzRing(hdc, x, y, Round(studs * dz.cell), sel ? 0x7DF0AE : 0x2FA35A)
}

DzLine(hdc, x1, y1, x2, y2, color, width, style := 0) {
    pen := DllCall("CreatePen", "int", style, "int", width, "uint", BGR(color), "ptr")
    op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
    DllCall("MoveToEx", "ptr", hdc, "int", x1, "int", y1, "ptr", 0)
    DllCall("LineTo", "ptr", hdc, "int", x2, "int", y2)
    DllCall("SelectObject", "ptr", hdc, "ptr", op)
    DllCall("DeleteObject", "ptr", pen)
}

DzRing(hdc, x, y, r, color) {
    pen := DllCall("CreatePen", "int", 1, "int", 1, "uint", BGR(color), "ptr")           ; dashed
    op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
    ob := DllCall("SelectObject", "ptr", hdc, "ptr", DllCall("GetStockObject", "int", 5, "ptr"), "ptr")   ; no fill
    DllCall("Ellipse", "ptr", hdc, "int", x - r, "int", y - r, "int", x + r, "int", y + r)
    DllCall("SelectObject", "ptr", hdc, "ptr", ob)
    DllCall("SelectObject", "ptr", hdc, "ptr", op)
    DllCall("DeleteObject", "ptr", pen)
}

; ---------------------------------------------------------------- self test

DzSelfTest(Say) {
    Show(what) {
        r := DzCheck(), t := ""
        for c in r.list
            t .= "`n  " (c.bad ? "! " : "- ") c.text
        Say("layout " what ": " DzText() t)
    }
    dz.extra := 0
    craft.goals := [{name: "Electric Motor", n: 1}], craft.have := CiMap(), craft.dust := 0, craft.cables := 0
    DzParse("")
    Show("empty")
    craft.plan := CraftPlan()
    n := DzAddPlan()
    craft.plan := CraftPlan()
    Show("from the plan (" n " added, then " DzAddPlan() ")")
    DzParse("m,Refinery Machine,0,0,0,Silicon;m,Solar Panel,4,0,0,;m,Metallurgic Infuser,30,0,0,Basic Circuit;m,Energy Dispenser,8,0,0,;m,Nonsense,1,1,0,;m,Carrier Drone,9,0,0,;w,1,2,c;w,2,4,c;w,5,1,c;w,1,3,c")
    Show("too little sun")
    DzParse("m,Compact Fission Reactor,0,0,0,;m,Steam Turbine,4,0,0,;m,Water Tank,8,0,0,;w,1,2,p;w,2,3,p")
    Show("reactor without a pump")
    DzParse("m,Fragment Burner,0,0,0,;m,Energy Dispenser,4,0,0,;m,Metallurgic Infuser,16,0,0,;m,Refinery Machine,24,0,0,;m,Turret Workbench,0,8,0,;m,Turret Workbench,4,8,0,;w,1,2,c")
    Show("a dispenser: 50 studs to the infuser, 78 to the refinery")
    DzParse("m,Compact Fission Reactor,0,0,0,;m,Steam Turbine,4,0,0,;m,Water Tank,8,0,0,;w,1,2,p;w,2,3,p")
    Say("wire: " DzWire(dz.ms[1], dz.ms[2], "c") " / removed: " DzWire(dz.ms[1], dz.ms[2], "p") dz.ws.Length)
    DzParse("m,Furnace,0,0,0,Ferrite Ingot;m,Crusher,10,0,0,Ferrite Plate;m,Small Safe,5,0,0,;m,Carrier Drone,0,0,0,")
    Show("a drone on top of a machine, all in its circle")
    DzParse("m,Furnace,0,0,0,Ferrite Ingot;m,Crusher,30,0,0,Ferrite Plate;m,Small Safe,3,0,0,;m,Carrier Drone,1,0,0,;m,Carrier Drone,30,1,0,;m,Carrier Drone,90,0,0,;m,Mine Drill,60,0,0,")
    Show("two drones that each reach only one end, one with nothing to do, a drill outside")
    DzParse("m,Compact Fission Reactor,0,0,0,;m,Steam Turbine,4,0,0,;m,Water Tank,8,0,0,;w,2,3,p")
    DzDelete(dz.ms[3])
    Say("tank deleted: " DzText())
    DzParse("u,1;m,Furnace,1,2,0,;m,Metallurgic Infuser,7,2,1,;m,Advanced Drill,21,0,0,;m,Carrier Drone,5,5,0,")
    Show("in studs, nothing on top of anything")
    DzParse("u,1;m,Furnace,1,2,0,;m,Metallurgic Infuser,6,2,1,")
    Show("in studs, one stud on top of each other")
    two := "u,1;m,Beacon,0,0,0,;m,Beacon,30,0,0,;m,Attachment Station,0,30,0,;m,Attachment Station,10,30,0,;m,Small Safe,256,8,0,;m,Small Safe,290,8,0,"
    DzParse(two)
    Show("two Beacons, two Attachment Stations, a Safe just inside and one just outside the territory")
    dz.extra := 15
    Show("the same with 15 extra placements")
    dz.extra := 0
    DzParse("")
}
