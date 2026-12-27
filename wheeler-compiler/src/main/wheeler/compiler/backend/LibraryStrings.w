//! Orders class, function, proof and global names for the canonical string table.

module wheeler.compiler.library_strings;

import wheeler.compiler.encoding;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_owners;
import wheeler.compiler.ir;

classical class LibraryStrings {
  private const long CLASS_NAME = 0;
  private const long FIRST_HELPER = 1;
  private const long MAX_HELPERS = MAX_SCALAR_HELPERS;
  private const long MAX_STRING_COUNT = MAX_HELPERS + 4;
  private const long SOURCE_NAME = 0;
  private const long MAIN_NAME = 1;
  private const long LIBRARY_NAME = 2;

  /// Maps each declaration to its position in the sorted string table.
  public record LibraryStringPlan(
    long nameIndex,
    long globalIndex,
    long[23] helperIndices,
    long entryIndex,
    long proofIndex,
    long stringCount,
    long encodedLength,
    long valid
  ) {}

  // Keep the two source ranges together so comparing or writing a long name
  // only needs one lookup of the helper and its declaring module.
  private record LibraryName(SourceRange owner, SourceRange name, long kind, long length) {}

  private long entryCandidate(MinimalProgram program) {
    return program.helperCount + 1;
  }

  private long proofCandidate(MinimalProgram program) {
    return program.helperCount + 2;
  }

  private long globalCandidate(MinimalProgram program) {
    return program.helperCount + 2 + program.proofCount;
  }

  private LibraryName candidateName(
    MinimalProgram program,
    SourceRange rootModule,
    HelperOwners owners,
    long candidate
  ) {
    SourceRange absent = new SourceRange(0, 0);
    if (candidate == CLASS_NAME) {
      return new LibraryName(absent, program.name, SOURCE_NAME, program.name.length);
    }

    if (candidate == globalCandidate(program)) {
      return new LibraryName(absent, program.global, SOURCE_NAME, program.global.length);
    }

    if (candidate == entryCandidate(program)) {
      if (program.library) {
        return new LibraryName(absent, absent, LIBRARY_NAME, 8);
      }

      // Only a module header adds the two separator bytes. A class
      // compiled on its own has the same entry name at every arity.
      long entryLength = 4;
      if (0 < rootModule.length) {
        entryLength += rootModule.length + 2;
      }

      return new LibraryName(rootModule, absent, MAIN_NAME, entryLength);
    }

    // Root proofs keep their source spelling. An imported proof follows
    // the owner of its subject, the first helper in this source profile.
    SourceRange name = program.proofName;
    SourceRange owner = absent;
    if (candidate == proofCandidate(program)) {
      owner = importedHelperModule(owners, 0);
    } else {
      long helper = candidate - FIRST_HELPER;
      name = helperAt(program, helper).name;
      owner = importedHelperModule(owners, helper);
      if (owner.length == 0) {
        owner = rootModule;
      }
    }

    long length = name.length;
    if (0 < owner.length) {
      length += owner.length + 2;
    }

    return new LibraryName(owner, name, SOURCE_NAME, length);
  }

  private long nameScalar(borrow utf8 source, LibraryName value, long index) {
    if (index < value.owner.length) {
      return utf8Scalar(source, value.owner.start + index);
    }

    long suffix = index - value.owner.length;
    if (0 < value.owner.length) {
      if (suffix < 2) {
        return 58;
      }

      suffix -= 2;
    }

    if (value.kind == MAIN_NAME) {
      long[4] mainName = new long[4](109, 97, 105, 110);
      return mainName[suffix];
    }

    if (value.kind == LIBRARY_NAME) {
      long[8] libraryName = new long[8](36, 108, 105, 98, 114, 97, 114, 121);
      return libraryName[suffix];
    }

    return utf8Scalar(source, value.name.start + suffix);
  }

  private long compareNames(borrow utf8 source, LibraryName left, LibraryName right) {
    long limit = left.length;
    if (right.length < limit) {
      limit = right.length;
    }

    // Most pairs share the same module range. Skip those identical bytes
    // and compare the suffixes, including any separator, in wire order.
    long index = 0;
    if (left.owner.start == right.owner.start) {
      if (left.owner.length == right.owner.length) {
        index = left.owner.length;
      }
    }

    while (index < limit) limit 1024 {
      long difference = nameScalar(source, left, index) - nameScalar(source, right, index);
      if (difference == 0) {} else {
        return difference;
      }

      index += 1;
    }

    return left.length - right.length;
  }

  private long rankNames(
    borrow utf8 source,
    MinimalProgram program,
    SourceRange rootModule,
    HelperOwners owners,
    long count,
    borrow mut words ranks
  ) {
    // Each pair contributes one smaller name to the larger name's rank.
    // With distinct names the final ranks form a permutation of 0..count-1.
    long length = 4 + count * 4;
    long left = 0;
    while (left < count) limit MAX_STRING_COUNT {
      LibraryName first = candidateName(program, rootModule, owners, left);
      length += first.length;

      long right = left + 1;
      while (right < count) limit MAX_STRING_COUNT {
        LibraryName second = candidateName(program, rootModule, owners, right);
        long order = compareNames(source, first, second);
        if (order == 0) {
          return -1;
        }

        long larger = left;
        if (order < 0) {
          larger = right;
        }

        set(ranks, larger, ranks[larger] + 1);
        right += 1;
      }

      left += 1;
    }

    return length;
  }

  private long[23] helperRanks(borrow mut words ranks) {
    return new long[23](
      ranks[1],
      ranks[2],
      ranks[3],
      ranks[4],
      ranks[5],
      ranks[6],
      ranks[7],
      ranks[8],
      ranks[9],
      ranks[10],
      ranks[11],
      ranks[12],
      ranks[13],
      ranks[14],
      ranks[15],
      ranks[16],
      ranks[17],
      ranks[18],
      ranks[19],
      ranks[20],
      ranks[21],
      ranks[22],
      ranks[23]
    );
  }

  private boolean validCounts(MinimalProgram program, HelperOwners owners) {
    if (program.globalCount < 0) {
      return false;
    }

    if (1 < program.globalCount) {
      return false;
    }

    if (program.proofCount < 0) {
      return false;
    }

    if (1 < program.proofCount) {
      return false;
    }

    if (program.helperCount < program.proofCount) {
      return false;
    }

    if (MAX_HELPERS < program.helperCount) {
      return false;
    }

    return importedHelperCount(owners) < program.helperCount + 1;
  }

  /// Measures the string section and assigns each name its canonical index.
  public LibraryStringPlan planLibraryStrings(
    borrow utf8 source,
    MinimalProgram program,
    SourceRange rootModule,
    HelperOwners owners
  ) {
    region arena = new region(/* bytes= */ 216, /* allocations= */ 1);
    words ranks = allocate(arena, MAX_STRING_COUNT);
    long count = 0;
    long length = -1;
    if (validCounts(program, owners)) {
      count = program.helperCount + 2 + program.proofCount + program.globalCount;
      length = rankNames(source, program, rootModule, owners, count, ranks);
    }

    if (length < 0) {
      long index = 0;
      while (index < count) limit MAX_STRING_COUNT {
        set(ranks, index, 0);
        index += 1;
      }

      LibraryStringPlan rejected = new LibraryStringPlan(
        0,
        0,
        helperRanks(ranks),
        0,
        0,
        0,
        0,
        0
      );
      drop(ranks);
      drop(arena);
      return rejected;
    }

    long entry = ranks[entryCandidate(program)];
    long proof = 0;
    if (program.proofCount == 1) {
      proof = ranks[proofCandidate(program)];
    }

    long global = 0;
    if (program.globalCount == 1) {
      global = ranks[globalCandidate(program)];
    }

    // Entry, proof and global immediately follow the active helpers. Clear
    // their ranks before copying the full fixed-width helper column.
    long tail = entryCandidate(program);
    while (tail < count) limit 3 {
      set(ranks, tail, 0);
      tail += 1;
    }

    LibraryStringPlan result = new LibraryStringPlan(
      ranks[CLASS_NAME],
      global,
      helperRanks(ranks),
      entry,
      proof,
      count,
      length,
      1
    );
    drop(ranks);
    drop(arena);
    return result;
  }

  private long candidateForIndex(
    MinimalProgram program,
    LibraryStringPlan plan,
    long stringIndex
  ) {
    if (stringIndex == plan.nameIndex) {
      return CLASS_NAME;
    }

    if (program.globalCount == 1) {
      if (stringIndex == plan.globalIndex) {
        return globalCandidate(program);
      }
    }

    long helper = 0;
    while (helper < program.helperCount) limit MAX_HELPERS {
      if (stringIndex == plan.helperIndices[helper]) {
        return helper + FIRST_HELPER;
      }

      helper += 1;
    }

    if (program.proofCount == 1) {
      if (stringIndex == plan.proofIndex) {
        return proofCandidate(program);
      }
    }

    return entryCandidate(program);
  }

  /// Writes each name in rank order with the same spelling used for comparison.
  public long writeLibraryStrings(
    borrow mut bytes output,
    long cursor,
    borrow utf8 source,
    MinimalProgram program,
    SourceRange rootModule,
    HelperOwners owners,
    LibraryStringPlan plan
  ) {
    cursor = writeUnsignedLittleEndian(output, cursor, plan.stringCount, 4);
    long stringIndex = 0;
    while (stringIndex < plan.stringCount) limit MAX_STRING_COUNT {
      long candidate = candidateForIndex(program, plan, stringIndex);
      LibraryName name = candidateName(program, rootModule, owners, candidate);
      cursor = writeUnsignedLittleEndian(output, cursor, name.length, 4);

      long scalar = 0;
      while (scalar < name.length) limit 1024 {
        setByte(output, cursor, nameScalar(source, name, scalar));
        cursor += 1;
        scalar += 1;
      }

      stringIndex += 1;
    }

    return cursor;
  }
}
