#Requires AutoHotkey v2.0
; ================================================================ crafting: where to find things
; Part of crafting.ahk: the window's fourth tab, a list to search. Type an item ("Walker
; Foot"), a creature ("Red War Walker": everything it drops) or a place ("Mine Drill").
; From recipes.txt: the raw lines say where things are found, the rest how they're made.

FindBuild(g, list) {
    CraftHead(list, 20, 62, 500, "WHERE TO FIND THINGS")
    list.Push(g.Add("Text", "x20 y82 w420 h30 Background" TH.field))
    craft.find := g.Add("Edit", "x30 y88 w400 r1 -E0x200 Background" TH.field " c" TH.text)
    SendMessage(0x1501, 1, StrPtr("An item, a creature or a place"), craft.find)      ; EM_SETCUEBANNER
    craft.find.OnEvent("Change", (*) => FindShow())
    list.Push(craft.find)
    CraftCols(list, 20, 124, [["Item", 230], ["Where", 560], ["Used in", 320]])
    craft.lvFind := CraftList(list, 20, 142, 1120, 520, [230, 560, 306])
    craft.lvFind.OnEvent("ItemFocus", FindPick)
    craft.findText := g.Add("Text", "x20 y672 w1120 h98 Background" TH.bg)
    craft.findText.SetFont("s10 c" TH.text)
    list.Push(craft.findText)
    craft.findRows := FindRows()
    FindShow()
}

; Every item: {name, where, used}. What you gather comes first.
FindRows() {
    used := CiMap(), rows := []
    for r in craft.recs
        for g in r.ings
            if !craft.holes.Has(g.name) {
                if !used.Has(g.name)
                    used[g.name] := []
                if !StIn(r.item, used[g.name])
                    used[g.name].Push(r.item)
            }
    Uses(item) {
        s := ""
        for v in used.Get(item, [])
            s .= (A_Index > 1 ? ", " : "") v
        return s
    }
    for item, where in craft.raw
        rows.Push({name: item, where: WhereFrom(item), used: Uses(item)})
    for item, list in craft.by {
        if craft.raw.Has(item)
            continue
        s := ""
        for r in list {
            s .= (A_Index > 1 ? "  or  " : "") r.mach ": "
            for g in r.ings
                s .= (A_Index > 1 ? ", " : "") g.n " " (craft.holes.Has(g.name) ? "?" : g.name)
        }
        rows.Push({name: item, where: s, used: Uses(item)})
    }
    return rows
}

; The rows with every word of the search in their name or place, names first.
FindMatch(rows, q) {
    words := StrSplit(Trim(RegExReplace(q, "\s+", " ")), " "), byName := [], byPlace := []
    for r in rows {
        inName := true, inAll := true
        for w in words {
            inName := inName && InStr(r.name, w)
            inAll := inAll && InStr(r.name " " r.where, w)
        }
        if inName
            byName.Push(r)
        else if inAll
            byPlace.Push(r)
    }
    for r in byPlace
        byName.Push(r)
    return byName
}

FindShow() {
    craft.findShown := FindMatch(craft.findRows, craft.find.Value)
    CraftFill(craft.lvFind, craft.findShown, 1, (r) => [r.name, r.where, r.used])
    if craft.findShown.Length && !craft.lvFind.GetNext()
        craft.lvFind.Modify(1, "Select Focus")
    FindPick()
}

; The selected row in full, under the list (the columns cut long ones off).
FindPick(*) {
    r := CraftPicked(craft.lvFind, craft.findShown)
    SetText(craft.findText, IsObject(r) ? r.name "`n" ((t := DropText(r.name)) = "" ? r.where : "Drops from: " t) (r.used = "" ? "" : "`nUsed in: " r.used) : "Nothing found")
}

FindSelfTest(Say) {
    rows := FindRows()
    for q in ["walker foot", "red war walker", "mine drill tin", "every boss", "xyzzy"] {
        s := "", n := 0
        for r in FindMatch(rows, q)
            if ++n <= 4
                s .= "`n  " r.name " | " r.where " | " (StrLen(r.used) > 60 ? SubStr(r.used, 1, 60) "..." : r.used)
        Say("find '" q "': " n s)
    }
}
