//! Binds packed aggregate layouts to package, module, and artifact identities.

module wheeler.compiler.closure.aggregate_identities;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class AggregateIdentities {
  private const long AGGREGATES = 64;
  private const long CASES = 128;
  private const long MEMBERS = 256;
  private const long IDENTITY_BYTES = 32;
  private const long DEPENDENCIES = 64;
  private const long HEADER_BYTES = 34 + 3 * IDENTITY_BYTES + 4 * 8;
  private const long ROW_BYTES = 8 * (8 * AGGREGATES + 4 * CASES + 4 * MEMBERS);
  private const long INPUT_BYTES = HEADER_BYTES + DEPENDENCIES * IDENTITY_BYTES + ROW_BYTES;
  private const long ARENA_BYTES = INPUT_BYTES + IDENTITY_BYTES;

  // Walk the member prefix exactly once. Record and sequence members have
  // no case. The variant pass below checks each field against its own arm.
  private void fields(long owner, long arm, long first, long count, borrow mut words members) {
    long row = first;
    while (row < first + count) limit MEMBERS {
      assert(members[row] == owner);
      assert(members[MEMBERS + row] == arm);
      row += 1;
    }
  }

  private void variant(
    long owner,
    long first,
    long count,
    long field,
    long size,
    borrow mut words cases,
    borrow mut words members
  ) {
    assert(0 < count);
    long end = field + size;
    long arm = first;
    while (arm < first + count) limit CASES {
      assert(cases[arm] == owner);
      assert(cases[2 * CASES + arm] == field);
      long width = cases[3 * CASES + arm];
      assert(artifactRange(field, width, end));
      fields(owner, arm, field, width, members);
      field += width;
      arm += 1;
    }

    assert(field == end);
  }

  // A range can fit its backing and still overlap a preceding descriptor.
  // Require consecutive runs in both tables, including empty records and arms.
  private void requireLayout(
    long owner,
    long aggregateCount,
    long caseCount,
    long memberCount,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    assert(bufferLength(aggregates) == 9 * AGGREGATES);
    assert(bufferLength(cases) == 4 * CASES);
    assert(bufferLength(members) == 4 * MEMBERS);
    assert(artifactRange(owner, 1, 512));
    assert(artifactRange(0, aggregateCount, AGGREGATES));
    assert(artifactRange(0, caseCount, CASES));
    assert(artifactRange(0, memberCount, MEMBERS));

    long arm = 0;
    long field = 0;
    long row = 0;
    while (row < aggregateCount) limit AGGREGATES {
      long kind = aggregates[row];
      assert(0 < kind);
      assert(kind < 5);
      assert(aggregates[AGGREGATES + row] == owner);
      assert(aggregates[4 * AGGREGATES + row] == arm);
      assert(aggregates[6 * AGGREGATES + row] == field);
      long arms = aggregates[5 * AGGREGATES + row];
      long width = aggregates[7 * AGGREGATES + row];
      assert(artifactRange(arm, arms, caseCount));
      assert(artifactRange(field, width, memberCount));

      if (kind == 4) {
        variant(row, arm, arms, field, width, cases, members);
      } else {
        assert(arms == 0);
        if (kind != 1) {
          assert(width == 1);
          long extent = aggregates[8 * AGGREGATES + row];
          if (kind == 2) {
            assert(0 < extent);
          } else {
            assert(extent == -1);
          }
        }

        fields(row, -1, field, width, members);
      }

      arm += arms;
      field += width;
      row += 1;
    }

    assert(arm == caseCount);
    assert(field == memberCount);
  }

  // All three tables use row-major order in the digest. Only the descriptor
  // table omits a column. The module identity already names the checked owner.
  private long writeRows(
    borrow mut words rows,
    long count,
    long stride,
    borrow mut bytes input,
    long cursor
  ) {
    long row = 0;
    while (row < count) limit MEMBERS {
      cursor = writeProductWord(rows[row], input, cursor);
      long cell = row + stride;
      if (stride == AGGREGATES) {
        cell += stride;
      }

      while (cell < bufferLength(rows)) limit 7 {
        cursor = writeProductWord(rows[cell], input, cursor);
        cell += stride;
      }

      row += 1;
    }

    return cursor;
  }

  private long writeHeader(
    borrow byteview packageIdentity,
    borrow byteview moduleIdentity,
    borrow byteview digest,
    long count,
    borrow byteview dependencies,
    borrow mut bytes input
  ) {
    writeAscii(input, 0, "wheeler-aggregate-module-product-1");
    long cursor = writeProductIdentities(packageIdentity, 0, 1, input, 34);
    cursor = writeProductIdentities(moduleIdentity, 0, 1, input, cursor);
    cursor = writeProductIdentities(digest, 0, 1, input, cursor);
    cursor = writeProductWord(count, input, cursor);
    return writeProductIdentities(dependencies, 0, count, input, cursor);
  }

  /// Publishes one stable identity after every packed layout row validates.
  public void publishAggregateModuleIdentity(
    borrow byteview artifact,
    long artifactLength,
    borrow byteview packageIdentity,
    borrow byteview moduleIdentity,
    long dependencyCount,
    borrow byteview dependencyIdentities,
    long owner,
    long aggregateCount,
    long caseCount,
    long memberCount,
    borrow mut words aggregateRows,
    borrow mut words caseRows,
    borrow mut words memberRows,
    borrow mut bytes identity
  ) {
    assert(0 < artifactLength);
    assert(artifactLength < bufferLength(artifact) + 1);
    assert(bufferLength(packageIdentity) == IDENTITY_BYTES);
    assert(bufferLength(moduleIdentity) == IDENTITY_BYTES);
    assert(artifactRange(0, dependencyCount, DEPENDENCIES));
    assert(bufferLength(dependencyIdentities) == DEPENDENCIES * IDENTITY_BYTES);
    assert(bufferLength(identity) == IDENTITY_BYTES);
    requireLayout(
      owner,
      aggregateCount,
      caseCount,
      memberCount,
      aggregateRows,
      caseRows,
      memberRows
    );

    region arena = new region(ARENA_BYTES, 2);
    bytes input = allocateBytes(arena, INPUT_BYTES);
    bytes digest = allocateBytes(arena, IDENTITY_BYTES);
    region hash = new region(1200, 3);
    hashSha256Range(artifact, 0, artifactLength, digest, hash);

    long cursor = writeHeader(
      packageIdentity,
      moduleIdentity,
      digest,
      dependencyCount,
      dependencyIdentities,
      input
    );
    drop(digest);

    cursor = writeProductWord(aggregateCount, input, cursor);
    cursor = writeProductWord(caseCount, input, cursor);
    cursor = writeProductWord(memberCount, input, cursor);
    cursor = writeRows(aggregateRows, aggregateCount, AGGREGATES, input, cursor);
    cursor = writeRows(caseRows, caseCount, CASES, input, cursor);
    cursor = writeRows(memberRows, memberCount, MEMBERS, input, cursor);
    hashSha256Range(input, 0, cursor, identity, hash);
    drop(hash);
    drop(input);
    drop(arena);
  }
}
