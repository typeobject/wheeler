//! Indexes record, variant and enum declarations at class member boundaries.

module wheeler.compiler.closure.source_aggregate_products;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceAggregateProducts {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_MEMBERS = 256;
  private const long MAX_NAME_BYTES = 256;
  private const long AGGREGATE_ROWS = 13 * MAX_AGGREGATES;
  private const long CASE_ROWS = 5 * MAX_CASES;
  private const long MEMBER_ROWS = 8 * MAX_MEMBERS;
  private const long SCRATCH_BYTES = (
    3 * MAX_COMPILER_TOKENS + AGGREGATE_ROWS + CASE_ROWS + MEMBER_ROWS
  ) * 8;

  /// An unresolved field carries its first token above the three resolved
  /// forms. The value column holds the first token after the type name.
  public const long PENDING_FIELD = 3;

  /// The counts on failure describe private staging. No caller rows changed.
  public record SourceAggregateProductPlan(
    long aggregateCount,
    long caseCount,
    long memberCount,
    boolean valid
  ) {}

  private SourceAggregateProductPlan rejected(SourceAggregateProductPlan plan) {
    return new SourceAggregateProductPlan(
      plan.aggregateCount,
      plan.caseCount,
      plan.memberCount,
      false
    );
  }

  // Only enums sort their cases. Each enum arm has the same owner and an
  // empty payload, so moving its name moves the complete case identity.
  private void orderEnumCases(borrow utf8 source, long first, long end, borrow mut words cases) {
    long row = first + 1;
    while (row < end) limit MAX_CASES {
      long start = cases[128 + row];
      long length = cases[256 + row];
      long target = row;
      while (first < target) limit MAX_CASES {
        long prior = target - 1;
        if (
          compareAsciiSlices(source, start, length, cases[128 + prior], cases[256 + prior]) != -1
        ) {
          break;
        }

        set(cases, 128 + target, cases[128 + prior]);
        set(cases, 256 + target, cases[256 + prior]);
        target = prior;
      }

      set(cases, 128 + target, start);
      set(cases, 256 + target, length);
      row += 1;
    }
  }

  /// A Slot's payload and depth identify one private variant per module.
  /// Its source spelling can include comments and alternate integer bases.
  public long sourceSlotRow(SlotUse use, long depth, long count, borrow mut words rows) {
    long row = 0;
    while (row < count) limit MAX_AGGREGATES {
      if (rows[576 + row] == depth) {
        if (rows[640 + row] == use.scalar) {
          if (rows[704 + row] == use.extent) {
            return row;
          }
        }
      }

      row += 1;
    }

    return -1;
  }

  // Number inner variants first. Until the names pass writes the full
  // spelling, point at '<' so no bare identifier can bind the variant.
  private SourceAggregateProductPlan slots(
    SlotUse use,
    long angle,
    SourceAggregateProductPlan plan,
    borrow mut words rows,
    borrow mut words cases,
    borrow mut words members
  ) {
    long depth = 1;
    long payload = use.scalar;
    long form = 0 - use.extent;
    while (depth < use.depth + 1) limit MAX_AGGREGATES {
      long row = sourceSlotRow(use, depth, plan.aggregateCount, rows);
      if (row < 0) {
        row = plan.aggregateCount;
        long arm = plan.caseCount;
        long field = plan.memberCount;
        assert(row < MAX_AGGREGATES);
        assert(arm + 1 < MAX_CASES);
        assert(field < MAX_MEMBERS);
        set(rows, row, 4);
        set(rows, 64 + row, angle);
        set(rows, 128 + row, 1);
        set(rows, 192 + row, arm);
        set(rows, 256 + row, 2);
        set(rows, 320 + row, field);
        set(rows, 384 + row, 1);
        set(rows, 576 + row, depth);
        set(rows, 640 + row, use.scalar);
        set(rows, 704 + row, use.extent);

        set(cases, arm, row);
        set(cases, arm + 1, row);
        set(cases, 384 + arm, field);
        set(cases, 384 + arm + 1, field);
        set(cases, 512 + arm + 1, 1);
        set(members, field, row);
        set(members, 256 + field, arm + 1);
        set(members, 1536 + field, form);
        set(members, 1792 + field, payload);
        plan = new SourceAggregateProductPlan(row + 1, arm + 2, field + 1, true);
      }

      payload = row;
      form = 1;
      depth += 1;
    }

    return plan;
  }

