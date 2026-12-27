#Requires AutoHotkey v2.0
#SingleInstance Force

; Claude push to talk
; Press the talk key, speak, press it again. The message goes to the chat that is open
; in the Claude desktop app, while the current window keeps the focus.

; Use real pixels on every monitor, so clicks land correctly with mixed scaling.
DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"
; No extra pause after switching windows.
SetWinDelay -1

SettingsFile := A_ScriptDir "\settings.ini"

ReadSetting(name, fallback) {
    return IniRead(SettingsFile, "Settings", name, fallback)
}

TalkKey := ReadSetting("TalkKey", "^d")
SetupKey := ReadSetting("SetupKey", "^!F8")
DictationShortcut := ReadSetting("DictationShortcut", "^d")
TranscribeDelay := Integer(ReadSetting("TranscribeDelay", "2000"))
AutoSend := Integer(ReadSetting("AutoSend", "1"))
SettleTime := Integer(ReadSetting("SettleTime", "500"))
Debug := Integer(ReadSetting("Debug", "0"))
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
LastBox := ""
InBackground := false
GuardedWindow := 0
GuardUntil := 0

; Names of Claude's buttons, in English and German.
StartNames := "i)^(dictate|start dictation|diktieren|diktat starten)"
StopOnlyNames := "i)^(stop|end|finish).*(dictat|record|listen)|^(diktat|aufnahme).*(stop|beend)"
StopNames := StopOnlyNames "|^(dictate|diktieren)"
SendNames := "i)^(send|queue|senden|nachricht senden)"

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
; Both work through Claude's own buttons in the background, so the current
; window keeps the focus. If the buttons are not found, the script switches to
; Claude for a moment and uses its keyboard shortcut.
Talk(*) {
    if Recording
        FinishTalking(true)
    else if !Busy
        StartTalking()
}

StartTalking() {
    global Busy, Recording, InBackground, ClaudeWindow
    Busy := true
    try {
        ClaudeWindow := FindClaude()
        if !ClaudeWindow {
            Notify("Claude is not open.")
            return
        }
        InBackground := PressButton(StartNames)
        if (!InBackground && !StartInForeground())
            return
        ; Holding the key repeats it, so wait until it is released.
        KeyWait HoldKey
        Recording := true
        SetTimer StopForgottenRecording, -MaxSeconds * 1000
        LogButtons("recording")
    } catch as err {
        Notify("Error: " err.Message)
        WriteLog("start error: " err.Message " line " err.Line)
    } finally {
        Busy := false
    }
}

FinishTalking(sendMessage) {
    global Busy, Recording
    if Busy
        return
    Busy := true
    SetTimer StopForgottenRecording, 0
    try {
        LogButtons("before stop")
        if (InBackground && PressButton(StopNames)) {
            KeyWait HoldKey
            if sendMessage && AutoSend
                SendInBackground()
        } else {
            FinishInForeground(sendMessage && AutoSend)
        }
    } catch as err {
        Notify("Error: " err.Message)
        WriteLog("finish error: " err.Message " line " err.Line)
    } finally {
        Recording := false
        Busy := false
    }
}

; Waits until the dictated text is complete, then presses the send button.
; The text is complete when it has not changed for SettleTime milliseconds.
SendInBackground() {
    started := A_TickCount
    lastText := ""
    lastChange := A_TickCount
    Loop {
        Sleep 50
        text := MessageText()
        if (text !== lastText) {
            lastText := text
            lastChange := A_TickCount
        }
        waited := A_TickCount - started
        settled := A_TickCount - lastChange >= SettleTime
        if (settled && Trim(text, " `t`r`n") != "" && !FindButton(StopOnlyNames)) {
            LogButtons("before send, " waited " ms")
            if PressButton(SendNames)
                return
        }
        if (waited > 10000) {
            LogButtons("send timeout, text length " StrLen(text))
            Notify("The message was not sent. Check the message box in Claude.")
            return
        }
    }
}

; Stops a recording that was never ended. The text stays in the message box.
StopForgottenRecording() {
    if !Recording
        return
    FinishTalking(false)
    Notify("Recording stopped after " MaxSeconds " seconds. The text was not sent.")
}

; ---------- Backup that switches to Claude ----------

StartInForeground() {
    global PreviousWindow
    PreviousWindow := WinExist("A")
    MouseGetPos &oldX, &oldY
    ; Stop movement keys such as W from being typed into the chat while the
    ; windows switch. "I" lets the keys sent by this script through.
    blocker := InputHook("L0 I")
    blocker.Start()
    started := false
    try {
        if !ActivateClaude() {
            Notify("Could not switch to Claude.")
            return false
        }
        box := FindMessageBox(ClaudeWindow)
        if !(box && FocusElement(box)) && !ClickSavedPosition(ClaudeWindow) {
            Notify("Message box not found. Point the mouse at it and press Ctrl + Alt + F8.")
            return false
        }
        MouseMove oldX, oldY, 0
        Sleep 100
        Send DictationShortcut
        started := true
    } finally {
        blocker.Stop()
        if !started
            RestorePreviousWindow()
    }
    return started
}

