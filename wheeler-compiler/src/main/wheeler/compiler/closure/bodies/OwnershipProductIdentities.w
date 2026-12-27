//! Binds canonical instruction-derived ownership events to callable bodies.

module wheeler.compiler.closure.ownership_product_identities;

import wheeler.compiler.closure.source_ownership_products;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class OwnershipProductIdentities {
  private const long EVENTS = 8192;
  private const long INSTRUCTIONS = 4096;
  private const long INPUT_BYTES = 36 + 8 + 4 * 8 * EVENTS;

  private long countEvents(long function, long eventCount, borrow mut words eventRows) {
    assert(-1 < function);
    assert(function < 64);
    assert(-1 < eventCount);
    assert(eventCount < EVENTS + 1);
    assert(bufferLength(eventRows) == 5 * EVENTS);

    long count = 0;
    long previous = -1;
    long event = 0;
    while (event < eventCount) limit EVENTS {
      long instruction = eventRows[EVENTS + event];
      long owner = eventRows[2 * EVENTS + event];
      assert((instruction < previous) == false);
      assert(
        validOwnershipEvent(
          eventRows[event],
          instruction,
          INSTRUCTIONS,
          owner,
          eventRows[3 * EVENTS + event],
          eventRows[4 * EVENTS + event]
        )
      );

      if (owner == function) {
        count += 1;
      }

      previous = instruction;
      event += 1;
    }

    return count;
  }

  /// Checks the whole event stream before publishing the selected function.
  public void publishOwnershipProductIdentity(
    long function,
    long eventCount,
    borrow mut words eventRows,
    borrow mut bytes identity
  ) {
    assert(bufferLength(identity) == 32);
    long count = countEvents(function, eventCount, eventRows);

    region product = new region(INPUT_BYTES, 1);
    bytes input = allocateBytes(product, INPUT_BYTES);
    writeAscii(input, 0, "wheeler-callable-ownership-product-1");
    long cursor = writeProductWord(count, input, 36);
    long event = 0;
    while (event < eventCount) limit EVENTS {
      if (eventRows[2 * EVENTS + event] == function) {
        cursor = writeProductWord(eventRows[event], input, cursor);
        cursor = writeProductWord(eventRows[EVENTS + event], input, cursor);
        cursor = writeProductWord(eventRows[3 * EVENTS + event], input, cursor);
        cursor = writeProductWord(eventRows[4 * EVENTS + event], input, cursor);
      }

      event += 1;
    }

    region hash = new region(1200, 3);
    hashSha256Range(input, 0, cursor, identity, hash);
    drop(hash);
    drop(input);
    drop(product);
  }
}
