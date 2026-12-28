//! Joins declared globals and callable names in private source-module emission storage.

module wheeler.compiler.closure.source_module_name_products;

import wheeler.compiler.closure.source_global_products;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.closure.source_module_strings;
import wheeler.compiler.compiler_token_limits;

classical class SourceModuleNameProducts {
  /// Places source globals after the complete private string-order workspace.
  public const long SOURCE_MODULE_GLOBAL_START = SOURCE_MODULE_STRING_ROWS;
  /// Sizes the directory workspace and complete global publication window.
  public const long SOURCE_MODULE_NAME_ROWS = SOURCE_MODULE_GLOBAL_START
    + SOURCE_GLOBAL_PUBLICATION_ROWS;
  /// The typed root uses a full name column for each state product column.
  public const long LINKED_MODULE_NAME_ROWS = SOURCE_MODULE_GLOBAL_START + LINKED_STATE_ROWS * (
    SOURCE_GLOBAL_COLUMNS + 1
  );
  private const long MAX_CALLABLES = 64;
  private const long LIBRARY_NAME_ID = 0;
  private const long LIBRARY_NAME_BYTES = 8;
  private const long QUALIFIER_BYTES = 2;

  /// Keep the member scan with the names it produced. The linker can use
  /// the same token coordinates until it releases this source window.
  public record SourceModuleNamePlan(
    long stringBytes,
    long stringCount,
    long classNameId,
    long globalCount,
    long tokenCount,
    boolean hasClaims
  ) {}

  private long copyName(
    borrow byteview input,
    long start,
    long length,
    borrow mut bytes output,
    long cursor
  ) {
    assert(-1 < start);
    assert(0 < length);
    assert(length < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(start < bufferLength(input) + 1);
    assert(length < bufferLength(input) - start + 1);
    assert(length < bufferLength(output) - cursor + 1);
    long copied = 0;
    while (copied < length) limit MAX_QUALIFIED_NAME_BYTES {
      setByte(output, cursor + copied, input[start + copied]);
      copied += 1;
    }

    return cursor + length;
  }

  private long appendCallableNames(
    borrow byteview moduleNames,
    long moduleNameStart,
    long moduleNameLength,
    long firstCallable,
    long callableCount,
    borrow byteview callableNames,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    long firstCallableName,
    borrow mut bytes strings,
    long cursor,
    borrow mut words stringStarts,
    borrow mut words stringLengths
  ) {
    long callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      long original = firstCallable + callable;
      long id = firstCallableName + callable;
      set(stringStarts, id, cursor);
      if (0 < moduleNameLength) {
        cursor = copyName(moduleNames, moduleNameStart, moduleNameLength, strings, cursor);
        writeAscii(strings, cursor, "::");
        cursor += QUALIFIER_BYTES;
      }

      cursor = copyName(
        callableNames,
        callableNameStarts[original],
        callableNameLengths[original],
        strings,
        cursor
      );
      set(stringLengths, id, cursor - stringStarts[id]);
      callable += 1;
    }

    return cursor;
  }

  private long orderSourceNames(
    long cursor,
    long firstCallableName,
    long callableCount,
    long globalCount,
    long stride,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words products
  ) {
    long firstGlobalName = firstCallableName + callableCount;
    assert(globalCount < MAX_SOURCE_MODULE_STRINGS - firstGlobalName + 1);

    long global = 0;
    while (global < globalCount) limit LINKED_STATE_ROWS {
      set(stringStarts, firstGlobalName + global, products[SOURCE_MODULE_GLOBAL_START + global]);
      set(
        stringLengths,
        firstGlobalName + global,
        products[SOURCE_MODULE_GLOBAL_START + stride + global]
      );
      global += 1;
    }

    long stringCount = materializeSourceModuleStringOrder(
      strings,
      cursor,
      firstGlobalName + globalCount,
      stringStarts,
      stringLengths,
      products
    );
    long mappedCallable = 0;
    while (mappedCallable < callableCount) limit MAX_CALLABLES {
      set(functionNameIds, mappedCallable, products[firstCallableName + mappedCallable]);
      mappedCallable += 1;
    }

    long mappedGlobal = 0;
    while (mappedGlobal < globalCount) limit LINKED_STATE_ROWS {
      set(
        products,
        SOURCE_MODULE_GLOBAL_START + SOURCE_GLOBAL_COLUMNS * stride + mappedGlobal,
        products[firstGlobalName + mappedGlobal]
      );
      mappedGlobal += 1;
    }

    return stringCount;
  }

  /// Prepares private names and globals for either callable or callable-free publication.
  /// An empty qualifier preserves bare callable names without inventing a module identity.
  /// Every output is compiler scratch. A rejected call must not publish any of these products.
  /// The caller lends an unused scanner or type column for the state fronts.
  public SourceModuleNamePlan materializeSourceModuleNames(
    long entryCallable,
    borrow utf8 source,
    borrow byteview archive,
    long classNameStart,
    long classNameLength,
    borrow byteview moduleNames,
    long moduleNameStart,
    long moduleNameLength,
    long firstCallable,
    long callableCount,
    borrow byteview callableNames,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long stride,
    borrow mut bytes strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words products
  ) {
    assert(-1 < moduleNameStart);
    assert(moduleNameStart < bufferLength(moduleNames) + 1);
    assert(-1 < moduleNameLength);
    assert(moduleNameLength < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(moduleNameLength < bufferLength(moduleNames) - moduleNameStart + 1);
    assert(-1 < firstCallable);
    assert(-1 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(-2 < entryCallable);
    assert(entryCallable < callableCount);
    assert(bufferLength(functionNameIds) == MAX_CALLABLES);
    if (stride == MAX_SOURCE_GLOBALS) {
      assert(SOURCE_MODULE_NAME_ROWS < bufferLength(products) + 1);
    } else {
      assert(LINKED_MODULE_NAME_ROWS < bufferLength(products) + 1);
    }

    SourceGlobalPlan globals = materializeSourceGlobalProducts(
      source,
      constantNames,
      constants,
      kinds,
      starts,
      lengths,
      fronts,
      stride,
      /* nameStart= */ 0,
      strings,
      SOURCE_MODULE_GLOBAL_START,
      products
    );
    assert(globals.valid);
    long cursor = globals.nameBytes;
    long classNameId = 0;
    if (entryCallable < 0) {
      writeAscii(strings, cursor, "$library");
      set(stringStarts, LIBRARY_NAME_ID, cursor);
      set(stringLengths, LIBRARY_NAME_ID, LIBRARY_NAME_BYTES);
      cursor += LIBRARY_NAME_BYTES;
      classNameId = LIBRARY_NAME_ID + 1;
    }

    long firstCallableName = classNameId + 1;
    set(stringStarts, classNameId, cursor);
    set(stringLengths, classNameId, classNameLength);
    cursor = copyName(archive, classNameStart, classNameLength, strings, cursor);
    cursor = appendCallableNames(
      moduleNames,
      moduleNameStart,
      moduleNameLength,
      firstCallable,
      callableCount,
      callableNames,
      callableNameStarts,
      callableNameLengths,
      firstCallableName,
      strings,
      cursor,
      stringStarts,
      stringLengths
    );

    long stringCount = orderSourceNames(
      cursor,
      firstCallableName,
      callableCount,
      globals.globalCount,
      stride,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      products
    );

    return new SourceModuleNamePlan(
      cursor,
      stringCount,
      products[classNameId],
      globals.globalCount,
      globals.tokenCount,
      globals.hasClaims
    );
  }
}
