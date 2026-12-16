# Local patches (Constable fork of lua_dardo_plus 0.3.1, Apache-2.0)

- Lexer: hexadecimal literals (`0xFF`) and exponents (`1e5`, `2.5e-1`) now parse.
- `load()`: compile errors return `luaErrSyntax` with the message instead of throwing;
  honours the `mode` argument ("t" rejects binary chunks).
- `error()` raises `LuaError` carrying the original Lua value; `pcall` returns it unchanged.
- `#` on strings returns the length (previously fell through to an error).
- `toIntegerX` accepts floats with an exact integer value and numeric strings.
- String library: real Lua pattern matching (port of lstrlib.c) for find/match/gmatch/gsub,
  including captures, `%b`, `%f`, position captures and table/function replacements.
- `string.format`: `%e %g %q %a`, precision for `%s`, width/flag padding.
- VM: optional instruction budget (`instructionLimit` / `instructionCount`), faster RETURN check.

Known gaps: `goto`/labels, coroutines resuming across nested calls, Lua 5.4 syntax.
- `\\ddd` decimal string escapes work.
