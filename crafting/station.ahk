#Requires AutoHotkey v2.0
; ================================================================ crafting: the stations
; Part of crafting.ahk. The one part of the crafting module that clicks in the game, and
; only when you ask: F5 or its buttons, with you standing next to a station.
;   - craft: makes the queue's steps that belong at this station
;   - scan: goes through every recipe it shows, for the ingredient names the Codex
;     doesn't give and for how many of everything you have
; It never runs together with the AFK run. Every step is checked on the screen: a recipe
; is crafted only when the window says it's the picked one, CRAFT is pressed again only
; after the ingredients went down, and when something isn't as expected it stops.
; The helper's "station" request reads the window (Read-Station in unsungfield_helper.ps1).

; io = how it reads and clicks (the self test puts a pretend station there),
; tabOf = item -> the tab it was found in, done = what this run made
station := {on: false, stop: "", now: "", mode: "", io: "", tabOf: CiMap(), note: "", mp: "", card: "", skipped: [], log: [], made: [], names: 0}
STATIONS := ["Crafting Station", "Turret Workbench", "Weaponsmithing Workbench", "Attachment Station"]

; ---------------------------------------------------------------- reading the window

; The helper's lines as an object, "" when no station's window is open.
StParse(out) {
    p := {title: "", tabs: [], cards: [], pick: "", ings: [], list: "", qty: "", btn: ""}
    loop parse out, "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        switch f[1] {
            case "title": p.title := f[2]
            case "tab": p.tabs.Push({name: f[2], x: Integer(f[3]), y: Integer(f[4]), on: f[5] = "1"})
            case "card": p.cards.Push({name: f[2], x: Integer(f[3]), y: Integer(f[4]), state: f[5], whole: f[6] = "1"})
            case "list": p.list := {x: Integer(f[2]), y: Integer(f[3])}
            case "pick": p.pick := f[2]
            case "ing": p.ings.Push({reads: StrSplit(f[2], "~"), have: Integer(f[3]), need: Integer(f[4]), ok: f[5] = "1", big: f[6] = "1"})
            case "qty": p.qty := {n: Integer(f[2]), minus: {x: Integer(f[3]), y: Integer(f[4])}, plus: {x: Integer(f[5]), y: Integer(f[6])}, max: {x: Integer(f[7]), y: Integer(f[8])}}
            case "btn": p.btn := {text: f[2], x: Integer(f[3]), y: Integer(f[4]), green: f[5] = "1"}
        }
    }
    return IsObject(p.list) ? p : ""
}

; Letters and digits only, with the ones the screen reader mixes up made the same.
StPlain(s) {
    s := RegExReplace(StrLower(s), "[^a-z0-9]")
    for pair in [["1", "l"], ["i", "l"], ["0", "o"], ["5", "s"], ["8", "b"]]
        s := StrReplace(s, pair[1], pair[2])
    return s
}

; The name in `names` that's nearest to one of the readings ("" = none is near enough,
; or two are equally near). "Titanium Alloy..." is matched on the part that shows.
StMatch(reads, names, most := 0.4) {
    static plain := Map()
    best := "", bd := 9, second := 9, seen := []
    for text in reads {
        cut := InStr(text, ".."), a := StPlain(cut ? SubStr(text, 1, cut - 1) : text)
        if StrLen(a) >= 3
            seen.Push({a: a, n: StrLen(a), cut: cut})
    }
    for name in names {
        d := 9
        if !plain.Has(name)
            plain[name] := StPlain(name)
        for t in seen {
            b := t.cut ? SubStr(plain[name], 1, t.n) : plain[name], long := Max(t.n, StrLen(b))
            if Abs(t.n - StrLen(b)) <= long * most
                d := Min(d, Lev(t.a, b) / long)
        }
        if d < bd
            second := bd, bd := d, best := name
        else if d < second && name != best
            second := d
    }
    return bd <= most && (bd = 0 || second - bd >= 0.07) ? best : ""
}

; Every item the planner knows, made or gathered or only ever an ingredient.
StItems() {
    seen := CiMap(), list := []
    Add(name) {
        if !seen.Has(name) && !craft.holes.Has(name)
            seen[name] := true, list.Push(name)
    }
    for r in craft.recs {
        Add(r.item)
        for g in r.ings
            Add(g.name)
    }
    for name in craft.raw
        Add(name)
    for name in craft.extra                   ; (seen in your bag)
        Add(name)
    return list
}

; What a station makes.
StMakes(where) {
    seen := CiMap(), list := []
    for r in craft.recs
        if r.mach = where && !seen.Has(r.item)
            seen[r.item] := true, list.Push(r.item)
    return list
}

StSorted(list) {
    s := ""
    for v in list
        s .= Format("{:06}", v) ","
    return Sort(RTrim(s, ","), "N R D,")
}