  // Finish the types in a member before adding the enclosing variant.
  // A comparison on a local named Slot has no complete type front.
  private SourceAggregateProductPlan memberSlots(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long end,
    SourceAggregateProductPlan plan,
    borrow mut words rows,
    borrow mut words cases,
    borrow mut words members
  ) {
    while (token + 3 < end) limit MAX_COMPILER_TOKENS {
      if (lengths[token] == 4) {
        if (utf8Scalar(source, starts[token + 1]) != PUNCTUATION_LESS_THAN) {
          token += 1;
          continue;
        }

        if (sourceTokenCode(source, starts, lengths, token) == TOKEN_SLOT) {
          SourceTypeFront type = sourceTypeFront(
            source,
            kinds,
            starts,
            lengths,
            end,
            token,
            false
          );
          if (type.valid) {
            if (token < type.nameStartToken) {
              SlotUse use = sourceSlotUse(source, starts, lengths, token, type);
              plan = slots(use, starts[token + 1], plan, rows, cases, members);
              token = type.nextToken;
              continue;
            }
          }
        }
      }

      token += 1;
    }

    return plan;
  }

  // The member front checked field names, separators and type syntax.
  // Keep each original byte range, including trivia inside a type. Store
  // the array length separately so equivalent spellings share a descriptor.
  private long fields(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long open,
    long close,
    long owner,
    long arm,
    long row,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    long token = open + 1;
    while (token < close) limit MAX_COMPILER_TOKENS {
      if (row == MAX_MEMBERS) {
        return -1;
      }

      SourceTypeFront type = sourceTypeFront(
        source,
        kinds,
        starts,
        lengths,
        close,
        token,
        false
      );
      assert(type.valid);
      long name = type.nextToken;
      long end = starts[name - 1] + lengths[name - 1];
      if (MAX_NAME_BYTES < lengths[name]) {
        return -1;
      }

      long form = 0;
      long value = type.baseType;
      if (token < type.nameStartToken) {
        SlotUse use = sourceSlotUse(source, starts, lengths, token, type);

        // The field profile admits brackets only on scalar elements.
        // A slot holding an array can still live in a local or signature.
        if (use.extent != 0) {
          return -1;
        }

        value = sourceSlotRow(use, use.depth, owner, aggregates);
        if (value < 0) {
          return -1;
        }

        if (use.close + 1 != name) {
          return -1;
        }

        form = 1;
      } else {
        if (type.compound) {
          // Only scalar elements can enter a field by way of a fixed array.
          // A slice would let a loan escape its defining frame.
          if (value < 0) {
            return -1;
          }

          if (name != token + 4) {
            return -1;
          }

          if (
            punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_SQUARE) == false
          ) {
            return -1;
          }

          long extent = parsedSignedNumber(source, starts, lengths, token + 2);
          if (MAX_NATIVE_FIXED_ARRAY_LENGTH < extent) {
            return -1;
          }

          form = 0 - extent;
        } else {
          if (value < 0) {
            form = PENDING_FIELD + token;
            value = type.nameEndToken;
          }
        }
      }

      set(members, row, owner);
      set(members, 256 + row, arm);
      set(members, 512 + row, starts[name]);
      set(members, 768 + row, lengths[name]);
      set(members, 1024 + row, starts[token]);
      set(members, 1280 + row, end - starts[token]);
      set(members, 1536 + row, form);
      set(members, 1792 + row, value);
      row += 1;
      token = name + 2;
    }

