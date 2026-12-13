#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

; FFXIV camera stick
; Nothing held      -> camera (right stick)
; Ctrl only         -> mouse cursor (normal speed; click = left, press and hold = right)
; Alt only          -> zoom (left/right) + tilt (up/down)
; Ctrl + Alt        -> camera
; Outside FFXIV     -> mouse cursor; Left Ctrl = slower, Left Ctrl + Alt = slowest;
;                      click = left click, press and hold = right click

COM_PORT := 6   ; the joystick's command port (Device Manager > Ports)

; Own tray icon and tooltip, so this script is easy to tell apart from the others
try TraySetIcon(A_ScriptDir "\camera-stick.ico")
A_IconTip := "FFXIV Camera Stick"

hPort := -1
currentMode := ""

OpenPort() {
    global hPort
    if (hPort != -1)
        return true
    h := DllCall("CreateFile", "Str", "\\.\COM" COM_PORT, "UInt", 0xC0000000
        , "UInt", 0, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
    if (h = -1)
        return false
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

Update(*) {
    if !WinActive("ahk_exe ffxiv_dx11.exe") {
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

Cleanup(*) {
    TellStick("R")                  ; leave the stick on the camera
    ClosePort()
}

; "~" lets Ctrl/Alt still reach the game normally
~*Ctrl::Update()
~*Ctrl up::Update()
~*Alt::Update()
~*Alt up::Update()


OnExit(Cleanup)
SetTimer(Update, 250)               ; safety net + auto-reconnect
if !OpenPort()
    TrayTip("Joystick not found on COM" COM_PORT ". Will keep trying.", "FFXIV Camera Stick")
Update()