FinishInForeground(sendMessage) {
    global PreviousWindow
    if InBackground
        PreviousWindow := WinExist("A")
    try {
        if !ActivateClaude() {
            Notify("Could not switch to Claude. Nothing was sent.")
            return
        }
        Send DictationShortcut
        KeyWait HoldKey
        Sleep TranscribeDelay
        if sendMessage {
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
    } finally {
        RestorePreviousWindow()
    }
}

ActivateClaude() {
    SetTimer GuardFocus, 0
    DllCall("LockSetForegroundWindow", "uint", 2)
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

; ---------- Claude's buttons and text ----------

; Presses the first button next to the message box whose name matches.
PressButton(names) {
    button := FindButton(names)
    if !button
        return false
    ; Pattern 10000 is Invoke, the same action as a click.
    ComCall(16, button.element, "int", 10000, "ptr*", &ptr := 0)
    if !ptr
        return false
    pattern := ComObjQuery(ComValue(13, ptr), "{fb377fbe-8ea6-46d5-9c73-6499642d3059}")
    StartFocusGuard()
    ComCall(3, pattern)
    WriteLog("pressed '" button.name "'")
    return true
}

; Claude brings its window to the front when one of its buttons is pressed.
; Windows can refuse that. If it still happens, the guard switches back at once.
StartFocusGuard() {
    global GuardedWindow, GuardUntil
    active := WinExist("A")
    if (!active || active = ClaudeWindow)
        return
    GuardedWindow := active
    GuardUntil := A_TickCount + 1500
    ; SPI_SETFOREGROUNDLOCKTIMEOUT: 200000 ms is the Windows default. AutoHotkey
    ; may set it to 0, which lets every program take the focus.
    DllCall("SystemParametersInfoW", "uint", 0x2001, "uint", 0, "ptr", 200000, "uint", 0)
    locked := DllCall("LockSetForegroundWindow", "uint", 1)
    WriteLog("focus lock " (locked ? "set" : "refused"))
    SetTimer GuardFocus, 10
}

GuardFocus() {
    if (A_TickCount > GuardUntil) {
        SetTimer GuardFocus, 0
        DllCall("LockSetForegroundWindow", "uint", 2)
        return
    }
    ; Clicks are ignored, because games use them all the time. Alt means the
    ; user is switching windows with Alt + Tab.
    if GetKeyState("Alt", "P")
        return
    if (WinExist("A") = ClaudeWindow && WinExist(GuardedWindow)) {
        started := A_TickCount
        DllCall("LockSetForegroundWindow", "uint", 2)
        try WinActivate GuardedWindow
        WriteLog("Claude took the focus, switched back in " (A_TickCount - started) " ms")
    }
}

FindButton(names) {
    for button in ListButtons() {
        if (button.enabled && RegExMatch(button.name, names))
            return button
    }
    return ""
}

; Lists only the buttons right next to the message box, not the whole window.
ListButtons() {
    global LastBox
    buttons := []
    try {
        if box := FindMessageBox(ClaudeWindow)
            LastBox := GetBox(box, ClaudeWindow)
    }
    if !LastBox
        return buttons
    try list := FindElements(ClaudeWindow, 50000, &count)
    catch
        return buttons
    Loop count {
        try {
            ComCall(4, list, "int", A_Index - 1, "ptr*", &ptr := 0)
            element := ComValue(13, ptr)
            rect := Buffer(16, 0)
            ComCall(43, element, "ptr", rect)
            left := NumGet(rect, 0, "int"), top := NumGet(rect, 4, "int")
            right := NumGet(rect, 8, "int"), bottom := NumGet(rect, 12, "int")
            if (bottom < LastBox.y - 60 || top > LastBox.y + LastBox.h + 120)
                continue
            if (left < LastBox.x - 60 || left > LastBox.x + LastBox.w + 200)
                continue
            ComCall(28, element, "int*", &enabled := 0)
            buttons.Push({ element: element, name: ElementName(element), enabled: enabled })
        }
    }
    return buttons
}

; Text in the message box, read through the Text pattern (10014).
MessageText() {
    try {
        box := FindMessageBox(ClaudeWindow)
        if !box
            return ""
        ComCall(16, box, "int", 10014, "ptr*", &ptr := 0)
        if !ptr
            return ""
        pattern := ComObjQuery(ComValue(13, ptr), "{32eba289-3583-42c9-9c59-3b6d9a1e9b6a}")
        ComCall(7, pattern, "ptr*", &ptr := 0)
        range := ComValue(13, ptr)
        ComCall(12, range, "int", -1, "ptr*", &text := 0)
        if !text
            return ""
        result := StrGet(text, "UTF-16")
        DllCall("oleaut32\SysFreeString", "ptr", text)
        return result
    }
    return ""
}

; Writes button names to debug.log when Debug=1. The dictated text is not logged.
LogButtons(label) {
    if !Debug
        return
    line := label ":"
    for button in ListButtons()
        line .= " [" button.name (button.enabled ? "" : ", disabled") "]"
    WriteLog(line)
}

WriteLog(line) {
    if Debug
        try FileAppend FormatTime(, "HH:mm:ss") "." Format("{:03}", A_MSec) " " line "`n", A_ScriptDir "\debug.log", "UTF-8"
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

; Returns all elements of one control type in the window.
FindElements(id, controlType, &count) {
    global Automation
    if !Automation
        Automation := ComObject("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")
    count := 0

    ; ElementFromHandle
    ComCall(6, Automation, "ptr", id, "ptr*", &ptr := 0)
    if !ptr
        return ""
    root := ComValue(13, ptr)

    ; CreatePropertyCondition: 30003 is the control type property
    value := Buffer(24, 0)
    NumPut("ushort", 3, value, 0)
    NumPut("int", controlType, value, 8)
    ComCall(23, Automation, "int", 30003, "ptr", value, "ptr*", &ptr := 0)
    condition := ComValue(13, ptr)

    ; FindAll in all descendants
    ComCall(6, root, "int", 4, "ptr", condition, "ptr*", &ptr := 0)
    if !ptr
        return ""
    list := ComValue(13, ptr)
    ComCall(3, list, "int*", &count)
    return list
}

SearchMessageBox(id) {
    ; 50004 is a text field
    list := FindElements(id, 50004, &count)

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
