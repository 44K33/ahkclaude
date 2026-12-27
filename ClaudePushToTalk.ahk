#Requires AutoHotkey v2.0
#SingleInstance Force

; Claude push to talk
; Hold the talk key, speak, let go. The message goes to the chat that is open
; in the Claude desktop app, then the previous window gets the focus back.

; Use real pixels on every monitor, so clicks land correctly with mixed scaling.
DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"

SettingsFile := A_ScriptDir "\settings.ini"

ReadSetting(name, fallback) {
    return IniRead(SettingsFile, "Settings", name, fallback)
}

TalkKey := ReadSetting("TalkKey", "F8")
SetupKey := ReadSetting("SetupKey", "^!F8")
DictationShortcut := ReadSetting("DictationShortcut", "^d")
TranscribeDelay := Integer(ReadSetting("TranscribeDelay", "1500"))
AutoSend := Integer(ReadSetting("AutoSend", "1"))
MaxSeconds := Integer(ReadSetting("MaxSeconds", "60"))

Busy := false

try {
    ; The star makes the key work while Shift or Ctrl is held, such as when sneaking.
    Hotkey "*" TalkKey, Talk
    Hotkey SetupKey, SavePosition
} catch as err {
    MsgBox "A key in settings.ini is not valid.`n`n" err.Message, "Claude push to talk", "Iconx"
    ExitApp
}

A_IconTip := "Claude push to talk (" TalkKey ")"

Talk(*) {
    global Busy
    if Busy
        return
    Busy := true
    blocker := ""
    previous := WinExist("A")
    MouseGetPos &oldX, &oldY

    try {
        claude := FindClaude()
        if !claude {
            Notify("Claude is not open.")
            return
        }

        ; Stop movement keys such as W from being typed into the chat.
        ; "I" lets the keys sent by this script through.
        blocker := InputHook("L0 I")
        blocker.Start()

        WinActivate claude
        if !WinWaitActive(claude, , 2) {
            Notify("Could not switch to Claude.")
            return
        }
        Sleep 100
        ClickMessageBox(claude)
        Sleep 100

        started := A_TickCount
        Send DictationShortcut
        KeyWait TalkKey, "T" MaxSeconds
        heldFor := A_TickCount - started

        ; Never type into another window if the focus moved in the meantime.
        if !WinActive(claude) {
            Notify("Claude lost the focus. Nothing was sent.")
            return
        }
        Send DictationShortcut

        ; A quick tap counts as a mistake and sends nothing.
        if (heldFor < 400)
            return

        Sleep TranscribeDelay
        if (AutoSend && WinActive(claude)) {
            Send "{Enter}"
            Sleep 200
        }
    } catch as err {
        Notify("Error: " err.Message)
    } finally {
        if blocker
            blocker.Stop()
        MouseMove oldX, oldY, 0
        if (previous && WinExist(previous))
            try WinActivate previous
        Busy := false
    }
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

; The position is saved from the left and bottom edge of the window,
; because the message box stays at the bottom when the window is resized.
ClickMessageBox(id) {
    left := ReadSetting("BoxFromLeft", "")
    bottom := ReadSetting("BoxFromBottom", "")
    if (left = "" || bottom = "")
        return
    WinGetClientPos &x, &y, &w, &h, id
    if (left >= w || bottom >= h) {
        Notify("Claude's window got smaller. Save the message box position again.")
        return
    }
    Click x + left, y + h - bottom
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
