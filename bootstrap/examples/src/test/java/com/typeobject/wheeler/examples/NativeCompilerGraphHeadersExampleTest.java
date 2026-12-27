package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Check the plan itself so later source linking cannot hide a missing edge. */
final class NativeCompilerGraphHeadersExampleTest {
  @Test
  void matchesEveryImportOfEachDependency() throws Exception {
    Program program = planner();
    for (int count : new int[] {6, 7}) {
      // The root reaches every node even if the planner forgets an edge.
      // The extra import belongs to the last dependency in each graph.
      check(program, count, "import a;", "", 1);
      check(program, count, "import a; import missing;", "", -1);
      check(program, count, "import a; import " + name(count - 1) + ";", "", -1);
      check(program, count, "", "import z;", -1);
      check(program, count, "", "", 0);
    }
  }

  private static String name(int index) {
    return Character.toString('a' + index);
  }

  private static void check(Program program, int count, String last, String trailing,
      long expected) {
    // Each slot has an independent UTF-8 header. Pad the six-node case
    // with an invalid seventh slot to catch a read past the active prefix.
    StringBuilder text = new StringBuilder().append(count);
    StringBuilder imports = new StringBuilder();
    for (int index = 0; index < 7; index++) {
      String header = "unused";
      if (index < count) {
        imports.append("import ").append(name(index)).append(';');
        header = "module " + name(index) + ";" + (index == count - 1 ? last : "")
            + "classical class Part {}";
      }
      text.append("%-112s".formatted(header));
    }
    text.append("%-112s".formatted("module root;" + imports + trailing + "classical class Root {}"));
    assertEquals(897, text.length());

    var machine = new VirtualMachine(program, text.toString().getBytes(StandardCharsets.UTF_8));
    var before = machine.snapshot();
    machine.run();
    assertEquals(expected, machine.global("edges"), count + ": " + last + trailing);
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(before, machine.snapshot());
  }

  private static Program planner() throws Exception {
    var sources = new LinkedHashMap<>(
        CompilerSources.moduleClosure("wheeler.compiler.graphs.six.plans"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.graphs.seven.plans"));
    sources.put("GraphHeaders.w", """
        module example.graph_headers;
        import wheeler.compiler.graphs.matrix;
        import wheeler.compiler.graphs.seven.plans;
        import wheeler.compiler.graphs.six.plans;

        classical class GraphHeaders {
          state long edges = -1;

          private utf8 part(borrow utf8 text, long index, borrow mut region arena) {
            bytes data = allocateBytes(arena, 112);
            long cursor = 0;
            while (cursor < 112) limit 112 {
              setByte(data, cursor, utf8Scalar(text, 1 + index * 112 + cursor));
              cursor += 1;
            }

            return freezeUtf8(data);
          }

          entry void main(borrow utf8 text) {
            region arena = new region(896, 8);
            utf8 a = part(text, 0, arena);
            utf8 b = part(text, 1, arena);
            utf8 c = part(text, 2, arena);
            utf8 d = part(text, 3, arena);
            utf8 e = part(text, 4, arena);
            utf8 f = part(text, 5, arena);
            utf8 g = part(text, 6, arena);
            utf8 root = part(text, 7, arena);

            if (utf8Scalar(text, 0) == 54) {
              BoundedGraphPlan six = planSixConstantGraph(a, b, c, d, e, f, root);
              if (six.valid) {
                edges = six.edgeCount;
                if (edges == 1) {
                  assert(plannedEdge(six, 0, 5));
                }
              }
            } else {
              BoundedGraphPlan seven = planSevenBoundedGraph(a, b, c, d, e, f, g, root);
              if (seven.valid) {
                edges = seven.edgeCount;
                if (edges == 1) {
                  assert(plannedEdge(seven, 0, 6));
                }
              }
            }

            drop(root);
            drop(g);
            drop(f);
            drop(e);
            drop(d);
            drop(c);
            drop(b);
            drop(a);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.graph_headers");
  }
}
