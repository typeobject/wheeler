//! Stages root statements in source order and publishes only a complete batch.

module wheeler.compiler.closure.direct_statement_products;

import wheeler.compiler.closure.direct_call_conditional_returns;
import wheeler.compiler.closure.direct_call_destinations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.root_instructions;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.closure.source_global_references;
import wheeler.compiler.closure.structured_source_coordinates;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectStatementProducts {
  private DirectStatementPlan failure(long statement, long code) {
    return new DirectStatementPlan(0, 0, 0, 0, statement, code, false);
  }

  // Only these columns can change while a statement binds its destination.
  // Copy their active prefixes so a late failure cannot expose earlier rows.
  private void prepare(
    DirectWindow window,
    borrow mut words effects,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words arities,
    borrow mut words callWidths,
    borrow mut words operands,
    borrow mut words results,
    borrow mut words widths,
    borrow mut words stagedKinds,
    borrow mut words stagedOperands,
    borrow mut words stagedResults,
    borrow mut words stagedWidths,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words directRows,
    borrow mut words typeRows,
    borrow mut bytes output
  ) {
    assert(bufferLength(symbolTypes) == 16384);
    assert(bufferLength(numbers) == 16384);
    assert(bufferLength(resolved) == 16384);
    assert(bufferLength(directRows) == DIRECT_ROWS);
    assert(bufferLength(typeRows) == TYPE_ROWS);
    assert(bufferLength(output) == MAX_CODE_BYTES);

    assert(-1 < window.moduleOwner);
    assert(-1 < window.functionCount);
    assert(window.functionCount < DIRECT_FUNCTIONS + 1);
    assert(bufferLength(effects) == 4096);
    assert(bufferLength(results) == DIRECT_FUNCTIONS);
    assert(-1 < window.statementCount);
    assert(window.statementCount < MAX_STATEMENTS + 1);
    assert(bufferLength(statements) == LOOP_STATEMENT_ROWS);
    assert(bufferLength(locals) == MAX_STATEMENTS * 2);
    assert(bufferLength(physical) == MAX_STATEMENTS);
    assert(bufferLength(widths) == MAX_STATEMENTS);
    assert(-1 < window.valueCount);
    assert(window.valueCount < LOOP_VALUE_COUNT_LIMIT + 1);
    assert(bufferLength(values) == LOOP_VALUE_ROWS);

    assert(-1 < window.callCount);
    assert(window.callCount < DIRECT_CALLS + 1);
    if (0 < window.callCount) {
      assert(bufferLength(calls) == 4 * DIRECT_CALLS);
      assert(bufferLength(callStatements) == DIRECT_CALLS);
      assert(bufferLength(arities) == DIRECT_CALLS);
      assert(bufferLength(callWidths) == DIRECT_CALLS);
      assert(bufferLength(operands) == DIRECT_CALLS);
    }

    long call = 0;
    while (call < window.callCount) limit DIRECT_CALLS {
      set(stagedKinds, call, calls[DIRECT_CALLS + call]);
      set(stagedOperands, call, operands[call]);
      call += 1;
    }

    long owner = 0;
    while (owner < window.functionCount) limit DIRECT_FUNCTIONS {
      if (effects[owner] != 0) {
        assert(effects[owner] == MEMBER_REV);
      }

      set(stagedResults, owner, results[owner]);
      owner += 1;
    }

    long row = 0;
    while (row < window.statementCount) limit MAX_STATEMENTS {
      assert(-1 < statements[row]);
      assert(statements[row] < window.functionCount);
      set(stagedWidths, row, widths[row]);
      row += 1;
    }
  }

  // The call writer emits the transfer later. Its final kind determines
  // how many instructions precede the next guard in this callable.
  private DirectStep bindCall(
    DirectWindow window,
    DirectRoot root,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words calls,
    borrow mut words arities,
    borrow mut words callWidths,
    borrow mut words callKinds,
    borrow mut words operands
  ) {
    long call = root.call;
    long name = calls[2 * DIRECT_CALLS + call];
    long arity = arities[call];
    long kind = callKinds[call];
    long type = 0;
    if (root.word == TOKEN_IF) {
      DirectCallConditionalReturn guard = directCallConditionalReturn(
        window,
        root,
        source,
        constantNames,
        constants,
        symbolNames,
        globalNames,
        globals,
        kinds,
        starts,
        lengths,
        owners,
        names,
        sizes,
        symbolTypes,
        numbers,
        resolved,
        name,
        kind,
        arity,
        callWidths[call],
        statements,
        locals,
        physical,
        values
      );
      if (guard.valid == false) {
        return new DirectStep(0, 0, 0, 0, guard.failureCode, false);
      }

      kind = guard.callKind;
      set(operands, call, guard.childValue);
      type = TYPE_BOOLEAN;
      if (sourceCallReturnsSignedChild(kind)) {
        type = TYPE_SIGNED;
      }
    } else {
      DirectCallDestination target = resolveDirectCallDestination(
        source,
        globalNames,
        window.globalCount,
        window.globalStart,
        globals,
        root.token,
        window.tokenCount,
        kinds,
        starts,
        lengths,
        statements[LOOP_STATEMENT_LENGTH_ROW + root.statement],
        name,
        arity,
        kind,
        root.effect,
        root.owner,
        root.ordinal,
        window.statementCount,
        statements,
        locals,
        physical,
        window.valueCount,
        values
      );
      if (target.valid == false) {
        return new DirectStep(0, 0, 0, 0, 0, false);
      }

      kind = target.kind;
      set(operands, call, target.operand);
    }

    set(callKinds, call, kind);
    return new DirectStep(0, sourceCallInstructionCount(kind, arity), 0, type, 0, true);
  }

  private DirectStatementPlan append(
    DirectStatementPlan prefix,
    DirectRoot root,
    DirectStep step,
    borrow mut words rows,
    borrow mut words results,
    borrow mut words widths,
    borrow mut words instructions
  ) {
    if (step.valid == false) {
      return failure(root.statement, step.failureCode);
    }

    // A later return must agree with the first, including a value
    // returned by the child of a call predicate.
    long owner = root.owner;
    if (step.resultType != 0) {
      if (results[owner] == 0) {
        set(results, owner, step.resultType);
      } else {
        if (results[owner] != step.resultType) {
          return failure(root.statement, 0);
        }
      }
    }

    if (-1 < root.instructionStart) {
      set(instructions, owner, root.instructionStart + step.instructions);
    }

    if (-1 < root.call) {
      return prefix;
    }

    long row = prefix.productCount;
    set(rows, row, root.statement);
    set(rows, MAX_STATEMENTS + row, owner);
    set(rows, 2 * MAX_STATEMENTS + row, step.instructions);
    set(rows, 3 * MAX_STATEMENTS + row, prefix.length);
    set(rows, 4 * MAX_STATEMENTS + row, step.next - prefix.length);
    set(rows, 5 * MAX_STATEMENTS + row, prefix.typeCount);
    set(rows, 6 * MAX_STATEMENTS + row, step.width);

    // A guard owns one code run and two frame rows. Preserve the split
    // measured by the frame planner instead of folding the child into it.
    if (root.word != TOKEN_IF) {
      set(widths, root.statement, step.width);
    }

    return new DirectStatementPlan(
      row + 1,
      prefix.instructionCount + step.instructions,
      step.next,
      prefix.typeCount + step.width,
      -1,
      0,
      true
    );
  }

  private DirectStep lower(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words calls,
    borrow mut words arities,
    borrow mut words callWidths,
    borrow mut words callKinds,
    borrow mut words operands,
    borrow mut words types,
    borrow mut bytes code
  ) {
    if (root.word == TOKEN_IF) {
      if (root.effect == MEMBER_REV) {
        return new DirectStep(0, 0, 0, 0, 0, false);
      }
    }

    if (-1 < root.call) {
      return bindCall(
        window,
        root,
        source,
        constantNames,
        constants,
        symbolNames,
        globalNames,
        globals,
        kinds,
        starts,
        lengths,
        statements,
        locals,
        physical,
        values,
        owners,
        names,
        sizes,
        symbolTypes,
        numbers,
        resolved,
        calls,
        arities,
        callWidths,
        callKinds,
        operands
      );
    }

    return writeRootInstructions(
      window,
      root,
      prefix,
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      globals,
      kinds,
      starts,
      lengths,
      statements,
      locals,
      physical,
      values,
      owners,
      names,
      sizes,
      symbolTypes,
      numbers,
      resolved,
      types,
      code
    );
  }

  // A root names a token, a frame and a position in its callable. Keep
  // the row even on failure so the driver can report the offending source.
  private DirectRoot readRoot(
    DirectWindow window,
    long row,
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words effects,
    borrow mut words callStatements,
    borrow mut words physical,
    borrow mut words instructions
  ) {
    long owner = statements[row];
    long token = tokenAtStart(
      statements[LOOP_STATEMENT_START_ROW + row],
      window.tokenCount,
      starts
    );
    long word = 0;
    if (-1 < token) {
      word = sourceTokenCode(source, starts, lengths, token);
      long children = statements[LOOP_STATEMENT_CHILD_COUNT_ROW + row];
      if (word == TOKEN_WHILE) {
        if (children != 1) {
          token = -1;
        }

        // The loop writer owns part of this prefix. Following calls
        // cannot recover the count until composition places the loop.
        set(instructions, owner, -1);
      } else {
        if (children != 0) {
          if (word != TOKEN_IF) {
            token = -1;
          }
        }
      }
    }

    return new DirectRoot(
      row,
      owner,
      statements[LOOP_STATEMENT_ORDINAL_ROW + row],
      effects[owner],
      token,
      word,
      callAtStatement(row, window.callCount, callStatements),
      physical[row],
      instructions[owner]
    );
  }

  // Rows group siblings by block. Walk their source positions so a guard
  // counts just the code already emitted for this callable.
  private DirectStatementPlan collect(
    DirectWindow window,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words calls,
    borrow mut words arities,
    borrow mut words callWidths,
    borrow mut words callKinds,
    borrow mut words operands,
    borrow mut words types,
    borrow mut bytes code,
    borrow mut words effects,
    borrow mut words callStatements,
    borrow mut words instructions,
    borrow mut words rows,
    borrow mut words results,
    borrow mut words widths
  ) {
    if (window.tokenCount < 0) {
      return failure(-1, 0);
    }

    DirectStatementPlan prefix = new DirectStatementPlan(0, 0, 0, 0, -1, 0, true);
    long current = -1;
    long block = -1;
    long prior = -1;
    long processed = 0;
    while (processed < window.statementCount) limit MAX_STATEMENTS {
      long row = nextLoopBodyStatement(
        prior,
        window.statementCount,
        statements,
        LOOP_STATEMENT_START_ROW
      );
      if (row == window.statementCount) {
        return failure(-1, 0);
      }

      prior = statements[LOOP_STATEMENT_START_ROW + row];
      long owner = statements[row];
      if (owner != current) {
        current = owner;
        block = loopBodyRootBlockForOwner(owner, window.statementCount, statements);
      }

      if (statements[MAX_STATEMENTS + row] == block) {
        DirectRoot root = readRoot(
          window,
          row,
          source,
          starts,
          lengths,
          statements,
          effects,
          callStatements,
          physical,
          instructions
        );
        if (root.token < 0) {
          return failure(row, 0);
        }

        if (root.word != TOKEN_WHILE) {
          DirectStep step = lower(
            window,
            root,
            prefix,
            source,
            constantNames,
            constants,
            symbolNames,
            globalNames,
            globals,
            kinds,
            starts,
            lengths,
            statements,
            locals,
            physical,
            values,
            owners,
            names,
            sizes,
            symbolTypes,
            numbers,
            resolved,
            calls,
            arities,
            callWidths,
            callKinds,
            operands,
            types,
            code
          );
          prefix = append(prefix, root, step, rows, results, widths, instructions);
          if (prefix.valid == false) {
            return prefix;
          }
        }
      }

      processed += 1;
    }

    return prefix;
  }

  /// Keep the scanner, temporary products and code private through the
  /// last root. Rejected batches report only the first failing statement.
  public DirectStatementPlan materializeDirectStatementProducts(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long moduleOwner,
    borrow mut words effects,
    long functionCount,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    long statementCount,
    borrow mut words statementRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words callStatements,
    borrow mut words callArgumentCounts,
    borrow mut words callLocalWidths,
    borrow mut words callResultOperands,
    long valueCount,
    borrow mut words valueRows,
    borrow mut words statementLocalRows,
    borrow mut words statementPhysicalStarts,
    borrow mut words statementPhysicalWidths,
    borrow mut words directRows,
    borrow mut words functionResultTypes,
    borrow mut words typeRows,
    borrow mut bytes output
  ) {
    // Reject ambiguous state names before binding any expression.
    requireSourceGlobalScope(
      globalNames,
      globalCount,
      globalProductStart,
      globals,
      symbolNames,
      moduleOwner,
      symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths
    );

    region staging = new region(DIRECT_STAGING_BYTES, DIRECT_STAGING_BUFFERS);
    words kinds = allocate(staging, MAX_COMPILER_TOKENS);
    words starts = allocate(staging, MAX_COMPILER_TOKENS);
    words lengths = allocate(staging, MAX_COMPILER_TOKENS);
    words rows = allocate(staging, DIRECT_ROWS);
    words types = allocate(staging, TYPE_ROWS);
    words results = allocate(staging, DIRECT_FUNCTIONS);
    words callKinds = allocate(staging, DIRECT_CALLS);
    words operands = allocate(staging, DIRECT_CALLS);
    words widths = allocate(staging, MAX_STATEMENTS);
    words instructions = allocate(staging, DIRECT_FUNCTIONS);
    bytes code = allocateBytes(staging, MAX_CODE_BYTES);

    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    DirectWindow window = new DirectWindow(
      moduleOwner,
      globalCount,
      globalProductStart,
      symbolCount,
      functionCount,
      statementCount,
      callCount,
      valueCount,
      tokens
    );
    prepare(
      window,
      effects,
      statementRows,
      statementLocalRows,
      statementPhysicalStarts,
      valueRows,
      callRows,
      callStatements,
      callArgumentCounts,
      callLocalWidths,
      callResultOperands,
      functionResultTypes,
      statementPhysicalWidths,
      callKinds,
      operands,
      results,
      widths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      directRows,
      typeRows,
      output
    );

    DirectStatementPlan batch = collect(
      window,
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      globals,
      kinds,
      starts,
      lengths,
      statementRows,
      statementLocalRows,
      statementPhysicalStarts,
      valueRows,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      callRows,
      callArgumentCounts,
      callLocalWidths,
      callKinds,
      operands,
      types,
      code,
      effects,
      callStatements,
      instructions,
      rows,
      results,
      widths
    );

    DirectStatementPlan result = publishDirectStatements(
      batch,
      callCount,
      functionCount,
      statementCount,
      rows,
      callKinds,
      operands,
      results,
      types,
      widths,
      code,
      directRows,
      callRows,
      callResultOperands,
      functionResultTypes,
      typeRows,
      statementPhysicalWidths,
      output
    );

    drop(code);
    drop(instructions);
    drop(widths);
    drop(operands);
    drop(callKinds);
    drop(results);
    drop(types);
    drop(rows);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(staging);
    return result;
  }
}
