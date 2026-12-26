//! Publishes source-ordered callable local, instruction, code, and type coordinates.

module wheeler.compiler.closure.callable_coordinate_products;

classical class CallableCoordinateProducts {
  private const long CALLABLE_CODE_LENGTH_ROW = 192;
  private const long CALLABLE_CODE_START_ROW = 128;
  private const long CALLABLE_INSTRUCTION_COUNT_ROW = 64;
  private const long CALLABLE_ROWS = 320;
  private const long CALLABLE_TYPE_START_ROW = 256;
  private const long MAX_CALLABLES = 64;
  private const long MAX_CODE_BYTES = 262144;
  private const long MAX_INSTRUCTIONS = 32768;
  private const long MAX_LOCALS = 256;
  private const long MAX_LOCAL_TYPES = 4096;
  private const long MAX_PRODUCTS = 4096;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long PRODUCT_CODE_LENGTH_ROW = 32768;
  private const long PRODUCT_INSTRUCTION_COUNT_ROW = 28672;
  private const long PRODUCT_KIND_ROW = 36864;
  private const long PRODUCT_LOGICAL_START_ROW = 16384;
  private const long PRODUCT_LOGICAL_WIDTH_ROW = 20480;
  private const long PRODUCT_PARENT_ROW = 12288;
  private const long PRODUCT_PHYSICAL_WIDTH_ROW = 24576;
  private const long PRODUCT_ROWS = 40960;
  private const long PRODUCT_SOURCE_END_ROW = 8192;
  private const long PRODUCT_SOURCE_START_ROW = 4096;
  private const long RESULT_CODE_LENGTH_ROW = 24576;
  private const long RESULT_CODE_START_ROW = 20480;
  private const long RESULT_INSTRUCTION_COUNT_ROW = 16384;
  private const long RESULT_INSTRUCTION_START_ROW = 12288;
  private const long RESULT_LOCAL_COUNT_ROW = 4096;
  private const long RESULT_LOCAL_END_ROW = 8192;
  private const long RESULT_ROWS = 36864;
  private const long RESULT_TYPE_COUNT_ROW = 32768;
  private const long RESULT_TYPE_START_ROW = 28672;

  /// Reports one complete callable coordinate extent.
  public record CallableCoordinatePlan(
    long productCount,
    long localTypeCount,
    long instructionCount,
    long codeLength,
    boolean valid
  ) {}

  private boolean fits(long width, long available) {
    if (width < 0) {
      return false;
    }

    return width < available + 1;
  }

  // Order by owner and then by source position. Keep the original row in
  // the low digits so consumers can still look up a product by its identity.
  private boolean keys(long owners, long count, borrow mut words rows, borrow mut words scratch) {
    long row = 0;
    while (row < count) limit MAX_PRODUCTS {
      long owner = rows[row];
      long start = rows[PRODUCT_SOURCE_START_ROW + row];
      long end = rows[PRODUCT_SOURCE_END_ROW + row];
      long kind = rows[PRODUCT_KIND_ROW + row];
      if (fits(owner, owners - 1) == false) {
        return false;
      }

      if (fits(start, MAX_SOURCE_BYTES - 1) == false) {
        return false;
      }

      if (end < start + 1) {
        return false;
      }

      if (MAX_SOURCE_BYTES < end) {
        return false;
      }

      if (kind < 1) {
        return false;
      }

      if (8 < kind) {
        return false;
      }

      long position = owner * MAX_SOURCE_BYTES + start;
      set(scratch, RESULT_LOCAL_COUNT_ROW + row, position * MAX_PRODUCTS + row);
      row += 1;
    }

    return true;
  }

  private long smaller(long left, long right) {
    if (left < right) {
      return left;
    }

    return right;
  }

  private void merge(
    borrow mut words scratch,
    long input,
    long output,
    long first,
    long middle,
    long end
  ) {
    long left = first;
    long right = middle;
    long dest = first;
    while (dest < end) limit MAX_PRODUCTS {
      boolean takeLeft = right == end;
      if (right < end) {
        if (left < middle) {
          takeLeft = scratch[input + left] < scratch[input + right];
        }
      }

      if (takeLeft) {
        set(scratch, output + dest, scratch[input + left]);
        left += 1;
      } else {
        set(scratch, output + dest, scratch[input + right]);
        right += 1;
      }

      dest += 1;
    }
  }

  // Both count columns come straight from the physical width. Use them
  // for the merge passes until the plan is ready to publish. Doubling the
  // run width twelve times orders all 4096 rows, even in reverse order.
  private long order(long count, borrow mut words scratch) {
    long input = RESULT_LOCAL_COUNT_ROW;
    long output = RESULT_TYPE_COUNT_ROW;
    long width = 1;
    while (width < count) limit 12 {
      long first = 0;
      while (first < count) limit MAX_PRODUCTS {
        long middle = smaller(first + width, count);
        long end = smaller(middle + width, count);
        merge(scratch, input, output, first, middle, end);
        first = end;
      }

      long complete = output;
      output = input;
      input = complete;
      width += width;
    }

    return input;
  }

  // The previous product and its parents are the only windows that can
  // contain the next product. Pop finished windows before checking the
  // claimed parent. Follow only links checked on earlier iterations.
  private boolean nested(long count, borrow mut words rows, borrow mut words scratch, long base) {
    long owner = -1;
    long prior = -1;
    long parent = -1;
    long depth = 0;
    long index = 0;
    while (index < count) limit MAX_PRODUCTS {
      long row = scratch[base + index] % MAX_PRODUCTS;
      if (rows[row] != owner) {
        owner = rows[row];
        prior = -1;
        parent = -1;
        depth = 0;
      }

      long start = rows[PRODUCT_SOURCE_START_ROW + row];
      if (start == prior) {
        return false;
      }

      while (-1 < parent) limit 5 {
        if (start < rows[PRODUCT_SOURCE_END_ROW + parent]) {
          break;
        }

        parent = rows[PRODUCT_PARENT_ROW + parent];
        depth -= 1;
      }

      if (rows[PRODUCT_PARENT_ROW + row] != parent) {
        return false;
      }

      if (4 < depth) {
        return false;
      }

      if (-1 < parent) {
        if (rows[PRODUCT_SOURCE_END_ROW + parent] < rows[PRODUCT_SOURCE_END_ROW + row]) {
          return false;
        }
      }

      prior = start;
      parent = row;
      depth += 1;
      index += 1;
    }

    return true;
  }

  private long stageOwner(
    long owner,
    long signature,
    long first,
    long count,
    long base,
    borrow mut words rows,
    borrow mut words callables,
    borrow mut words coordinates
  ) {
    long typeStart = callables[CALLABLE_TYPE_START_ROW + owner];
    long codeStart = callables[CALLABLE_CODE_START_ROW + owner];
    long logical = signature;
    long physical = signature;
    long instructions = 0;
    long total = 0;
    long index = first;
    while (index < count) limit MAX_PRODUCTS {
      long row = coordinates[base + index] % MAX_PRODUCTS;
      if (rows[row] != owner) {
        break;
      }

      long width = rows[PRODUCT_LOGICAL_WIDTH_ROW + row];
      long locals = rows[PRODUCT_PHYSICAL_WIDTH_ROW + row];
      long operations = rows[PRODUCT_INSTRUCTION_COUNT_ROW + row];
      long length = rows[PRODUCT_CODE_LENGTH_ROW + row];
      if (rows[PRODUCT_LOGICAL_START_ROW + row] != logical) {
        return -1;
      }

      if (fits(width, MAX_LOCALS - logical) == false) {
        return -1;
      }

      if (fits(locals, MAX_LOCALS - physical) == false) {
        return -1;
      }

      if (fits(operations, MAX_INSTRUCTIONS - instructions) == false) {
        return -1;
      }

      if (fits(length, MAX_CODE_BYTES - codeStart - total) == false) {
        return -1;
      }

      // Instructions restart at zero in each callable. Type and code
      // offsets address the whole module and include all earlier owners.
      set(coordinates, row, physical);
      set(coordinates, RESULT_LOCAL_END_ROW + row, physical + locals);
      set(coordinates, RESULT_INSTRUCTION_START_ROW + row, instructions);
      set(coordinates, RESULT_INSTRUCTION_COUNT_ROW + row, operations);
      set(coordinates, RESULT_CODE_START_ROW + row, codeStart + total);
      set(coordinates, RESULT_CODE_LENGTH_ROW + row, length);
      set(coordinates, RESULT_TYPE_START_ROW + row, typeStart + physical);

      logical += width;
      physical += locals;
      instructions += operations;
      total += length;
      index += 1;
    }

    set(callables, owner, physical);
    set(callables, CALLABLE_INSTRUCTION_COUNT_ROW + owner, instructions);
    set(callables, CALLABLE_CODE_LENGTH_ROW + owner, total);
    return index;
  }

  private CallableCoordinatePlan rejected() {
    return new CallableCoordinatePlan(0, 0, 0, 0, false);
  }

  private CallableCoordinatePlan stage(
    long owners,
    borrow mut words signatures,
    long count,
    borrow mut words rows,
    borrow mut words callables,
    borrow mut words coordinates
  ) {
    if (keys(owners, count, rows, coordinates) == false) {
      return rejected();
    }

    long base = order(count, coordinates);
    if (nested(count, rows, coordinates, base) == false) {
      return rejected();
    }

    long types = 0;
    long instructions = 0;
    long total = 0;
    long index = 0;
    long owner = 0;
    while (owner < owners) limit MAX_CALLABLES {
      long signature = signatures[owner];
      if (fits(signature, MAX_LOCALS) == false) {
        return rejected();
      }

      set(callables, CALLABLE_TYPE_START_ROW + owner, types);
      set(callables, CALLABLE_CODE_START_ROW + owner, total);
      index = stageOwner(owner, signature, index, count, base, rows, callables, coordinates);
      if (index < 0) {
        return rejected();
      }

      // An empty body still contributes its full signature to the type
      // section. Check the total here even when the owner has no products.
      types += callables[owner];
      instructions += callables[CALLABLE_INSTRUCTION_COUNT_ROW + owner];
      total += callables[CALLABLE_CODE_LENGTH_ROW + owner];
      if (MAX_LOCAL_TYPES < types) {
        return rejected();
      }

      if (MAX_INSTRUCTIONS < instructions) {
        return rejected();
      }

      owner += 1;
    }

    if (index != count) {
      return rejected();
    }

    long product = 0;
    while (product < count) limit MAX_PRODUCTS {
      long physical = rows[PRODUCT_PHYSICAL_WIDTH_ROW + product];
      set(coordinates, RESULT_LOCAL_COUNT_ROW + product, physical);
      set(coordinates, RESULT_TYPE_COUNT_ROW + product, physical);
      product += 1;
    }

    return new CallableCoordinatePlan(count, types, instructions, total, true);
  }

  private void publish(
    long count,
    long stride,
    long columns,
    borrow mut words staged,
    borrow mut words output
  ) {
    long column = 0;
    while (column < columns) limit 9 {
      long start = column * stride;
      long row = start;
      while (row < start + count) limit MAX_PRODUCTS {
        set(output, row, staged[row]);
        row += 1;
      }

      column += 1;
    }
  }

  /// Plans every product by source coordinate without depending on product storage order.
  public CallableCoordinatePlan materializeCallableCoordinateProducts(
    long callableCount,
    borrow mut words signatureLocalCounts,
    long productCount,
    borrow mut words productRows,
    borrow mut words callableRows,
    borrow mut words coordinateRows
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(signatureLocalCounts) == MAX_CALLABLES);
    assert(-1 < productCount);
    assert(productCount < MAX_PRODUCTS + 1);
    assert(bufferLength(productRows) == PRODUCT_ROWS);
    assert(bufferLength(callableRows) == CALLABLE_ROWS);
    assert(bufferLength(coordinateRows) == RESULT_ROWS);

    region staging = new region(/* bytes= */ 297472, /* allocations= */ 2);
    words callables = allocate(staging, CALLABLE_ROWS);
    words coordinates = allocate(staging, RESULT_ROWS);
    CallableCoordinatePlan plan = stage(
      callableCount,
      signatureLocalCounts,
      productCount,
      productRows,
      callables,
      coordinates
    );
    if (plan.valid) {
      publish(callableCount, MAX_CALLABLES, 5, callables, callableRows);
      publish(productCount, MAX_PRODUCTS, 9, coordinates, coordinateRows);
    }

    drop(coordinates);
    drop(callables);
    drop(staging);
    return plan;
  }
}
