package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.tools.BootstrapModuleSources.Header;
import java.io.IOException;
import java.nio.BufferUnderflowException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.SortedMap;

/** Ask the seed to locate names before we have a graph to pass it. */
final class BootstrapHeaders implements BootstrapModuleSources.Inspector {
  private static final int MAX_EDGES = 3_072;
  static final int REPORT_BYTES = 5 * 512 + 4 * MAX_EDGES;
  private final Program seed;
  private final long limit;
  private final List<Long> transitions = new ArrayList<>();

  BootstrapHeaders(Program seed, long limit) {
    this.seed = seed;
    this.limit = limit;
  }

  @Override
  public List<Header> inspect(SortedMap<String, byte[]> files) throws IOException {
    byte[] input = BootstrapCompilerInput.headers(List.copyOf(files.values()));
    var machine = VirtualMachine.withBinaryInput(seed, input, REPORT_BYTES);
    long steps = BootstrapCompilerCommand.run(machine, limit);
    byte[] rows = machine.hostOutput();
    if (machine.global("verification") != 0 || machine.global("codeStart") != 0
        || machine.global("finalCursor") != rows.length) {
      throw new IOException("Expected a compiler header report");
    }

    var headers = decode(files, rows);
    transitions.add(steps);
    return headers;
  }

  long transitions(int query) {
    return transitions.get(query);
  }

  static List<Header> decode(SortedMap<String, byte[]> files, byte[] report) throws IOException {
    if (files.isEmpty() || files.size() > 512 || report.length > REPORT_BYTES) {
      throw new IOException("Invalid compiler header report size");
    }

    // The compiler reports offsets into each individual file. Check the
    // ranges before reading names. The manifest checks their grammar and
    // graph closure once we know every local module.
    var rows = ByteBuffer.wrap(report).order(ByteOrder.LITTLE_ENDIAN);
    List<Header> headers = new ArrayList<>();
    int edges = 0;
    for (var file : files.entrySet()) {
      try {
        int count = Byte.toUnsignedInt(rows.get());
        edges += count;
        if (count > 64 || edges > MAX_EDGES) {
          throw new IOException("Too many reported imports in " + file.getKey());
        }

        List<String> names = new ArrayList<>();
        byte[] source = file.getValue();
        int previousEnd = 0;
        for (int index = 0; index <= count; index++) {
          int start = Short.toUnsignedInt(rows.getShort());
          int length = Short.toUnsignedInt(rows.getShort());
          if (length < 1 || length > 256 || start < previousEnd || start > source.length - length) {
            throw new IOException("Invalid compiler name range in " + file.getKey());
          }

          String name = new String(source, start, length, StandardCharsets.US_ASCII);
          if (index > 1 && names.getLast().compareTo(name) >= 0) {
            throw new IOException("Unordered compiler imports in " + file.getKey());
          }
          names.add(name);
          previousEnd = start + length;
        }
        headers.add(new Header(names.getFirst(), names.subList(1, names.size())));
      } catch (BufferUnderflowException exception) {
        throw new IOException("Missing compiler header data for " + file.getKey(), exception);
      }
    }

    if (rows.hasRemaining()) {
      throw new IOException("Trailing compiler header data");
    }
    return List.copyOf(headers);
  }
}
