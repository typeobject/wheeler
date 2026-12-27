//! Indexes the closed signatures and layouts that a source body may use.

module wheeler.compiler.closure.body_catalog;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.imported_source_call_targets;
import wheeler.compiler.closure.linked_aggregate_sections;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.constant_product_schema;
import wheeler.compiler.type_codes;

classical class BodyCatalog {
  // Keep one spelling per declaration. A module changes only the set of
  // visible owners as the compiler advances through dependency order.
  private const long BUCKETS = 8192;
  private const long MODULES = 512;
  private const long DECLARATIONS = MAX_CLOSURE_FUNCTIONS + MAX_AGGREGATES + MAX_CONSTANT_PRODUCTS;
  private const long HEAD = MODULES;
  private const long NEXT = HEAD + BUCKETS;
  private const long OWNER = NEXT + DECLARATIONS;
  private const long PUBLIC_NAME = OWNER + DECLARATIONS;
  private const long START = PUBLIC_NAME + DECLARATIONS;
  private const long SIZE = START + DECLARATIONS;

  /// The three namespaces address callable names, layout strings and
  /// original source bytes respectively. Row zero is valid in each.
  public const long BODY_CALL = 0;
  /// Search record, variant and enum declarations together.
  public const long BODY_NOMINAL = MAX_CLOSURE_FUNCTIONS;
  /// Scalar products keep their evaluated value and type separately.
  public const long BODY_CONSTANT = BODY_NOMINAL + MAX_AGGREGATES;
  /// First parameter of each function in the closed signature table.
  public const long BODY_FIRST = SIZE + DECLARATIONS;
  /// Arity excludes the implicit reversible result slot.
  public const long BODY_ARITY = BODY_FIRST + MAX_CLOSURE_FUNCTIONS;
  /// Void functions have result code zero.
  public const long BODY_RESULT = BODY_ARITY + MAX_CLOSURE_FUNCTIONS;
  /// Call encoding depends on the callee's effect.
  public const long BODY_EFFECT = BODY_RESULT + MAX_CLOSURE_FUNCTIONS;
  /// Parameter types already include loan conversion.
  public const long BODY_PARAMETER = BODY_EFFECT + MAX_CLOSURE_FUNCTIONS;
  /// Type codes of evaluated scalar declarations.
  public const long BODY_SCALAR = BODY_PARAMETER + MAX_CLOSURE_PARAMETERS;
  /// Signed bits of evaluated scalar declarations.
  public const long BODY_VALUE = BODY_SCALAR + MAX_CONSTANT_PRODUCTS;

  // A serialized descriptor ID belongs to one kind. Map it back to the
  // closure row before following the arm or member range. Equal structural
  // declarations share one ID and the same element type.
  private const long REVERSE = BODY_VALUE + MAX_CONSTANT_PRODUCTS;
  /// Final code for a named or structural declaration.
  public const long BODY_TYPE = REVERSE + 4 * MAX_AGGREGATES;
  /// First arm on variants, first field on records and sequences.
  public const long BODY_CHILD = BODY_TYPE + MAX_AGGREGATES;
  /// Number of arms or fields. Arrays use their declared extent.
  public const long BODY_WIDTH = BODY_CHILD + MAX_AGGREGATES;
  /// First field in an arm's payload.
  public const long ARM_FIRST = BODY_WIDTH + MAX_AGGREGATES;
  /// Field count of each arm, including zero for enum cases.
  public const long ARM_WIDTH = ARM_FIRST + MAX_CASES;
  private const long ARM_START = ARM_WIDTH + MAX_CASES;
  private const long ARM_SIZE = ARM_START + MAX_CASES;
  private const long FIELD_START = ARM_SIZE + MAX_CASES;
  private const long FIELD_SIZE = FIELD_START + MAX_MEMBERS;
  /// Final type of each field in the declaring module's namespace.
  public const long FIELD_TYPE = FIELD_SIZE + MAX_MEMBERS;
  /// Scratch for one complete closure. All rows are private until verification.
  public const long BODY_CATALOG_ROWS = FIELD_TYPE + MAX_MEMBERS;

  private long bucket(borrow byteview names, long start, long size) {
    assert(-1 < start);
    assert(0 < size);
    assert(size < MAX_CONSTANT_NAME_BYTES + 1);
    assert(size < bufferLength(names) - start + 1);
    long hash = 0;
    long index = 0;
    while (index < size) limit MAX_CONSTANT_NAME_BYTES {
      hash = (hash * 31 + names[start + index]) % BUCKETS;
      index += 1;
    }

    return HEAD + hash;
  }

  private void insert(
    borrow mut words table,
    long row,
    long owner,
    long exported,
    borrow byteview names,
    long start,
    long length
  ) {
    long head = bucket(names, start, length);
    set(table, NEXT + row, table[head]);
    set(table, OWNER + row, owner);
    set(table, PUBLIC_NAME + row, exported);
    set(table, START + row, start);
    set(table, SIZE + row, length);
    set(table, head, row + 1);
  }

  /// Visit each owner once. Its stamp makes a previous owner's imports
  /// invisible without clearing the declaration index between sources.
  public void enterBodyScope(
    borrow mut words table,
    long owner,
    long first,
    long count,
    borrow mut words targets
  ) {
    long index = 0;
    while (index < count) limit 64 {
      long target = targets[first + index];
      assert(-1 < target);
      assert(target < MODULES);
      set(table, target, owner + 1);
      index += 1;
    }
  }

  private boolean visible(borrow mut words table, long row, long owner, long qualifier) {
    long declaring = table[OWNER + row];
    if (-1 < qualifier) {
      if (declaring != qualifier) {
        return false;
      }
    }

    if (declaring == owner) {
      return true;
    }

    if (table[declaring] != owner + 1) {
      return false;
    }

    return table[PUBLIC_NAME + row] == 1;
  }

  private boolean equal(
    borrow byteview source,
    long start,
    long size,
    borrow byteview names,
    long target,
    long width
  ) {
    if (size != width) {
      return false;
    }

    long i = 0;
    while (i < size) limit MAX_CONSTANT_NAME_BYTES {
      if (source[start + i] != names[target + i]) {
        return false;
      }

      i += 1;
    }

    return true;
  }

  /// The hash chooses a chain only. Compare every byte and finish the
  /// chain before rejecting ambiguous imports. A local can shadow both.
  public long bodyDeclaration(
    borrow mut words table,
    long namespace,
    long owner,
    long qualifier,
    borrow byteview archive,
    long start,
    long size,
    borrow byteview names
  ) {
    long end = namespace + MAX_CLOSURE_FUNCTIONS;
    if (namespace == BODY_CONSTANT) {
      end = DECLARATIONS;
    }

    long selected = -1;
    long local = -1;
    long link = table[bucket(archive, start, size)];
    while (0 < link) limit DECLARATIONS {
      long row = link - 1;
      link = table[NEXT + row];
      if (row < namespace) {
        continue;
      }

      if (end - 1 < row) {
        continue;
      }

      if (visible(table, row, owner, qualifier) == false) {
        continue;
      }

      if (
        equal(archive, start, size, names, table[START + row], table[SIZE + row])
      ) {
        if (table[OWNER + row] == owner) {
          assert(local == -1);
          local = row - namespace;
        } else {
          if (selected == -1) {
            selected = row - namespace;
          } else {
            selected = -2;
          }
        }
      }
    }

    if (-1 < local) {
      return local;
    }

    return selected;
  }

  /// Index all scalar names from the original archive. Resolution has
  /// already required every constant to have one complete value.
  public void indexBodyConstants(
    borrow mut words table,
    borrow byteview archive,
    long modules,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words visibility,
    borrow mut words types,
    borrow mut words values
  ) {
    long owner = 0;
    while (owner < modules) limit MODULES {
      long row = first[owner];
      long end = row + counts[owner];
      while (row < end) limit MAX_CONSTANT_PRODUCTS {
        insert(
          table,
          BODY_CONSTANT + row,
          owner,
          visibility[row],
          archive,
          starts[row],
          lengths[row]
        );
        set(table, BODY_SCALAR + row, types[row]);
        set(table, BODY_VALUE + row, values[row]);
        row += 1;
      }

      owner += 1;
    }
  }

  private long reverseSlot(long type) {
    long kind = type / TYPE_RECORD;
    long id = type & TYPE_DESCRIPTOR_MASK;
    assert(0 < kind);
    assert(kind < 5);
    assert(id < MAX_AGGREGATES);
    return REVERSE + (kind - 1) * MAX_AGGREGATES + id;
  }

  /// Check both the kind and ID, including descriptor zero.
  public long bodyDescriptor(borrow mut words table, long type) {
    long row = table[reverseSlot(type)] - 1;
    assert(-1 < row);
    assert(table[BODY_TYPE + row] == type);
    return row;
  }

  /// A structural type has no name to look up. The linker numbers each
  /// kind densely, so the first empty reverse slot ends the search.
  public long bodySequence(borrow mut words table, long element, long extent) {
    long kind = TYPE_ARRAY;
    if (extent == 0) {
      kind = TYPE_SLICE;
    }

    long base = reverseSlot(kind);
    long id = 0;
    while (id < MAX_AGGREGATES) limit MAX_AGGREGATES {
      long row = table[base + id] - 1;
      if (row < 0) {
        break;
      }

      if (table[BODY_WIDTH + row] == extent) {
        if (table[FIELD_TYPE + table[BODY_CHILD + row]] == element) {
          assert(table[BODY_TYPE + row] == kind + id);
          return kind + id;
        }
      }

      id += 1;
    }

    assert(false);
    return -1;
  }

  // An ordinary variant cannot contain '<' in its identifier. Among the
  // generated ones, owner and Holding's field type identify a unique Slot.
  private long slotVariant(
    borrow mut words table,
    borrow byteview names,
    long owner,
    long payload
  ) {
    long base = reverseSlot(TYPE_VARIANT);
    long id = 0;
    while (id < MAX_AGGREGATES) limit MAX_AGGREGATES {
      long row = table[base + id] - 1;
      assert(-1 < row);
      long name = BODY_NOMINAL + row;
      if (table[OWNER + name] == owner) {
        if (4 < table[SIZE + name]) {
          if (names[table[START + name] + 4] == 60) {
            long holding = table[BODY_CHILD + row] + 1;
            if (table[FIELD_TYPE + table[ARM_FIRST + holding]] == payload) {
              return table[BODY_TYPE + row];
            }
          }
        }
      }

      id += 1;
    }

    assert(false);
    return -1;
  }

  /// Start from the scalar payload and resolve each enclosing variant.
  public long bodySlot(
    borrow mut words table,
    borrow byteview names,
    long owner,
    long scalar,
    long extent,
    long depth
  ) {
    long type = scalar;
    if (0 < extent) {
      type = bodySequence(table, scalar, extent);
    }

    while (0 < depth) limit 64 {
      type = slotVariant(table, names, owner, type);
      depth -= 1;
    }

    return type;
  }

  private void requireType(borrow mut words table, long type) {
    if (TYPE_DONE < type) {
      assert(-1 < bodyDescriptor(table, type));
    }
  }

  /// Entry selection sees the original parameter modes. All reads and
  /// transfers inside a body see the corresponding frame types.
  public void indexBodyCalls(
    borrow mut words table,
    long count,
    borrow byteview names,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words effects,
    borrow mut words results,
    borrow mut words types,
    borrow mut words modes
  ) {
    long row = 0;
    while (row < count) limit MAX_CLOSURE_FUNCTIONS {
      insert(table, row, owners[row], visibility[row], names, starts[row], lengths[row]);
      long result = results[row];
      requireType(table, result);
      set(table, BODY_RESULT + row, result);
      set(table, BODY_EFFECT + row, effects[row]);
      set(table, BODY_FIRST + row, first[row]);
      set(table, BODY_ARITY + row, counts[row]);

      long parameter = first[row];
      long end = parameter + counts[row];
      while (parameter < end) limit MAX_CALLABLE_PARAMETERS {
        long type = sourceParameterLocalType(types[parameter], modes[parameter]);
        assert(0 < type);
        requireType(table, type);
        set(table, BODY_PARAMETER + parameter, type);
        parameter += 1;
      }

      row += 1;
    }
  }

  private void indexArms(
    borrow mut words table,
    long base,
    long row,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates,
    borrow mut words cases
  ) {
    long first = aggregates[4 * MAX_AGGREGATES + row];
    long count = aggregates[5 * MAX_AGGREGATES + row];
    set(table, BODY_CHILD + row, first);
    set(table, BODY_WIDTH + row, count);
    long arm = first;
    while (arm < first + count) limit MAX_CASES {
      assert(cases[arm] == row);
      long name = base + cases[MAX_CASES + arm];
      set(table, ARM_START + arm, starts[name]);
      set(table, ARM_SIZE + arm, lengths[name]);
      set(table, ARM_FIRST + arm, cases[2 * MAX_CASES + arm]);
      set(table, ARM_WIDTH + arm, cases[3 * MAX_CASES + arm]);
      arm += 1;
    }
  }

  private void indexFields(
    borrow mut words table,
    long base,
    long row,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids
  ) {
    long first = aggregates[6 * MAX_AGGREGATES + row];
    long width = aggregates[7 * MAX_AGGREGATES + row];
    if (aggregates[row] != 4) {
      set(table, BODY_CHILD + row, first);
      if (aggregates[row] == 1) {
        set(table, BODY_WIDTH + row, width);
      } else {
        assert(width == 1);
        set(table, BODY_WIDTH + row, aggregates[8 * MAX_AGGREGATES + row]);
      }
    }

    long field = first;
    while (field < first + width) limit MAX_MEMBERS {
      assert(members[field] == row);
      long local = members[2 * MAX_MEMBERS + field];
      if (-1 < local) {
        set(table, FIELD_START + field, starts[base + local]);
        set(table, FIELD_SIZE + field, lengths[base + local]);
      }

      long type = linkedFieldType(
        members[3 * MAX_MEMBERS + field],
        row,
        count,
        aggregates,
        ids
      );
      set(table, FIELD_TYPE + field, type);
      field += 1;
    }
  }

  /// The canonical name includes its module. Search by the bare suffix
  /// and check the module independently, just as the signature pass does.
  public void indexBodyLayouts(
    borrow mut words table,
    long count,
    borrow mut words moduleLengths,
    borrow byteview names,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words ids
  ) {
    long row = 0;
    while (row < count) limit MAX_AGGREGATES {
      long owner = aggregates[MAX_AGGREGATES + row];
      long base = bases[owner];
      long kind = aggregates[row];
      assert(0 < kind);
      assert(kind < 5);
      assert(-1 < ids[row]);
      assert(ids[row] < MAX_AGGREGATES);
      long type = aggregateTypeTag(kind) + ids[row];
      long slot = reverseSlot(type);
      set(table, BODY_TYPE + row, type);
      boolean named = kind == 1;
      if (kind == 4) {
        indexArms(table, base, row, starts, lengths, aggregates, cases);
        named = true;
      }

      if (named) {
        assert(table[slot] == 0);
        long name = base + aggregates[3 * MAX_AGGREGATES + row];
        long prefix = moduleLengths[owner];
        if (0 < prefix) {
          prefix += 2;
        }

        insert(
          table,
          BODY_NOMINAL + row,
          owner,
          aggregates[8 * MAX_AGGREGATES + row],
          names,
          starts[name] + prefix,
          lengths[name] - prefix
        );
      }

      set(table, slot, row + 1);
      indexFields(table, base, row, count, starts, lengths, aggregates, members, ids);
      row += 1;
    }
  }

  /// Return the field or case ordinal in the selected descriptor only.
  public long bodyMember(
    borrow mut words table,
    long type,
    borrow byteview strings,
    borrow byteview archive,
    long start,
    long size
  ) {
    long row = bodyDescriptor(table, type);
    long names = FIELD_START;
    long sizes = FIELD_SIZE;
    if ((type & TYPE_KIND_MASK) == TYPE_VARIANT) {
      names = ARM_START;
      sizes = ARM_SIZE;
    } else {
      assert((type & TYPE_KIND_MASK) == TYPE_RECORD);
    }

    long slot = 0;
    while (slot < table[BODY_WIDTH + row]) limit MAX_MEMBERS {
      long target = table[BODY_CHILD + row] + slot;
      if (
        equal(archive, start, size, strings, table[names + target], table[sizes + target])
      ) {
        return slot;
      }

      slot += 1;
    }

    return -1;
  }
}
