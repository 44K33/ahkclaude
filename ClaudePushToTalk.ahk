#Requires AutoHotkey v2.0
#SingleInstance Force

; Claude push to talk
; Press the talk key, speak, press it again. The message goes to the chat that is open
; in the Claude desktop app, then the previous window gets the focus back.

; Use real pixels on every monitor, so clicks land correctly with mixed scaling.
DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"

SettingsFile := A_ScriptDir "\settings.ini"

ReadSetting(name, fallback) {
    return IniRead(SettingsFile, "Settings", name, fallback)
}

TalkKey := ReadSetting("TalkKey", "^d")
SetupKey := ReadSetting("SetupKey", "^!F8")
DictationShortcut := ReadSetting("DictationShortcut", "^d")
TranscribeDelay := Integer(ReadSetting("TranscribeDelay", "2000"))
AutoSend := Integer(ReadSetting("AutoSend", "1"))
MaxSeconds := Integer(ReadSetting("MaxSeconds", "120"))

; The key without modifiers such as Ctrl. The script waits until it is released.
HoldKey := RegExReplace(TalkKey, "^[\^!+#<>*~$]+(?=.)")

Busy := false
Recording := false
PreviousWindow := 0
ClaudeWindow := 0
Automation := ""
BoxElement := ""
BoxWindow := 0

try {
    ; "*" makes a single key work while Shift or Ctrl is held, such as when sneaking.
    ; "$" stops a combination from reacting to keys that this script sends itself.
    prefix := (HoldKey = TalkKey) ? "*" : "$"
    Hotkey prefix . TalkKey, Talk
    Hotkey SetupKey, SavePosition
} catch as err {
    MsgBox "A key in settings.ini is not valid.`n`n" err.Message, "Claude push to talk", "Iconx"
    ExitApp
}

A_IconTip := "Claude push to talk (" TalkKey ")"

; Look for the message box once in advance, so the first use is faster.
SetTimer WarmUp, -1000

; First press starts dictation, second press stops it and sends the message.
Talk(*) {
    if Recording
        FinishTalking(true)
    else if !Busy
        StartTalking()
}

StartTalking() {
    global Busy, Recording, PreviousWindow, ClaudeWindow
    Busy := true
    blocker := ""
    PreviousWindow := WinExist("A")
    MouseGetPos &oldX, &oldY

    try {
        ClaudeWindow := FindClaude()
        if !ClaudeWindow {
            Notify("Claude is not open.")
            return
        }

        ; Search before switching windows, so the game keeps the focus meanwhile.
        box := FindMessageBox(ClaudeWindow)

        ; Stop movement keys such as W from being typed into the chat while the
        ; windows switch. "I" lets the keys sent by this script through.
        blocker := InputHook("L0 I")
        blocker.Start()

        if !ActivateClaude() {
            Notify("Could not switch to Claude.")
            return
        }
        if !box
            box := FindMessageBox(ClaudeWindow)
        if !(box && FocusElement(box)) && !ClickSavedPosition(ClaudeWindow) {
            Notify("Message box not found. Point the mouse at it and press Ctrl + Alt + F8.")
            return
        }
        MouseMove oldX, oldY, 0
        Sleep 100

        Send DictationShortcut
        ; Holding the key repeats it, so wait until it is released.
        KeyWait HoldKey
        Recording := true
        SetTimer StopForgottenRecording, -MaxSeconds * 1000
    } catch as err {
        Notify("Error: " err.Message)
    } finally {
        if blocker
            blocker.Stop()
        Busy := false
        if !Recording
            RestorePreviousWindow()
    }
}

FinishTalking(sendMessage) {
    global Busy, Recording
    if Busy
        return
    Busy := true
    SetTimer StopForgottenRecording, 0

    try {
        if !ActivateClaude() {
            Notify("Could not switch to Claude. Nothing was sent.")
            return
        }
        Send DictationShortcut
        KeyWait HoldKey
        Sleep TranscribeDelay
        if (sendMessage && AutoSend) {
            ; Switch back if another window was opened during the wait.
            if !ActivateClaude() {
                Notify("Could not switch to Claude. The text is still in the message box.")
                return
            }
            if BoxElement
                FocusElement(BoxElement)
            Send "{Enter}"
            Sleep 200
        }
    } catch as err {
        Notify("Error: " err.Message)
    } finally {
        Recording := false
        RestorePreviousWindow()
        Busy := false
    }
}

; Stops a recording that was never ended. The text stays in the message box.
StopForgottenRecording() {
    if !Recording
        return
    FinishTalking(false)
    Notify("Recording stopped after " MaxSeconds " seconds. The text was not sent.")
}

ActivateClaude() {
    if !WinExist(ClaudeWindow)
        return false
    if WinActive(ClaudeWindow)
        return true
    WinActivate ClaudeWindow
    if !WinWaitActive(ClaudeWindow, , 2)
        return false
    Sleep 100
    return true
}

RestorePreviousWindow() {
    if (PreviousWindow && WinExist(PreviousWindow))
        try WinActivate PreviousWindow
}

