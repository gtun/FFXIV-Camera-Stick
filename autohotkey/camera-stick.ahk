#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

; FFXIV camera stick
; In FFXIV:
;   Nothing held      -> camera (right stick)
;   Ctrl only         -> mouse cursor (normal speed; click = left, press and hold = right)
;   Alt only          -> zoom (left/right) + tilt (up/down)
;   Ctrl + Alt        -> camera
; Outside FFXIV:
;   Nothing held      -> mouse cursor; Left Ctrl = slower, Left Ctrl + Alt = slowest;
;                        click = left click, press and hold = right click
;   Caps Lock held    -> arrow keys (Shift/Ctrl still apply, e.g. Shift = select text)
;   Tap, then hold Caps Lock -> Home/End (left/right) and PgUp/PgDn (up/down)
;                        Caps Lock belongs to NavKeys.ahk (run by main.ahk), which tells
;                        this script when its layers are held. Without it, Caps Lock does nothing here.
;   Shift held        -> scroll, up/down and left/right
;   (Caps Lock wins if both are held)

COM_PORT := 6   ; the joystick's command port (Device Manager > Ports)
ARROWS_AND_SCROLL_IN_FFXIV := false   ; true = the Caps Lock and Shift modes work in FFXIV too

; Arrow keys (Caps Lock held)
ARROW_THRESHOLD := 0.5   ; how far (0-1) to push before an arrow key fires (0.5 = halfway)
ARROW_DELAY := 300       ; ms a push is held before it starts repeating
ARROW_RATE_MIN := 8      ; repeats per second just past the threshold
ARROW_RATE_MAX := 30     ; repeats per second at full push

; Scroll (Shift held)
SCROLL_THRESHOLD := 1.0  ; how far (0-1) of the reading to push before scrolling starts. This stick
                         ; reads full push at about half its travel, so 1.0 = about halfway physically
SCROLL_RAMP := 2.0       ; seconds of holding the push to go from SCROLL_MIN to SCROLL_MAX
SCROLL_MIN := 2          ; wheel clicks per second just past the threshold
SCROLL_MAX := 25         ; wheel clicks per second at full push
AXIS_LOCK := true        ; scroll one direction at a time: the direction your push reaches first
                         ; owns it until it drops back (false = allow diagonal scrolling)

GAME := "ahk_exe ffxiv_dx11.exe"

; Own tray icon and tooltip, so this script is easy to tell apart from the others
try TraySetIcon(A_ScriptDir "\camera-stick.ico")
A_IconTip := "FFXIV Camera Stick"

hPort := -1
currentMode := ""
stickJob := ""           ; "arrows" or "scroll" while the board streams the stick (mode J)
stickH := 0              ; latest stick position from the board, -127..127 (right/down = positive)
stickV := 0
stickTime := 0           ; A_TickCount when that position arrived
rxText := ""             ; serial text not yet split into lines
arrowX := {dir: 0, next: 0}
arrowY := {dir: 0, next: 0}
scrollX := 0.0           ; fractional wheel clicks carried between ticks
scrollY := 0.0
scrollHeldX := 0.0       ; seconds each scroll direction has been held
scrollHeldY := 0.0
scrollAxis := ""         ; "h" or "v": the direction that owns the current scroll push (AXIS_LOCK)
navLayer := 0            ; from NavKeys.ahk: 0 = no Caps layer, 1 = arrow layer, 2 = nav layer
valuesOn := false        ; tray menu "Show stick values": tooltip with the stick reading
NAVKEYS_MSG := 0x8123    ; message NavKeys.ahk posts to this script (must match NavKeys.ahk)

