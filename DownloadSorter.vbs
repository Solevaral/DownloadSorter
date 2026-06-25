' Silent launcher — runs DownloadSorter.ps1 in the background with no console window.
' Path is resolved relative to this file's location.
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
folder = fso.GetParentFolderName(WScript.ScriptFullName)
ps1 = folder & "\DownloadSorter.ps1"
sh.Run "powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & ps1 & """", 0, False