; Picks the largest visible Claude window, to skip small helper windows.
FindClaude() {
    best := 0
    bestArea := 0
    minimized := 0
    for id in WinGetList("ahk_exe claude.exe") {
        try {
            if (WinGetTitle(id) = "")
                continue
            if (WinGetMinMax(id) = -1) {
                minimized := id
                continue
            }
            WinGetPos , , &w, &h, id
            if (w * h > bestArea) {
                best := id
                bestArea := w * h
            }
        }
    }
    return best ? best : minimized
}

WarmUp() {
    if (Busy || Recording)
        return
    try {
        if claude := FindClaude()
            FindMessageBox(claude)
    }
}

; Finds the message box through Windows UI Automation, the interface that
; screen readers use. Returns the element, or an empty string.
FindMessageBox(id) {
    global BoxElement, BoxWindow
    if (BoxElement && BoxWindow = id && GetBox(BoxElement, id))
        return BoxElement
    BoxElement := ""
    BoxWindow := id
    ; Claude may only build this information after the first request.
    Loop 3 {
        try BoxElement := SearchMessageBox(id)
        if BoxElement
            return BoxElement
        Sleep 250
    }
    return ""
}

SearchMessageBox(id) {
    global Automation
    if !Automation
        Automation := ComObject("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")

    ; ElementFromHandle
    ComCall(6, Automation, "ptr", id, "ptr*", &ptr := 0)
    if !ptr
        return ""
    root := ComValue(13, ptr)

    ; CreatePropertyCondition: ControlType (30003) is Edit (50004)
    value := Buffer(24, 0)
    NumPut("ushort", 3, value, 0)
    NumPut("int", 50004, value, 8)
    ComCall(23, Automation, "int", 30003, "ptr", value, "ptr*", &ptr := 0)
    condition := ComValue(13, ptr)

    ; FindAll in all descendants
    ComCall(6, root, "int", 4, "ptr", condition, "ptr*", &ptr := 0)
    if !ptr
        return ""
    list := ComValue(13, ptr)
    ComCall(3, list, "int*", &count := 0)

    ; The message box is the lowest wide text field. A field whose name
    ; mentions Claude, a prompt or a reply wins over others.
    best := ""
    bestScore := -1000000
    Loop count {
        try {
            ComCall(4, list, "int", A_Index - 1, "ptr*", &ptr := 0)
            element := ComValue(13, ptr)
            box := GetBox(element, id)
            if (!box || box.w < 200)
                continue
            score := box.y + box.h
            if RegExMatch(ElementName(element), "i)claude|prompt|reply|message|nachricht|antwort")
                score += 100000
            if (score > bestScore) {
                best := element
                bestScore := score
            }
        }
    }
    return best
}

; Screen rectangle of an element, or an empty string if it is not usable.
GetBox(element, id) {
    try {
        ComCall(28, element, "int*", &enabled := 0)
        rect := Buffer(16, 0)
        ComCall(43, element, "ptr", rect)
        left := NumGet(rect, 0, "int")
        top := NumGet(rect, 4, "int")
        width := NumGet(rect, 8, "int") - left
        height := NumGet(rect, 12, "int") - top
        WinGetClientPos &x, &y, &w, &h, id
        centerX := left + width // 2
        centerY := top + height // 2
        if (!enabled || width <= 0 || height <= 0)
            return ""
        if (centerX < x || centerX > x + w || centerY < y || centerY > y + h)
            return ""
        return { x: left, y: top, w: width, h: height }
    }
    return ""
}

ElementName(element) {
    ComCall(23, element, "ptr*", &text := 0)
    if !text
        return ""
    name := StrGet(text, "UTF-16")
    DllCall("oleaut32\SysFreeString", "ptr", text)
    return name
}

FocusElement(element) {
    try {
        ComCall(3, element)
        Sleep 50
        ComCall(26, element, "int*", &focused := 0)
        if focused
            return true
    }
    ; Clicking also works when the element does not accept the focus directly.
    if box := GetBox(element, WinExist("A")) {
        Send "{Click " (box.x + box.w // 2) " " (box.y + box.h // 2) "}"
        return true
    }
    return false
}

; Backup: the position saved with the setup key. It is measured from the left
; and bottom edge, because the box stays at the bottom when the window resizes.
ClickSavedPosition(id) {
    left := ReadSetting("BoxFromLeft", "")
    bottom := ReadSetting("BoxFromBottom", "")
    if (left = "" || bottom = "")
        return false
    WinGetClientPos &x, &y, &w, &h, id
    if (left >= w || bottom >= h)
        return false
    Send "{Click " (x + left) " " (y + h - bottom) "}"
    return true
}

SavePosition(*) {
    MouseGetPos &mouseX, &mouseY, &id
    if !id || !WinExist("ahk_id " id " ahk_exe claude.exe") {
        Notify("Point the mouse at Claude's message box first.")
        return
    }
    WinGetClientPos &x, &y, &w, &h, id
    IniWrite mouseX - x, SettingsFile, "Settings", "BoxFromLeft"
    IniWrite y + h - mouseY, SettingsFile, "Settings", "BoxFromBottom"
    Notify("Message box position saved.")
}

Notify(text) {
    ToolTip text
    SetTimer () => ToolTip(), -3000
}
