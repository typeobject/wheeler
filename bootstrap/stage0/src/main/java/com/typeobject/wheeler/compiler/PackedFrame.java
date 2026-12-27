package com.typeobject.wheeler.compiler;

import com.typeobject.wheeler.core.bytecode.FunctionBody;
import com.typeobject.wheeler.core.bytecode.Instruction;
import com.typeobject.wheeler.core.bytecode.InstructionForm.OperandRole;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.ValueType;
import java.util.ArrayList;
import java.util.BitSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Assigns physical slots to one verified ordinary function in declaration order. */
final class PackedFrame {
  private record Literal(ValueType type, long bits) {}

  private final FunctionBody function;
  private final List<Instruction> body;
  private final int[] writes;
  private final int[] lastUse;
  private final int[] definition;
  private final int[] origin;
  private final int[] home;
  private final int[] slot;
  private final int[] block;
  private final int[] position;
  private final BitSet pinned = new BitSet();
  private final BitSet targets = new BitSet();
  private final BitSet omitted = new BitSet();
  private final Map<Literal, Integer> constants = new LinkedHashMap<>();

  private PackedFrame(FunctionBody function) {
    this.function = function;
    body = function.forward();
    int size = function.localCount();
    writes = new int[size];
    lastUse = new int[size];
    definition = new int[size];
    origin = new int[size];
    home = new int[size];
    slot = new int[size + 1];
    block = new int[body.size()];
    position = new int[body.size() + 1];

    for (int local = 0; local < size; local++) {
      origin[local] = local;
      home[local] = local;
      if (local < function.parameterCount()) {
        writes[local] = 1;
      }
    }
  }

  static FunctionBody layout(FunctionBody function) {
    // Each reversible direction names the same slots. Leave that contract
    // intact, including the final pair for an implicit result.
    if (function.reversible()) {
      return function;
    }

    var frame = new PackedFrame(function);
    frame.index();
    frame.partition();
    frame.shareValues();
    frame.placeWindows();
    return frame.emit();
  }

  // A descriptor's field index and a region's byte capacity are immediates.
  // Other operations use the same role names for local operands.
  private static boolean local(Opcode opcode, OperandRole role) {
    return switch (role) {
      case RESULT, RESULT_SLOT, LOCAL, DESTINATION, SOURCE, LEFT_SOURCE, RIGHT_SOURCE,
          CONDITION, OWNER, ITERATION, LIMIT, START, LENGTH, KEY -> true;
      case INDEX -> opcode != Opcode.RECORD_GET && opcode != Opcode.VARIANT_GET;
      case CAPACITY -> opcode != Opcode.REGION_NEW;
      case FUNCTION, GLOBAL, LEFT_GLOBAL, RIGHT_GLOBAL, IMMEDIATE, TARGET,
          ARGUMENT_BASE, ARGUMENT_COUNT, DESCRIPTOR, ELEMENT_BASE, ELEMENT_COUNT,
          TAG, OPERATION, ALLOCATION_LIMIT -> false;
    };
  }

  private static int index(Instruction instruction, OperandRole role) {
    return Math.toIntExact(instruction.operand(role));
  }

  private static int destination(Instruction instruction) {
    if (instruction.opcode() == Opcode.CALL_VALUE) {
      return index(instruction, OperandRole.RESULT);
    }

    if (instruction.opcode().form().roles().contains(OperandRole.DESTINATION)) {
      return index(instruction, OperandRole.DESTINATION);
    }

    return -1;
  }

  private void index() {
    for (int pc = 0; pc < body.size(); pc++) {
      Instruction instruction = body.get(pc);
      Opcode opcode = instruction.opcode();
      int destination = destination(instruction);
      if (destination >= 0) {
        writes[destination]++;
        definition[destination] = pc;
      }

      for (OperandRole role : opcode.form().roles()) {
        if (local(opcode, role)) {
          lastUse[index(instruction, role)] = pc;
        }

        switch (role) {
          case TARGET -> targets.set(index(instruction, role));
          case ARGUMENT_BASE -> window(instruction, role, OperandRole.ARGUMENT_COUNT);
          case ELEMENT_BASE -> window(instruction, role, OperandRole.ELEMENT_COUNT);
          case ITERATION -> {
            int counter = index(instruction, role);
            writes[counter]++;
            pinned.set(counter);
          }
          case RESULT_SLOT -> {
            int base = index(instruction, role);
            pinned.set(base, base + 2);
          }
          default -> { }
        }
      }
    }
  }

  private void window(Instruction instruction, OperandRole start, OperandRole width) {
    int first = index(instruction, start);
    int count = index(instruction, width);
    pinned.set(first, first + count);
  }

  // A read of a changing local may share its slot only until control splits,
  // joins, or a store intervenes. In particular a loop can change its limit
  // expression's source on a back edge after taking the initial snapshot.
  private void partition() {
    int current = 0;
    for (int pc = 0; pc < body.size(); pc++) {
      if (targets.get(pc)) {
        current++;
      }

      block[pc] = current;
      Instruction instruction = body.get(pc);
      Opcode opcode = instruction.opcode();
      int destination = destination(instruction);
      if (opcode == Opcode.JUMP || opcode == Opcode.JUMP_IF_ZERO
          || opcode == Opcode.LOCAL_LOOP_CHECK || (destination >= 0 && writes[destination] > 1)) {
        current++;
      }

      if (opcode == Opcode.JUMP && (index(instruction, OperandRole.TARGET) == pc + 1
          || (pc > 0 && !targets.get(pc) && terminates(body.get(pc - 1).opcode())))) {
        omitted.set(pc);
      }
    }
  }

