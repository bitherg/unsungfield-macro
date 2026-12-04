#Requires AutoHotkey v2.0
; ================================================================ crafting: the machines, and your bag
; Part of crafting.ahk; runs like station.ahk does (F5, its checks and its stops).
;   - F5 at a Furnace or Crusher: collects what's ready, loads the queue's next step that
;     fits there with the exact amount and the Coal for it, closes the window and lets go.
;     The card over Roblox counts down; F5 there again collects it and loads the next one.
;   - Read my bag: the inventory's MATERIALS tab, for how many of everything you have.
; It only ever adds Coal as fuel, never Wood (the user's rule). Every press is checked on the
; bag's numbers, since how much one +1 or +10 loads depends on the recipe.

MACHINES := ["Furnace", "Crusher"]
; craft.jobs = what's in the machines: [{mach, item, left, end}], left = how many come out, end = when (UTC)
; station.mp = the machine's window as last read

; ---------------------------------------------------------------- what's in the machines

McJobsLoad(text) {
    list := []
    for part in StrSplit(text, "|")
        if RegExMatch(part, "^(.+):(.+):(\d+):(\d{14})$", &m) && craft.by.Has(m[2])
            list.Push({mach: m[1], item: m[2], left: Integer(m[3]), end: m[4]})
    return list
}

McJobsText(list) {
    s := ""
    for j in list
        s .= "|" j.mach ":" j.item ":" j.left ":" j.end
    return SubStr(s, 2)
}

McLeft(j) => Max(0, DateDiff(j.end, A_NowUTC, "Seconds"))

; "1:05", "ready"
McWhen(j) {
    s := McLeft(j)
    return !s ? "ready" : s >= 3600 ? Format("{}:{:02}:{:02}", s // 3600, Mod(s // 60, 60), Mod(s, 60)) : Format("{}:{:02}", s // 60, Mod(s, 60))
}

; How many of an item are on their way.
McComing(item) {
    n := 0
    for j in craft.jobs
        if j.item = item
            n += j.left
    return n
}

; The oldest job of a kind of machine.
McJob(where) {
    for j in craft.jobs
        if j.mach = where
            return j
    return ""
}

McForget(job) {
    for i, j in craft.jobs
        if j == job {
            craft.jobs.RemoveAt(i)
            return
        }
}

; ---------------------------------------------------------------- reading

; The helper's lines (Read-Machine) as an object, "" when no machine's window is open.
McParse(out) {
    p := {title: "", close: "", job: "", busy: false, ins: [], outs: [], fuel: "", coal: -1, stored: -1, collect: "", mode: "", items: [], list: ""}
    At(x, y) => {x: Integer(x), y: Integer(y)}
    loop parse out, "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        switch f[1] {
            case "mach": p.title := f[2], p.close := At(f[3], f[4])
            case "job": p.job := f[2]
            case "state": p.busy := f[2] = "busy"
            case "in": p.ins := McNumbers(f)
            case "out": p.outs := McNumbers(f)
            case "fuel": p.fuel := {coal: Integer(f[2]), wood: Integer(f[3]), tab: f[4], coalTab: At(f[5], f[6]), one: At(f[7], f[8]), ten: At(f[9], f[10])}
            case "coal": p.coal := Integer(f[2])
            case "stored": p.stored := Integer(f[2])
            case "collect": p.collect := {x: Integer(f[2]), y: Integer(f[3]), on: f[4] = "1"}
            case "mode": p.mode := {now: f[2], crush: At(f[3], f[4]), flatten: At(f[5], f[6]), most: Integer(f[8])}
            case "item": p.items.Push({name: f[2], n: Integer(f[4]), y: Integer(f[6]), one: At(f[5], f[6]), ten: At(f[7], f[8])})
            case "list": p.list := At(f[2], f[3])
        }
    }
    return IsObject(p.fuel) && IsObject(p.list) && IsObject(p.collect) ? p : ""
}

McNumbers(f) {
    list := []
    for v in f
        if A_Index > 1
            list.Push(Integer(v))
    return list
}

; The inventory's MATERIALS tab (Read-Bag).
BagParse(out) {
    p := {on: false, tab: "", items: [], list: ""}
    loop parse out, "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        switch f[1] {
            case "bag": p.on := f[2] = "1", p.tab := {x: Integer(f[3]), y: Integer(f[4])}
            case "item": p.items.Push({name: f[2], reads: StrSplit(f[2], "~"), n: Integer(f[3]), y: Integer(f[4])})
            case "list": p.list := {x: Integer(f[2]), y: Integer(f[3])}
        }
    }
    return IsObject(p.tab) && IsObject(p.list) ? p : ""
}