; The recipe of `item` at this station whose amounts are the ones on the screen.
; per = how many crafts the shown amounts are for. "" = none fits.
StRecipe(item, where, p, &per) {
    shown := [], per := 1
    for g in p.ings
        shown.Push(g.need)
    for k in (IsObject(p.qty) && p.qty.n > 1 ? [1, p.qty.n] : [1])
        for r in craft.by.Get(item, []) {
            if r.mach != where || r.ings.Length != shown.Length
                continue
            needs := []
            for g in r.ings
                needs.Push(g.n * k)
            if StSorted(needs) = StSorted(shown) {
                per := k
                return r
            }
        }
    return ""
}

; Learns what the picked recipe shows: the ingredients' names where the Codex has only
; icons, and how many of each you have. Returns {r, ings: [{name, have, need}]} (need =
; for one craft, name "" = not recognised), or why not as a text.
StLearn(item, where, p) {
    for g in p.ings
        if g.need < 1
            return "couldn't read its amounts"
    if !IsObject(r := StRecipe(item, where, p, &per))
        return "its amounts aren't the ones in recipes.txt (the game was updated?)"
    all := StItems(), got := [], known := CiMap(), own := []
    for g in r.ings
        if !craft.holes.Has(g.name)
            known[g.name] := g.n, own.Push(g.name)
    for g in p.ings {
        ; (first among this recipe's own ingredients, with the same amount)
        name := StMatch(g.reads, own)
        if name = "" || known[name] * per != g.need
            name := r.holes ? StMatch(g.reads, all) : ""
        if name = "" && r.holes && g.big && g.reads.Length > 1 && g.reads[1] == g.reads[2] && RegExMatch(g.reads[1], "^[A-Z][a-z]{2,}( [A-Z][a-z]{2,}){0,3}$")
            name := g.reads[1]                ; (clearly read, twice the same: an item the Codex's recipes don't name)
        if name != "" && r.holes && CraftNeeds(name, item)
            name := ""
        got.Push({name: name, have: g.have, need: g.need // per})
    }
    if !r.holes
        loop 2                                ; badly read ones: the nearest of those left with the same amount, or the only one left
            for i, g in got {
                if g.name != ""
                    continue
                left := []
                for name in own
                    if known[name] = g.need && !StNamed(got, name)
                        left.Push(name)
                g.name := left.Length = 1 ? left[1] : StMatch(p.ings[i].reads, left, 0.65)
            }
    if r.holes {
        given := [], used := Map()
        for slot in r.ings {                  ; the Codex's order has the amounts; a name goes to the first free slot of its amount
            given.Push("")
            for i, g in got
                if !used.Has(i) && g.name != "" && g.need = slot.n {
                    given[given.Length] := g.name, used[i] := true
                    break
                }
        }
        before := r.holes
        for i, slot in r.ings                 ; (a name you gave stays when the screen didn't settle that slot)
            if given[i] = "" && !craft.holes.Has(slot.name) && !StIn(slot.name, given)
                given[i] := slot.name
        NameIngredients(r, given)
        if r.holes < before {
            station.names += before - r.holes
            line := ""
            for v in given
                line .= (A_Index > 1 ? "|" : "") v
            CraftIni(line, "Names", r.id)
        }
    }
    for g in got
        if g.name != "" && g.have >= 0
            CraftSetHave(g.name, g.have)
    return {r: r, ings: got}
}

StNamed(got, name) {
    for g in got
        if g.name = name
            return true
    return false
}

StIn(name, list) {
    for v in list
        if v = name
            return true
    return false
}

; The machine a "[G] Open Furnace | Fuel 0 | Ready 0" note is for, "" = none (a station's).
StMachine(text) {
    for word in StrSplit(RegExReplace(text, "[^A-Za-z]+", " "), " ")
        for name in ["Furnace", "Crusher", "Refinery", "Infuser", "Burner", "Purifier", "Drill", "Recycler"]
            if StrLen(word) >= 5 && Lev(StPlain(word), StPlain(name)) <= 2
                return name
    return RegExMatch(text, "i)\b(Fuel|Ready)\b") ? "machine" : ""
}

; ---------------------------------------------------------------- reading and clicking for real

class StReal {
    Read() {
        if !Client(&cx, &cy, &cw, &ch)
            return ""
        return StParse(Helper("station", cx, cy, cw, ch))
    }
    ReadMach() => Client(&cx, &cy, &cw, &ch) ? McParse(Helper("machine", cx, cy, cw, ch)) : ""
    ReadBag() => Client(&cx, &cy, &cw, &ch) ? BagParse(Helper("bag", cx, cy, cw, ch)) : ""
    Key(k) => PressKey(k)
    Click(x, y) => ClickAt(x, y)
    Wheel(x, y, dir) {
        MouseMove x, y, 0
        Sleep 25
        Nudge()
        Click dir > 0 ? "WheelDown" : "WheelUp"
    }
    ; G, but only where the game's note at the bottom says it opens a station. "" = pressed, else why not.
    Open() {
        if !Client(&cx, &cy, &cw, &ch)
            return "Roblox's window can't be read"
        for mode in ["light", "dark"]
            for l in Ocr(cx + cw * 0.2, cy + ch * 0.8, cw * 0.26, ch * 0.13, mode, 2) {
                if !InStr(l.text, "Open ")
                    continue
                what := StMachine(l.text)
                if what != "" && !IndexOf(MACHINES, what)
                    return "you're next to a " what ": only stations, the Furnace and the Crusher can be done so far"
                PressKey("g")
                return ""
            }
        return "no station or machine in reach: stand next to one, so its [G] Open note shows"
    }
    ; Waits, then makes sure it may go on: Roblox in front, and your hands off the mouse and keys.
    Wait(ms) {
        until_ := A_TickCount + ms, since := A_TickCount
        loop {
            if station.stop != ""
                return
            if !WinActive(ROBLOX) {
                station.stop := "Roblox isn't the window in front any more"
                return
            }
            idle := A_TimeIdlePhysical >= 400 || A_TimeIdlePhysical > A_TickCount - station.began
            if !idle && A_TickCount - since > 8000 {
                station.stop := "you're using the mouse or keyboard"
                return
            }
            if idle && A_TickCount >= until_
                return
            Sleep 20
        }
    }
}

; ---------------------------------------------------------------- the run

; F5 and the buttons. mode: craft / scan.
StToggle(mode, *) {
    if station.on
        station.stop := "you stopped it"
    else
        SetTimer(StStart.Bind(mode), -10)
}

StStart(mode) {
    if station.on
        return
    if running
        return StTell("The AFK run is on: stop it with F1 first. Crafting never clicks while it runs.")
    if hud.edit
        HudDone()
    if !craft.recs.Length
        return StTell("crafting\recipes.txt is missing.")
    if !WinExist(ROBLOX)
        return StTell("Roblox isn't open.")
    if mode = "craft" && !craft.goals.Length && !craft.jobs.Length
        return StTell("Nothing is queued. Queue something in the planner first.")
    try WinActivate(ROBLOX)
    if !WinWaitActive(ROBLOX, , 2)
        return StTell("Couldn't switch to Roblox: click into it, then press F5.")
    station.io := StReal(), station.on := true, station.stop := "", station.began := A_TickCount + 1000
    StShow()
    Log("crafting station: " (mode = "scan" ? "reading every recipe" : mode = "bag" ? "reading the bag" : "crafting the queue") " started")
    try StRun(mode)
    catch as e {
        Problem("crafting station: " e.Message " (line " e.Line ")")
        station.stop := "an error: " e.Message
    }
    station.on := false, station.now := ""
    sum := StSummary(mode)
    Log("crafting station: " sum)
    StSay(sum), StTell(sum)
    CraftChanged()
    StShow()
}

; The steps of the plan that are made at `where` ("" = at any station).
StSteps(where) {
    list := []
    for s in craft.plan.steps
        if where = "" ? IndexOf(STATIONS, s.r.mach) > 0 : s.r.mach = where
            list.Push(s)
    return list
}

StRun(mode) {
    station.mode := mode, station.made := [], station.names := 0, station.skipped := [], station.log := [], station.count := 0, station.note := ""
    craft.plan := CraftPlan()
    if mode = "bag"
        return BagRun()
    if !IsObject(p := StOpen(mode = "craft"))
        return
    if p.HasProp("fuel")
        return McRun(p)
    where := StMatch([p.title], STATIONS)
    if where = "" {
        station.stop := "this window's title reads '" p.title "', which isn't a station I know"
        return
    }
    CraftRemember()                           ; (Undo in the planner goes back to before this run)
    StSay((mode = "scan" ? "Reading every recipe of the " : "Crafting at the ") where)
    if mode = "scan"
        StScan(where)
    else
        StCraft(where)
}

; The open station's window (G opens it), "" = there's none. mach = a machine's will do too.
StOpen(mach := false) {
    if IsObject(p := station.io.Read()) || (mach && IsObject(p := station.io.ReadMach())) || IsObject(p := StLook())
        return p
    if station.stop != ""
        return ""
    if (why := station.io.Open()) != "" {
        station.stop := why
        return ""
    }
    loop 10 {
        station.io.Wait(300)
        if station.stop != ""
            return ""
        if IsObject(p := station.io.Read()) || (mach && IsObject(p := station.io.ReadMach()))
            return p
    }
    station.stop := "pressed G, but no window opened that I can read"
    return ""
}

; Reads the window; a miss is read again (a frame in between, a menu fading in).
StLook() {
    loop 3 {
        if IsObject(p := station.io.Read())
            return p
        station.io.Wait(150)
        if station.stop != ""
            return ""
    }
    return ""
}

StClick(at, wait := 250) {
    station.io.Wait(0)
    if station.stop = "" {
        station.io.Click(at.x, at.y)
        station.io.Wait(wait)
    }
}

; What the list shows, to see whether scrolling still moves it.
StListKey(p) {
    s := ""
    for c in p.cards
        s .= c.name "@" c.y "|"
    return s
}

; One notch of the wheel over the list; false = it's at the end.
StScroll(&p, dir) {
    was := StListKey(p)
    loop 2 {                                  ; (a notch the game missed is tried once more)
        station.io.Wait(0)
        if station.stop != ""
            return false
        station.io.Wheel(p.list.x, p.list.y, dir)
        station.io.Wait(250)
        if station.stop != "" || !IsObject(q := StLook())
            return false
        p := q
        if StListKey(p) != was
            return true
    }
    return false
}

StTop(&p) {
    loop 60
        if !StScroll(&p, -1)
            return
}

StTab(&p) {
    for t in p.tabs
        if t.on
            return A_Index
    return 0
}

; Switches to tab i. false = it didn't get picked.
StGoTab(&p, i) {
    loop 2 {
        if StTab(&p) = i
            return true
        if i > p.tabs.Length
            return false
        StClick(p.tabs[i])
        if station.stop != "" || !IsObject(q := StLook())
            return false
        p := q
    }
    return StTab(&p) = i
}

; Clicks a card and waits until the page shows its recipe. Returns the item, "" = unclear.
StPick(&p, c, makes) {
    want := StMatch([c.name], makes)
    StClick(c)
    loop 6 {
        if station.stop != "" || !IsObject(q := StLook())
            return ""
        p := q, got := StMatch([p.pick], makes)
        if got != "" && (want = "" ? A_Index > 1 : got = want)
            return got
        station.io.Wait(200)
    }
    return got
}

; Finds `item` in the list and picks it. "" = done, else why not.
StFind(&p, item, where) {
    makes := StMakes(where)
    if StMatch([p.pick], makes) = item
        return ""
    n := p.tabs.Length, first := station.tabOf.Get(item, 0) || StTab(&p) || 1
    loop Max(n, 1) {
        tab := n ? Mod(first - 2 + A_Index, n) + 1 : 0
        if tab && !StGoTab(&p, tab)
            continue
        StTop(&p)
        loop 80 {
            for c in p.cards {
                if StMatch([c.name], makes) != item
                    continue
                if c.state = "locked"
                    return "locked: it needs a tech" (craft.by[item][1].tech = "" ? "" : " (" craft.by[item][1].tech ")")
                if StPick(&p, c, makes) = item {
                    station.tabOf[item] := tab
                    return ""
                }
                break                         ; (clicked something else: look on further down)
            }
            if station.stop != "" || !StScroll(&p, 1)
                break
        }
        if station.stop != ""
            return station.stop
    }
    return "not found in this station's list"
}

; ---------------------------------------------------------------- crafting the queue

StCraft(where) {
    skip := CiMap()
    loop 500 {
        s := ""
        for t in StSteps(where)
            if !skip.Has(t.item) {
                s := t
                break
            }
        if !IsObject(s) || station.stop != ""
            return
        item := s.item
        if !IsObject(p := StOpen())
            return
        why := StFind(&p, item, where)
        if station.stop != ""
            return
        if why = "" {
            StTip("Crafting " s.times " x " item)
            got := StLearn(item, where, p)
            craft.plan := CraftPlan()         ; (your real stock can change what's still to do)
            if !IsObject(got)
                why := got
            else {
                n := 0
                for t in StSteps(where)
                    if t.item = item
                        n := t.times
                if !n
                    continue
                most := 999999
                for g in got.ings
                    most := Min(most, g.have // g.need)
                can := Min(n, most)
                if !can
                    why := "missing " StMissing(got)
                else if !IsObject(p.btn) || !p.btn.green
                    why := "the button says " (IsObject(p.btn) && p.btn.text != "" ? p.btn.text : "nothing")
                else {
                    k := StMake(&p, item, where, got, can, can = most)
                    if station.stop != ""
                        return
                    if !k
                        why := "couldn't set the amount"
                    else
                        continue              ; (the plan is worked out again: more of it, or the next step)
                }
            }
        }
        skip[item] := true, station.skipped.Push({item: item, why: why})
        StSay("Skipped " item ": " why)
    }
}

StMissing(got) {
    s := ""
    for g in got.ings
        if g.have >= 0 && g.have < g.need
            s .= (s = "" ? "" : ", ") (g.need - g.have) " " (g.name = "" ? "of an unnamed ingredient" : g.name)
    return s = "" ? "an ingredient" : s
}

; Makes up to n of the picked recipe with one press of CRAFT, and checks that the
; ingredients went down. Returns how many times it crafted.
; all = n is as many as the ingredients allow (what the MAX button picks).
StMake(&p, item, where, got, n, all) {
    k := 1
    if IsObject(p.qty) {
        k := StAmount(&p, Min(n, 50), all && n <= 50)
        if !k || station.stop != "" || StMatch([p.pick], StMakes(where)) != item || !IsObject(p.btn) || !p.btn.green
            return 0
    }
    StClick(p.btn, 150)
    halt := station.stop, station.stop := ""  ; (stopped right after the press: still see what it made)
    made := StWent(&p, item, where, got, k)
    if halt != ""
        station.stop := halt
    if !made {
        StSay("Pressed CRAFT for " item ", but couldn't see it being made")
        if station.stop = ""
            station.stop := "pressed CRAFT for " item ", but the ingredients didn't go down"
        return 0
    }
    StMade(got.r, k)
    StSay("Made " k * got.r.n " " item)
    return k
}

; Sets the amount to k (all = that's what MAX gives). Returns what it's on, 0 = couldn't.
StAmount(&p, k, all) {
    loop 4 {
        q := p.qty.n
        if q < 1
            return 0
        if q = k
            return k
        if A_Index = 1 && k > 6 && all {
            StClick(p.qty.max)
        } else
            loop Min(50, Abs(k - q)) {
                StClick(k > q ? p.qty.plus : p.qty.minus, 40)
                if station.stop != ""
                    return 0
            }
        station.io.Wait(200)
        if station.stop != "" || !IsObject(v := StLook()) || !IsObject(v.qty)
            return 0
        p := v
    }
    return p.qty.n >= 1 && p.qty.n < k ? p.qty.n : 0
}

; Did the press work? The ingredients go down (or, the window having closed, after opening it again).
StWent(&p, item, where, got, k) {
    loop 12 {
        station.io.Wait(250)
        if station.stop != ""
            return false
        if !IsObject(q := station.io.Read()) {
            if A_Index < 5
                continue
            if !IsObject(q := StOpen()) || StFind(&q, item, where) != ""
                return false
        }
        p := q
        if p.ings.Length != got.ings.Length
            continue
        for i, g in p.ings
            if g.have >= 0 && got.ings[i].have >= 0 && g.have < got.ings[i].have {
                for j, v in p.ings            ; what's left, straight from the screen
                    if got.ings[j].name != "" && v.have >= 0
                        CraftSetHave(got.ings[j].name, v.have)
                return true
            }
    }
    return false
}

; It was made: off the queue, and what the queue doesn't want itself goes to what you
; have. (The ingredients were already taken off, from the screen.)
StMade(r, times) {
    station.made.Push({item: r.item, n: times * r.n})
    StGot(r.item, times * r.n)
}

; `out` of an item is yours now: off the queue, and the rest to what you have.
StGot(item, out) {
    i := 1, was := craft.plan
    while out && i <= craft.goals.Length {
        g := craft.goals[i]
        if g.name != item {
            i++
            continue
        }
        d := Min(g.n, out), g.n -= d, out -= d
        if !g.n
            craft.goals.RemoveAt(i)
    }
    if out
        CraftSetHave(item, craft.have.Get(item, 0) + out)
    CraftChanged()
    CraftCount(was)
}

; ---------------------------------------------------------------- reading every recipe

StScan(where) {
    makes := StMakes(where), seen := CiMap()
    if !IsObject(p := StLook())
        return
    n := p.tabs.Length
    loop Max(n, 1) {
        tab := A_Index
        if n && !StGoTab(&p, tab) {
            if station.stop != ""
                return
            StSay("Couldn't open tab " tab)
            continue
        }
        StTop(&p)
        loop 80 {
            for c in p.cards.Clone() {
                item := StMatch([c.name], makes)
                if item = "" && !c.whole || item != "" && seen.Has(item)
                    continue
                item := StPick(&p, c, makes)
                if station.stop != ""
                    return
                if item = "" || seen.Has(item)
                    continue
                seen[item] := true, station.tabOf[item] := tab, station.count := seen.Count
                StTip("Reading recipes: " seen.Count " of " makes.Length)
                got := StLearn(item, where, p)
                if !IsObject(got)
                    station.skipped.Push({item: item, why: got}), StSay(item ": " got)
                else
                    for i, g in got.ings
                        if g.name = ""
                            StSay(item ": didn't recognise '" p.ings[i].reads[1] "'")
            }
            if !StScroll(&p, 1)
                break
        }
        if station.stop != ""
            return
    }
}

; ---------------------------------------------------------------- what it says

StSummary(mode) {
    if station.stop = "" && station.note != ""
        return station.note "."
    s := station.stop = "" ? "Done" : "Stopped: " station.stop
    if mode = "bag"
        return s "."
    if mode = "scan" {
        if station.HasProp("count") && station.count
            s .= ". Read " station.count " recipes, " station.names " new ingredient name" (station.names = 1 ? "" : "s")
    } else {
        sum := CiMap(), t := ""
        for m in station.made
            sum[m.item] := sum.Get(m.item, 0) + m.n
        for item, n in sum
            t .= (t = "" ? "" : ", ") n " " item
        s .= t = "" ? ". Nothing made" : ". Made " t
        if station.HasProp("skipped") && station.skipped.Length
            s .= ". Skipped " station.skipped.Length
    }
    return s "."
}

StSay(text) {
    station.log.Push(FormatTime(, "HH:mm:ss") "  " text)
    StShow()
}

; A small note over the game, above the stations' and machines' windows (it would be in the way of reading them).
StTip(text) {
    if !(station.io is StReal)
        return
    station.now := text
    HudShow()
    if HudUp()                                ; (the crafting card says it)
        ToolTip()
    else
        StNote(text "   (F5 stops it)")
}

StNote(text) {
    if !Client(&cx, &cy, &cw, &ch)
        return
    CoordMode "ToolTip", "Screen"
    ToolTip text, cx + cw // 2 - 160, cy + Round(ch * 0.085)
}

; The same once it's over, or can't start: shown for a while, and in the window.
StTell(text) {
    station.told := text
    if WinActive(ROBLOX)
        HudSay(text) ? ToolTip() : (StNote(text), SetTimer(() => ToolTip(), -7000))
    StShow()
}

; ---------------------------------------------------------------- the window's third tab

StBuild(g, list) {
    CraftHead(list, 20, 62, 600, "CRAFT IN THE GAME")
    t := g.Add("Text", "x20 y84 w1120 h84 Background" TH.bg, "Stand next to a station or machine and press F5 (or the button). F5 also stops it. At a station it makes the queue's steps that belong there. "
        . "At a Furnace or Crusher it collects what's ready, loads the next step with Coal and lets go: press F5 there again when it's ready.`n"
        . "'Read every recipe' goes through a station's list, for the ingredient names the Codex doesn't give (a few minutes). "
        . "'Read my bag' counts your materials and replaces the numbers you entered. Neither crafts anything.")
    t.SetFont("s9 c" TH.dim)
    list.Push(t)
    CraftBtn(list, "x20 y176 w240 h36", "Craft the queue here (F5)", (*) => StToggle("craft"), true)
    CraftBtn(list, "x270 y176 w200 h36", "Read every recipe", (*) => StToggle("scan"))
    CraftBtn(list, "x480 y176 w200 h36", "Read my bag", (*) => StToggle("bag"))
    craft.stStatus := g.Add("Text", "x20 y226 w1120 h40 Background" TH.bg)
    craft.stStatus.SetFont("s10 c" TH.text)
    list.Push(craft.stStatus)
    CraftHead(list, 20, 278, 500, "IN THE MACHINES, AND THE QUEUE'S STEPS")
    craft.lvSt := CraftList(list, 20, 298, 550, 430, [210, 170, 150])
    CraftBtn(list, "x20 y738 w170 h32", "I took it out", McJobDone.Bind(true))
    CraftBtn(list, "x200 y738 w170 h32", "Forget it", McJobDone.Bind(false))
    CraftHead(list, 590, 278, 500, "LAST RUN")
    craft.lvStLog := CraftList(list, 590, 298, 550, 430, [526])
}

StShow() {
    if !IsObject(craft.win)
        return
    craft.stStatus.Value := station.on ? "Running. F5 stops it."
        : station.HasProp("told") ? station.told : "Not running."
    rows := []
    for j in craft.jobs
        rows.Push({job: j, text: FmtInt(j.left) " " j.item, mach: j.mach, state: McLeft(j) ? "in it, " McWhen(j) " left" : "ready to collect"})
    for s in craft.plan.steps
        if IndexOf(STATIONS, s.r.mach) || IndexOf(MACHINES, s.r.mach)
            rows.Push({job: "", text: FmtInt(s.out) " " s.item, mach: s.r.mach, state: StReady(s)})
    craft.stRows := rows
    CraftFill(craft.lvSt, rows, 1, (v) => [v.text, v.mach, v.state])
    rows := []
    for i, v in station.log
        rows.InsertAt(1, v)
    CraftFill(craft.lvStLog, rows, 1, (v) => [v])
}

; The countdowns in the list, while it's on screen.
StTick() {
    if IsObject(craft.win) && craft.jobs.Length && craft.tab = "station" && DllCall("IsWindowVisible", "ptr", craft.win.Hwnd)
        StShow()
}

; Does what you have cover a step? (only as good as the stock the planner knows)
StReady(s) {
    for g in s.r.ings
        if craft.holes.Has(g.name)
            return "read when you get there"
    for g in s.r.ings
        if craft.have.Get(g.name, 0) < g.n * s.times
            return "needs more " g.name
    return "ready"
}

; ---------------------------------------------------------------- self test: a pretend station

; Stands in for the game: a list that scrolls, tabs, amounts and a CRAFT button, with the
; screen reader's usual slips in the names. tabs = [[{item, ings: {name: need}, qty, locked}, ...], ...]
class StFake {
    __New(title, tabs, have) {
        this.title := title, this.tabs := tabs, this.have := have, this.tab := 1, this.top := 0
        this.sel := 1, this.q := 1, this.shown := false, this.clicks := 0, this.crafts := "", this.dead := false, this.shuts := false
    }
    Slip(s) => StrReplace(StrReplace(StrReplace(s, "g", "q"), "1", "I"), "ti", "t")
    Open() {
        this.shown := true
        return ""
    }
    Wait(ms) {
    }
    ReadMach() => ""
    Wheel(x, y, dir) {
        this.top := Max(0, Min(this.tabs[this.tab].Length * 96 - 450, this.top + dir * 130))
        this.top := Max(0, this.top)
    }
    Most(r) {
        n := 9999
        for name, need in r.ings
            n := Min(n, this.have.Get(name, 0) // need)
        return n
    }
    Read() {
        if !this.shown
            return ""
        s := "title|" this.Slip(this.title) "`n"
        for t in this.tabs
            s .= Format("tab|T{}|{}|516|{}`n", A_Index, 800 + 73 * A_Index, A_Index = this.tab)
        for r in this.tabs[this.tab] {
            y0 := Max(535, 541 + (A_Index - 1) * 96 - this.top), y1 := Min(985, 541 + (A_Index - 1) * 96 - this.top + 86)
            if y1 - y0 > 20
                s .= Format("card|{}|1012|{}|{}|{}`n", this.Slip(r.item), (y0 + y1) // 2, r.locked ? "locked" : this.Most(r) ? "ready" : "missing", y1 - y0 > 78)
        }
        r := this.tabs[this.tab][this.sel]
        s .= "list|982|769`npick|" this.Slip(r.item) "`n"
        for name, need in r.ings
            s .= Format("ing|{}~{}|{}|{}|{}|1`n", this.Slip(name), StrReplace(name, "r", "i"), this.have.Get(name, 0), need * this.q, this.have.Get(name, 0) >= need * this.q)
        if r.qty
            s .= "qty|" this.q "|1174|921|1306|921|1358|921`n"
        return StParse(s "btn|" (this.Most(r) >= this.q ? "CRAFT|1550|921|1" : "MISSING MATERIALS|1432|921|0"))
    }
    Click(x, y) {
        this.clicks++
        r := this.tabs[this.tab][this.sel]
        if y = 516
            this.tab := (x - 800) // 73, this.top := 0, this.sel := 1, this.q := 1
        else if y < 990 && x = 1012 {
            i := (y - 541 + this.top) // 96 + 1
            this.sel := i, this.q := 1
        } else if x = 1174
            this.q := Max(1, this.q - 1)
        else if x = 1306
            this.q := this.q + 1
        else if x = 1358
            this.q := Max(1, this.Most(r))
        else if x = 1550 && !this.dead {
            for name, need in r.ings
                this.have[name] -= need * this.q
            this.crafts .= " " this.q "x" r.item
            if this.shuts
                this.shown := false, this.sel := 1, this.q := 1
        }
    }
}

StSelfTest(Say) {
    global CRAFT_INI
    ; what the helper read on the real screenshots (12/02): the names have to come out right
    for item in ["Iron Pickaxe", "Iron Axe", "Wood Block", "Wood Slab", "Wood Pillar", "Small Wood Block", "Wood Plate", "Wood Wedge"]
        craft.hide[item] := true              ; (as if the Codex showed these only as icons: the station has to name them)
    LoadRecipes()
    for t in [["Crafting Station", "Wood Block", "title|Craf6ng Staton`nlist|1|1`npick|Wood Block`ning|Wood~Wood|2|1|1|1`nqty|1|1174|921|1306|921|1358|921`nbtn|CRAFT x4|1550|921|1"]
            , ["Crafting Station", "Mine Drill", "title|Craf6ng Staton`nlist|1|1`npick|Mine Drill`ning|Copper In got~Copper Ingot|0|4|0|1`ning|Ferrite Ingot~Ferrite Ingot|10|8|1|1`ning|Raw Crystal~Raw Crystal|23|3|1|1"]
            , ["Crafting Station", "Iron Pickaxe", "title|Craf6ng Staton`nlist|1|1`npick|Iron Pickaxe`ning|Ferrite got~Ferrite Ingot|10|3|1|1`ning|Stone~Stone|58|5|1|1`ning|Wood~Wood|2|3|0|1"]
            , ["Crafting Station", "PT-FMK1 Power Frame", "title|Craf6ng Staton`nlist|1|1`npick|PT-FMKI Power Frame`ning|Heuv Bdliqic...~Heo, Ballistic...|135|4|1|0`ning|Darksteel Platina~Darksteel Plating|146|6|1|0`ning|Flite Circuit~Flite Circuit|319|3|1|0`ning|Gas Canister~Gas Canister|435|3|1|0`ning|Hy&aulic Piston~Hydraulic Piston|646|4|1|0`ning|Mini Reactor~Mini Reactor|157|1|1|0`ning|Mithril Innnt~Mithril Innot|0|4|0|0`ning|9mer Ratterv~Sa mej Bartel v|504|2|1|0`ning|fitmium Allov...~Titanitllh Allov...|0|10|0|0`ning|Walker Rrain~Walker Rrain|39|1|1|0`ning|Walker r-nnt~Walker r-nnt|214|2|1|0"]] {
        p := StParse(t[3]), where := StMatch([p.title], STATIONS), item := StMatch([p.pick], StMakes(where))
        got := item = "" ? "?" : StLearn(item, where, p), s := ""
        if IsObject(got)
            for g in got.ings
                s .= (s = "" ? "" : ", ") (g.name = "" ? "??" : g.name) " " g.have "/" g.need
        Say("station shot: " where " / " item (item = t[2] ? "" : "  WRONG") ": " (IsObject(got) ? s : got))
    }
    for t in ["[G] Open Crafing", "[GI Open Fumace I Fuel O I Ready O", "[G] Open Attachments"]
        Say("station note '" t "': " (StMachine(t) || "a station"))
    Say("station saved: Iron Pickaxe = " IniRead(CRAFT_INI, "Names", "Iron Pickaxe @ Crafting Station", "(none)"))
    Card(item, qty, ings*) {
        m := Map(), i := 1
        while i < ings.Length
            m[ings[i]] := ings[i + 1], i += 2
        return {item: item, qty: qty, ings: m, locked: false}
    }
    Tabs() {
        machines := []
        for r in craft.recs                   ; some machines, as the game would list them
            if r.mach = "Crafting Station" && StIn(r.item, ["Crusher", "Metallurgic Infuser", "Refinery Machine", "Water Pump", "Water Tank", "Steam Turbine"]) {
                m := Map()
                for g in r.ings
                    m[g.name] := g.n
                machines.Push({item: r.item, qty: false, ings: m, locked: false})
            }
        return [[Card("Iron Pickaxe", false, "Ferrite Ingot", 3, "Stone", 5, "Wood", 3), Card("Iron Axe", false, "Ferrite Ingot", 3, "Stone", 4, "Wood", 3)]
              , [Card("Wood Block", true, "Wood", 1), Card("Wood Slab", true, "Wood", 1), Card("Wood Pillar", true, "Wood", 1), Card("Small Wood Block", true, "Wood", 1), Card("Wood Plate", true, "Wood", 1), Card("Wood Wedge", true, "Wood", 1)]
              , machines]
    }
    Run(what, mode, goals, have, tweak := "") {
        LoadRecipes()                         ; (no names learned by the run before)
        craft.goals := [], craft.have := CiMap(), station.stop := "", station.tabOf := CiMap()
        for g in goals
            craft.goals.Push({name: g[1], n: g[2]})
        station.io := StFake("Crafting Station", Tabs(), have)
        if tweak
            tweak(station.io)
        StRun(mode)
        skipped := ""
        for v in station.skipped
            skipped .= " [" v.item ": " v.why "]"
        Say("station " what ": " StSummary(mode) " In the game:" (station.io.crafts = "" ? " nothing" : station.io.crafts) skipped " / still queued: " CraftText(craft.goals) " / have: " CraftText(craft.have))
    }
    stock() => Map("Wood", 40, "Stone", 100, "Ferrite Ingot", 30, "Copper Ingot", 10, "Steel Ingot", 1, "Aluminium Ingot", 1)
    Run("reads every recipe", "scan", [], stock())
    Run("crafts a queue", "craft", [["Iron Axe", 2], ["Crusher", 1], ["Wood Plate", 100]], stock())
    Run("amounts", "craft", [["Wood Block", 160], ["Small Wood Block", 16]], stock())
    Run("too little wood", "craft", [["Wood Block", 400]], stock())
    Run("the window shuts after each craft", "craft", [["Iron Axe", 2]], stock(), (io) => io.shuts := true)
    Run("CRAFT does nothing", "craft", [["Iron Axe", 2]], stock(), (io) => io.dead := true)
    Run("locked", "craft", [["Crusher", 1], ["Iron Axe", 1]], stock(), LockAll)
    LockAll(io) {
        for r in io.tabs[3]
            r.locked := true
    }
    Run("another window", "craft", [["Iron Axe", 1]], stock(), (io) => io.title := "Shop")
    station.io := "", station.stop := "", station.log := [], craft.goals := [], craft.have := CiMap()
}
