NOWBASIC MICRO 0.0.124 / b124
Public WIP release - 0.0.124 / Windows 3 hotfix 1
========================================================================

ABOUT NOWBASIC MICRO

NowBasic is a BASIC language project exploring application development
for classic computers and operating systems. NowBasic Micro is its
small, independent implementation for early Microsoft Windows. It
implements a subset of the NowBasic language suited to the limitations
of the original hardware, rather than the full language specification.

Micro is a fun retrocomputing project, not intended as a serious or
production development tool. It is, however, a functional development
environment: on an XT running Windows in real mode, you can visually
design forms, edit BASIC code, compile it into native Windows EXEs and
run the resulting applications, all on the same machine.

The IDE and compiler fit into a single executable of around 53 KiB.
There is no separate BASIC runtime, assembler or linker required to
build or run your applications. NowBasic Micro has been tested on
physical hardware as well as in emulated environments.

This is a public work-in-progress release. Expect limitations
and occasional bugs, and keep backup copies of your source files.

PROJECT AUTHORSHIP AND DEVELOPMENT
----------------------------------
NowBasic Micro was conceived, designed, developed and directed by 4am
Programming / Tech Distractions as part of the wider NowBasic project.

The project's architecture, language design, technical requirements and
physical hardware testing are human-led, while the software engineering
and coding have been undertaken by OpenAI Codex, ChatGPT and Qwen under
human direction.

The project is an exploration of what can be achieved by combining human
creativity, technical knowledge and a passion for retrocomputing with
modern AI-assisted software development.

SYSTEM REQUIREMENTS AND INSTALLATION
------------------------------------
  CPU:        Intel 8086/8088 or compatible, or later
  Windows:    1.01, 2.03 or 3.0 in real mode
  Files:      NBMICRO.EXE  (Windows 1/2)
              NBMICRO3.EXE (Windows 3)
              HELP.TXT    (in-IDE language reference)
              EXAMPLES    (sample BASIC programs)

Extract the appropriate release ZIP to a DOS-accessible directory.
Start Windows (WIN /R for Windows 3.0 real mode) and launch the matching
EXE from the directory containing HELP.TXT. No installation program is
needed. You need your own DOS and Windows installation and sufficient
free memory and disk space for the IDE and your program.

WINDOWS 3 HOTFIX 1 (2026-12-03)
-------------------------------
The corrected NBMICRO3.EXE is 54064 bytes and gives the native
multiline EDIT its own expandable heap. This fixes reported NBS
loading (including command-line startup) and first-form sync failures.
The maintainer confirmed the corrected executable works in a Win3 VM.
Full regression remains outstanding. NBMICRO.EXE is unchanged.
Original release ZIPs may still contain the affected b124 Win3 EXE.
Use the corrected binary from the repository DIST directory.
The executable retains its original b124 version string.

YOUR FIRST PROGRAM
------------------
1. Open EXAMPLES\HELLO.NBS using File > Open, or enter this code:

       TARGET MICROWIN
       STARTUP SUB Main

       SUB Main()
           MsgBox "Hello from NowBasic Micro!"
       END SUB

2. Save the source as HELLO.NBS.
3. In Build, select the desired target and choose Build > Build.
4. Run HELLO.EXE (or HELLO3.EXE for Win3) from your Windows shell.

TARGET MICROWIN selects the Micro language profile. STARTUP identifies
where the program begins. Every source program needs a startup entry.
Generated applications are standalone native Windows executables.

USING THE EDITOR
----------------
File > New, Open, Save and Save As manage .NBS source files. Use the
native file picker to select drives, directories and files. Enter a
DOS wildcard in the pattern box and choose Filter to narrow the list.
Save writes to the associated file; existing files require confirmation.

The title bar shows the filename. An asterisk (*) means the source has
changed since it was last saved. A plus (+) indicates pending form
layout changes. Building does not save the source automatically.

Config > Syntax Highlighting enables optional keyword (blue), string
(red) and comment (green) colours. It is off by default. Press Enter
to inherit the preceding line's indentation. Tab inserts four spaces.
On some displays, long lines or unusual text geometry may not colour
fully; native repainting can temporarily restore plain text.

Keyboard shortcuts (Windows 2 and later):
  F5       Build           Ctrl+N    New
  Ctrl+O   Open            Ctrl+S    Save
  Ctrl+X   Cut             Ctrl+C    Copy
  Ctrl+V   Paste           Shift+Del Cut
  Ctrl+Ins Copy            Shift+Ins Paste
  F1       QuickHelp

Use the menus and mouse on Windows 1. F1 QuickHelp is also available.
Windows 3 users can select editor and dialog fonts independently via
Config > Editor Font and Config > UI Font. Font choices are per session.

DESIGNING A FORM
----------------
1. Start with the example above or an existing .NBS program.
2. Choose Edit > Insert... and select Add First Form. The existing
   Main procedure is preserved and called when the form loads.
3. Choose Edit > Insert... again to add a Button or another control.
4. Click a control to select it. Drag to move, or use the lower-right
   handle (or Shift-drag) to resize it.
5. Choose Sync > Form -> Code to apply the layout to your BASIC source.
6. Edit captions, properties and event procedures in the source editor.
   Choose Sync > Code -> Form to update the preview from your code.
7. Save the source, build it and run the resulting Windows EXE.

