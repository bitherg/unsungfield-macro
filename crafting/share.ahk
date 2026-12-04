#Requires AutoHotkey v2.0
; ================================================================ crafting: sharing a layout or a queue
; Part of crafting.ahk: a layout or a queue as a line of text to paste to a friend, and back.
; "UNSUNG1-L<packed text>." (L = layout, Q = queue). The text is packed with Windows' own
; LZNT1, then base64 with - and _ (chats leave those alone); the first bytes are its length
; and a checksum. Whatever comes in is checked piece by piece: it's someone else's text.

; "" = it couldn't be packed.
ShareCode(kind, text) {
    raw := Buffer(StrPut(text, "UTF-8"))
    StrPut(text, raw, "UTF-8")
    size := raw.Size - 1
    if size > 65000
        return ""
    DllCall("ntdll\RtlGetCompressionWorkSpaceSize", "ushort", 0x102, "uint*", &ws := 0, "uint*", &frag := 0)
    work := Buffer(ws), pack := Buffer(size * 2 + 4096), n := 0
    if DllCall("ntdll\RtlCompressBuffer", "ushort", 0x102, "ptr", raw, "uint", size, "ptr", pack, "uint", pack.Size, "uint", 4096, "uint*", &n, "ptr", work, "uint")
        return ""
    all := Buffer(n + 6)
    NumPut("ushort", size, "uint", ShareSum(raw, size), all)
    DllCall("RtlMoveMemory", "ptr", all.Ptr + 6, "ptr", pack, "ptr", n)
    len := 0
    DllCall("crypt32\CryptBinaryToString", "ptr", all, "uint", all.Size, "uint", 0x40000001, "ptr", 0, "uint*", &len)
    s := Buffer(len * 2)
    DllCall("crypt32\CryptBinaryToString", "ptr", all, "uint", all.Size, "uint", 0x40000001, "ptr", s, "uint*", &len)
    return "UNSUNG1-" kind StrReplace(StrReplace(RTrim(StrGet(s), "=`r`n"), "+", "-"), "/", "_") "."
}

; {kind, text} out of whatever was pasted, "" = no code in it, or a broken one.
ShareRead(pasted) {
    if StrLen(pasted) > 200000 || !RegExMatch(pasted, "UNSUNG1-([LQ])([A-Za-z0-9_\-\s]+)\.", &m)
        return ""
    b := StrReplace(StrReplace(RegExReplace(m[2], "\s+"), "-", "+"), "_", "/")
    while Mod(StrLen(b), 4)
        b .= "="
    n := 0
    if !DllCall("crypt32\CryptStringToBinary", "str", b, "uint", 0, "uint", 1, "ptr", 0, "uint*", &n, "ptr", 0, "ptr", 0) || n < 8
        return ""
    all := Buffer(n)
    DllCall("crypt32\CryptStringToBinary", "str", b, "uint", 0, "uint", 1, "ptr", all, "uint*", &n, "ptr", 0, "ptr", 0)
    size := NumGet(all, 0, "ushort"), raw := Buffer(65536, 0), got := 0
    if DllCall("ntdll\RtlDecompressBuffer", "ushort", 2, "ptr", raw, "uint", raw.Size, "ptr", all.Ptr + 6, "uint", n - 6, "uint*", &got, "uint")
        return ""
    if got != size || ShareSum(raw, got) != NumGet(all, 2, "uint")
        return ""
    return {kind: m[1], text: StrGet(raw, got, "UTF-8")}
}

ShareSum(buf, n) {
    h := 2166136261
    loop n
        h := ((h ^ NumGet(buf, A_Index - 1, "uchar")) * 16777619) & 0xFFFFFFFF
    return h
}

; ---------------------------------------------------------------- the buttons

ShareLayout(*) {
    if !dz.ms.Length
        return DzTip("This layout is empty")
    code := ShareCode("L", dz.name "`n" DzText())
    if code = ""
        return DzTip("This layout is too big for a code")
    A_Clipboard := code
    DzTip("Copied a code for '" dz.name "' (" StrLen(code) " characters" (StrLen(code) > 2000 ? ", too long for one Discord message: send it as a file" : "") ").`nYour friend clicks 'Paste a code' in their macro.")
}

ShareQueue(*) {
    if !craft.goals.Length
        return DzTip("The queue is empty")
    A_Clipboard := ShareCode("Q", CraftText(craft.goals))
    DzTip("Copied a code for your queue.`nYour friend clicks 'Paste a code' in their macro.")
}

