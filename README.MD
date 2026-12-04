# NowBasic Micro

**Public WIP release — 0.0.126 (b126)**

## About the project

[NowBasic](https://github.com/techdistractions/nowbasic) is a BASIC language project exploring application development for classic computers and operating systems. **NowBasic Micro is a small, independent implementation of a subset of the NowBasic language**, designed specifically for early Microsoft Windows and the limitations of original 8086/8088 hardware. It is not intended to implement the full language specification.

This is a fun retrocomputing project rather than a serious or production development tool. It is, however, a functional development environment: on an XT running Windows in real mode, you can **design forms, edit BASIC code, compile native Windows executables and run your applications**, all on the same machine.

The entire IDE and compiler fit into a single executable of around 53 KiB. No separate BASIC runtime, assembler or linker is required to compile and run applications. NowBasic Micro has been tested on physical hardware as well as in emulated environments.

## Project authorship and development

NowBasic Micro was conceived, designed, developed and directed by **4am Programming / Tech Distractions** as part of the wider NowBasic project.

The project's architecture, language design, technical requirements and physical hardware testing are human-led, while the software engineering and coding have been undertaken by OpenAI Codex, ChatGPT and Qwen under human direction.

The project is an exploration of what can be achieved by combining human creativity, technical knowledge and a passion for retrocomputing with modern AI-assisted software development.

## Download and run

| Windows version | Executable | Size |
|---|---|---:|
| Windows 1.01 / 2.03 | `NBMICRO.EXE` | 54,288 bytes |
| Windows 3.0 real mode | `NBMICRO3.EXE` | 54,064 bytes |

Download complete packages from the [releases page](https://github.com/techdistractions/NBMICRO/releases). The current [repository archive](https://github.com/techdistractions/NBMICRO/archive/refs/heads/main.zip) also contains the complete ready-to-run DIST directory.

Extract into a DOS-accessible directory, start Windows (`WIN /R` for Windows 3.0 real mode), and launch the appropriate executable from the directory containing HELP.TXT. Bring your own DOS and Windows installation.

### Changes in 0.0.126

- Extend the independent native multiline EDIT heap to Windows 1/2, addressing the reported NBS loading and form synchronisation failures. Uses only existing early Windows KERNEL imports.
- Windows 1/2 executable: 54,288 bytes (+48); Windows 3 remains 54,064 bytes. Compiler workspace unchanged.
- The Windows 3 functional fix was confirmed in a Windows 3 VM in b125. The Windows 2 fix has been confirmed by the project maintainer. Windows 1 live qualification remains outstanding.
- Both executables identify as b126.

## What can you do with it?

- Write and edit BASIC using optional syntax highlighting, auto-indent and F1 QuickHelp.
- Visually lay out forms and native controls; edit properties and event procedures in BASIC.
- Compile standalone native 16-bit Windows NE executables for the early Windows and Windows 3 target profiles.
- Use integer, long, software floating-point and string types, arrays, procedures, structured control flow, native controls, menus, graphics and file operations.
- Compile projects interactively or in batch mode.

## A first program

```basic
TARGET MICROWIN
STARTUP SUB Main

SUB Main()
    MsgBox "Hello from NowBasic Micro!"
END SUB
```

Save as `HELLO.NBS`, select the desired target in the Build menu, then choose **Build > Build**. Run the resulting `HELLO.EXE` or `HELLO3.EXE` in Windows. To turn the program into a form application, choose **Edit > Insert... > Add First Form**, add a control, then choose **Sync > Form → Code**.

## Documentation and examples

- [User guide](DIST/README.TXT): installation, editor, form designer, compilation and current limits.
- [Micro language reference](DIST/HELP.TXT): the syntax, functions, properties, methods and events available in this release; also used by F1 QuickHelp.
- [Examples](DIST/EXAMPLES): simple programs and larger demonstrations, including a text editor, graphics and multiple forms.
- [NowBasic language specification](DOCS/LANGREF.TXT): the broader language reference, not a claim of complete compatibility with Micro.

## Work in progress

This is a public WIP release, not a production-ready tool. Physical hardware testing has been carried out, but not every language feature, operating-system configuration or designer workflow has been exhaustively tested. Keep backups of your source files. The designer uses explicit Code/Form synchronisation, and the compact compiler has finite workspaces. Refer to the user guide and Micro language reference for current limitations.

## Source code

The IDE and compiler are written in 8086 assembly. The application source is published for inspection and study. The host-side build toolchain and internal QA infrastructure are maintained separately and are not included in this repository, so the published tree alone is not sufficient to rebuild NBMicro itself. The supplied executable can compile BASIC applications directly on the original hardware without any external build tools. The Windows 1/2 host entry is [SRC/MICRO.ASM](SRC/MICRO.ASM); the Windows 3 host entry is [SRC/MICRO3.ASM](SRC/MICRO3.ASM). Both use the common assembly modules in SRC. Both host entries include their native EDIT heap allocation directly. No source patch is required.

## Feedback

Include the NBMicro build number, Windows version, hardware or emulator, and steps to reproduce an issue. Small example programs are particularly useful.

## Licensing

Original NowBasic Micro implementation code is dedicated to the public domain under [CC0 1.0 Universal](LICENSE), consistent with the main [NowBasic project](https://github.com/techdistractions/nowbasic). The full NowBasic language specification retains its separate CC BY-ND 4.0 notice. Third-party components retain their respective licences. See `DOCS/REUSE.TXT` for implementation provenance.
