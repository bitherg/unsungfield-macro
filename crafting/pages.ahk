#Requires AutoHotkey v2.0
; ================================================================ crafting: its pages in the settings window
; Part of crafting.ahk. The CRAFTING half of the sidebar: Planner, My base and In the game
; (BuildGui lays them out, with ui.copt = an option's name -> its switch or box). These
; settings are kept in data\unsungfield_crafting.ini, not with the run's. Several also have a
; place in the crafting window or on the card, so every change goes through CraftOptSet and
; every showing through CraftOptsShow.

; name -> [section, key, default, lowest, highest] ("" for a default = may be empty)
CRAFT_OPTS := Map(
    "dust",   ["Plan", "CrushOreFirst", 0, 0, 1],
    "cables", ["Plan", "CrusherOnCables", 0, 0, 1],
    "scrap",  ["Plan", "ScrapFirst", 1, 0, 1],
    "most",   ["Plan", "MostJobsPerLoad", 0, 0, 9999],
    "extra",  ["Layout", "ExtraLimit", 0, 0, 99],
    "mine",   ["Gather", "mine", "", 0, 99],
    "adv",    ["Gather", "adv", "", 0, 99],
    "day",    ["Layout", "DaySeconds", 90, 15, 600],
    "night",  ["Layout", "NightSeconds", 180, 15, 900],
    "steps",  ["Hud", "Steps", 1, 0, 1],
    "stepsN", ["Hud", "StepRows", 4, 1, 6],
    "gather", ["Hud", "Gather", 1, 0, 1],
    "gatherN", ["Hud", "GatherRows", 5, 1, 8],
    "size",   ["Hud", "Size", 100, 80, 175],
    "see",    ["Hud", "Opacity", 92, 35, 100])

; Where each one lives while the macro runs.
CraftOptGet(name) {
    switch name {
    case "dust", "cables", "scrap", "most": return craft.%name%
    case "extra": return dz.extra
    case "mine", "adv": return ga.%name%
    case "day", "night": return out.%name%
    case "steps", "gather", "stepsN", "gatherN": return hud.%name%
    case "size": return Round(hud.k * 100)
    case "see": return Round(hud.see / 2.55)
    }
}

CraftOptPut(name, v) {
    switch name {
    case "dust", "cables", "scrap", "most": craft.%name% := v
    case "extra": dz.extra := v
    case "mine", "adv": ga.%name% := v
    case "day", "night": out.%name% := v
    case "steps", "gather", "stepsN", "gatherN": hud.%name% := v
    case "size": hud.k := v / 100
    case "see": hud.see := Round(v * 2.55)
    }
}

; The ones nothing else loads.
CraftOptsLoad() {
    for name in ["scrap", "most", "day", "night", "stepsN", "gatherN"] {
        o := CRAFT_OPTS[name], v := IniRead(CRAFT_INI, o[1], o[2], "")
        CraftOptPut(name, IsInteger(v) && v >= o[4] && v <= o[5] ? Integer(v) : o[3])
    }
}

; A change from a page. What's typed has to be a number in its range ("" where that means
; something); until then the old one stays in use.
CraftOptSet(name, v) {
    o := CRAFT_OPTS[name], v := Trim(v)
    if !(v = "" && o[3] = "") && (!IsInteger(v) || v < o[4] || v > o[5])
        return
    v := v = "" ? "" : Integer(v)
    if v == CraftOptGet(name)
        return
    CraftOptPut(name, v)
    if o[1] = "Hud" {
        if !hud.steps && !hud.gather          ; (one of them stays)
            CraftOptPut(name = "steps" ? "gather" : "steps", 1)
        HudSave()
        if name = "see"                       ; (see-through is set when it's built)
            hud.built := ""
        SetTimer(HudShow, -10)
        return CraftOptsShow()
    }
    CraftIni(v, o[1], o[2])
    if IsObject(craft.win)
        craft.tDust.Value := craft.dust, craft.tCables.Value := craft.cables
    if o[1] = "Plan"
        CraftChanged()
    else if IsObject(craft.win) {
        DzRefresh()
        CraftShow()
    }
    CraftOptsShow()
}

; The pages, as things are now.
CraftOptsShow() {
    if !ui.HasProp("copt")
        return
    for name, ctl in ui.copt {
        v := CraftOptGet(name)
        if ctl is Gui.Edit {
            if ctl.Value != String(v) && !(ui.win.FocusedCtrl == ctl && CraftTyping(name, ctl.Value))
                ctl.Value := v
        } else if ctl.Value != v
            ctl.Value := v
    }
    if ui.HasProp("page") && ui.page = "Base"
        SetText(ui.baseText, CraftBaseText())
}

; Half a number in the box being typed in: left alone.
CraftTyping(name, v) => v = "" || !IsInteger(v) || v < CRAFT_OPTS[name][4] || v > CRAFT_OPTS[name][5]

; My base at a glance.
CraftBaseText() {
    if !dz.ms.Length
        return "'" dz.name "' is empty. Open Machine layout, pick a machine on the left and click on the grid."
    md := OutModel(), ends := OutEnds(md), t := "'" dz.name "': " dz.ms.Length " machine" (dz.ms.Length = 1 ? "" : "s") "`n"
    if ends.Length {
        afk := OutSolve(md, false), full := OutSolve(md, true), s := ""
        for item in ends
            if A_Index <= 4
                s .= (s = "" ? "" : ", ") PerHour(afk.items[item].made) " (" PerHour(full.items[item].made) ") " item
        t .= "Makes an hour AFK (with the Safes full): " s (ends.Length > 4 ? ", ..." : "") "`n"
    } else
        t .= "No machine has something picked under 'Makes' yet`n"
    n := 0, first := ""
    for c in DzCheck().list
        if c.bad {
            n++
            if first = ""
                first := c.text
        }
    return t (n ? n " thing" (n = 1 ? "" : "s") " to look at: " first (n > 1 ? " ..." : "") : "Nothing wrong with it")
}

PagesSelfTest(Say) {
    was := Map()
    for name in CRAFT_OPTS
        was[name] := CraftOptGet(name)
    CraftOptsLoad(), s := ""
    for name, o in CRAFT_OPTS {
        CraftOptSet(name, "x"), CraftOptSet(name, o[5] + 1), CraftOptSet(name, "-1")
        kept := CraftOptGet(name) == was[name] || IndexOf(["scrap", "most", "day", "night", "stepsN", "gatherN"], name)
        CraftOptSet(name, o[4]), a := CraftOptGet(name)
        CraftOptSet(name, o[5]), b := CraftOptGet(name)
        s .= " " name " " a ".." b (kept ? "" : " TOOK JUNK")
    }
    Say("crafting options:" s)
    HudLoad(), DzLoad(), GaLoad(), OutLoad(), CraftOptsLoad(), s := ""
    for name in CRAFT_OPTS
        if !IndexOf(["dust", "cables"], name)
            s .= " " name " " CraftOptGet(name)
    Say("  read back:" s)
    craft.have := CiMap(), craft.have["Scrap Metal"] := 10, craft.goals := [{name: "Ferrite Plate", n: 5}], craft.dust := craft.cables := 0
    for on in [1, 0] {
        craft.scrap := on, craft.plan := CraftPlan(), s := ""
        for st in craft.plan.steps
            s .= " > " st.out " " st.item
        Say("  scrap first " on ":" s)
    }
    Say("  base page: " StrReplace(CraftBaseText(), "`n", " / "))
    DzParse("u,1;m,Mine Drill,0,0,0,;m,Furnace,10,0,0,Ferrite Ingot;m,Refinery Machine,20,0,0,Zinc Ingot")
    Say("  base page: " StrReplace(CraftBaseText(), "`n", " / "))
    DzParse("")
    craft.goals := [], craft.have := CiMap()
    for name, v in was
        CraftOptPut(name, v)
    craft.plan := CraftPlan()
}