SharePaste(*) {
    if !IsObject(v := ShareRead(A_Clipboard))
        return DzTip("There's no whole code in the clipboard.`nCopy the text from UNSUNG1 up to the dot at its end first.")
    if v.kind = "Q" {
        goals := ShareGoals(v.text)
        if !goals.Length
            return DzTip("That queue has nothing this version knows")
        CraftRemember()
        for g in goals
            CraftAddGoal(g.name, g.n)
        CraftChanged()
        CraftTab("plan")
        return DzTip("Added " goals.Length " thing" (goals.Length > 1 ? "s" : "") " to your queue. Undo takes them out again.")
    }
    if (name := ShareUse(v.text)) = ""
        return DzTip("That layout has no machines this version knows")
    CraftTab("layout")
    DzTip("Loaded as '" name "'. Your own layouts are still there, under Switch.")
}

ShareGoals(text) {
    goals := []
    for part in StrSplit(text, "|")
        if goals.Length < 200 && RegExMatch(part, "^(.+):(\d{1,5})$", &m) && craft.by.Has(m[1]) && m[2] > 0
            goals.Push({name: craft.by[m[1]][1].item, n: Integer(m[2])})
    return goals
}

; Puts a shared layout in as a new one and loads it. Its name, "" = nothing usable in it
; (then yours stays).
ShareUse(text) {
    p := InStr(text, "`n"), was := DzText()
    name := Trim(SubStr(RegExReplace(SubStr(text, 1, p ? p - 1 : 0), "[^\w \-'!().&+]"), 1, 40))
    DzSave()
    DzParse(SubStr(text, p + 1))
    i := dz.ms.Length
    while i {
        m := dz.ms[i]
        if Abs(m.x) > 5000 || Abs(m.y) > 5000 || i > 1000
            DzDelete(m)
        else if m.item != "" && !DzCan(m.k.name, m.item)
            m.item := ""
        i--
    }
    if !dz.ms.Length {
        DzParse(was)
        return ""
    }
    if name = ""
        name := "Shared base"
    names := DzNames(), new := name, n := 1
    while IndexOf(names, new) || new = dz.name
        n += 1, new := name " (" n ")"
    dz.name := new, dz.undo := [], dz.tool := "select"
    DzFit()
    DzChanged()
    return dz.name
}

ShareSelfTest(Say) {
    dz.name := "My base", dz.extra := 0
    DzParse("u,1;m,Furnace,0,0,0,Ferrite Ingot;m,Crusher,10,-4,1,Ferrite Plate;m,Fragment Burner,30,0,0,;m,Carrier Drone,5,5,0,;w,2,3,c")
    DzSave()
    was := DzText(), code := ShareCode("L", dz.name "`n" was)
    Say("share: " RegExReplace(code, "^(.{9}).*(.)$", "$1...$2") ", " (StrLen(code) < 250 ? "short" : StrLen(code) " characters"))
    v := ShareRead("look at this: " SubStr(code, 1, 40) "`r`n  " SubStr(code, 41) " nice. isn't it")
    Say("  back: " (IsObject(v) ? ShareUse(v.text) ", the same " (DzText() = was) : "broken"))
    bad := 0
    loop StrLen(code) - 10 {                  ; any one letter changed, or the end missing: never taken for something else
        c := SubStr(code, A_Index + 9, 1), v := ShareRead(SubStr(code, 1, A_Index + 8) (c == "A" ? "B" : "A") SubStr(code, A_Index + 10))
        bad += IsObject(v) && v.text != "My base`n" was
        v := ShareRead(SubStr(code, 1, A_Index + 8) ".")
        bad += IsObject(v) && v.text != "My base`n" was
    }
    Say("  broken codes taken: " bad)
    Say("  junk: '" ShareUse("x`nm,Nonsense,1,1,0,;w,1,2,c") "', '" ShareUse("") "', still " dz.name)
    Say("  odd: " ShareUse("a]=b;[c`nu,1;m,Furnace,1,1,0,Steel Sheet;m,Furnace,99999,1,0,;m,Crusher,3,3,7,Steel Sheet;w,1,3,c;w,1,9,c") " " DzText())
    big := "u,1"
    loop 120
        big .= ";m,Mine Drill," Mod(A_Index, 12) * 9 "," A_Index // 12 * 9 ",0,;m,Furnace," Mod(A_Index, 12) * 9 "," 100 + A_Index // 12 * 9 ",0,Ferrite Ingot"
    code := ShareCode("L", "Big`n" big)
    Say("  240 machines: " (StrLen(code) < 4000 ? "fits" : StrLen(code)) ", back " (IsObject(v := ShareRead(code)) && v.text = "Big`n" big))
    craft.goals := [{name: "Furnace", n: 2}, {name: "Electric Motor", n: 30}]
    v := ShareRead(ShareCode("Q", CraftText(craft.goals))), s := ""
    for g in ShareGoals(v.text "|Nonsense:3|Furnace:0|Furnace:-1")
        s .= " " g.n " " g.name
    Say("  queue " v.kind ":" s)
    craft.goals := []
    DzParse("")
}
