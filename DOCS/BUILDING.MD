# Building NowBasic Micro

The shipped executables run natively on Win16. Rebuilding the compiler itself is a separate host-side operation.

## Windows development host

1. Install Python 3.8+ and native Windows JWASM (2.11).
2. Ensure `JWASM.EXE` is on PATH, set `JWASM_EXE` in the environment, or specify its full path in `MAKE.LOCAL`.
3. Run `MAKE` from the repository root.

No DOSBox-X, NBJWLINK, proprietary Windows files or pip packages are needed for MAKE. The custom Python NE emitter is the linker. New candidates appear in `BUILD/LOCAL/<timestamp>/DIST`; existing `DIST` remains unchanged. The timestamped OUTPUT ZIP includes build diagnostics and successful candidates. `MAKE /CHECK` checks tools only.

## GNU alternative

With GNU `as`, `ld` and `objcopy` on PATH, run `python3 TOOLS/MAKELOG.PY --backend gnu`. Reference hashes are in `DOCS/B124_REFERENCE.JSON`. JWASM may emit equivalent instructions using different bytes; hash differences alone do not establish native compatibility.

The public source package includes only tools required to rebuild and validate the compiler binaries. Internal QA infrastructure is maintained separately.