OpenPort() {
    global hPort
    if (hPort != -1)
        return true
    h := DllCall("CreateFile", "Str", "\\.\COM" COM_PORT, "UInt", 0xC0000000
        , "UInt", 0, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
    if (h = -1)
        return false
    ; Reads return at once with whatever has arrived; writes give up after 200 ms
    timeouts := Buffer(20, 0)
    NumPut("UInt", 0xFFFFFFFF, timeouts, 0)
    NumPut("UInt", 200, timeouts, 16)
    DllCall("SetCommTimeouts", "Ptr", h, "Ptr", timeouts)
    DllCall("EscapeCommFunction", "Ptr", h, "UInt", 5)   ; SETDTR: tells the board the port is open
    DllCall("PurgeComm", "Ptr", h, "UInt", 0x0A)         ; drop anything old
    hPort := h
    return true
}

ClosePort() {
    global hPort
    if (hPort != -1)
        DllCall("CloseHandle", "Ptr", hPort)
    hPort := -1
}

TellStick(mode) {
    global currentMode
    if (mode = currentMode)
        return
    if !OpenPort()
        return                      ; board not plugged in; retry on next check
    buf := Buffer(1, Ord(mode))
    written := 0
    ok := DllCall("WriteFile", "Ptr", hPort, "Ptr", buf, "UInt", 1
        , "UInt*", &written, "Ptr", 0)
    if (!ok || written != 1) {
        ClosePort()                 ; board was unplugged or reset; reconnect next time
        currentMode := ""
        return
    }
    currentMode := mode
}

; Read the "J<h>,<v>" lines the board sends in stream mode; keep the newest
ReadStick() {
    global stickH, stickV, stickTime, rxText, currentMode
    if (hPort = -1)
        return
    buf := Buffer(512)
    loop 8 {
        got := 0
        if !DllCall("ReadFile", "Ptr", hPort, "Ptr", buf, "UInt", buf.Size, "UInt*", &got, "Ptr", 0) {
            ClosePort()             ; board unplugged or reset; reconnect on next check
            currentMode := ""
            return
        }
        if (got = 0)
            break
        rxText .= StrGet(buf, got, "CP0")
    }
    while (p := InStr(rxText, "`n")) {
        line := Trim(SubStr(rxText, 1, p - 1), "`r ")
        rxText := SubStr(rxText, p + 1)
        if RegExMatch(line, "^J(-?\d+),(-?\d+)$", &m) {
            stickH := Integer(m[1])
            stickV := Integer(m[2])
            stickTime := A_TickCount
        }
    }
    if (StrLen(rxText) > 1024)
        rxText := ""
}

ResetStick() {
    global stickH, stickV, stickTime, rxText, scrollX, scrollY, scrollAxis
    stickH := 0, stickV := 0, stickTime := 0, rxText := "", scrollAxis := ""
    arrowX.dir := 0, arrowY.dir := 0
    scrollX := 0.0, scrollY := 0.0
    if (hPort != -1)
        DllCall("PurgeComm", "Ptr", hPort, "UInt", 0x0A)
}

; Runs every 15 ms; only does anything while the stick is in arrow or scroll mode
StickTick() {
    static lastJob := "", lastTick := 0
    now := A_TickCount
    dt := Min((now - lastTick) / 1000, 0.05)
    lastTick := now
    job := (currentMode = "J") ? stickJob : ""
    if (job != lastJob) {
        ResetStick()
        lastJob := job
    }
    if (job = "") {
        ShowValues("")
        return
    }
    ReadStick()
    h := stickH, v := stickV
    if (now - stickTime > 300)      ; nothing heard from the board lately: treat as centered
        h := 0, v := 0
    ShowValues(Format("left/right {}   up/down {}   push {}%", h, v, Round(Max(Abs(h), Abs(v)) / 127 * 100)))
    if (job = "scroll")
        Scroll(h, v, dt)
    else if (job = "nav") {
        ArrowAxis(arrowX, h, "Home", "End", now)
        ArrowAxis(arrowY, v, "PgUp", "PgDn", now)
    } else {
        ArrowAxis(arrowX, h, "Left", "Right", now)
        ArrowAxis(arrowY, v, "Up", "Down", now)
    }
}

ShowValues(text) {
    static shown := ""
    if !valuesOn
        text := ""
    if (text != shown) {
        if (text = "")
            ToolTip()
        else
            ToolTip(text)
        shown := text
    }
}

ToggleShowValues(name, pos, menu) {
    global valuesOn := !valuesOn
    valuesOn ? menu.Check(name) : menu.Uncheck(name)
}

; One press when a push passes the threshold, then repeats after ARROW_DELAY,
; faster the further it's pushed
ArrowAxis(st, value, negKey, posKey, now) {
    thr := ARROW_THRESHOLD * 127
    dir := value >= thr ? 1 : value <= -thr ? -1 : 0
    if (dir = 0) {
        st.dir := 0
        return
    }
    if (dir != st.dir) {
        st.dir := dir
        st.next := now + ARROW_DELAY
    } else if (now < st.next) {
        return
    } else {
        frac := (Abs(value) - thr) / (127 - thr)
        st.next := now + 1000 / (ARROW_RATE_MIN + frac * (ARROW_RATE_MAX - ARROW_RATE_MIN))
    }
    Send("{Blind}{" (dir > 0 ? posKey : negKey) "}")   ; {Blind}: Shift/Ctrl you're holding still apply
}

Scroll(h, v, dt) {
    global scrollX, scrollY, scrollHeldX, scrollHeldY, scrollAxis
    static prevH := 0, prevV := 0
    if AXIS_LOCK {
        ; The stick reads full (127) at about half its travel, so a push that leans even a
        ; little sideways maxes out both axes and their sizes can't be compared. Instead,
        ; the direction that reaches the threshold first keeps the push until it drops back.
        thr := Min(SCROLL_THRESHOLD * 127, 126.5)
        if (scrollAxis = "v" && Abs(v) < thr) || (scrollAxis = "h" && Abs(h) < thr)
            scrollAxis := ""
        if (scrollAxis = "" && (Abs(h) >= thr || Abs(v) >= thr)) {
            if (Abs(h) >= thr && Abs(v) >= thr)     ; both crossed in the same tick: use the last reading
                scrollAxis := Abs(prevV) >= Abs(prevH) ? "v" : "h"
            else
                scrollAxis := Abs(v) >= thr ? "v" : "h"
        }
        prevH := h, prevV := v
        if (scrollAxis = "v")
            h := 0
        else if (scrollAxis = "h")
            v := 0
    }
    scrollX := ScrollAcc(scrollX, h, dt, &scrollHeldX)
    scrollY := ScrollAcc(scrollY, v, dt, &scrollHeldY)
    nx := Integer(scrollX), ny := Integer(scrollY)
    if (!nx && !ny)
        return
    scrollX -= nx, scrollY -= ny
    keys := ""
    if ny
        keys .= "{Wheel" (ny > 0 ? "Down " : "Up ") Abs(ny) "}"
    if nx
        keys .= "{Wheel" (nx > 0 ? "Right " : "Left ") Abs(nx) "}"
    ; Windows apps treat Shift + wheel as sideways scrolling, so let go of Shift
    ; just for these wheel clicks, then put it back if it's still held
    lsh := GetKeyState("LShift"), rsh := GetKeyState("RShift")
    pre := (lsh ? "{LShift up}" : "") (rsh ? "{RShift up}" : "")
    post := (lsh && GetKeyState("LShift", "P") ? "{LShift down}" : "") (rsh && GetKeyState("RShift", "P") ? "{RShift down}" : "")
    Send("{Blind}" pre keys post)
}

; Adds this tick's share of wheel clicks. Nothing until the push reaches SCROLL_THRESHOLD;
; past that, speed grows from SCROLL_MIN to SCROLL_MAX the further you push past it or the
; longer you hold it (whichever is more), squared for fine control at the start
ScrollAcc(acc, value, dt, &held) {
    thr := Min(SCROLL_THRESHOLD * 127, 126.5)   ; 1.0 still triggers at the full reading (127)
    if (Abs(value) < thr) {
        held := 0.0
        return 0.0
    }
    dir := value > 0 ? 1 : -1
    if (acc * dir <= 0) {           ; new push or reversed: first click right away, speed starts over
        acc := 0.999 * dir
        held := 0.0
    }
    held += dt
    frac := Min(Max((Abs(value) - thr) / (127 - thr), held / SCROLL_RAMP), 1)
    rate := SCROLL_MIN + (SCROLL_MAX - SCROLL_MIN) * frac ** 2
    return acc + dir * rate * dt
}

Update(*) {
    global stickJob
    inGame := WinActive(GAME)
    if (!inGame || ARROWS_AND_SCROLL_IN_FFXIV) {
        job := navLayer = 1 ? "arrows" : navLayer = 2 ? "nav" : GetKeyState("Shift", "P") ? "scroll" : ""
        if (job != "") {
            stickJob := job
            TellStick("J")          ; board streams the stick; StickTick does the rest
            return
        }
    }
    stickJob := ""
    if !inGame {
        ; mouse cursor: Left Ctrl = slower, Left Ctrl + Alt = slowest
        lctrl := GetKeyState("LCtrl", "P")
        alt := GetKeyState("Alt", "P")
        TellStick(lctrl ? (alt ? "S" : "P") : "M")
        return
    }
    ctrl := GetKeyState("Ctrl", "P")
    alt := GetKeyState("Alt", "P")
    if (alt && !ctrl)
        TellStick("Z")              ; Alt only  -> zoom/tilt
    else if (ctrl && !alt)
        TellStick("M")              ; Ctrl only -> mouse cursor (normal speed)
    else
        TellStick("R")              ; neither or both -> camera
}

; NavKeys.ahk posts NAVKEYS_MSG whenever its Caps Lock layers change
NavKeysMsg(wParam, *) {
    global navLayer := wParam
    Update()
}

Cleanup(*) {
    TellStick("R")                  ; leave the stick on the camera
    ClosePort()
}

; "~" lets Ctrl/Alt/Shift still reach apps and the game normally
~*Ctrl::Update()
~*Ctrl up::Update()
~*Alt::Update()
~*Alt up::Update()
~*Shift::Update()
~*Shift up::Update()

OnExit(Cleanup)
A_TrayMenu.Add()
A_TrayMenu.Add("Show stick values", ToggleShowValues)
OnMessage(NAVKEYS_MSG, NavKeysMsg)
SetTimer(Update, 250)               ; safety net + auto-reconnect
SetTimer(StickTick, 15)             ; arrow keys / scrolling
if !OpenPort()
    TrayTip("Joystick not found on COM" COM_PORT ". Will keep trying.", "FFXIV Camera Stick")
Update()
