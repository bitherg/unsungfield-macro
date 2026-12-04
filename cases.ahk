; ================================================================ title cases
; Part of unsungfield_macro.ahk (it #Includes this file). Opens title cases with money
; while the run waits for rebirths, for players without the Auto Title Case pass:
; MENU > Cosmetics > TITLES > CASE, "Skip animation" ticked, then the batches picked on the
; Title cases page one after another, OK on the results after each. (Duplicates pay XP, but
; not on Peaceful servers.) The window stays open through rebirths.
;
; It takes turns with the tech tree, which would cover it: every few minutes (CaseTurn) the
; window is closed, the counts are read and Ascend is tried, then it's back to the cases.
;
; Where things are: found by the window's words (CaseLayout), at any size. Or at the positions
; set by hand (CASE_POS, CaseCal), once all nine are there ("own positions": at.cal).
;
; What gets clicked: "Open with Robux" has the same buttons right under "Open with money".
; So a batch is only clicked with TITLES and CASE the picked tabs (PETS has cases for Ascend
; Credit and Robux), the button green there at that moment and its spot between the two headings
; (with own positions: if those can be read). The results say how many were opened
; ("Results  (x50000)"): if that's another batch than the one clicked, no more are opened in this run.

; The batches as the window has them, left to right.
CASE_BATCHES := [["x1", 1, "$5,000"], ["x10", 10, "$50K"], ["x100", 100, "$500K"], ["x500", 500, "$2.5M"]
               , ["x1K", 1000, "$5M"], ["x5K", 5000, "$25M"], ["x10K", 10000, "$50M"], ["x50K", 50000, "$250M"]]
CASE_BURST := 5000           ; ms of opening per tick (the day panel, alerts and the weapon check come in between)
CASE_STAY  := 45             ; s: an ascension / a buy due sooner than this is waited for in the tree
CASE_VISIT := 120000         ; ms a look at the tree may last while there's nothing to buy (Ascend not possible after all)

; The positions to set by hand: [cfg name, what it's called, what to do first, what to hover over].
; (POSITIONS in the macro has the same names, for the ini.)
CASE_POS := [["cMenu",   "MENU",              "", "the MENU button, left of the hotbar"]
           , ["cCos",    "Cosmetics",         "Click MENU. ", "Cosmetics in the menu"]
           , ["cTitles", "TITLES",            "Click Cosmetics. ", "the TITLES tab"]
           , ["cCase",   "CASE",              "Click TITLES. ", "the CASE tab under it"]
           , ["cSkip",   "Skip animation",    "Click CASE. ", "the box left of 'Skip animation'"]
           , ["cX1",     "x1, with money",    "", "the middle of x1 under 'Open with MONEY' (not Robux)"]
           , ["cX50K",   "x50K, with money",  "", "the middle of x50K under 'Open with MONEY' (not Robux)"]
           , ["cOk",     "OK on the results", "Click x1 ($5,000) and wait for the results. ", "the OK button"]
           , ["cClose",  "X (close)",         "Click OK. ", "the X in the window's top right corner"]]
casePosQueue := []           ; "Set them one by one": what's still to come (cfg names)

cs := NewCases()

; open: the Cosmetics window is up (by us), "?" = not known yet; at: where its parts are (CaseLayout)
; visit: it's the tech tree's turn, since visitAt, with ascTries rounds of Ascend; treeAt: when that's next
; next: no opening before then; fail: windows that didn't come, in a row; last: the batch clicked last
; rest / miss: per batch, not before then / clicks without results in a row; sure: batches whose results had the right number
; okUp: with own positions, how far above the one for OK its top strip is (CaseOkTop); clicked: waiting for results
NewCases() => {open: "?", at: "", checked: false, visit: true, visitAt: A_TickCount, clicks0: 0, ascTries: 0, treeAt: 0
             , next: 0, fail: 0, last: 0, rest: Map(), miss: Map(), sure: Map(), okUp: "", clicked: false
             , opened: 0, off: "", going: false, trying: false}

; The batches picked, as numbers in CASE_BATCHES, smallest first: "5,8" -> [5, 8].
CasePicks(str := "cfg") {
    list := "," StrReplace(str == "cfg" ? cfg.caseSizes : str, " ") ",", picks := []
    loop CASE_BATCHES.Length
        if InStr(list, "," A_Index ",")
            picks.Push(A_Index)
    return picks
}
CaseNames(picks) {
    names := ""
    for k in picks
        names .= (A_Index = 1 ? "" : ", ") CASE_BATCHES[k][1]
    return names
}
CasesOn() => cfg.autoCases && CasePicks().Length > 0
CaseStopped() => aborting || paused || !(running || cs.trying)
; Whether the run needs the tech tree at all.
CaseTreeUsed() => cfg.autoAscend || cfg.autoUpgrade && order.Length

; Whose turn it is among the picked batches: the one after `last` that isn't resting, 0 = all are.
CaseNext(picks, last, rest, now) {
    for later in [true, false]
        for k in picks
            if (k > last) = later && !(rest.Has(k) && rest[k] > now)
                return k
    return 0
}

; ---------------------------------------------------------------- whose turn it is

; True: open cases on this tick. Otherwise the tech tree has its turn (or nothing can be opened now).
CaseTurn() {
    now := A_TickCount
    if !CasesOn() || cs.off != "" || now < cs.next
        return false
    if !CaseTreeUsed()
        return true
    if !cs.visit {
        if now < cs.treeAt
            return true
        ; Time to look: the counts first, so the upgrades know whether the next buy is affordable.
        cs.visit := true, cs.visitAt := now, cs.ascTries := 0, cs.clicks0 := clicks
        Trace("cases: the tech tree's turn (counts, upgrades, ascending)")
        SetStatus("Checking the rebirths and whether you can ascend")
        if EnsureAscTab()
            CheckCounts()
        return false
    }
    if CaseBuying()
        return false
    r := Rates()
    gap := CaseGap(counts, r.recentMin != "" && r.recentMin > 0 ? r.recentMin : r.rebMin, cfg.autoAscend
        , cfg.autoUpgrade && order.Length ? waitCost : "", cfg.caseCheckMin)
    spent := now - cs.visitAt
    if !CaseVisitDone(spent, lastReadOk >= cs.visitAt, !cfg.autoAscend || clicks > cs.clicks0 || cs.ascTries >= 4, gap)
        return false
    if gap < CASE_STAY                   ; (waited long enough: it can't ascend or buy after all)
        gap := cfg.caseCheckMin * 60
    cs.visit := false, cs.treeAt := now + Round(gap * 1000)
    Trace(Format("cases: done in the tree after {} s, back to it in {} s", Round(spent / 1000), Round(gap)))
    return true
}

; In the middle of buying skills (as TickBody has it: a fresh tree is bought into first).
CaseBuying() => cfg.autoUpgrade && order.Length
    && (upgradeState = "progress" || upgradeState = "" || upgradeState = "retry" && retries < 3)

; Seconds of cases until the tree is needed: checkMin minutes, or sooner when the next
; ascension or the skill being saved up for is due before that (rate: rebirths a minute, "" = not known yet).
CaseGap(c, rate, ascend, cost, checkMin) {
    s := checkMin * 60
    if rate = ""
        return Min(s, 60)
    if !IsObject(c) || rate <= 0
        return s
    if ascend
        s := Min(s, Max(0, AscCost(c.asc) - c.reb) / rate * 60 * 0.9)
    if cost != ""
        s := Min(s, Max(0, cost - c.reb) / rate * 60 * 0.9)
    return s
}

; Whether the tree's turn is over: the counts read and Ascend tried, or neither worked for 20 s
; (no ASCENSION tab before your first ascension, say), and nothing due in a moment. An ascension
; that stays "due" (other skills not maxed yet) is given up on after CASE_VISIT.
CaseVisitDone(spent, read, tried, gap) {
    if !(read && tried) && spent < 20000
        return false
    return gap >= CASE_STAY || spent >= CASE_VISIT
}

; While cases are opened the rebirths are only seen every few minutes: how long without
; new ones is normal then (ms), for the stuck alert and the stuck restart.
CaseQuiet() => CasesOn() && cs.off = "" ? Round(cfg.caseCheckMin * 60000 * 2.5) : 0

; ---------------------------------------------------------------- opening them

; One tick's worth. True if anything was opened.
CaseStep(ms := CASE_BURST, most := 0) {
    sc := TraceScope("CaseStep", CaseNames(CasePicks()) "  window " (cs.open = "?" ? "not known" : cs.open ? "open" : "closed"))
    CaseStatus()
    if !CaseReady() {
        if CaseStopped() || cs.off != ""
            return sc.Ret(false)
        cs.fail++
        wait := Min(5, cs.fail)
        cs.next := A_TickCount + wait * 60000
        if cs.fail >= 2
            NoteProblem("cases", "title cases: can't get to MENU > Cosmetics > TITLES > CASE - trying again every few minutes")
        DebugShot("no_case_window")
        SetStatus("Title cases: the case window didn't come up - trying again in " wait " min")
        return sc.Ret(false)
    }
    cs.fail := 0, end := A_TickCount + ms, n := 0
    while !CaseStopped() && A_TickCount < end && (!most || n < most) {
        picks := CasePicks()
        if !(k := CaseNext(picks, cs.last, cs.rest, A_TickCount)) {
            for q in picks               ; (none of them can be had now: the rest of the run goes on meanwhile)
                cs.next := A_Index = 1 ? cs.rest[q] : Min(cs.next, cs.rest[q])
            break
        }
        r := CaseOpenOne(k)
        if r = "opened" {
            n++, cs.last := k, cs.miss[k] := 0
            if noted.Has("cases")
                noted.Delete("cases")
            CaseStatus()
            continue
        }
        if r = "lost"
            break
        ; Clicked twice without results, or not green at all: not enough money, most likely.
        ; That batch rests, the others go on.
        cs.miss[k] := (cs.miss.Has(k) ? cs.miss[k] : 0) + (r = "off" ? 2 : 1)
        if cs.miss[k] >= 2 {
            b := CASE_BATCHES[k], wait := Min(5, cs.miss[k] // 2)
            cs.rest[k] := A_TickCount + wait * 60000, cs.last := k
            Note("cases", "title cases: " b[1] " (" b[3] ") doesn't open - not enough money? Trying it again every few minutes")
            SetStatus("Title cases: " b[1] " didn't open (not enough money?) - trying it again in " wait " min")
        }
    }
    return sc.Out(n " opened", n > 0)
}

CaseStatus() => SetStatus("Opening title cases (" CaseNames(CasePicks()) ")" (cs.opened ? ": " FmtInt(cs.opened) " so far" : ""))

; Gets the window to the case page with Skip animation ticked. False if it can't.
CaseReady() {
    if cs.open = 1 && IsObject(cs.at) && cs.checked {
        st := CaseLook()
        if st = "results"                ; (left over from the last tick)
            return CaseOk()
        if st != "gone" && CaseTicked()
            return true
    }
    cs.checked := false
    if !CaseFind() {
        if CaseStopped() || !CloseTree(false) || !CaseOpenWindow()
            return false
    }
    ; TITLES first (its own CASE / COLLECTION / STYLE row comes with it), then CASE.
    for tab in ["TITLES", "CASE"] {
        loop 3 {
            if CaseStopped()
                return false
            if CaseTab(tab)
                break
            if A_Index = 3
                return false
            Trace("cases: " tab " isn't the picked tab - clicking it")
            ClickAt(CaseSpot(tab)*)
            Sleep cfg.delay
            if !CaseFind()
                return false
        }
    }
    if CaseLook() = "results" && (!CaseOk() || !CaseFind())
        return false
    ; The batches have to be in the money row, or nothing gets clicked.
    for k in CasePicks() {
        if why := CaseRowDoubt(cs.at, k) {
            Trace("cases: not clicking anything: " why)
            if cs.at.cal
                NoteProblem("casepos", "title cases: your positions for x1 / x50K aren't in the 'Open with money' row - set them again")
            return false
        }
    }
    loop 3 {
        if CaseTicked()
            break
        if A_Index = 3 {                 ; (it still works, just slower)
            NoteProblem("caseskip", "title cases: couldn't tick 'Skip animation' - opening them with the animation")
            break
        }
        if CaseStopped()
            return false
        Trace("cases: ticking Skip animation")
        ClickAt(CaseSpot("skip")*)
        CaseRest()                       ; (off the box: the game's own cursor would cover the X)
        Sleep cfg.delay
    }
    cs.checked := true
    st := CaseLook()
    return !CaseStopped() && st != "gone" && st != "results"
}

; The mouse away from the buttons (they're darker under it), onto an empty spot.
CaseRest() {
    Sleep 40
    spot := CaseSpot("rest")
    MouseMove spot[1], spot[2], 0
    Nudge()
}

; One batch: click it, wait for the results, OK. "opened", "miss" (no results), "off" (the
; button isn't green) or "lost" (the window went away, was covered, or it's time to stop).
CaseOpenOne(k) {
    b := CASE_BATCHES[k]
    st := CaseLook(k)
    if st = "wait"
        st := CaseAwait((x) => x != "wait", 800, k)
    if st = "wait" && !CaseStopped()
        return "off"
    if st != "case"
        return CaseLost("the case page isn't there (" st ")")
    spot := CaseSpot("batch", k)
    ClickAt(spot*)
    if CursorStuck(spot*) {
        FreeMouse("title cases")
        return CaseLost("the mouse was locked")
    }
    CaseRest()
    cs.clicked := true                   ; (OK's green there means results from here on)
    st := CaseAwait((x) => x = "results", CaseTicked() ? 4000 : 15000, k)
    if st = "results" && cs.at.cal && cs.okUp = ""
        CaseOkTop()
    cs.clicked := false
    if CaseStopped() && st != "results"
        return "lost"
    if st = "gone"
        return CaseLost("the window went away after the click")
    if st != "results"
        return "miss"
    ; This batch's first results in this run: is it the one that was picked?
    if !cs.sure.Has(k) {
        n := CaseResults()
        if n && n != b[2] {
            cs.off := "the results said x" n ", not " b[1]
            Problem("title cases: clicked " b[1] " but " cs.off " - no more cases in this run")
            DebugShot("case_wrong_batch")
            SetStatus("Title cases stopped: " cs.off)
            CaseOk()
            return "lost"
        }
        Trace("cases: the results say x" (n ? n : "? (unreadable)"))
        if n
            cs.sure[k] := true
    }
    cs.opened += b[2]
    if !CaseOk()
        CaseLost("the results stayed up after OK")
    return "opened"
}

CaseLost(why) {
    Trace("cases: " why " - looking for the window again")
    cs.checked := false
    return "lost"
}

; OK on the results. It's drawn over the case page's AUTO OPEN button (a gamepass): only its
; top strip, which is above that one, is clicked, so a click that comes late hits nothing.
CaseOk() {
    if cs.at.cal && cs.okUp = "" && CaseLook() = "results"
        CaseOkTop()
    loop 3 {
        if CaseStopped() || CaseLook() != "results"
            break
        ClickAt(CaseSpot("ok")*)
        if CaseAwait((x) => x != "results", 2500) != "results"
            break
    }
    st := CaseLook()
    return st != "results" && st != "gone"
}

; With an own position for OK, which can be anywhere on it: how far up its top strip is.
; Followed upwards left of the word "OK", as long as it's green. Only with the results showing.
CaseOkTop(px := "") {
    spot := CaseSpot("ok"), u := cs.at.u, pts := [], n := 0
    loop 30
        pts.Push(spot[1] - 40 * u, spot[2] - (A_Index - 1) * 2 * u)
    for c in (px ? px : Pixels)(pts*) {
        if ButtonKind(c) != "green"
            break
        n := A_Index
    }
    cs.okUp := n ? Max(0, Round(((n - 1) * 2 - 5) * u)) : 0
    Trace("cases: OK's top strip is " cs.okUp " px above the position set for it")
}

; Waits until done(what CaseLook says) is true; returns what's showing at the end ("gone" only after 3 looks in a row).
CaseAwait(done, ms, k := 0) {
    t0 := A_TickCount, gone := 0, st := "wait"
    while A_TickCount - t0 < ms && !CaseStopped() {
        st := CaseLook(k)
        if st != "gone" && done(st)
            return st
        gone := st = "gone" ? gone + 1 : 0
        if gone >= 3
            return st
        Sleep 40
    }
    return st = "gone" ? "wait" : st
}

; ---------------------------------------------------------------- the window

; Opens it: the MENU button left of the hotbar, then Cosmetics in what pops up.
CaseOpenWindow() {
    SetStatus("Title cases: opening MENU > Cosmetics")
    if IsObject(c := CaseCal())
        return CaseOpenCal(c)
    loop 2 {
        m := CaseMenuLines()
        if !m.cos {
            if !m.menu {
                Trace("cases: no MENU button to be seen")
                return false
            }
            ClickAt(MidX(m.menu), MidY(m.menu))
            if CursorStuck(MidX(m.menu), MidY(m.menu)) {
                FreeMouse("title cases")
                continue
            }
            Sleep cfg.delay
            m := CaseMenuLines()
        }
        if CaseStopped()
            return false
        if !m.cos {
            Trace("cases: MENU is open but Cosmetics can't be read")
            continue
        }
        ClickAt(MidX(m.cos), MidY(m.cos))
        t0 := A_TickCount
        while A_TickCount - t0 < 3000 && !CaseStopped() {
            Sleep 250
            if CaseFind()
                return true
        }
    }
    return false
}

; The same at your own positions. (A menu that was open already is closed by the first click on MENU.)
CaseOpenCal(c) {
    loop 3 {
        for spot in [c.p.cMenu, c.p.cCos] {
            if CaseStopped()
                return false
            ClickAt(spot*)
            if CursorStuck(spot*)
                FreeMouse("title cases")
            Sleep cfg.delay
        }
        t0 := A_TickCount
        while A_TickCount - t0 < 2000 && !CaseStopped() {
            if CaseCalUp(c, Pixels)
                return CaseFind()
            Sleep 100
        }
    }
    return CaseFind()
}

; The MENU button and, with the menu open, its Cosmetics.
CaseMenuLines() {
    m := {menu: "", cos: ""}
    if !Client(&cx, &cy, &cw, &ch)
        return m
    for mode in ["light", "dark"] {
        for l in Ocr(cx + cw * 0.2, cy + ch * 0.7, cw * 0.3, ch * 0.3, mode, 2) {
            if !m.menu && RegExMatch(l.text, "i)^\W*MENU\W*$")
                m.menu := l
            if !m.cos && RegExMatch(l.text, "i)^\W*Cosmetics\W*$")
                m.cos := l
        }
        if m.menu && m.cos
            break
    }
    return m
}

; Looks for the window (cs.at, cs.open): at your own positions if they're all set, else by its
; words. False: it isn't up.
CaseFind() {
    c := CaseCal(), up := IsObject(c) && CaseCalUp(c, Pixels)
    lines := MiddleLines("light")
    at := CaseLayout(lines, up ? c : "")
    if !at || !at.results && !(at.money && at.robux)      ; (something was missed: the other way of reading too)
        at := CaseLayout(Joined(lines, MiddleLines("dark")), up ? c : "")
    cs.at := at, cs.open := at ? 1 : 0
    if at && IsObject(c) && !up
        Note("casepos", "title cases: the Cosmetics window isn't where your positions say - using the ones it finds itself")
    Trace("cases: " (at ? "the window: " CaseStr(at) : "the Cosmetics window isn't up"))
    return at ? true : false
}

; Closes the window if it's up (the auto attack and the tech tree need the screen). False if it stays.
CloseCases() {
    if !cs.open || !CasesOn() && cs.open = "?"
        return true
    if !CaseFind()
        return true
    cs.checked := false
    loop 3 {
        if aborting
            return false
        ClickAt(CaseSpot("close")*)
        Sleep cfg.delay
        if !CaseFind()
            return true
    }
    NoteProblem("caseclose", "title cases: the Cosmetics window won't close")
    return false
}

; OCR lines -> the window: {x, y: the middle of the word TITLES, u: its size (1 = 2560x1440),
; money, robux, skip: the lines with those words ("" = not there), results: the results page,
; cal: by your own positions}, or "". With those (own), only the lines are looked for.
CaseLayout(lines, own := "") {
    Find(re, ok) {
        for l in lines
            if RegExMatch(l.text, re) && ok(l)
                return l
        return ""
    }
    if IsObject(own)
        at := {x: own.x, y: own.y, u: own.u, cal: true, p: own.p}
    else {
        if !(t := Find("i)^\W*TITLES\W*$", (l) => true))
            return ""
        ; (PETS in the same row, and the window's title above them: not the menu's Cosmetics, not a word in the chat)
        if !(pets := Find("i)^\W*PETS\W*$", (l) => Abs(MidY(l) - MidY(t)) <= t.h && l.x > t.x + 2 * t.w))
            return ""
        at := {x: MidX(t), y: MidY(t), u: (MidX(pets) - MidX(t)) / 310, cal: false}
        if at.u < 0.4 || at.u > 3 || !Find("i)^\W*Cosmetics\W*$", (l) => Abs(at.y - MidY(l) - 46 * at.u) <= 8 * at.u && l.x < at.x)
            return ""
    }
    Inside(l) => l.x > at.x && l.x < at.x + 800 * at.u && l.y > at.y && l.y < at.y + 620 * at.u
    at.money := Find("i)open\s*with\s*money", Inside), at.robux := Find("i)open\s*with\s*robux", Inside)
    at.skip := Find("i)skip\s*anim", Inside)
    at.results := Find("i)^\W*Results\b", (l) => Abs(MidY(l) - at.y - 98 * at.u) <= (at.cal ? 30 : 12) * at.u) ? true : false
    return at
}

CaseStr(at) => Format("{}TITLES at {},{} size {:.3f}, money {}, robux {}, skip {}{}", at.cal ? "(own positions) " : "", at.x, at.y, at.u
    , at.money ? MidY(at.money) : "-", at.robux ? MidY(at.robux) : "-", at.skip ? at.skip.x "," MidY(at.skip) : "-", at.results ? ", the results" : "")

; Your own positions on the screen: {p: name -> [x, y], x, y, u} as in CaseLayout, or why not
; ("" = none set). Another window place and size can be given (a screenshot's).
CaseCal(cx := "", cy := "", cw := "", ch := "") {
    n := 0, spots := {}
    for d in CASE_POS
        n += cfg.%d[1]%X != "" && cfg.%d[1]%Y != "" ? 1 : 0
    if n < CASE_POS.Length
        return n ? n " of " CASE_POS.Length " set" : ""
    if cw = "" && !Client(&cx, &cy, &cw, &ch)
        return "Roblox isn't open"
    for d in CASE_POS
        spots.%d[1]% := [cx + Round(cfg.%d[1]%X * cw), cy + Round(cfg.%d[1]%Y * ch)]
    return CaseCalCheck(spots)
}

; The layout the nine spots make, or what's wrong with them. Judged by how they lie to each
; other, not by size: heights as shares of the way from TITLES down to Skip animation.
CaseCalCheck(p) {
    w := p.cX50K[1] - p.cX1[1], h := p.cSkip[2] - p.cTitles[2]
    if w < 100
        return "x50K has to be to the right of x1"
    if h < 100
        return "Skip animation has to be under TITLES"
    Down(name) => (p.%name%[2] - p.cTitles[2]) / h
    ; (measured: CASE 0.10, the money row 0.63, the Robux row 0.86, OK 1.12 to 1.22, X -0.09)
    for d in [["cCase", 0.04, 0.2, "CASE has to be right under TITLES"], ["cX1", 0.52, 0.75, "x1 isn't in the 'Open with money' row"]
            , ["cX50K", 0.52, 0.75, "x50K isn't in the 'Open with money' row"], ["cOk", 1.02, 1.35, "OK isn't where the results have it"]
            , ["cClose", -0.2, -0.03, "X isn't in the window's top right corner"]]
        if Down(d[1]) < d[2] || Down(d[1]) > d[3]
            return d[4]
    if p.cClose[1] < p.cX50K[1] || p.cTitles[1] > p.cX1[1]
        return "X isn't in the window's top right corner"
    return {p: p, x: p.cTitles[1], y: p.cTitles[2], u: Min(w / 457.8, h / 479), cal: true}
}

; Whether the window is up at your own positions: its X, and the blue title bar left of that.
CaseCalUp(c, px) {
    x := c.p.cClose[1], y := c.p.cClose[2], u := c.u, plain := 0
    for i, q in px(x - 45 * u, y, x - 250 * u, y, x - 500 * u, y
                 , x, y, x - 9 * u, y, x + 9 * u, y, x, y - 9 * u, x, y + 9 * u) {
        if i > 3
            plain += ButtonKind(q) = "gray" ? 1 : 0
        else if (q & 0xFF) - (q >> 16 & 0xFF) < 40 || (q & 0xFF) < 80
            return false
    }
    return plain >= 2
}

; A spot in the window as [x, y]: measured on the 2560x1440 screenshots, from the word TITLES,
; or one of your own positions.
CaseSpot(what, k := 1, at := "") {
    static spots := Map("TITLES", [0, 0], "CASE", [0, 48], "close", [771, -45], "skip", [274, 479], "rest", [500, 479], "ok", [355, 543])
    static own := Map("TITLES", "cTitles", "CASE", "cCase", "close", "cClose", "skip", "cSkip", "rest", "cSkip", "ok", "cOk")
    a := at ? at : cs.at
    if a.cal {
        if what = "batch"
            return [Round(a.p.cX1[1] + (a.p.cX50K[1] - a.p.cX1[1]) * (k - 1) / 7), Round(a.p.cX1[2] + (a.p.cX50K[2] - a.p.cX1[2]) * (k - 1) / 7)]
        o := a.p.%own[what]%
        return what = "rest" ? [Round(o[1] + 226 * a.u), o[2]] : what = "ok" && cs.okUp != "" ? [o[1], o[2] - cs.okUp] : [o[1], o[2]]
    }
    d := what = "batch" ? [289 + 65.4 * (k - 1), 304] : spots[what]
    return [Round(a.x + d[1] * a.u), Round(a.y + d[2] * a.u)]
}

; The points that tell a thing's colour, as offsets from its spot: one clear of the words, or
; (an own position can be anywhere on it) a few around it.
CaseProbe(what, cal) {
    if !cal
        return what = "batch" ? [[-24, -25]] : what = "ok" ? [[-80, 0]] : [[-51, 0]]
    return what = "batch" ? [[0, 0], [-14, -14], [14, -14], [-14, 14], [14, 14]]
        : what = "ok" ? [[-24, 0], [24, 0], [0, 0]] : [[-24, 0], [0, 0], [24, 0], [-24, 10], [0, 10], [24, 10]]
}
CaseProbeAt(what, k := 1) {
    spot := CaseSpot(what, k), pts := []
    for d in CaseProbe(what, cs.at.cal)
        pts.Push(spot[1] + d[1] * cs.at.u, spot[2] + d[2] * cs.at.u)
    return pts
}

; Why the k-th batch's spot can't be trusted to be in the "Open with money" row ("" = it can).
; Own positions are believed if the headings can't be read.
CaseRowDoubt(at, k) {
    y := CaseSpot("batch", k, at)[2], m := at.money ? MidY(at.money) : "", r := at.robux ? MidY(at.robux) : ""
    if at.cal {
        if m != "" && (y - m < 14 * at.u || y - m > 90 * at.u) || r != "" && r - y < 14 * at.u
            return Format("the row is at y {}, the headings at {} and {}", y, m, r)
        return ""
    }
    if m = "" || r = ""
        return "the heading '" (m = "" ? "Open with money" : "Open with Robux") "' can't be read"
    if Abs(y - m - 47 * at.u) > 8 * at.u || r - y < 45 * at.u
        return Format("the row is at y {}, the headings at {} and {}", y, m, r)
    return ""
}

; What's showing, by a few pixels: "case" (with the k-th batch's button green; 0 = the first
; picked), "results", "wait" (the case page with that button not green, or something in between)
; or "gone". px: where the pixels come from (the screen, or a screenshot).
CaseLook(k := 0, px := "") {
    if !IsObject(cs.at)
        return "gone"
    if !k
        k := (picks := CasePicks()).Length ? picks[1] : 1
    pts := [], sizes := []
    for what in ["TITLES", "CASE", "ok", "batch"] {
        one := CaseProbeAt(what, k)
        pts.Push(one*), sizes.Push(one.Length // 2)
    }
    got := (px ? px : Pixels)(pts*), g := [], i := 0
    for m in sizes {
        g.Push([])
        loop m
            g[g.Length].Push(got[++i])
    }
    return CaseState(g, cs.at.cal, cs.okUp != "" || cs.clicked || cs.at.results)
}

; g: the colours at the TITLES tab, the CASE tab, OK and the batch button.
; Found by itself, OK's point is in its top strip: plain panel on the case page. At an own
; position AUTO OPEN can be there, just as green: then the batch button decides, and OK only
; counts once its top strip is known or results are expected (okSure).
CaseState(g, cal, okSure) {
    if CaseCount(g[1], CaseNavy) < (cal ? 2 : 1) || CaseCount(g[2], CaseNavy) < (cal ? 2 : 1)
        return "gone"
    if !cal
        return CaseCount(g[3], CaseGreen) ? "results" : CaseCount(g[4], CaseGreen) ? "case" : "wait"
    if CaseCount(g[4], CaseBright) >= 3
        return "case"
    return okSure && CaseCount(g[3], CaseGreen) >= 2 ? "results" : "wait"
}
CaseCount(list, ok) {
    n := 0
    for c in list
        n += ok(c) ? 1 : 0
    return n
}

; Is this tab (TITLES, CASE) the picked one?
CaseTab(what) => CaseCount(Pixels(CaseProbeAt(what)*), CaseNavy) >= (cs.at.cal ? 2 : 1)

; The picked tab's 23306E (the others are C9C5BC), with room for the game's red tint.
CaseNavy(c) => (c & 0xFF) - (c >> 16 & 0xFF) >= 25 && (c & 0xFF) >= 60 && (c & 0xFF) < 180 && (c >> 8 & 0xFF) < 110
CaseGreen(c) => ButtonKind(c) = "green"
; A batch button's 2F9E4F, not the dark green of a title on the results.
CaseBright(c) => (c >> 8 & 0xFF) >= 125 && (c >> 8 & 0xFF) - Max(c >> 16 & 0xFF, c & 0xFF) >= 45
CaseBlack(c) => Max(c >> 16 & 0xFF, c >> 8 & 0xFF, c & 0xFF) < 70

; The X in the Skip animation box: nearly black; the empty box is nearly white, its edge 5B5852.
CaseTicked(px := "") {
    spot := CaseSpot("skip"), pts := [], r := cs.at.cal ? 2 : 1, d := cs.at.cal ? 3 * cs.at.u : 1
    loop 2 * r + 1 {
        i := A_Index - r - 1
        loop 2 * r + 1
            pts.Push(spot[1] + i * d, spot[2] + (A_Index - r - 1) * d)
    }
    return CaseCount((px ? px : Pixels)(pts*), CaseBlack) > 0
}

; How many the results page says were opened (0 = can't read it as one of the batches).
CaseResults() {
    a := cs.at
    for mode in ["dark", "light"]
        for l in Ocr(a.x - 70 * a.u, a.y + 76 * a.u, 400 * a.u, 40 * a.u, mode, 2)
            if n := CaseResultsNumber(l.text)
                return n
    return 0
}

; "Results  (x50000)", also as OCR has it ("Results 0(50000)") -> 50000.
CaseResultsNumber(s) {
    if RegExMatch(s, "i)^\W*Results\b.*?\(?\W*x?\s*(\d+)\W*$", &m)
        for b in CASE_BATCHES
            if m[1] = b[2]
                return b[2]
    return 0
}

; ---------------------------------------------------------------- the settings page

; "Open one now". While running it's just moved up.
TryCases() {
    global acting, aborting, cs
    if running {
        cs.next := 0, cs.rest := Map(), cs.visit := false, cs.treeAt := A_TickCount + 30000
        SetStatus(CasesOn() ? "Title cases: on the next step" : "Title cases are switched off")
        return
    }
    if acting || station.on
        return SetStatus("Something else is clicking in the game: try again when it's done")
    if !WinExist(ROBLOX)
        return SetStatus("Open Roblox first")
    SaveSettings()
    if !CasePicks().Length
        return SetStatus("Pick how many at a time first")
    cs := NewCases()
    acting := true, aborting := false, cs.trying := true
    try {
        WinActivate(ROBLOX)
        WinWaitActive(ROBLOX, , 2)
        Sleep 300
        if CaseStep(20000, 1)
            SetStatus("Title cases: opened " CASE_BATCHES[cs.last][1] " - it works")
    } finally acting := false, cs.trying := false
}

; A row of buttons to switch on and off; Value = the numbers of those that are on, "5,8".
; Saves like the switches.
class UiPicks {
    __New(win, x, y, w, texts, value, reg) {
        this.btns := [], this.v := value
        gap := 4, bw := (w - gap * (texts.Length - 1)) / texts.Length
        for i, t in texts {
            b := reg(win.Add("Text", Format("x{} y{} w{} h30 Center 0x200", Round(x + (i - 1) * (bw + gap)), y, Round(bw)), t))
            b.OnEvent("Click", ((n, *) => this.Flip(n)).Bind(i))
            ui.hand[b.Hwnd] := true
            this.btns.Push(b)
        }
        this.Paint()
    }
    Value {
        get => this.v
        set {
            this.v := value
            this.Paint()
        }
    }
    IsOn(n) => InStr("," this.v ",", "," n ",") > 0
    Flip(n) {
        str := ""
        loop this.btns.Length
            if this.IsOn(A_Index) != (A_Index = n)
                str .= (str = "" ? "" : ",") A_Index
        this.v := str
        this.Paint()
        SaveSettings()
        CaseShowPrice()
    }
    Paint() {
        for i, b in this.btns {
            b.Opt("+Background" (this.IsOn(i) ? TH.accent : TH.line))
            b.SetFont(this.IsOn(i) ? "s9 bold c" TH.onAccent : "s9 norm c" TH.text)
            b.Redraw()
        }
    }
}

CaseShowPrice() {
    picks := CasePicks(), n := picks.Length, str := ""
    if n > 4
        str := n " sizes in turn, from " CASE_BATCHES[picks[1]][3] " to " CASE_BATCHES[picks[n]][3] " each."
    else {
        for k in picks
            str .= (A_Index = 1 ? "" : ", then ") CASE_BATCHES[k][1] " for " CASE_BATCHES[k][3]
        str .= n > 1 ? ", and again." : " each time."
    }
    ui.casePrice.Value := n ? str : "Nothing picked: no cases are opened."
}

; The "Ascending" card on the Title cases page: what its interval is for with your switches.
CaseShowCheck() {
    if !ui.HasProp("caseCheckHint")
        return
    used := CaseTreeUsed()
    ui.caseCheckLbl.Value := cfg.autoAscend || !used ? "Check if I can ascend every (minutes)" : "Check for upgrades every (minutes)"
    ui.caseCheckLbl.SetFont("c" (used ? TH.text : TH.dim))
    ui.caseCheck.Enabled := used
    ui.caseCheckHint.Value := !used ? "Not used: auto ascend and auto upgrade are off" (cfg.autoUpgrade ? " (auto upgrade has no buy order)" : "")
        . ", so it opens cases without a break."
        : "The tech tree is closed while cases are opened. It also looks sooner when your rebirth rate says "
        . (cfg.autoAscend ? "an ascension or the next upgrade is due." : "the next upgrade is affordable.")
}

; ---- the positions page

CaseShowSpots() {
    for d in CASE_POS
        ui.casePos.%d[1]%.Value := d[2] ":  " (cfg.%d[1]%X = "" ? "not set" : Format("{:.1f}% across, {:.1f}% down", cfg.%d[1]%X * 100, cfg.%d[1]%Y * 100))
    c := CaseCal()
    if c = "Roblox isn't open"
        c := CaseCal(0, 0, 1920, 1080)
    ui.caseCalNow.Value := IsObject(c) ? "All set: it clicks at your positions." : c = "" ? "None set: it finds everything itself."
        : "It still finds everything itself: " c "."
    ui.caseCalNow.SetFont("c" (IsObject(c) ? TH.good : c = "" || InStr(c, " of ") ? TH.dim : TH.bad))
    ui.caseCalSum.Value := IsObject(c) ? "At the positions you set" : "Found by itself"
}

; "Set them one by one": each F6 goes on to the next. Pressed again, it stops.
CaseSetAll() {
    global casePosQueue, armed
    if casePosQueue.Length {
        casePosQueue := [], armed := ""
        ToolTip()
        return SetStatus("Setting the positions: stopped")
    }
    if running
        return SetStatus("Stop the macro first")
    if !WinExist(ROBLOX)
        return SetStatus("Open Roblox first")
    for d in CASE_POS
        casePosQueue.Push(d[1])
    SetStatus("Follow the note in the top left corner of the screen (the button again = stop)")
    WinActivate(ROBLOX)
    ArmCapture(casePosQueue[1])
}

; One was saved with F6: on to the next, if they're being set one by one. True if there is one.
CasePosNext(what) {
    if !casePosQueue.Length || casePosQueue[1] != what
        return false
    casePosQueue.RemoveAt(1)
    if casePosQueue.Length {
        ArmCapture(casePosQueue[1])
        return true
    }
    c := CaseCal()
    SetStatus(IsObject(c) ? "Title cases: all positions set" : "Title cases, the positions: " c)
    return false
}

; What ArmCapture's note says ("" = not one of these). Setting another one on its own ends the round.
CasePosHelp(what) {
    global casePosQueue
    for i, d in CASE_POS {
        if d[1] != what
            continue
        if casePosQueue.Length && casePosQueue[1] = what
            return Format("{} of {}:  {}Hover over {} and press F6", i, CASE_POS.Length, d[3], d[4])
        casePosQueue := []
        return "Hover over " d[4] " and press F6"
    }
    casePosQueue := []
    return ""
}

CaseForgetPos() {
    global casePosQueue, armed
    casePosQueue := [], armed := ""
    ToolTip()
    for d in CASE_POS
        cfg.%d[1]%X := "", cfg.%d[1]%Y := ""
    SavePositions()
}

; ---------------------------------------------------------------- checks

; /casetest [cal] a.png b.png ...: what it makes of screenshots (full screen), and where it would
; click. cal: at the positions in the ini, with the screenshot as a 2560x1440 Roblox window.
RunCaseTest() {
    global cs
    tmp := A_Temp "\unsungfield_casetest.txt", useCal := false
    for i, f in A_Args {
        if i = 1
            continue
        if f = "cal" {
            useCal := true
            continue
        }
        SplitPath(f, &name)
        lines := [], file := f, own := ""
        Shot(pts*) {
            got := []
            loop pts.Length // 2
                got.Push(FilePixel(file, Round(pts[A_Index * 2 - 1]), Round(pts[A_Index * 2])))
            return got
        }
        if useCal {
            own := CaseCal(0, 0, 2560, 1440)
            if !IsObject(own) || !CaseCalUp(own, Shot) {
                FileAppend(name ": " (IsObject(own) ? "no Cosmetics window at the positions" : "positions: " own) "`n", "*")
                continue
            }
        }
        for m in ["light", "dark"] {
            try FileDelete(tmp)
            RunWait(A_ComSpec ' /c ""powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "' HELPER_PS1
                . '" -ImagePath "' f '" -Mode ' m ' -Scale 1 > "' tmp '""', , "Hide")
            for l in ParseOcr(FileExist(tmp) ? FileRead(tmp) : "")
                lines.Push(l)
        }
        cs := NewCases()
        if !(cs.at := CaseLayout(lines, own)) {
            FileAppend(name ": no Cosmetics window`n", "*")
            continue
        }
        doubt := CaseRowDoubt(cs.at, 1)
        text := name ": " CaseStr(cs.at) "`n  doubt about the money row: " (doubt = "" ? "none" : doubt) "`n "
        for b in CASE_BATCHES {
            spot := CaseSpot("batch", A_Index)
            text .= "  " b[1] " " spot[1] "," spot[2] " " CaseLook(A_Index, Shot)
        }
        if cs.at.cal && cs.at.results
            CaseOkTop(Shot)
        text .= "`n  Skip animation " (CaseTicked(Shot) ? "ticked" : "not ticked")
        for what in ["TITLES", "CASE", "close", "skip", "ok"] {
            spot := CaseSpot(what)
            text .= "  " what " " spot[1] "," spot[2] " " Hex(Shot(spot*)[1])
        }
        FileAppend(text "`n", "*")
    }
}

CaseSelfTest() {
    Say(str) => FileAppend("cases: " str "`n", "*")
    Word(text, x, y, w, h := 13) => {text: text, x: x, y: y, w: w, h: h}
    Scaled(list, by) {
        out := []
        for o in list
            out.Push(Word(o.text, Round(o.x * by), Round(o.y * by), Round(o.w * by), Round(o.h * by)))
        return out
    }
    ; the window as OCR read it at 2560x1440 (and with the menu's own "Cosmetics" below it)
    top := [Word("Cosmetics", 770, 1136, 70, 12), Word("Cosmetics", 858, 399, 95), Word("TITLES", 894, 445, 62), Word("PETS", 1212, 445, 46), Word("CASE", 900, 493, 50)]
    page := Joined(top, [Word("Open with money", 1184, 699, 152, 17), Word("Open with Robux", 1184, 806, 150, 17), Word("X Skip animation", 1193, 923, 150, 17)])
    for size in [1, 0.75] {
        at := CaseLayout(Scaled(page, size)), b1 := CaseSpot("batch", 1, at), b8 := CaseSpot("batch", 8, at)
        Say(Format("size {}: {}; x1 {},{}  x50K {},{}  doubt '{}'", size, CaseStr(at), b1[1], b1[2], b8[1], b8[2], CaseRowDoubt(at, 8)))
    }
    at := CaseLayout(Joined(top, [Word("Results 0(50000)", 865, 540, 162, 19)]))
    Say("results page: " CaseStr(at) "; doubt '" CaseRowDoubt(at, 1) "'")
    ; only the Robux heading, or the rows somewhere else: nothing to click
    Say("no money heading: doubt '" CaseRowDoubt(CaseLayout(Joined(top, [Word("Open with Robux", 1184, 699, 150, 17)])), 1) "'")
    Say("rows swapped: doubt '" CaseRowDoubt(CaseLayout(Joined(top, [Word("Open with Robux", 1184, 699, 150, 17), Word("Open with money", 1184, 806, 152, 17)])), 1) "'")
    Say("no window: '" CaseLayout([Word("Cosmetics", 770, 1136, 70, 12), Word("TITLES", 30, 200, 62)]) "'")
    Auto(t, c, ok, b) => CaseState([[t], [c], [ok], [b]], false, false)
    Say("states: " Auto(0x23306E, 0x23306E, 0xC9C5BC, 0x2F9E4F) ", " Auto(0x23306E, 0x23306E, 0x2F9E4F, 0x7F2B5B) ", "
        . Auto(0x23306E, 0x23306E, 0x216F37, 0x4CA858) ", " Auto(0x23306E, 0x23306E, 0xC9C5BC, 0xC9C5BC) ", "
        . Auto(0xC9C5BC, 0x23306E, 0xC9C5BC, 0x2F9E4F) ", " Auto(0x030A01, 0x0B1409, 0x29381D, 0x022005))
    ; own positions: AUTO OPEN as green as OK, on the same spot
    navy := [0x23306E, 0xFFFFFF, 0x23306E, 0x23306E, 0xFFFFFF, 0x23306E], green := [0x2F9E4F, 0x2F9E4F, 0xFFFFFF], batch := [0x2F9E4F, 0x2F9E4F, 0xFFFFFF, 0x2F9E4F, 0xFFFFFF]
    title := [0x2E6C38, 0x2E6C38, 0x2E6C38, 0x2E6C38, 0x2E6C38], plain := [0xC9C5BC, 0xC9C5BC, 0xC9C5BC]
    Say("states, own positions: " CaseState([navy, navy, green, batch], true, true) ", " CaseState([navy, navy, green, title], true, true) ", "
        . CaseState([navy, navy, green, title], true, false) ", " CaseState([navy, navy, plain, plain], true, true) ", " CaseState([navy, plain, green, batch], true, true))
    ; nine spots a few pixels off the middle; then mistakes
    Own(changes*) {
        p := {cMenu: [704, 1387], cCos: [805, 1142], cTitles: [930, 455], cCase: [920, 497], cSkip: [1201, 932], cX1: [1210, 758], cX50K: [1676, 752], cOk: [1290, 1010], cClose: [1694, 408]}
        for c in changes
            p.%c[1]% := [c[2], c[3]]
        return CaseCalCheck(p)
    }
    ok := Own(), at := CaseLayout(page, ok), b5 := CaseSpot("batch", 5, at)
    Say(Format("own positions: {}; x1K {},{}  doubt '{}', unreadable '{}'", CaseStr(at), b5[1], b5[2], CaseRowDoubt(at, 5), CaseRowDoubt(CaseLayout([], ok), 5)))
    for bad in [[["cX1", 1210, 861], ["cX50K", 1676, 861]], [["cX50K", 1676, 861]], [["cClose", 300, 408]], [["cX50K", 1200, 758]], [["cOk", 1290, 758]], [["cCase", 1235, 455]]] {
        r := Own(bad*)
        Say("own positions, wrong " bad[1][1] ": " (IsObject(r) ? "taken" : r))
    }
    low := [Word("Open with money", 1184, 640, 152, 17), Word("Open with Robux", 1184, 747, 150, 17)]
    Say("own positions, the window moved up: doubt '" CaseRowDoubt(CaseLayout(low, ok), 1) "'")
    Say("results number: " CaseResultsNumber("Results (x50000)") ", " CaseResultsNumber("Results 0(50000)") ", " CaseResultsNumber("Results (x1)")
        . ", " CaseResultsNumber("Results (x123)") ", " CaseResultsNumber("Duplicates: +50000"))
    Say("picks: '" CaseNames(CasePicks("5,8")) "', '" CaseNames(CasePicks("8, 1,9,x")) "', '" CaseNames(CasePicks("")) "'")
    turns := "", last := 0
    loop 6
        turns .= (last := CaseNext([2, 5, 8], last, Map(5, 1000), A_Index < 4 ? 500 : 1500)) " "
    Say("in turn (x1K resting at first): " turns "; all resting: " CaseNext([2, 5], 2, Map(2, 1000, 5, 1000), 500) "; just one: " CaseNext([5], 5, Map(), 500))
    ; whose turn: 3 min between looks, sooner when something's due
    far := {reb: 2000, rebMax: 2500, asc: 100, ascMax: 100}
    Say("gap: far off " CaseGap(far, 24, true, "", 3) ", in 2 min " Round(CaseGap({reb: 2452, rebMax: 2500, asc: 100, ascMax: 100}, 24, true, "", 3))
        . ", ready " Round(CaseGap({reb: 2500, rebMax: 2500, asc: 100, ascMax: 100}, 24, true, "", 3)) ", a buy due " Round(CaseGap(far, 24, true, 2040, 3))
        . ", no rate " CaseGap(far, "", true, "", 3) ", no counts " CaseGap("", 24, true, "", 3) ", first ascension " Round(CaseGap({reb: 4, rebMax: 2500, asc: 0, ascMax: 100}, 2, true, "", 10)))
    Say("visit over: " CaseVisitDone(5000, true, true, 180) CaseVisitDone(5000, true, false, 180) CaseVisitDone(5000, true, true, 0)
        . CaseVisitDone(21000, false, false, 60) CaseVisitDone(60000, true, true, 10) CaseVisitDone(121000, true, true, 0) " (want 100101)")
}