  private static boolean terminates(Opcode opcode) {
    return opcode == Opcode.JUMP || opcode == Opcode.HALT
        || opcode == Opcode.RETURN || opcode == Opcode.RETURN_VALUE;
  }

  private void shareValues() {
    for (int pc = 0; pc < body.size(); pc++) {
      Instruction instruction = body.get(pc);
      if (instruction.opcode() == Opcode.LOCAL_CONST) {
        int result = destination(instruction);
        if (writes[result] == 1 && !pinned.get(result)) {
          var key = new Literal(function.localType(result), instruction.operand(OperandRole.IMMEDIATE));
          origin[result] = constants.computeIfAbsent(key, ignored -> result);
          omitted.set(pc);
        }
      } else if (instruction.opcode() == Opcode.LOCAL_MOVE) {
        shareMove(pc, destination(instruction), index(instruction, OperandRole.SOURCE));
      }
    }
  }

  private void shareMove(int pc, int result, int input) {
    int source = origin[input];
    if (pinned.get(result) || pinned.get(source)) {
      return;
    }

    if (writes[result] == 1) {
      if (writes[source] == 1 || block[pc] == block[lastUse[result]]) {
        origin[result] = source;
        omitted.set(pc);
      }
      return;
    }

    // The last instruction of an expression can write the assignment
    // directly if the move is the only path out of that instruction.
    // A pooled literal runs at entry and must never write a mutable slot.
    if (pc > 0 && !targets.get(pc) && !omitted.get(pc - 1) && source == input
        && source >= function.parameterCount() && writes[source] == 1
        && definition[source] == pc - 1 && lastUse[source] == pc) {
      origin[source] = result;
      omitted.set(pc);
    }
  }

  private void placeWindows() {
    for (Instruction instruction : body) {
      var roles = instruction.opcode().form().roles();
      if (roles.contains(OperandRole.ARGUMENT_BASE)) {
        placeWindow(index(instruction, OperandRole.ARGUMENT_BASE),
            index(instruction, OperandRole.ARGUMENT_COUNT));
      } else if (roles.contains(OperandRole.ELEMENT_BASE)) {
        placeWindow(index(instruction, OperandRole.ELEMENT_BASE),
            index(instruction, OperandRole.ELEMENT_COUNT));
      }
    }
  }

  private int copiedValue(int local) {
    Instruction transfer = body.get(definition[local]);
    if (transfer.opcode() != Opcode.LOCAL_MOVE) {
      return -1;
    }

    return origin[index(transfer, OperandRole.SOURCE)];
  }

  private boolean directWindow(int first, int count) {
    int source = copiedValue(first);
    if (source < 0 || (count > 1 && source + count > function.parameterCount())) {
      return false;
    }

    for (int offset = 1; offset < count; offset++) {
      if (copiedValue(first + offset) != source + offset) {
        return false;
      }
    }

    return true;
  }

  private void placeWindow(int first, int count) {
    // Only plain value calls leave their arguments intact. One such value
    // or any consecutive parameter run already has the required layout.
    if (count == 0) {
      return;
    }

    boolean direct = directWindow(first, count);
    for (int cell = first; cell < first + count; cell++) {
      int source = copiedValue(cell);
      if (direct) {
        origin[cell] = source;
        omitted.set(definition[cell]);
      } else if (source >= function.parameterCount() && !pinned.get(source)
          && home[source] == source) {
        // Each window belongs to one instruction. Let the first copy of a
        // value give it a permanent home. Other windows still need copies.
        home[source] = cell;
        omitted.set(definition[cell]);
      }
    }
  }

  private int physical(int local) {
    return slot[home[origin[local]]];
  }

  private FunctionBody emit() {
    // Keep every window contiguous, even when a later window becomes the
    // home of a value produced much earlier. Empty windows may start at end.
    List<ValueType> types = new ArrayList<>();
    for (int local = 0; local < function.localCount(); local++) {
      slot[local] = types.size();
      if (origin[local] == local && home[local] == local) {
        types.add(function.localType(local));
      }
    }
    slot[function.localCount()] = types.size();

    // Literals in separate arms share one definition. Put it before every
    // branch target so an edge can never skip initialization or reenter it.
    List<Instruction> code = new ArrayList<>();
    constants.forEach((literal, original) -> code.add(
        Instruction.of(Opcode.LOCAL_CONST, physical(original), literal.bits())));
    int next = code.size();
    for (int pc = 0; pc < body.size(); pc++) {
      position[pc] = next;
      if (!omitted.get(pc)) {
        next++;
      }
    }
    position[body.size()] = next;

    for (int pc = 0; pc < body.size(); pc++) {
      if (!omitted.get(pc)) {
        code.add(place(body.get(pc)));
      }
    }

    return new FunctionBody(function.id(), function.name(), function.coherent(),
        function.parameterCount(), types, function.resultType(), function.implicitResultSlot(),
        code, function.inverse());
  }

  private Instruction place(Instruction instruction) {
    Opcode opcode = instruction.opcode();
    long[] operands = new long[opcode.operandCount()];
    int next = 0;
    for (OperandRole role : opcode.form().roles()) {
      long value = instruction.operand(role);
      if (local(opcode, role)) {
        value = physical(Math.toIntExact(value));
      } else if (role == OperandRole.ARGUMENT_BASE || role == OperandRole.ELEMENT_BASE) {
        int base = Math.toIntExact(value);
        var width = role == OperandRole.ARGUMENT_BASE
            ? OperandRole.ARGUMENT_COUNT : OperandRole.ELEMENT_COUNT;
        value = index(instruction, width) == 0 ? slot[base] : physical(base);
      } else if (role == OperandRole.TARGET) {
        value = position[Math.toIntExact(value)];
      }

      operands[next++] = value;
    }

    return Instruction.of(opcode, operands);
  }
}
