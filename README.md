# Claude Push to Talk

A Windows hotkey for talking to the Claude desktop app from a game or any other program. Press Ctrl + D, speak, and press Ctrl + D again. The script sends the message to the open Claude chat while your current window keeps the focus.

This is an unofficial script and is not made by Anthropic.

## Requirements

- Windows 10 or 11
- Claude desktop app, with microphone access allowed
- [AutoHotkey v2](https://www.autohotkey.com)

## Setup

1. Open Claude, click into the message box and press Ctrl + D. Dictation should start. Press Ctrl + D again to stop it. If this does not work, the script will not work either.
2. Download this repository and unpack it to a folder where it can stay.
3. Double click `Install.cmd`. It installs AutoHotkey v2 if needed, starts the script and adds it to Windows startup.
4. Check that a green H icon appears in the taskbar.

The script finds the message box by itself. If it cannot, point the mouse at the box and press Ctrl + Alt + F8 to save its position as a backup.

## Use

1. Leave the chat you want to use open in Claude.
2. Press Ctrl + D and speak.
3. Press Ctrl + D again. The message is sent as soon as the text is complete.

The script presses Claude's own buttons in the background, so Claude should be visible, for example on a second monitor. If the window is minimized or a button is not found, the script switches to Claude for a moment instead.

A recording that is never ended stops after two minutes. Its text stays in the message box and is not sent.

To stop the script from starting with Windows, double click `Uninstall.cmd`.

## Games with anti cheat

Some anti cheat systems react to AutoHotkey. Before starting such a game, right click the green H icon and choose Exit.

## Minecraft

- The game keeps running while you talk.
- While the script runs, other programs do not receive Ctrl + D. If Ctrl is the sprint key, sprinting to the right starts the script, so move sprint to another key.
- If the script has to switch windows, the game may pause. Press F3 + P once to turn that off.

## Settings

Edit `settings.ini`, then right click the green H icon and choose Reload Script.

| Setting | Meaning |
| --- | --- |
| TalkKey | Key that starts and stops talking. `^d` is Ctrl + D, `SC029` is the key left of 1. Use `XButton1` or `XButton2` for side mouse buttons |
| SetupKey | Key that saves the message box position |
| DictationShortcut | Claude's dictation shortcut |
| SettleTime | The message is sent when the text has not changed for this many milliseconds |
| TranscribeDelay | Wait before sending when the script had to switch to Claude, in milliseconds |
| Debug | 1 writes button names and errors to `debug.log`. The dictated text is not logged |
| AutoSend | 1 sends the message, 0 only fills in the text |
| MaxSeconds | A recording stops by itself after this many seconds |

## Troubleshooting

- **The message is not sent or its end is missing:** raise SettleTime to 1000.
- **The text does not land in the message box:** save the position again with Ctrl + Alt + F8.
- **Nothing happens in a game:** if the game runs as administrator, run the script as administrator too.
