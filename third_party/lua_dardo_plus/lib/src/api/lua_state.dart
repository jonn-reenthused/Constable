import 'lua_aux_lib.dart';
import 'lua_basic_api.dart';
import 'lua_coroutine.dart';
import 'lua_debug.dart';
import '../state/lua_state_impl.dart';

const luaMinStack = 20;
const luaMaxStack = 1000000;
const luaRegistryIndex = -luaMaxStack - 1000;
const luaMultret = -1;
const luaRidxGlobals = 2;

const luaMaxInteger = 1 << 63 - 1;
const luaMinInteger = -1 << 63;

/// Returns the pseudo-index for an upvalue at the given index (1-based).
/// Use this in Dart closures to access upvalues pushed before the closure.
int luaUpvalueIndex(int i) => luaRegistryIndex - i;

/// Abstract base class for Lua state operations.
/// Combines basic API, auxiliary library, coroutine support, and debug features.
abstract class LuaState extends LuaBasicAPI implements LuaAuxLib, LuaCoroutineLib, LuaDebug {
  /// Maximum VM instructions before an error is raised (0 = unlimited).
  int get instructionLimit;
  set instructionLimit(int value);

  /// Instructions executed since the counter was last reset.
  int get instructionCount;
  set instructionCount(int value);

  /// Wall-clock deadline for the current execution, in microseconds since
  /// the epoch (0 = no time limit). Checked periodically, not per
  /// instruction, so it only bounds long-running calls.
  int get executionDeadlineUs;
  set executionDeadlineUs(int value);

  static LuaState newState() {
    return LuaStateImpl();
  }
}