    return row;
  }

  private SourceAggregateProductPlan arms(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    SourceMemberFront front,
    SourceAggregateProductPlan before,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    long row = before.caseCount;
    long member = before.memberCount;
    long token = front.nameToken + 2;
    long end = front.nextToken - 1;
    while (token < end) limit MAX_COMPILER_TOKENS {
      if (row == MAX_CASES) {
        return rejected(before);
      }

      long name = token + 1;
      if (MAX_NAME_BYTES < lengths[name]) {
        return rejected(before);
      }

      long first = member;
      if (front.kind == TOKEN_ENUM) {
        token = name + 2;
      } else {
        long close = closingToken(source, kinds, starts, name + 1, end, 40, 41);
        assert(-1 < close);
        member = fields(
          source,
          kinds,
          starts,
          lengths,
          name + 1,
          close,
          before.aggregateCount,
          row,
          first,
          aggregates,
          members
        );
        if (member < 0) {
          return rejected(before);
        }

        token = close + 2;
      }

      set(cases, row, before.aggregateCount);
      set(cases, 128 + row, starts[name]);
      set(cases, 256 + row, lengths[name]);
      set(cases, 384 + row, first);
      set(cases, 512 + row, member - first);
      row += 1;
    }

    if (front.kind == TOKEN_ENUM) {
      orderEnumCases(source, before.caseCount, row, cases);
    }

    return new SourceAggregateProductPlan(before.aggregateCount + 1, row, member, true);
  }

  /// Fields and duplicate declarations search the same named prefix.
  public long localAggregateRow(
    borrow utf8 source,
    long start,
    long length,
    long count,
    borrow mut words aggregates
  ) {
    return aggregateNameRow(
      source,
      start,
      length,
      aggregates,
      MAX_AGGREGATES,
      MAX_AGGREGATES,
      0,
      count
    );
  }

  private SourceAggregateProductPlan declaration(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    SourceMemberFront front,
    SourceAggregateProductPlan before,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    long row = before.aggregateCount;
    long name = front.nameToken;
    if (row == MAX_AGGREGATES) {
      return rejected(before);
    }

    if (MAX_NAME_BYTES < lengths[name]) {
      return rejected(before);
    }

    if (
      localAggregateRow(source, starts[name], lengths[name], row, aggregates) != -1
    ) {
      return rejected(before);
    }

    long kind = 4;
    SourceAggregateProductPlan after = before;
    if (front.kind == TOKEN_RECORD) {
      kind = 1;
      long next = fields(
        source,
        kinds,
        starts,
        lengths,
        name + 1,
        front.nextToken - 3,
        row,
        -1,
        before.memberCount,
        aggregates,
        members
      );
      if (next < 0) {
        return rejected(before);
      }

      after = new SourceAggregateProductPlan(row + 1, before.caseCount, next, true);
    } else {
      after = arms(
        source,
        kinds,
        starts,
        lengths,
        front,
        before,
        aggregates,
        cases,
        members
      );
      if (after.valid == false) {
        return after;
      }
    }

    MemberModifiers visibility = sourceVisibilityModifiers(
      source,
      starts,
      lengths,
      token,
      name
    );
    long last = front.nextToken - 1;
    set(aggregates, row, kind);
    set(aggregates, 64 + row, starts[name]);
    set(aggregates, 128 + row, lengths[name]);
    set(aggregates, 192 + row, before.caseCount);
    set(aggregates, 256 + row, after.caseCount - before.caseCount);
    set(aggregates, 320 + row, before.memberCount);
    set(aggregates, 384 + row, after.memberCount - before.memberCount);
    if (visibility.exported) {
      set(aggregates, 448 + row, 1);
    }

    set(aggregates, 512 + row, starts[token]);
    set(aggregates, 768 + row, starts[last] + lengths[last]);
    return after;
  }

  /// Collect the named prefix before a field or signature can refer to a
  /// later declaration. The linker keeps the tokens for qualified lookups.
  public SourceAggregateProductPlan stageSourceDeclarations(
    borrow utf8 source,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    boolean includeSlots
  ) {
    SourceAggregateProductPlan plan = new SourceAggregateProductPlan(0, 0, 0, true);
    if (count < 1) {
      return rejected(plan);
    }

    // The descriptor columns are still empty. Use the first two cells
    // for module coordinates and clear them before staging any row.
    long body = moduleBodyStart(source, kinds, starts, lengths, aggregates, count);
    set(aggregates, 0, 0);
    set(aggregates, 1, 0);
    if (body < 0) {
      return rejected(plan);
    }

    if (classPrefixValid(source, kinds, starts, lengths, body, count) == false) {
      return rejected(plan);
    }

    // A keyword in a callable body or a module name cannot start a type.
    long cursor = body + 4;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        if (cursor + 1 == count) {
          return plan;
        }

        return rejected(plan);
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (front.valid == false) {
        return rejected(plan);
      }

      if (includeSlots) {
        plan = memberSlots(
          source,
          kinds,
          starts,
          lengths,
          cursor,
          front.nextToken,
          plan,
          aggregates,
          cases,
          members
        );
      }

      if (sourceNominalMember(front.kind)) {
        plan = declaration(
          source,
          kinds,
          starts,
          lengths,
          cursor,
          front,
          plan,
          aggregates,
          cases,
          members
        );
        if (plan.valid == false) {
          return plan;
        }
      }

      cursor = front.nextToken;
    }

    return rejected(plan);
  }

  /// Named declarations come first. Fields and signatures share each
  /// structural descriptor in encounter order. Only a slice has extent zero.
  public long sourceSequenceRow(
    SourceAggregateProductPlan named,
    long count,
    long element,
    long extent,
    long start,
    long length,
    borrow mut words aggregates
  ) {
    if (validSequenceElement(element) == false) {
      return -1;
    }

    if (extent < 0) {
      return -1;
    }

    if (MAX_NATIVE_FIXED_ARRAY_LENGTH < extent) {
      return -1;
    }

    long row = named.aggregateCount;
    while (row < count) limit MAX_AGGREGATES {
      if (aggregates[640 + row] == element) {
        if (aggregates[704 + row] == extent) {
          return row;
        }
      }

      row += 1;
    }

    if (row == MAX_AGGREGATES) {
      return -1;
    }

    if (MAX_NAME_BYTES < length) {
      return -1;
    }

    long kind = 2;
    if (extent == 0) {
      kind = 3;
    }

    set(aggregates, row, kind);
    set(aggregates, 64 + row, start);
    set(aggregates, 128 + row, length);
    set(aggregates, 192 + row, named.caseCount);
    set(aggregates, 320 + row, named.memberCount);
    set(aggregates, 512 + row, start);
    set(aggregates, 640 + row, element);
    set(aggregates, 704 + row, extent);
    set(aggregates, 768 + row, start + length);
    return row;
  }

  /// A negative field form holds a fixed array extent until the element
  /// and length have a local descriptor row.
  public long sourceArrayFieldRow(
    SourceAggregateProductPlan named,
    long count,
    long member,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    return sourceSequenceRow(
      named,
      count,
      members[1792 + member],
      0 - members[1536 + member],
      members[1024 + member],
      members[1280 + member],
      aggregates
    );
  }

  private SourceAggregateProductPlan stageSourceAggregateProducts(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    SourceAggregateProductPlan named = stageSourceDeclarations(
      source,
      tokens,
      kinds,
      starts,
      lengths,
      aggregates,
      cases,
      members,
      false
    );
    if (named.valid == false) {
      return named;
    }

    long count = named.aggregateCount;
    long member = 0;
    while (member < named.memberCount) limit MAX_MEMBERS {
      long form = members[1536 + member];
      if (form == 0) {
        member += 1;
        continue;
      }

      long target = -1;
      if (form < 0) {
        target = sourceArrayFieldRow(named, count, member, aggregates, members);
        if (target == count) {
          count += 1;
        }
      } else {
        // This entry has no module graph. Only bare local names can bind.
        long first = form - PENDING_FIELD;
        if (members[1792 + member] == first + 1) {
          target = localAggregateRow(
            source,
            starts[first],
            lengths[first],
            named.aggregateCount,
            aggregates
          );
        }
      }

      if (target < 0) {
        return rejected(named);
      }

      set(members, 1536 + member, 1);
      set(members, 1792 + member, target);
      member += 1;
    }

    return new SourceAggregateProductPlan(count, named.caseCount, named.memberCount, true);
  }

  /// Resolves forward and recursive fields only after the class has closed.
  public SourceAggregateProductPlan materializeSourceAggregateProducts(
    borrow utf8 source,
    borrow mut words aggregateRows,
    borrow mut words caseRows,
    borrow mut words memberRows
  ) {
    assert(bufferLength(aggregateRows) == AGGREGATE_ROWS);
    assert(bufferLength(caseRows) == CASE_ROWS);
    assert(bufferLength(memberRows) == MEMBER_ROWS);

    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 6);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words aggregates = allocate(scratch, AGGREGATE_ROWS);
    words cases = allocate(scratch, CASE_ROWS);
    words members = allocate(scratch, MEMBER_ROWS);
    SourceAggregateProductPlan plan = stageSourceAggregateProducts(
      source,
      kinds,
      starts,
      lengths,
      aggregates,
      cases,
      members
    );
    drop(lengths);
    drop(starts);
    drop(kinds);

    if (plan.valid) {
      publishAggregateRows(aggregates, aggregateRows, MAX_AGGREGATES, plan.aggregateCount);
      publishAggregateRows(cases, caseRows, MAX_CASES, plan.caseCount);
      publishAggregateRows(members, memberRows, MAX_MEMBERS, plan.memberCount);
    } else {
      drop(members);
      drop(cases);
      drop(aggregates);
    }

    drop(scratch);
    return plan;
  }
}
