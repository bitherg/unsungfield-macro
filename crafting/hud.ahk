#Requires AutoHotkey v2.0
; ================================================================ crafting: the card over Roblox
; Part of crafting.ahk. The queue's next steps and what's still to gather, over the game:
; click-through, never focused, and only while something is queued, Roblox is in front and
; the AFK run is off. The In the game page has its switch (F10 too) and "Move the card",
; which unlocks it: drag it, change its size, see-through and parts, then Done.
; Windows leaves it out of screen captures, so the macro never reads its own card (and it
; isn't in your screenshots either).

; x, y = its corner as a fraction of the Roblox window, k = size, see = 0..255, steps / gather = its parts, stepsN / gatherN = how many of them
hud := {g: "", k: 1.0, x: 0.87, y: 0.645, see: 235, steps: 1, gather: 1, stepsN: 4, gatherN: 5, edit: false, rows: [], built: "", unseen: false
      , w: 0, h: 0, off: 0, card: 0, drag: false, say: "", sayUntil: 0, mode: "off"}      ; mode: off until the macro is up (so no test shows it) / live / test
HUD_SIZES := [0.8, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75]
HUD_SHORT := Map("Refinery Machine", "Refinery", "Metallurgic Infuser", "Infuser", "Crafting Station", "Station"
               , "Turret Workbench", "Turret bench", "Weaponsmithing Workbench", "Weapon bench", "Attachment Station", "Attachments")
HUD_MOST := 20                                ; rows at most

HudLoad() {
    Num(key, def, lo, hi) {
        v := IniRead(CRAFT_INI, "Hud", key, "")
        return IsNumber(v) && v >= lo && v <= hi ? v + 0 : def
    }
    hud.x := Num("X", 0.87, 0, 1), hud.y := Num("Y", 0.645, 0, 1), hud.k := Num("Size", 1.0, 0.8, 1.75)
    hud.see := Num("Opacity", 235, 90, 255), hud.steps := Num("Steps", 1, 0, 1), hud.gather := Num("Gather", 1, 0, 1)
}

HudSave() {
    for p in [["X", Round(hud.x, 4)], ["Y", Round(hud.y, 4)], ["Size", hud.k], ["Opacity", hud.see], ["Steps", hud.steps], ["Gather", hud.gather], ["StepRows", hud.stepsN], ["GatherRows", hud.gatherN]]
        CraftIni(p[2], "Hud", p[1])
}

; What it shows: {title, right, rows: [{kind, l, r}]}, kind = now / next / step / head / item / note.
HudRows(p) {
    rows := [], n := p.steps.Length, done := craft.doneSteps
    Add(kind, l, r := "") => rows.Push({kind: kind, l: l, r: r})
    if station.on && station.now != ""
        Add("now", station.now)
    else if hud.say != "" && A_TickCount < hud.sayUntil
        Add("now", hud.say)
    for j in craft.jobs
        if A_Index <= 3
            Add(McLeft(j) ? "job" : "ready", FmtInt(j.left) " " j.item, j.mach " " McWhen(j))
    if hud.steps {
        for s in p.steps {
            if A_Index > hud.stepsN
                break
            Add(A_Index = 1 ? "next" : "step", FmtInt(s.out) " " s.item, HUD_SHORT.Get(s.r.mach, s.r.mach))
        }
        if n > hud.stepsN
            Add("note", "+ " (n - hud.stepsN) " more step" (n = hud.stepsN + 1 ? "" : "s"))
    }
    if hud.gather {
        miss := [], holes := 0
        for m in p.mats
            if m.raw && m.miss {
                if m.hole
                    holes++
                else
                    miss.Push(m)
            }
        room := Min(hud.gatherN, HUD_MOST - rows.Length - 3)
        if miss.Length || holes
            Add("head", "STILL TO GATHER")
        else if n
            Add("note", "Nothing left to gather")
        for m in miss {
            if A_Index > room
                break
            Add("item", FmtInt(m.miss) " " m.name, HudWhere(m.name))
        }
        if miss.Length > room
            Add("note", "+ " (miss.Length - room) " more")
        if holes
            Add("note", holes " ingredient" (holes = 1 ? "" : "s") " without a name")
    }
    return {title: station.on ? "CRAFTING  " Chr(0xB7) "  F5 STOPS IT" : "CRAFTING"
          , right: n ? "step " (done + 1) " of " (done + n) : "", rows: rows}
}

; Where to gather something, short: the likeliest creature ("Red War Walker 12%") or place.
HudWhere(item) {
    s := craft.raw.Get(item, "")
    if InStr(s, "drops: ") != 1
        return RegExReplace(s, "[,;(].*")
    s := StrSplit(SubStr(s, 8), ";")[1], n := RegExMatch(s, "\d+%", &m) ? " " m[0] : ""
    return RegExReplace(s, "(,| and \d+ more| \d+%).*") n
}

; Stands in while you arrange the card with nothing queued.
HudSample() => {steps: [{out: 3, item: "Copper Ingot", r: {mach: "Furnace"}}, {out: 1, item: "Steel Ingot", r: {mach: "Furnace"}}
                      , {out: 1, item: "Crusher", r: {mach: "Crafting Station"}}]
              , mats: [{name: "Copper Ore", miss: 6, raw: true, hole: false}, {name: "Coal", miss: 3, raw: true, hole: false}]}

; Shows / refreshes / hides it (a timer, and whenever the plan changes).
HudShow() {
    static inside := false
    if inside || hud.mode = "off"
        return
    inside := true
    try HudDraw()
    finally
        inside := false
}

HudDraw() {
    p := craft.plan
    on := !running && cfg.showCraft && IsObject(p) && (p.steps.Length || craft.jobs.Length || station.on || hud.say != "" && A_TickCount < hud.sayUntil)
    if hud.mode = "test"
        cx := -4000, cy := 0, cw := 2560, ch := 1440, on := true
    else if hud.edit && (running || !WinExist(ROBLOX))
        return HudDone()
    else if !(hud.edit || on && WinActive(ROBLOX)) || !Client(&cx, &cy, &cw, &ch) {
        HudHide()
        return
    }
    if hud.edit && !p.steps.Length && !craft.jobs.Length
        p := HudSample()
    want := hud.k "|" hud.edit
    if hud.built != want
        HudBuild(want)
    d := HudRows(p)
    k := A_ScreenDPI / 96 * hud.k, pad := Round(10 * k), lh := Round(19 * k), titleH := Round(24 * k), w := Round(248 * k)
    SetText(hud.title, d.title), SetText(hud.right, d.right)
    RowH(r) => r.kind = "now" ? lh * 2 : r.kind = "head" ? lh + Round(6 * k) : lh
    card := pad * 2 + titleH, tools := hud.edit ? HudToolsH(k) : 0
    for r in d.rows
        card += RowH(r)
    ; (arranging it low on the screen, the buttons go above the card, so it can sit right at the bottom)
    off := tools && Round(ch * hud.y) + card + tools > ch ? tools : 0
    if hud.off != off
        hud.off := off, hud.w := 0
    y := off + pad + titleH
    for i, c in hud.rows {
        on := i <= d.rows.Length
        if on {
            r := d.rows[i], sig := r.kind "|" (r.r = "") "|" y
            if c.sig != sig {                 ; (laid out and coloured again only when the row's kind changed)
                c.sig := sig
                rw := r.r = "" ? 0 : Round(w * (r.kind = "job" || r.kind = "ready" ? 0.4 : r.kind = "item" ? 0.46 : 0.33)), x := pad + Round(4 * k)
                c.l.SetFont((r.kind = "next" || r.kind = "head" || r.kind = "now" ? "bold" : "norm") " c"
                    . (r.kind = "ready" ? TH.good : r.kind = "job" ? TH.warn : r.kind = "head" || r.kind = "note" ? TH.dim : r.kind = "now" ? TH.warn : r.kind = "next" ? TH.accent : TH.text))
                c.l.Move(x, r.kind = "head" ? y + Round(6 * k) : y, w - x - pad - rw, r.kind = "now" ? lh * 2 : lh)
                c.r.Move(w - pad - rw, y, rw, lh)
                c.l.Opt(r.kind = "now" ? "-0x4000" : "+0x4000")       ; (SS_ENDELLIPSIS: "Heavy Ballis..." instead of a lost word)
            }
            SetText(c.l, r.l), SetText(c.r, r.r)
            y += RowH(r)
        }
        if c.l.Visible != on
            c.l.Visible := on, c.r.Visible := on
        if !on
            c.sig := ""
    }
    if hud.edit
        HudTools(off ? pad : card, pad, w, k)
    h := card + tools, hud.card := card
    if w != hud.w || h != hud.h {
        hud.w := w, hud.h := h
        hud.stripe.Move(0, 0, Round(3 * k), h)
        hud.title.Move(pad + Round(4 * k), off + pad, Round(w * 0.6), Round(20 * k))
        hud.right.Move(w - pad - Round(w * 0.34), off + pad, Round(w * 0.34), Round(20 * k))
    }
    ; inside the Roblox window, also after it or the card changed size
    x := Max(cx, Min(cx + Round(cw * hud.x), cx + cw - w)), top := Max(cy, Min(cy + Round(ch * hud.y) - off, cy + ch - h))
    if station.on && !hud.unseen && HudCovers(x, top, w, h, cx, cy, cw, ch) {
        HudHide()                             ; (this Windows can't leave it out of captures, and it would cover the station's window)
        return
    }
    if !hud.drag
        hud.g.Show(Format("x{} y{} w{} h{} NoActivate", x, top, w, h))
}

; Would it lie over what the station crafter reads (the window in the middle, the note at the bottom)?
HudCovers(x, y, w, h, cx, cy, cw, ch) {
    k := ch / 1440
    for r in [[cx + cw / 2 - 520 * k, cy + ch / 2 - 570 * k, 1040 * k, 1140 * k], [cx + cw * 0.2, cy + ch * 0.8, cw * 0.26, ch * 0.13]]
        if x < r[1] + r[3] && x + w > r[1] && y < r[2] + r[4] && y + h > r[2]
            return true
    return false
}

HudHide() {
    if IsObject(hud.g)
        hud.g.Hide()
}

HudBuild(want) {
    if IsObject(hud.g)
        hud.g.Destroy()
    g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000000" (hud.edit ? "" : " +E0x20"))
    g.BackColor := TH.bg
    g.MarginX := 0, g.MarginY := 0
    Label(opts, font) {
        c := g.Add("Text", "x0 y0 w10 h10 0x80 Background" TH.bg " " opts)      ; (SS_NOPREFIX)
        c.SetFont(font, "Segoe UI")
        return c
    }
    hud.g := g, hud.w := hud.h := 0, hud.rows := [], hud.drag := false
    s8 := "s" Round(8 * hud.k, 1), s9 := "s" Round(9 * hud.k, 1)
    hud.stripe := g.Add("Text", "x0 y0 w3 h10 Background" (hud.edit ? TH.warn : TH.accent))
    hud.title := Label("", s8 " bold c" TH.accent)
    hud.right := Label("Right", s8 " c" TH.dim)
    loop HUD_MOST
        hud.rows.Push({l: Label("", s9), r: Label("Right 0x4000", s8 " c" TH.dim), sig: ""})
    hud.tools := []
    if hud.edit
        for t in [["Smaller", HudSize.Bind(-1)], ["Bigger", HudSize.Bind(1)], ["Fainter", HudSee.Bind(-25)], ["More solid", HudSee.Bind(25)]
                , ["Steps", HudPart.Bind("steps")], ["Gather", HudPart.Bind("gather")], ["Reset", HudReset], ["Done", HudDone]] {
            b := g.Add("Text", "x0 y0 w10 h10 Center 0x200 Background" (t[1] = "Done" ? TH.accent : TH.line), t[1])
            b.SetFont(s9 (t[1] = "Done" ? " bold c" TH.onAccent : " c" TH.text), "Segoe UI")
            b.OnEvent("Click", t[2]), b.OnEvent("DoubleClick", t[2])      ; (quick clicks count too)
            ui.hand[b.Hwnd] := true
            hud.tools.Push({name: t[1], ctl: b})
        }
    g.Show("NoActivate Hide")
    WinSetTransparent(hud.see, g)
    hud.unseen := hud.mode = "live" && DllCall("SetWindowDisplayAffinity", "ptr", g.Hwnd, "uint", 0x11) != 0      ; WDA_EXCLUDEFROMCAPTURE
    hud.built := want
}

; The buttons with the card while you arrange it, two to a row.
HudToolsH(k) => (hud.tools.Length + 1) // 2 * (Round(26 * k) + Round(6 * k)) + Round(4 * k)
HudTools(y, pad, w, k) {
    gap := Round(6 * k), bw := (w - 2 * pad - gap) // 2, bh := Round(26 * k)
    for t in hud.tools {
        t.ctl.Move(pad + Mod(A_Index - 1, 2) * (bw + gap), y + (A_Index - 1) // 2 * (bh + gap), bw, bh)
        if t.name = "Steps" || t.name = "Gather"
            SetText(t.ctl, t.name ": " ((t.name = "Steps" ? hud.steps : hud.gather) ? "on" : "off"))
    }
}

; ---------------------------------------------------------------- arranging it

; "Move the card" on the In the game page.
HudEdit(*) {
    if hud.edit
        return HudDone()
    if running || station.on {
        SetStatus(running ? "Stop the run first (F1): the crafting card is hidden while it's on" : "Crafting at a station is going on: stop it with F5 first")
        return
    }
    if !WinExist(ROBLOX) {
        SetStatus("Open Roblox first: the crafting card is placed over its window")
        return
    }
    static hooked := false
    if !hooked
        hooked := true, OnMessage(0x0201, HudMouseDown)      ; WM_LBUTTONDOWN
    try WinActivate(ROBLOX)
    hud.edit := true
    SetStatus("Drag the crafting card where you want it, then press Done on it")
    HudShow()
}

HudDone(*) {
    hud.edit := false
    HudSave()
    CraftOptsShow()
    if !running
        SetStatus("Ready. Open Roblox, then press F1.")
    SetTimer(HudShow, -10)                    ; (not from inside its own button's click: the card is built anew)
}

HudSize(by, *) {
    at := 3
    for i, v in HUD_SIZES
        if Abs(v - hud.k) < 0.01
            at := i
    hud.k := HUD_SIZES[Max(1, Min(HUD_SIZES.Length, at + by))]
    SetTimer(HudShow, -10)
}

HudSee(by, *) {
    hud.see := Max(90, Min(255, hud.see + by))
    WinSetTransparent(hud.see, hud.g)
}

HudPart(part, *) {
    hud.%part% := !hud.%part%
    if !hud.steps && !hud.gather              ; (one of them stays)
        hud.%part = "steps" ? "gather" : "steps"% := 1
    SetTimer(HudShow, -10)
}

HudReset(*) {
    hud.k := 1.0, hud.x := 0.87, hud.y := 0.645, hud.see := 235, hud.steps := hud.gather := 1, hud.stepsN := 4, hud.gatherN := 5
    hud.built := ""
    SetTimer(HudShow, -10)
}

; Dragging, anywhere on the card but its buttons.
HudMouseDown(wParam, lParam, msg, hwnd) {
    if !hud.edit || !IsObject(hud.g) || hwnd != hud.g.Hwnd && DllCall("GetParent", "ptr", hwnd, "ptr") != hud.g.Hwnd
        return
    for t in hud.tools
        if hwnd = t.ctl.Hwnd
            return
    CoordMode "Mouse", "Screen"
    MouseGetPos(&mx, &my)
    WinGetPos(&x0, &y0, &w, &h, hud.g)
    hud.drag := true
    while GetKeyState("LButton", "P") && hud.edit {
        MouseGetPos(&nx, &ny)
        if Client(&cx, &cy, &cw, &ch) {
            x := Max(cx, Min(x0 + nx - mx, cx + cw - w)), y := Max(cy, Min(y0 + hud.off + ny - my, cy + ch - hud.card))
            hud.x := (x - cx) / cw, hud.y := (y - cy) / ch
            WinMove(x, y - hud.off, , , hud.g)
        }
        Sleep 10
    }
    hud.drag := false
    return 0
}

; A line on the card for a while (what a station run ended with). false = the card isn't on.
HudSay(text) {
    hud.say := text, hud.sayUntil := A_TickCount + 15000
    HudShow()
    return HudUp()
}

HudUp() => IsObject(hud.g) && DllCall("IsWindowVisible", "ptr", hud.g.Hwnd) != 0

; F10: the card on / off (the same as its switch).
HudSwitch(*) {
    if hud.edit
        return HudDone()
    ui.craftHud.Value := !ui.craftHud.Value
    SaveSettings()
    HudShow()
}

HudSelfTest(Say) {
    Show(what) {
        p := craft.plan, d := HudRows(p), s := ""
        for r in d.rows
            s .= "`n  " r.kind ": " r.l (r.r = "" ? "" : " | " r.r)
        Say("hud " what ": " d.title " / " d.right s)
    }
    LoadRecipes()
    craft.undo := [], craft.have := CiMap(), craft.doneSteps := 0, hud.steps := hud.gather := 1
    craft.goals := []
    CraftChanged(), Show("nothing queued")
    craft.goals := [{name: "Crusher", n: 1}, {name: "Electric Motor", n: 2}, {name: "Iron Axe", n: 1}]
    CraftChanged(), Show("a queue")
    CraftDone(craft.plan.steps[1]), Show("first step done")
    hud.steps := 0, Show("only what to gather")
    hud.steps := 1, hud.gather := 0, station.on := true, station.now := "Crafting 1 x Crusher"
    Show("only steps, a station run")
    station.on := false, station.now := "", hud.gather := 1, craft.goals := [], craft.have := CiMap()
    HudSave(), hud.k := 1.5, HudLoad()
    Say("hud saved: size " hud.k " at " hud.x "," hud.y)
}
