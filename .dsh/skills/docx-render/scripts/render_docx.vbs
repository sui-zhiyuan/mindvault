' render_docx.vbs - drive Word from VBScript, because PowerShell's late-bound COM
' adapter deadlocks on Word's Save/Export calls (spins CPU forever, no I/O, no dialog).
' cscript runs the very same calls without a problem.
'
' Paths arrive through process environment variables (Unicode-safe; keeps this file ASCII).
'   DOCX_SRC  - the private copy to open (already copied by the caller)
'   DOCX_PDF  - where to write the PDF
'   DOCX_TXT  - where to write the plain text (UTF-16LE, converted to UTF-8 by the caller)
' This file MUST stay pure ASCII.

On Error Resume Next
Dim sh, env, fso, w, d, src, pdf, txt, body
Set sh = CreateObject("WScript.Shell")
Set env = sh.Environment("PROCESS")
src = env("DOCX_SRC")
pdf = env("DOCX_PDF")
txt = env("DOCX_TXT")
Set fso = CreateObject("Scripting.FileSystemObject")

If Not fso.FileExists(src) Then
  WScript.Echo "ERROR=NO_SOURCE"
  WScript.Quit 3
End If

Set w = CreateObject("Word.Application")
If Err.Number <> 0 Then
  WScript.Echo "ERROR=WORD_START " & Err.Description
  WScript.Quit 4
End If
w.Visible = False
w.DisplayAlerts = 0
Err.Clear

Set d = w.Documents.Open(src, False, True, False)
If Err.Number <> 0 Then
  WScript.Echo "ERROR=OPEN " & Err.Number & " " & Err.Description
  w.Quit
  WScript.Quit 4
End If
Err.Clear

WScript.Echo "PAGES=" & d.ComputeStatistics(2)
Err.Clear

d.ExportAsFixedFormat pdf, 17
If Err.Number <> 0 Then
  WScript.Echo "EXPORT_ERR=" & Err.Number & " " & Err.Description
ElseIf fso.FileExists(pdf) Then
  WScript.Echo "PDF_BYTES=" & fso.GetFile(pdf).Size
End If
Err.Clear

body = d.Content.Text
body = Replace(body, vbCr, vbLf)
Set ts = fso.CreateTextFile(txt, True, True)
ts.Write body
ts.Close
If Err.Number <> 0 Then WScript.Echo "TEXT_ERR=" & Err.Number & " " & Err.Description
Err.Clear

d.Close 0
Err.Clear
w.Quit

WScript.Echo "STATUS=DONE"
