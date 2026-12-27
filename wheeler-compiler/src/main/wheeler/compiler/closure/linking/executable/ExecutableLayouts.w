//! Links the original type declarations in the same order as executable bodies.

module wheeler.compiler.closure.executable_layouts;

import wheeler.compiler.closure.aggregate_descriptor_rows;
import wheeler.compiler.closure.counted_aggregate_layouts;
import wheeler.compiler.closure.executable_types;
import wheeler.compiler.closure.imported_nominal_products;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_products;
import wheeler.compiler.closure.source_aggregate_strings;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.type_codes;

classical class ExecutableLayouts {
  private const long MODULES = 512;
  private const long MAX_STRINGS = 16384;
  private const long LOCAL_STRINGS = 512;
  private const long LOCAL_AGGREGATES = 64;
  private const long LOCAL_MEMBERS = 256;
  private const long DESCRIPTORS = 13 * LOCAL_AGGREGATES;
  private const long CASES = 5 * 128;
  private const long MEMBERS = 8 * LOCAL_MEMBERS;
  private const long LOCAL_BYTES = 8 * (DESCRIPTORS + CASES + MEMBERS);
  private const long MAX_AGGREGATES = 4096;
  private const long SCAN_BYTES = LOCAL_BYTES + 8 * 3 * MAX_COMPILER_TOKENS;
  private const long PASS_BYTES = LOCAL_BYTES + 8 * (
    2 * LOCAL_STRINGS + 2 * MODULES + MAX_STRINGS + 2 * MAX_AGGREGATES + CANDIDATE_ROWS
  );

  private record Scope(
    long owner,
    long named,
    long sourceStart,
    long firstImport,
    long importCount,
    long firstRow,
    long candidates
  ) {}

  /// Only descriptors and their names extend the existing executable.
  public record ExecutableLayoutPlan(long aggregates, long cases, long strings, long nameBytes) {}

  /// Append module::name and update only the destination row. A proof
  /// and a field can refer to the same original spelling.
  public long qualifyExecutableName(
    borrow byteview archive,
    long moduleStart,
    long moduleLength,
    long local,
    long target,
    long cursor,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names
  ) {
    assert(-1 < moduleStart);
    assert(0 < moduleLength);
    assert(moduleLength < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(moduleLength < bufferLength(archive) - moduleStart + 1);
    long start = starts[local];
    long size = lengths[local];
    assert(-1 < start);
    assert(0 < size);
    assert(size < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(size < cursor - start + 1);
    long width = moduleLength + 2 + size;
    assert(width < bufferLength(names) - cursor + 1);

    long offset = 0;
    while (offset < moduleLength) limit MAX_QUALIFIED_NAME_BYTES {
      setByte(names, cursor + offset, archive[moduleStart + offset]);
      offset += 1;
    }

    setByte(names, cursor + moduleLength, 58);
    setByte(names, cursor + moduleLength + 1, 58);
    offset = 0;
    while (offset < size) limit MAX_QUALIFIED_NAME_BYTES {
      setByte(names, cursor + moduleLength + 2 + offset, names[start + offset]);
      offset += 1;
    }

    set(starts, target, cursor);
    set(lengths, target, width);
    return cursor + width;
  }

  // A public descriptor cannot expose a private local type. Check this
  // while the source rows still distinguish visibility and local IDs.
  private void checkExports(
    SourceAggregateProductPlan plan,
    long named,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    assert(named < plan.aggregateCount + 1);
    long row = 0;
    while (row < plan.memberCount) limit LOCAL_MEMBERS {
      if (members[1536 + row] == 1) {
        long target = members[1792 + row];
        if (target < named) {
          if (aggregates[448 + members[row]] == 1) {
            assert(aggregates[448 + target] == 1);
          }
        }
      }

      row += 1;
    }

    // A sequence follows the named prefix. Its element has no name row.
    row = named;
    while (row < plan.aggregateCount) limit LOCAL_AGGREGATES {
      if (aggregates[row] != 2) {
        assert(aggregates[row] == 3);
      }

      assert(validSequenceElement(aggregates[640 + row]));
      row += 1;
    }
  }

  // A bare name searches this module first. A self qualifier stops there.
  // Other qualifiers select a direct import even when a local type has
  // the same spelling.
  private long bindName(
    Scope scope,
    long first,
    long end,
    borrow utf8 source,
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words targets,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words candidates,
    borrow mut words aggregates,
    borrow mut words bases,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow byteview names,
    borrow mut words local
  ) {
    long rank = nominalReferenceRank(
      archive,
      scope.sourceStart,
      starts,
      lengths,
      first,
      end,
      scope.owner,
      scope.firstImport,
      scope.importCount,
      targets,
      moduleStarts,
      moduleLengths
    );
    long start = starts[end - 1];
    long size = lengths[end - 1];
    if (rank < 0) {
      assert(LOCAL_NOMINAL - 1 < rank);
      long row = localAggregateRow(source, start, size, scope.named, local);
      if (-1 < row) {
        return scope.firstRow + row;
      }

      assert(row == -1);
      assert(rank == BARE_NOMINAL);
    }

    ImportedNominalResolution target = resolveImportedNominalProduct(
      archive,
      scope.sourceStart + start,
      size,
      names,
      rank,
      scope.candidates,
      candidates,
      aggregates,
      bases,
      nameStarts,
      nameLengths,
      /* expectedKind= */ 0
    );
    assert(target.valid);
    assert(target.aggregateRow < scope.firstRow);
    return target.aggregateRow;
  }

  // Field rows keep their local IDs or point back into the import prefix.
  private void bindFields(
    Scope scope,
    borrow utf8 source,
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words targets,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words candidates,
    borrow mut words aggregates,
    borrow mut words bases,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow byteview names,
    borrow mut words local,
    long count,
    borrow mut words members
  ) {
    long field = 0;
    while (field < count) limit LOCAL_MEMBERS {
      long form = members[1536 + field];
      if (PENDING_FIELD - 1 < form) {
        long target = bindName(
          scope,
          form - PENDING_FIELD,
          members[1792 + field],
          source,
          archive,
          starts,
          lengths,
          targets,
          moduleStarts,
          moduleLengths,
          candidates,
          aggregates,
          bases,
          nameStarts,
          nameLengths,
          names,
          local
        );
        if (target < scope.firstRow) {
          set(members, 1536 + field, IMPORTED_FIELD);
          set(members, 1792 + field, target);
        } else {
          set(members, 1536 + field, 1);
          set(members, 1792 + field, target - scope.firstRow);
        }
      }

      field += 1;
    }
  }

  // Resolve each element before interning the sequence. Two imports can
  // both declare record zero. Only the closure row identifies the same
  // declaration through a bare name, a self qualifier and an import.
  private long stageSignatureShapes(
    Scope scope,
    borrow utf8 source,
    SourceAggregateProductPlan named,
    long tokenCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words local,
    borrow mut words uses,
    borrow byteview archive,
    borrow mut words targets,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words candidates,
    borrow mut words aggregates,
    borrow mut words bases,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow byteview names
  ) {
    long count = named.aggregateCount;
    long token = 0;
    long row = uses[scope.owner];
    long lastRow = uses[TYPE_USE_END + scope.owner];
    while (token < tokenCount) limit MAX_COMPILER_TOKENS {
      boolean signature = false;
      if (row < lastRow) {
        signature = starts[token] == uses[TYPE_USE_START + row] - scope.sourceStart;
      }

      long first = token;
      if (signature == false) {
        first = sequenceStart(source, kinds, starts, lengths, token, tokenCount);
        if (first < 0) {
          token += 1;
          continue;
        }
      }

      SourceTypeFront type = sourceTypeFront(
        source,
        kinds,
        starts,
        lengths,
        tokenCount,
        first,
        false
      );
      assert(type.valid);
      long element = type.baseType;
      long selected = -1;
      if (element < 0) {
        selected = bindName(
          scope,
          first,
          type.nameEndToken,
          source,
          archive,
          starts,
          lengths,
          targets,
          moduleStarts,
          moduleLengths,
          candidates,
          aggregates,
          bases,
          nameStarts,
          nameLengths,
          names,
          local
        );
        if (signature) {
          if (scope.firstRow - 1 < selected) {
            if (uses[TYPE_USE_PUBLIC + row] == 1) {
              assert(local[448 + selected - scope.firstRow] == 1);
            }
          }
        }

        element = TYPE_SOURCE_METADATA_SCALE + selected;
      }

      if (type.compound) {
        SequenceUse shape = stageSequence(
          source,
          first,
          type,
          element,
          scope.firstRow,
          named,
          count,
          starts,
          lengths,
          local
        );
        count = shape.count;
        selected = scope.firstRow + shape.row;
        if (signature) {
          if (first < type.nameStartToken) {
            assert(uses[TYPE_USE_PUBLIC + row] == 0);
          }
        }
      }

      if (signature) {
        long last = type.nextToken - 1;
        assert(starts[last] + lengths[last] == uses[TYPE_USE_LIMIT + row] - scope.sourceStart);
        assert(-1 < selected);
        set(uses, TYPE_USE_START + row, selected);
        set(uses, TYPE_USE_LIMIT + row, -1);
        row += 1;
      }

      token = type.nextToken;
    }

    assert(row == lastRow);
    return count;
  }

  // The member pass counts declarations. Only closed slots can add
  // rows to that count. Leave their visibility cells clear.
  private Scope nominalScope(
    Scope declared,
    long count,
    borrow mut words rows,
    borrow mut words exported
  ) {
    assert(count < MAX_AGGREGATES - declared.firstRow + 1);
    long declarations = 0;
    long row = 0;
    while (row < count) limit LOCAL_AGGREGATES {
      if (rows[576 + row] == 0) {
        declarations += 1;
        set(exported, declared.firstRow + row, rows[448 + row]);
      }

      row += 1;
    }

    assert(declarations == declared.named);
    return new Scope(
      declared.owner,
      count,
      declared.sourceStart,
      declared.firstImport,
      declared.importCount,
      declared.firstRow,
      declared.candidates
    );
  }

  private ModuleLayouts projectModule(
    Scope declared,
    borrow utf8 source,
    borrow byteview archive,
    borrow mut words targets,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words candidates,
    borrow mut words exported,
    borrow mut words closure,
    borrow mut words bases,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut bytes names,
    SourceAggregateStringPlan before,
    borrow mut words ranks,
    borrow mut words projected,
    borrow mut words arms,
    borrow mut words fields,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words uses
  ) {
    region arena = new region(/* bytes= */ SCAN_BYTES, /* allocations= */ 6);
    words aggregates = allocate(arena, DESCRIPTORS);
    words cases = allocate(arena, CASES);
    words members = allocate(arena, MEMBERS);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(arena, MAX_COMPILER_TOKENS);
    long tokens = scanSemanticTokens(source, kinds, tokenStarts, tokenLengths);
    SourceAggregateProductPlan named = stageSourceDeclarations(
      source,
      tokens,
      kinds,
      tokenStarts,
      tokenLengths,
      aggregates,
      cases,
      members,
      true
    );
    assert(named.valid);
    Scope scope = nominalScope(declared, named.aggregateCount, aggregates, exported);
    long count = stageSignatureShapes(
      scope,
      source,
      named,
      tokens,
      kinds,
      tokenStarts,
      tokenLengths,
      aggregates,
      uses,
      archive,
      targets,
      moduleStarts,
      moduleLengths,
      candidates,
      closure,
      bases,
      nameStarts,
      nameLengths,
      names
    );
    drop(kinds);
    bindArrayFields(named, count, aggregates, members);
    assert(count < MAX_AGGREGATES - scope.firstRow + 1);
    SourceAggregateProductPlan plan = new SourceAggregateProductPlan(
      count,
      named.caseCount,
      named.memberCount,
      true
    );
    bindFields(
      scope,
      source,
      archive,
      tokenStarts,
      tokenLengths,
      targets,
      moduleStarts,
      moduleLengths,
      candidates,
      closure,
      bases,
      nameStarts,
      nameLengths,
      names,
      aggregates,
      plan.memberCount,
      members
    );
    drop(tokenLengths);
    drop(tokenStarts);
    checkExports(plan, scope.named, aggregates, members);

    ModuleLayouts result = projectExecutableTypes(
      source,
      archive,
      scope.sourceStart,
      scope.owner,
      declared.named,
      scope.named,
      plan,
      aggregates,
      cases,
      members,
      projected,
      arms,
      fields,
      starts,
      lengths,
      before,
      names,
      ranks,
      nameStarts,
      nameLengths
    );
    drop(members);
    drop(cases);
    drop(aggregates);
    drop(arena);
    return result;
  }

  // Keep bare names until all import lookups finish. Each nominal owns
  // its own name row. Structural types never enter the string table.
  private long qualifyNames(
    borrow byteview archive,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    long count,
    borrow mut words aggregates,
    borrow mut words bases,
    SourceAggregateStringPlan strings,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names
  ) {
    long cursor = strings.archiveBytes;
    long row = 0;
    while (row < count) limit MAX_AGGREGATES {
      long kind = aggregates[row];
      if (kind == 3) {
        row += 1;
        continue;
      }

      if (kind != 2) {
        if (kind != 1) {
          assert(kind == 4);
        }

        long owner = aggregates[MAX_AGGREGATES + row];
        if (moduleLengths[owner] == 0) {
          row += 1;
          continue;
        }

        long local = aggregates[3 * MAX_AGGREGATES + row];
        long target = bases[owner] + local;
        assert(-1 < local);
        assert(target < strings.stringCount);
        cursor = qualifyExecutableName(
          archive,
          moduleStarts[owner],
          moduleLengths[owner],
          target,
          target,
          cursor,
          starts,
          lengths,
          names
        );
      }

      row += 1;
    }

    return cursor;
  }

  // A scalar signature can hide a local array or Slot declaration.
  // Only the parser can tell type delimiters from indices or comments.
  private boolean needsLayout(
    borrow byteview archive,
    long owner,
    long named,
    borrow mut words uses,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (0 < named) {
      return true;
    }

    if (uses[owner] < uses[TYPE_USE_END + owner]) {
      return true;
    }

    long cursor = starts[owner];
    long end = cursor + lengths[owner];
    while (cursor < end) limit MAX_SOURCE_STRING_BYTES {
      long scalar = archive[cursor];
      if (scalar == PUNCTUATION_GREATER_THAN) {
        return true;
      }

      if (scalar == PUNCTUATION_OPEN_SQUARE) {
        return true;
      }

      cursor += 1;
    }

    return false;
  }

  private record Layouts(CountedAggregateLayoutPlan rows, SourceAggregateStringPlan strings) {}

  // Each module sees only the completed dependency prefix. Reuse the
  // same candidate, layout and string scratch for every owner.
  private Layouts collect(
    borrow byteview archive,
    long moduleCount,
    borrow mut words order,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words nominals,
    borrow mut words uses,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words processed,
    borrow mut words first,
    borrow mut words exported,
    borrow mut words candidates,
    borrow mut words ranks,
    borrow mut words projected,
    borrow mut words arms,
    borrow mut words fields,
    borrow mut words localStarts,
    borrow mut words localLengths
  ) {
    CountedAggregateLayoutPlan rows = new CountedAggregateLayoutPlan(0, 0, 0, 0);
    SourceAggregateStringPlan strings = new SourceAggregateStringPlan(0, 0);
    long rank = 0;
    while (rank < moduleCount) limit MODULES {
      long owner = order[rank];
      long named = nominals[owner];
      if (needsLayout(archive, owner, named, uses, sourceStarts, sourceLengths)) {
        region input = new region(/* bytes= */ MAX_SOURCE_STRING_BYTES, /* allocations= */ 1);
        bytes raw = allocateBytes(input, sourceLengths[owner]);
        copyArchiveSource(archive, sourceStarts[owner], raw);
        utf8 source = freezeUtf8(raw);
        long total = directNominalCandidates(
          firstImports[owner],
          directCounts[owner],
          targets,
          first,
          nominals,
          exported,
          candidates
        );
        Scope scope = new Scope(
          owner,
          named,
          sourceStarts[owner],
          firstImports[owner],
          directCounts[owner],
          rows.aggregateCount,
          total
        );
        ModuleLayouts result = projectModule(
          scope,
          source,
          archive,
          targets,
          moduleStarts,
          moduleLengths,
          candidates,
          exported,
          aggregates,
          bases,
          starts,
          lengths,
          names,
          strings,
          ranks,
          projected,
          arms,
          fields,
          localStarts,
          localLengths,
          uses
        );

        // Generated variants can precede public declarations. Search
        // the whole named prefix and let visibility select the exports.
        set(first, owner, rows.aggregateCount);
        set(nominals, owner, result.named);
        set(bases, owner, strings.stringCount);
        strings = result.strings;
        ProjectedSourceAggregatePlan local = result.layout;
        drop(source);
        drop(input);

        rows = appendProjectedAggregateLayouts(
          owner,
          rows.moduleCount,
          rows.aggregateCount,
          rows.caseCount,
          rows.memberCount,
          local.aggregateCount,
          local.caseCount,
          local.memberCount,
          projected,
          arms,
          fields,
          processed,
          aggregates,
          cases,
          members
        );
      }

      rank += 1;
    }

    return new Layouts(rows, strings);
  }

  /// Lay out the original names before binding callable signatures. The
  /// body pass appends its own spellings after this prefix.
  public ExecutableLayoutPlan linkExecutableLayouts(
    borrow byteview archive,
    long moduleCount,
    borrow mut words order,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words nominals,
    borrow mut words uses,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words descriptors
  ) {
    region pass = new region(/* bytes= */ PASS_BYTES, /* allocations= */ 11);
    words processed = allocate(pass, MODULES);
    words first = allocate(pass, MODULES);
    words exported = allocate(pass, MAX_AGGREGATES);
    words candidates = allocate(pass, CANDIDATE_ROWS);
    words ranks = allocate(pass, MAX_STRINGS);
    words projected = allocate(pass, DESCRIPTORS);
    words arms = allocate(pass, CASES);
    words fields = allocate(pass, MEMBERS);
    words localStarts = allocate(pass, LOCAL_STRINGS);
    words localLengths = allocate(pass, LOCAL_STRINGS);
    Layouts result = collect(
      archive,
      moduleCount,
      order,
      targets,
      firstImports,
      directCounts,
      sourceStarts,
      sourceLengths,
      moduleStarts,
      moduleLengths,
      nominals,
      uses,
      starts,
      lengths,
      names,
      bases,
      aggregates,
      cases,
      members,
      processed,
      first,
      exported,
      candidates,
      ranks,
      projected,
      arms,
      fields,
      localStarts,
      localLengths
    );
    drop(localLengths);
    drop(localStarts);
    drop(fields);
    drop(arms);
    drop(projected);
    drop(ranks);
    drop(candidates);

    // The last column holds an extent on arrays. Named types need the
    // visibility bit here so body references see the same public frontier
    // as fields and signatures after the candidate table goes away.
    long row = 0;
    while (row < result.rows.aggregateCount) limit MAX_AGGREGATES {
      if (exported[row] == 1) {
        set(aggregates, 8 * MAX_AGGREGATES + row, 1);
      }

      row += 1;
    }

    drop(exported);
    drop(first);

    CountedAggregateLayoutPlan rows = result.rows;
    SourceAggregateStringPlan strings = result.strings;
    long cursor = qualifyNames(
      archive,
      moduleStarts,
      moduleLengths,
      rows.aggregateCount,
      aggregates,
      bases,
      strings,
      starts,
      lengths,
      names
    );
    words published = allocate(pass, MAX_AGGREGATES);
    assignFinalAggregateDescriptorRows(
      rows.aggregateCount,
      aggregates,
      processed,
      members,
      descriptors,
      published
    );
    drop(published);
    drop(processed);
    drop(pass);
    return new ExecutableLayoutPlan(
      rows.aggregateCount,
      rows.caseCount,
      strings.stringCount,
      cursor
    );
  }
}