The designer is a simple visual layout tool. Properties and event code
are edited in BASIC, not in a separate property inspector. The editor
remains available while the preview is open.

Config > Show Grid and Snap to Grid assist placement. Hold Ctrl to
bypass snapping; Escape cancels a drag. Sync > Next Form cycles through
forms. Delete or Edit > Remove Control removes an unreferenced selected
control. Edit > Remove Form removes an unreferenced auxiliary form.

Code and layout do not merge automatically. Sync > Form -> Code applies
the layout draft to the code; Sync > Code -> Form rebuilds the preview.
If both have changed, review the confirmation before choosing which
version to keep. Save, Build, New and Open require pending layout
changes to be applied or discarded. Exit also offers discard or cancel.

COMPILING APPLICATIONS
----------------------
Choose one or both target profiles in the Build menu:
  Win1/2 NE: HELLO.EXE   (default target)
  Win3 NE:   HELLO3.EXE  (Windows 3.0 baseline)

Outputs use DOS 8.3 filenames based on the source name. The Win3 target
adds 3, shortening the stem if necessary to avoid collisions. Files
are written beside the last opened or saved source. Untitled programs
build UNTITLED.EXE and UNTITLE3.EXE in the current DOS directory.
Existing EXE files are protected against unintended replacement.
Compiler errors identify the first offending line; correct and retry.

You can also use a Windows launcher to open or compile a source:
  NBMICRO.EXE HELLO.NBS       Open source in the editor
  NBMICRO.EXE /B1 HELLO.NBS   Build Win1/2 and exit
  NBMICRO.EXE /B2 HELLO.NBS   Build Win3 and exit
  NBMICRO.EXE /B3 HELLO.NBS   Build both and exit

The same switches work with NBMICRO3.EXE. Batch mode requires a .NBS
file and runs without editor or message boxes. Results and errors are
written to a source-named LOG file (e.g. HELLO.LOG), replacing the
previous log. A failed first export stops /B3. Use valid DOS paths.

LANGUAGE AND QUICKHELP
----------------------
The Micro subset includes INTEGER, LONG, software SINGLE and STRING;
fixed and dynamic arrays; SUB and FUNCTION procedures; structured
control flow; native forms, controls and menus; graphics; file I/O;
and error handling. Not all features of the full NowBasic language
are available. Consult HELP.TXT for the implemented syntax, properties,
methods, events and limitations.

Place the caret on a keyword or member name and press F1 (or choose
Help > QuickHelp). A matching reference entry appears in a selectable
text window. You can copy examples into your source. Editing help text
in that window does not change the reference file or your program.
QuickHelp uses HELP.TXT in the IDE's startup directory.

EXAMPLES TO TRY
---------------
  HELLO.NBS     A first message box
  LOOPS.NBS     Control flow
  PROCS.NBS     Procedures and functions
  STRINGS.NBS   String handling
  FORMS.NBS     A native Windows form
  CONTROLS.NBS  Checkboxes and radio buttons
  MULTFORM.NBS  Multiple forms and events
  GRAPHICS.NBS  Drawing on forms
  MPAINT.NBS    A small paint demonstration
  MINIPAD.NBS   A simple text editor
  PADMENU.NBS   A menu-driven editor
  HELPVIEW.NBS  A searchable help viewer
  TEXTIO.NBS    Text file input and output
  BINARY72.NBS  Binary file operations
  BROWSE.NBS    Drive, directory and file lists
  GUI77.NBS     Timer, list box and scrollbar
  GUI78.NBS     Monochrome picture box (requires PIC78.BMP)

More examples are included. Run the picture example from the EXAMPLES
directory, and run the help viewer beside HELP.TXT.

CURRENT LIMITATIONS
-------------------
This is a deliberately compact implementation, with finite compiler
workspaces and the restrictions of 16-bit Windows. A native EDIT control
may hold less text than the compiler's source buffer. Keep projects
small. The following limits are useful when planning your programs:

  Source including line endings      16,383 bytes
  Identifier length                   31 characters
  String literal length               127 characters
  Fixed string capacity               28,672 characters
  Shared compiler name arena          2,048 bytes
  Expression / block nesting          16 / 8
  Initialized data staging            2,048 bytes
  Emitted code staging                15,360 bytes
  Combined EXE workspace              19,456 bytes
  Menu entries (including separators) 12
  Command tail                        127 characters
  Shell path and arguments            127 characters each

Forms, controls, arrays and strings share finite application memory.
No separate arbitrary count quota is imposed on forms and controls.
SINGLE uses software arithmetic; no 8087 is required. Error handlers
cover explicit ERROR and channel I/O failures; not all runtime failures
can be trapped. Networking is outside the current subset.

The designer does not yet provide a property inspector or visual menu
editor. PictureBox is represented by a placeholder in the preview.
The WIP release has not undergone exhaustive compatibility testing.

SAFE SAVING AND FEEDBACK
------------------------
Keep backups of important .NBS files. If the native editor cannot load
an entire file, the original is left untouched and the editor copy is
marked untitled/modified. Check the contents before saving elsewhere.
If a save fails, inspect NBMICRO.$$$ and NBMICRO.BAK beside the source
before retrying. Staged saves are not guaranteed against power loss.

When reporting a problem, include the NBMicro build number, Windows
version, machine or emulator, and a small source example if possible.
Please identify whether the problem is with the IDE, compiler or
compiled application.
