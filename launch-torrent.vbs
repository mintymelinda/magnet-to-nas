Option Explicit

Dim shell, fso, rootDir, powershellExe, handlerPath, torrentPath, command

Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

If WScript.Arguments.Count <> 1 Then
    WScript.Quit 2
End If

torrentPath = WScript.Arguments(0)
rootDir = fso.GetParentFolderName(WScript.ScriptFullName)
powershellExe = shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"
handlerPath = fso.BuildPath(rootDir, "add-torrent-file.ps1")

If Not fso.FileExists(powershellExe) Then
    WScript.Quit 3
End If
If Not fso.FileExists(handlerPath) Then
    WScript.Quit 4
End If

' WScript runs this command without opening a console window. Keep every
' path and the incoming file argument quoted, including paths with spaces.
command = """" & powershellExe & """ -NoLogo -NoProfile -WindowStyle Hidden -STA -ExecutionPolicy Bypass -File """ & handlerPath & """ """ & torrentPath & """"
shell.Run command, 0, False
