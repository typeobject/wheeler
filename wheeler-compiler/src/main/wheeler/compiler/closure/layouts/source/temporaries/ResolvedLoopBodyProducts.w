//! Resolves loop leaves in source order and publishes their frames together.

module wheeler.compiler.closure.resolved_loop_body_products;

import wheeler.compiler.closure.direct_loop_body_products;
import wheeler.compiler.closure.guarded_returns;
import wheeler.compiler.closure.loop_body_instruction_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.closure.loop_nested_conditions;
import wheeler.compiler.closure.source_statement_products;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.tokens;

classical class ResolvedLoopBodyProducts {
  private const long ROWS = 4096;
  private const long OWNERS = 64;
  private const long LOCALS = 256;
  private const long FIRST_CHILD = 5 * ROWS;

  /// A bad row reports its statement index and publishes no body or guard rows.
  public record ResolvedLoopBodyPlan(
    long bodyCount,
    long nestedCount,
    long failureStatement,
    boolean valid
  ) {}

  private record Inputs(long statements, long values, long calls) {}

  private ResolvedLoopBodyPlan failed(long statement) {
    return new ResolvedLoopBodyPlan(0, 0, statement, false);
  }

  // A return inside a root guard belongs to the direct writer. Check
  // the same parent and child windows here before skipping that row.
  private boolean rootReturn(
    LoopScope scope,
    long statement,
    long root,
    long count,
    borrow mut words rows,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long block = rows[ROWS + statement];
    long parent = 0;
    long matches = 0;
    while (parent < count) limit ROWS {
      if (rows[parent] == scope.owner) {
        if (rows[ROWS + parent] == root) {
          if (rows[FIRST_CHILD + parent] == block) {
            long token = tokenAtStart(
              rows[LOOP_STATEMENT_START_ROW + parent],
              scope.tokens,
              starts
            );
            GuardedReturn guard = guardedReturn(
              source,
              token,
              scope.tokens,
              kinds,
              starts,
              lengths,
              scope.owner,
              parent,
              count,
              rows
            );
            if (guard.child == statement) {
              matches += 1;
            }
          }
        }
      }

      parent += 1;
    }

    return matches == 1;
  }

  private long freeLocal(LoopScope scope, borrow mut words values, borrow mut words next) {
    long base = localBaseAtOrdinal(scope.owner, scope.ordinal, scope.values, values);
    if (base < next[scope.owner]) {
      return next[scope.owner];
    }

    return base;
  }

  private ResolvedLoopBodyPlan control(
    ResolvedLoopBodyPlan plan,
    LoopScope scope,
    long statement,
    long token,
    long word,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words guards,
    borrow mut words widths,
    borrow mut words next
  ) {
    if (word == TOKEN_WHILE) {
      // The coordinate pass inserts each loop's five header locals.
      set(widths, statement, 5);
      return plan;
    }

    if (word != TOKEN_IF) {
      return failed(statement);
    }

    LoopNestedCondition guard = resolveLoopNestedCondition(
      scope,
      token,
      source,
      values,
      kinds,
      starts,
      lengths
    );
    if (guard.kind < 0) {
      return failed(statement);
    }

    long base = freeLocal(scope, values, next);
    if (LOCALS - guard.localCount < base) {
      return failed(statement);
    }

    long row = plan.nestedCount;
    set(next, scope.owner, base + guard.localCount);
    set(guards, row, statement);
    set(guards, NESTED_KIND_ROW + row, guard.kind);
    set(guards, NESTED_CONDITION_LOCAL_ROW + row, guard.local);
    set(guards, NESTED_CONDITION_LITERAL_ROW + row, guard.literal);
    set(guards, NESTED_LOCAL_BASE_ROW + row, base);
    set(widths, statement, guard.localCount);
    return new ResolvedLoopBodyPlan(plan.bodyCount, row + 1, -1, true);
  }

  private ResolvedLoopBodyPlan leaf(
    ResolvedLoopBodyPlan plan,
    LoopScope scope,
    long statement,
    long callCount,
    borrow utf8 source,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words calls,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words bodies,
    borrow mut words widths,
    borrow mut words next
  ) {
    // A nested call already has an argument and transfer window. Keep
    // the window in the frame without emitting the transfer a second time.
    long call = loopStatementRow(statement, callCount, calls);
    if (call != -1) {
      if (call < 0) {
        return failed(statement);
      }

      long base = freeLocal(scope, values, next);
      long width = widths[statement];
      if (width < 0) {
        return failed(statement);
      }

      if (LOCALS - width < base) {
        return failed(statement);
      }

      set(next, scope.owner, base + width);
      return plan;
    }

    DirectLoopBodyProduct product = resolveDirectLoopBodyProduct(
      source,
      scope.owner,
      scope.ordinal,
      statements[LOOP_STATEMENT_START_ROW + statement],
      statements[LOOP_STATEMENT_LENGTH_ROW + statement],
      next[scope.owner],
      scope.values,
      values,
      scope.tokens,
      kinds,
      starts,
      lengths
    );
    if (product.valid == false) {
      return failed(statement);
    }

    long count = loopBodyLocalCount(product.opcode, product.operand);
    if (count < 1) {
      return failed(statement);
    }

    if (product.localBase < 0) {
      return failed(statement);
    }

    if (LOCALS - count < product.localBase) {
      return failed(statement);
    }

    long row = plan.bodyCount;
    set(next, scope.owner, product.localBase + count);
    set(bodies, row, statement);
    set(bodies, BODY_LOCAL_BASE_ROW + row, product.localBase);
    set(bodies, BODY_OPCODE_ROW + row, product.opcode);
    set(bodies, BODY_OPERAND_KIND_ROW + row, product.operandKind);
    set(bodies, BODY_OPERAND_ROW + row, product.operand);
    set(widths, statement, count);
    return new ResolvedLoopBodyPlan(row + 1, plan.nestedCount, -1, true);
  }

  // Check the owner before indexing its frame and the child count
  // before choosing between a leaf and a one-arm control statement.
  private boolean validRow(long row, borrow mut words statements) {
    long owner = statements[row];
    if (owner < 0) {
      return false;
    }

    if (OWNERS - 1 < owner) {
      return false;
    }

    long ordinal = statements[LOOP_STATEMENT_ORDINAL_ROW + row];
    if (ordinal < 0) {
      return false;
    }

    if (ROWS - 1 < ordinal) {
      return false;
    }

    long children = statements[LOOP_STATEMENT_CHILD_COUNT_ROW + row];
    if (children == 0) {
      return true;
    }

    return children == 1;
  }

  private ResolvedLoopBodyPlan stage(
    Inputs inputs,
    borrow utf8 source,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words calls,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words bodies,
    borrow mut words guards,
    borrow mut words widths,
    borrow mut words next
  ) {
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    if (tokens < 0) {
      return failed(-1);
    }

    // Source rows group siblings by block. Walk by byte position so a
    // child reserves its frame before the next sibling of its parent.
    ResolvedLoopBodyPlan plan = new ResolvedLoopBodyPlan(0, 0, -1, true);
    long prior = -1;
    long previousOwner = -1;
    long root = -1;
    long position = 0;
    while (position < inputs.statements) limit ROWS {
      long row = nextLoopBodyStatement(
        prior,
        inputs.statements,
        statements,
        LOOP_STATEMENT_START_ROW
      );
      if (row == inputs.statements) {
        return failed(-1);
      }

      if (validRow(row, statements) == false) {
        return failed(row);
      }

      prior = statements[LOOP_STATEMENT_START_ROW + row];
      long owner = statements[row];
      if (owner != previousOwner) {
        previousOwner = owner;
        root = loopBodyRootBlockForOwner(owner, inputs.statements, statements);
      }

      if (root < statements[ROWS + row]) {
        long ordinal = statements[LOOP_STATEMENT_ORDINAL_ROW + row];
        LoopScope scope = new LoopScope(owner, ordinal, inputs.values, tokens);
        long token = tokenAtStart(prior, tokens, starts);
        if (token < 0) {
          return failed(row);
        }

        long word = sourceTokenCode(source, starts, lengths, token);
        long children = statements[LOOP_STATEMENT_CHILD_COUNT_ROW + row];
        if (children == 1) {
          plan = control(
            plan,
            scope,
            row,
            token,
            word,
            source,
            values,
            kinds,
            starts,
            lengths,
            guards,
            widths,
            next
          );
        } else {
          if (word == TOKEN_RETURN) {
            if (
              rootReturn(
                scope,
                row,
                root,
                inputs.statements,
                statements,
                source,
                kinds,
                starts,
                lengths
              ) == false
            ) {
              return failed(row);
            }
          } else {
            plan = leaf(
              plan,
              scope,
              row,
              inputs.calls,
              source,
              statements,
              values,
              calls,
              kinds,
              starts,
              lengths,
              bodies,
              widths,
              next
            );
          }
        }

        if (plan.valid == false) {
          return plan;
        }
      }

      position += 1;
    }

    return plan;
  }

  /// The caller already measured the roots and calls. Replace only the
  /// loop widths and publish all three tables after the final leaf binds.
  public ResolvedLoopBodyPlan materializeResolvedLoopBodyProducts(
    borrow utf8 source,
    long statementCount,
    borrow mut words statementRows,
    long valueCount,
    borrow mut words valueRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words bodyRows,
    borrow mut words nestedRows,
    borrow mut words statementPhysicalWidths
  ) {
    assert(-1 < statementCount);
    assert(statementCount < ROWS + 1);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(-1 < valueCount);
    assert(valueCount < LOOP_VALUE_COUNT_LIMIT + 1);
    assert(bufferLength(valueRows) == LOOP_VALUE_ROWS);
    assert(-1 < callCount);
    assert(callCount < 257);
    assert(bufferLength(callRows) == 256);
    assert(bufferLength(bodyRows) == BODY_ROWS);
    assert(bufferLength(nestedRows) == NESTED_ROWS);
    assert(bufferLength(statementPhysicalWidths) == ROWS);

    region staging = new region(
      /* bytes= */ LOOP_BODY_RESOLUTION_ARENA_BYTES,
      /* allocations= */ 7
    );
    words kinds = allocate(staging, MAX_COMPILER_TOKENS);
    words starts = allocate(staging, MAX_COMPILER_TOKENS);
    words lengths = allocate(staging, MAX_COMPILER_TOKENS);
    words bodies = allocate(staging, BODY_ROWS);
    words guards = allocate(staging, NESTED_ROWS);
    words widths = allocate(staging, ROWS);
    words next = allocate(staging, OWNERS);
    publishStatementRows(statementPhysicalWidths, widths, ROWS, statementCount);

    Inputs inputs = new Inputs(statementCount, valueCount, callCount);
    ResolvedLoopBodyPlan plan = stage(
      inputs,
      source,
      statementRows,
      valueRows,
      callRows,
      kinds,
      starts,
      lengths,
      bodies,
      guards,
      widths,
      next
    );
    if (plan.valid) {
      publishStatementRows(bodies, bodyRows, ROWS, plan.bodyCount);
      publishStatementRows(guards, nestedRows, ROWS, plan.nestedCount);
      publishStatementRows(widths, statementPhysicalWidths, ROWS, statementCount);
    }

    drop(next);
    drop(widths);
    drop(guards);
    drop(bodies);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(staging);
    return plan;
  }
}