; Reads with `what` (a method of station.io); a miss is read again.
McLook(what) {
    loop 4 {
        if IsObject(p := station.io.%what%())
            return p
        station.io.Wait(200)
        if station.stop != ""
            return ""
    }
    return ""
}

; The machine's window again, into station.mp. false = it's gone.
McRead() {
    if !IsObject(p := McLook("ReadMach"))
        return false
    station.mp := p
    return true
}

McKey(p) {
    s := ""
    for c in p.items
        s .= c.name "@" c.y "|"
    return s
}

; One notch of the wheel over a list; false = it's at the end.
McScroll(&p, dir, what) {
    was := McKey(p)
    loop 2 {                                  ; (a notch the game missed is tried once more)
        station.io.Wait(0)
        if station.stop != ""
            return false
        station.io.Wheel(p.list.x, p.list.y, dir)
        station.io.Wait(250)
        if station.stop != "" || !IsObject(q := McLook(what))
            return false
        p := q
        if McKey(p) != was
            return true
    }
    return false
}

; What a machine's bag can show: every ingredient of its recipes.
McTakes(where) {
    seen := CiMap(), list := []
    for r in craft.recs
        if r.mach = where
            for g in r.ings
                if !seen.Has(g.name) && !craft.holes.Has(g.name)
                    seen[g.name] := true, list.Push(g.name)
    return list
}

; The bag card of an item ("" = it isn't there).
McFind(name, where) {
    takes := McTakes(where)
    loop 2 {                                  ; from here down, then once more from the top
        loop 40 {
            for c in station.mp.items
                if StMatch([c.name], takes) = name
                    return c
            p := station.mp, more := McScroll(&p, 1, "ReadMach"), station.mp := p
            if !more
                break
        }
        if A_Index = 2 || station.stop != ""
            return ""
        loop 40 {
            p := station.mp, more := McScroll(&p, -1, "ReadMach"), station.mp := p
            if !more
                break
        }
    }
    return ""
}

; ---------------------------------------------------------------- a visit to a machine

McRun(p) {
    station.mp := p
    where := StMatch([p.title], MACHINES)
    if where = "" {
        station.stop := "this machine's title reads '" p.title "', which isn't a Furnace or a Crusher"
        return
    }
    CraftRemember()                           ; (Undo in the planner goes back to before this visit)
    StTip("At the " where)
    rest := ""
    if p.collect.on || p.stored > 0
        if !McCollect(where, &rest)
            return
    if !McIdle() {
        j := McJob(where)
        station.note := "The " where (station.mp.busy ? " is still working" (IsObject(j) && McLeft(j) ? ": about " McWhen(j) " left for " j.item : "")
            : " has something in it but isn't running: no fuel, or half of an alloy")
        return McClose()
    }
    if IsObject(rest) {                       ; (the machine is empty, so the rest of that job isn't coming any more)
        StSay(rest.left " " rest.item " fewer than expected")
        McForget(rest)
    }
    if craft.goals.Length
        McStock(where)
    if station.stop != ""
        return
    CraftChanged()
    for s in craft.plan.steps {
        if s.r.mach != where || s.r.holes
            continue
        why := McLoadStep(s, where)
        if station.stop != ""
            return
        if why = "" {
            j := craft.jobs[craft.jobs.Length]
            station.note := "The " where " is making " FmtInt(j.left) " " j.item ", about " McWhen(j) ". Press F5 there again when it's ready"
            return McClose()
        }
        station.skipped.Push({item: s.item, why: why})
        StSay("Skipped " s.item ": " why)
    }
    station.note := station.skipped.Length ? "Nothing to load. " station.skipped[1].item ": " station.skipped[1].why
        : "Nothing in the queue is made at the " where " now"
    McClose()
}

; Goes through the machine's list of your bag once, so the plan knows what you really have
; (and doesn't smelt what's there already).
McStock(where) {
    takes := McTakes(where), found := CiMap(), p := station.mp
    loop 40
        if !McScroll(&p, -1, "ReadMach")
            break
    loop 40 {
        for c in p.items
            if (name := StMatch([c.name], takes)) != ""
                found[name] := c.n
        if !McScroll(&p, 1, "ReadMach")
            break
    }
    station.mp := p
    if station.stop = "" && found.Count
        for name in takes
            if found.Get(name, 0) >= 0        ; (-1: it's there, but its number wasn't read)
                CraftSetHave(name, found.Get(name, 0))
}

McIdle() {
    if station.mp.busy
        return false
    for n in station.mp.ins
        if n != 0
            return false
    return true
}

McClose() {
    StClick(station.mp.close, 100)
}

; Takes what's ready. rest = the job it belongs to, when not all of it came out. false = stopped.
McCollect(where, &rest) {
    had := station.mp.stored, kinds := 0
    for n in station.mp.outs
        kinds += n != 0
    Gone() => !station.mp.collect.on || had > 0 && station.mp.stored >= 0 && station.mp.stored < had
    loop 2 {
        StClick(station.mp.collect, 300)
        if station.stop != ""
            return false
        loop 6 {
            if !McRead()
                return false
            if Gone()
                break 2
            station.io.Wait(250)
        }
    }
    if !Gone() {
        station.stop := "pressed COLLECT, but nothing was taken (is your bag full?)"
        return false
    }
    got := had > 0 ? had - Max(0, station.mp.stored) : 0
    j := McJob(where)
    if !IsObject(j) || kinds > 1 || !got {
        StSay("Collected " (got ? got : "some") " item" (got = 1 ? "" : "s") " the macro can't name. 'Read my bag' counts them")
        return true
    }
    n := Min(got, j.left), j.left -= n
    if j.left
        rest := j
    else
        McForget(j)
    StGot(j.item, n)
    StSay("Collected " got " " j.item)
    return true
}

; Loads one step of the plan. "" = it's in and written down, else why not.
McLoadStep(s, where) {
    r := s.r, most := 999999
    for g in r.ings {                         ; what you really have, off the machine's own list
        c := McFind(g.name, where)
        if station.stop != ""
            return station.stop
        n := IsObject(c) ? c.n : 0
        if n < 0
            return "couldn't count your " g.name
        CraftSetHave(g.name, n)
        if n < g.n
            return "missing " (g.n - n) " " g.name
        most := Min(most, n // g.n)
    }
    sets := Min(s.times, most, craft.most ? craft.most : 999999), fuel := 0,      ; (craft.most: to spread a step over several machines)
     mode := station.mp.mode

    ; the fuel: Coal only (what's in the machine already counts, whatever it is)
    if !(where = "Crusher" && IsObject(mode) && (mode.most > 0 || mode.most < 0 && craft.cables)) {
        if station.mp.fuel.tab != "coal" {
            StClick(station.mp.fuel.coalTab)
            if station.stop != "" || !McRead()
                return "its window can't be read"
            if station.mp.fuel.tab != "coal"
                return "the COAL tab didn't open"
        }
        coal := station.mp.coal, per := 0
        if coal < 0
            return "couldn't count your Coal"
        CraftSetHave("Coal", coal)
        for g in r.ings
            if g.name = "Coal"
                per := g.n
        inside := 2 * station.mp.fuel.coal + station.mp.fuel.wood      ; 1 Coal = 2 jobs, 1 Wood = 1
        while sets && sets * per + McFuelFor(sets, inside) > coal
            sets--
        if !sets
            return "missing Coal to burn"
        fuel := McFuelFor(sets, inside)
    }
    if where = "Crusher" && IsObject(mode) {
        want := RegExMatch(r.item, "(Plate|Sheet)$") ? "flatten" : "crush"
        if mode.now != want {
            StClick(mode.%want%)
            if station.stop != "" || !McRead()
                return "its window can't be read"
            if !IsObject(station.mp.mode) || station.mp.mode.now != want
                return "its mode didn't change to " StrUpper(want)
        }
    }
    StTip("Loading the " where ": " sets * r.n " " r.item)
    if fuel && McPress(fuel, "", where) < fuel {
        if station.stop = ""
            station.stop := "couldn't load enough Coal into the " where
        return station.stop
    }
    got := 999999
    for g in r.ings
        got := Min(got, station.stop = "" ? McPress(sets * g.n, g.name, where) // g.n : 0)
    if !got {
        if station.stop = ""
            station.stop := "couldn't load the " where " with " r.item ". Look what's in it"
        return station.stop
    }
    was := craft.plan
    craft.jobs.Push({mach: where, item: r.item, left: got * r.n, end: DateAdd(A_NowUTC, got * Max(1, r.sec), "Seconds")})
    CraftChanged()
    CraftCount(was)
    StSay("Loaded the " where ": " got * r.n " " r.item (fuel ? " with " fuel " Coal" : "") (got < sets ? ". It didn't take all " sets * r.n : ""))
    loop 8 {                                  ; is it going, and making the right thing?
        if station.stop != "" || !McRead()
            return ""
        if station.mp.busy {
            made := StMatch([station.mp.job], StMakes(where))
            if made != "" && made != r.item
                StSay("Careful: the " where " says it's making " made)
            return ""
        }
        station.io.Wait(300)
    }
    StSay("The " where " is loaded but doesn't say it's running: have a look")
    return ""
}

McFuelFor(sets, inside) => Max(0, Ceil((sets - inside) / 2))

; How many the bag has of an ingredient (its card), or of Coal to burn (name "").
McCount(name, where) {
    if name = ""
        return station.mp.coal
    station.card := McFind(name, where)
    return IsObject(station.card) ? station.card.n : 0
}

; Presses +1 / +10 until `want` of it has gone in (name "" = Coal as fuel). How much a press
; loads shows on the bag's number after it. Returns how much went in.
McPress(want, name, where) {
    left := want, by1 := 0, by10 := 0, misses := 0, n := McCount(name, where)
    while left > 0 && n > 0 && misses < 2 && A_Index < 150 && station.stop = "" {
        tens := by1 && left >= (by10 ? by10 : 10 * by1)
        if by1 && !tens && left < by1         ; (a press is more than what's still wanted)
            break
        at := name = "" ? station.mp.fuel : station.card
        if !IsObject(at)
            break
        StClick(tens ? at.ten : at.one, 120)
        now := n
        loop 6 {                              ; (also when it was stopped: what went in must be counted)
            if !IsObject(p := station.io.ReadMach())
                break
            station.mp := p
            now := McCount(name, where)
            if now >= 0 && now < n
                break
            station.io.Wait(150)
        }
        if now < 0 || now >= n {
            misses++
            continue
        }
        d := n - now, left -= d, n := now, misses := 0
        if tens
            by10 := d
        else
            by1 := d
        CraftSetHave(name = "" ? "Coal" : name, n)
    }
    return want - left
}

; ---------------------------------------------------------------- your bag

BagRun() {
    if !IsObject(p := station.io.ReadBag()) {
        station.io.Wait(0)
        if station.stop != ""
            return
        station.io.Key("f")
        station.io.Wait(500)
        if station.stop != "" || !IsObject(p := McLook("ReadBag")) {
            if station.stop = ""
                station.stop := "the inventory (F) didn't open"
            return
        }
    }
    StTip("Reading your bag")
    loop 3 {
        if p.on
            break
        StClick(p.tab, 300)
        if station.stop != "" || !IsObject(q := McLook("ReadBag"))
            return
        p := q
    }
    if !p.on {
        station.stop := "the MATERIALS tab didn't open"
        return
    }
    loop 60
        if !McScroll(&p, -1, "ReadBag")
            break
    found := CiMap(), seen := Map(), known := StItems(), jumped := false, unread := 0
    loop 100 {
        overlap := false
        for c in p.items {
            if seen.Has(c.name) {
                overlap := true
                continue
            }
            seen[c.name] := true
            name := StMatch(c.reads, known, 0.3)
            if name = ""
                name := BagNewName(c.reads)
            if name = "" || c.n < 0 {
                unread++
                StSay(name = "" ? "Couldn't make out the name '" c.reads[1] "'" : "Couldn't count your " name)
                continue
            }
            found[name] := c.n
        }
        if A_Index > 1 && !overlap
            jumped := true
        if !McScroll(&p, 1, "ReadBag")
            break
    }
    if station.stop != ""
        return
    if !found.Count {
        station.stop := "found no materials in your bag"
        return
    }
    CraftRemember()
    if unread || jumped {                     ; (not all of it was read: the rest keeps its old numbers)
        for name, n in found
            CraftSetHave(name, n)
    } else
        craft.have := found
    if jumped
        StSay("The list moved more than a screen at once, so some items may be missing")
    station.note := "Read your bag: " found.Count " materials" (unread ? ", " unread " couldn't be read" : "")
    CraftChanged()
    station.io.Key("f")                       ; (closes it again)
}

; An item the recipes don't name (most creature drops): taken over when its name reads
; like words. The screen reader takes the "tin" of "Chitin" and "Plating" for "bn".
BagNewName(reads) {
    for text in reads {
        name := StrReplace(text, "bn", "tin")
        if !RegExMatch(name, "^[A-Z][a-z]{2,}( [A-Z][a-z]{2,}){0,4}$")
            continue
        craft.extra[name] := true
        s := ""
        for v in craft.extra
            s .= (s = "" ? "" : "|") v
        CraftIni(s, "Plan", "OtherItems")
        return name
    }
    return ""
}

; ---------------------------------------------------------------- the window's list: what's running

; "I took it out" (got) / "Forget it", for the selected job in the third tab's list.
McJobDone(got, *) {
    row := CraftPicked(craft.lvSt, craft.stRows)
    if !IsObject(row) || !IsObject(row.job) {
        craft.win.Opt("+OwnDialogs")
        MsgBox("Select a line that's in a machine first (it says ready, or how long it still takes).", "Unsungfield crafting")
        return
    }
    CraftRemember()
    for j in craft.jobs.Clone()
        if McJobsText([j]) = McJobsText([row.job]) {
            McForget(j)
            if got
                StGot(j.item, j.left)
            break
        }
    CraftChanged()
}

; ---------------------------------------------------------------- self test: a pretend machine and bag

; takes = [{name, set}], set = how many one +1 loads. cap = the most that fits in of one thing.
; made = {item: recipe}: runs as soon as a whole recipe is in, and is done when the test says so.
class McFake {
    __New(title, takes, bag, opt := "") {
        this.title := title, this.takes := takes, this.bag := bag, this.top := 0, this.in := Map(), this.coal := 0, this.wood := 0
        this.tab := "wood", this.mode := "crush", this.out := 0, this.busy := "", this.shown := true, this.cap := 9999, this.power := 0, this.stuck := false
        if IsObject(opt)
            for k, v in opt.OwnProps()
                this.%k% := v
    }
    Read() => ""
    Open() => ""
    Wait(ms) {
    }
    Cards() {                                 ; (the ones you have first, like the game)
        list := []
        for has in [true, false]
            for t in this.takes
                if (this.bag.Get(t.name, 0) > 0) = has
                    list.Push(t)
        return list
    }
    Wheel(x, y, dir) {
        this.top := Max(0, Min((this.takes.Length - 1) // 4 - 1, this.top + dir))
    }
    ReadMach() {
        if !this.shown
            return ""
        s := "mach|" StrReplace(this.title, "r", "i", , , 1) "|1766|283`njob|" StrUpper(this.busy) "`nstate|" (this.busy = "" ? "idle" : "busy") "`nin"
        n := 0
        for k, v in this.in
            if v && ++n <= 4
                s .= "|" v
        loop 4 - Min(4, n)
            s .= "|0"
        s .= "`nout|" this.out "|0|0`nfuel|" this.coal "|" this.wood "|" this.tab "|1202|410|1259|473|1304|473`ncoal|" (this.tab = "coal" ? this.bag.Get("Coal", 0) : -1)
            . "`nstored|" this.out "|200`ncollect|1690|449|" (this.out > 0)
        if this.title = "Crusher"
            s .= "`nmode|" this.mode "|1202|485|1315|485|" this.power "|" this.power
        cards := this.Cards()
        loop 8 {
            i := this.top * 4 + A_Index
            if i <= cards.Length
                s .= Format("`nitem|{}|x|{}|{}|{}|{}|{}", StrReplace(cards[i].name, "tin", "bn"), this.bag.Get(cards[i].name, 0)
                    , 1000 + i, 600 + (A_Index - 1) // 4, 2000 + i, 600 + (A_Index - 1) // 4)
        }
        return McParse(s "`nlist|1420|850")
    }
    Click(x, y) {
        if x = 1766
            this.shown := false
        else if x = 1202 && y = 410
            this.tab := "coal"
        else if x = 1202 || x = 1315
            this.mode := x = 1202 ? "crush" : "flatten"
        else if x = 1690 && !this.stuck
            this.bag[this.makes] := this.bag.Get(this.makes, 0) + this.out, this.out := 0
        else if x = 1259 || x = 1304 {
            n := Min(this.bag.Get("Coal", 0), x = 1259 ? 1 : 10)
            this.bag["Coal"] := this.bag.Get("Coal", 0) - n, this.coal += n
        } else if x > 1000 && x < 3000 && y >= 600 {
            t := this.Cards()[Mod(x, 1000)], n := t.set * (x > 2000 ? 10 : 1)
            n := Min(n, this.bag.Get(t.name, 0), this.cap - this.in.Get(t.name, 0))
            this.bag[t.name] := this.bag.Get(t.name, 0) - n, this.in[t.name] := this.in.Get(t.name, 0) + n
            this.Go()
        }
    }
    Go() {
        for r in craft.recs
            if r.mach = this.title && (this.coal + this.wood || this.power) {
                all := r.ings.Length = this.Kinds()
                for g in r.ings
                    all := all && this.in.Get(g.name, 0) >= g.n
                if all {
                    this.busy := r.item, this.makes := r.item, this.of := r
                    return
                }
            }
    }
    Kinds() {
        n := 0
        for k, v in this.in
            n += v > 0
        return n
    }
    Finish(lost := 0) {                       ; the test's clock: the job is done
        sets := 99999
        for g in this.of.ings
            sets := Min(sets, this.in[g.name] // g.n)
        for g in this.of.ings
            this.in[g.name] -= sets * g.n
        this.out := sets * this.of.n - lost, this.busy := "", this.shown := true, this.coal := Max(0, this.coal - Ceil(sets / 2))
        for j in craft.jobs
            j.end := A_NowUTC
    }
    In_() {
        s := ""
        for k, v in this.in
            if v
                s .= " " v " " k
        return s = "" ? " nothing" : s
    }
}

; An inventory of `rows` rows of six, of which two show.
class BagFake {
    __New(items) {
        this.items := items, this.shown := false, this.on := false, this.top := 0
    }
    Wait(ms) {
    }
    Key(k) {
        this.shown := !this.shown
    }
    Click(x, y) {
        this.on := true
    }
    Wheel(x, y, dir) {
        this.top := Max(0, Min((this.items.Length - 1) // 6 - 1, this.top + dir))
    }
    ReadBag() {
        if !this.shown
            return ""
        s := "bag|" this.on "|1124|540`nlist|1280|700"
        if this.on
            loop 12
                if (i := this.top * 6 + A_Index) <= this.items.Length
                    s .= Format("`nitem|{}|{}|{}", this.items[i][1], this.items[i][2], 565 + (A_Index - 1) // 6 * 133)
        return BagParse(s)
    }
}

McSelfTest(Say) {
    Set(what, goals, have := "") {
        LoadRecipes()
        craft.goals := [], craft.have := CiMap(), craft.jobs := [], craft.undo := [], station.stop := ""
        for g in goals
            craft.goals.Push({name: g[1], n: g[2]})
        CraftChanged()
    }
    Visit(what) {
        station.stop := ""
        StRun("craft")
        jobs := "", skipped := ""
        for j in craft.jobs
            jobs .= " " j.left " " j.item " (" (McLeft(j) ? "running" : "ready") ")"
        for v in station.skipped
            skipped .= " [" v.item ": " v.why "]"
        Say("machine " what ": " RegExReplace(StSummary("craft"), "about [\d:]+", "about ...") skipped "`n  in it:" station.io.In_() ", " station.io.coal " Coal, " station.io.wood " Wood"
            . " / window " (station.io.shown ? "open" : "closed") " / jobs:" (jobs = "" ? " none" : jobs) " / queued: " CraftText(craft.goals) " / have: " CraftText(craft.have))
    }
    T(list*) {
        out := []
        for v in list
            out.Push({name: v[1], set: v[2]})
        return out
    }
    ores := T(["Aluminium Ore", 2], ["Tin Ore", 2], ["Ferrite Ingot", 2], ["Steel Ingot", 2], ["Ferrite Ore", 2], ["Copper Ore", 2], ["Pyrite Ore", 2]
            , ["Golden Ore", 2], ["Ferrite Dust", 1], ["Copper Dust", 1], ["Tin Ingot", 1], ["Coal", 1], ["Copper Ingot", 2])
    ; the helper's answer for the real Furnace shots (12/02)
    p := McParse("mach|Furnace|1766|283`nauto|AUTO OFF`njob|ALUHINIUH INGOT`nstate|busy`nin|2|0|0|0`nout|0|0|0`nfuel|0|4|coal|1202|410|1259|473|1304|473`ncoal|0`nstored|0|200`ncollect|1690|449|0"
        . "`nitem|Aluminium Ore|2 1 Alumnium Ingci >|8|1122|674|1170|674`nlist|1420|850")
    Say("machine shot: " StMatch([p.title], MACHINES) " making " StMatch([p.job], StMakes("Furnace")) ", busy " p.busy ", " p.fuel.coal " Coal " p.fuel.wood " Wood in it, " p.items[1].n " " p.items[1].name)

    Set("", [["Ferrite Ingot", 14]])
    station.io := McFake("Furnace", ores, Map("Ferrite Ore", 60, "Coal", 20, "Tin Ore", 4))
    Visit("14 ingots")
    Say("  the plan meanwhile: " craft.plan.steps.Length " steps, " McComing("Ferrite Ingot") " coming")
    station.io.shown := true, Visit("...back too early")
    station.io.Finish(), Visit("...back when ready")
    Set("", [["Steel Ingot", 3]])
    station.io := McFake("Furnace", ores, Map("Ferrite Ingot", 10, "Coal", 10), {wood: 4})
    Visit("an alloy, with Wood in it already")
    Set("", [["Ferrite Ingot", 30]])
    station.io := McFake("Furnace", ores, Map("Ferrite Ore", 60, "Coal", 3))
    Visit("Coal for 6 only")
    station.io.Finish(2), Visit("...2 went missing, no Coal left")
    Set("", [["Ferrite Ingot", 30]])
    station.io := McFake("Furnace", ores, Map("Ferrite Ore", 60, "Coal", 30), {cap: 24})
    Visit("it only takes 24 ore")
    Set("", [["Ferrite Ingot", 5]])
    station.io := McFake("Furnace", ores, Map("Ferrite Ore", 60, "Wood", 50))
    Visit("Wood but no Coal")
    station.io := McFake("Furnace", ores, Map("Ferrite Ore", 60, "Coal", 9), {out: 7, makes: "Tin Ingot"})
    Visit("something of yours in it")
    Set("", [["Ferrite Ingot", 5]])
    station.io := McFake("Furnace", ores, Map("Coal", 9), {out: 7, makes: "Tin Ingot", stuck: true})
    Visit("COLLECT does nothing")
    Set("", [["Ferrite Plate", 4], ["Gravel", 5]])
    crush := T(["Ferrite Ingot", 1], ["Stone", 1], ["Coal", 1], ["Gravel", 2])
    station.io := McFake("Crusher", crush, Map("Ferrite Ingot", 9, "Stone", 9), {power: 500})
    Visit("a Crusher on cables")
    station.io.Finish(), Visit("...next job")
    Say("machine saved: " RegExReplace(IniRead(CRAFT_INI, "Plan", "InMachines", ""), "\d{14}", "(time)"))

    Set("", [["Crusher", 1]])
    craft.have["Wood"] := 99
    items := [["Advanced Circuit~Advan ced Circuit", 4], ["Aegis Driver Core~Aegis C)river Core", 1], ["Aluminium Ore~Aluminium Ore", 10], ["Anomaly Alloy~Anomaly Alloy", 548]
            , ["Armored Tread~Armored Tread", 299], ["Assembly Core~Assembly Core", 32], ["Basic Circuit~Basic Circuit", 5], ["Blue Crystal Shard~Blue Crystal Sh ard", 5]
            , ["Chibn Plate~Chibn Plate", 39], ["Crystal Circuit~Crystal Circuit", 3], ["Darksteel Platng~C)arksteel Plabng", 146], ["Ferrite Ingot~Ferrite Ingot", 10]
            , ["Steel Ingot~Steel Ingot", 22], ["Stone~Stone", 58], ["Tin Ore~Tin Ore", 10]]
    station.io := BagFake(items)
    StRun("bag")
    Say("bag: " StSummary("bag") " have: " CraftText(craft.have) " / window " (station.io.shown ? "open" : "closed"))
    for v in station.log
        Say("  " SubStr(v, 11))
    craft.goals := [], craft.have := CiMap(), craft.jobs := [], craft.extra := CiMap(), station.io := "", station.stop := "", station.log := [], station.note := ""
}
