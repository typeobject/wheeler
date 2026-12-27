//! Round a signed phase literal once to the binary64 wire value.

module wheeler.compiler.closure.gate_angles;

import wheeler.compiler.closure.body_frame;
import wheeler.compiler.source_scalars;

classical class GateAngles {
  private const long LIMIT = 4096;
  private const long HIDDEN = 4503599627370496;
  private const long SIGN = -9223372036854775808;

  // Binary64 midpoints are multiples of 2^-1075. Their decimal expansions
  // end by the 1075th fractional place. Any later nonzero digit can only
  // break a tie. Keep 27 whole and 90 fractional groups of twelve digits.
  private const long GROUP = 12;
  private const long POINT = 27;
  private const long END = POINT + 90;
  private const long STICKY = END;
  private const long LEFT = STICKY + 1;
  private const long RIGHT = LEFT + 1;
  private const long ARENA = (RIGHT + 1) * 8;

  private long digit(long scalar) {
    if (47 < scalar) {
      if (scalar < 58) {
        return scalar - 48;
      }
    }

    if (64 < scalar) {
      if (scalar < 71) {
        return scalar - 55;
      }
    }

    if (96 < scalar) {
      if (scalar < 103) {
        return scalar - 87;
      }
    }

    return 16;
  }

  private long power(borrow byteview archive, long first, long end, long radix) {
    if (first == end) {
      assert(radix == 10);
      return 0;
    }

    long marker = archive[first];
    if (marker < 97) {
      marker += 32;
    }

    if (radix == 10) {
      assert(marker == 101);
    } else {
      assert(marker == 112);
    }

    long token = first + 1;
    assert(token < end);
    // The source lexer joins a sign to an exponent only after e or E.
    // A sign after p or P would start a separate token in stage 0.
    long sign = 1;
    if (radix == 10) {
      if (archive[token] == 45) {
        sign = -1;
        token += 1;
      } else {
        if (archive[token] == 43) {
          token += 1;
        }
      }
    }

    // An exponent larger than four times the token limit dominates
    // every possible significand. Still check the rest of its digits.
    assert(token < end);
    long result = 0;
    while (token < end) limit LIMIT {
      long value = digit(archive[token]);
      assert(value < 10);
      if (result < 20000) {
        result = 10 * result + value;
      }

      token += 1;
    }

    return sign * result;
  }

  private void fill(
    borrow mut words groups,
    borrow byteview archive,
    long first,
    long end,
    long point,
    long radix
  ) {
    long offset = POINT * GROUP - point;
    long cursor = first;
    set(groups, LEFT, POINT - 1);
    set(groups, RIGHT, POINT);
    while (cursor < end) limit LIMIT {
      long scalar = archive[cursor];
      if (scalar != PUNCTUATION_DOT) {
        long value = digit(scalar);
        if (offset < 0) {
          assert(value == 0);
        } else {
          long index = offset / GROUP;
          if (index < END) {
            set(groups, index, radix * groups[index] + value);
            // Leading zeros must not trigger a normalization step.
            // Halving a tiny fraction would spend its subnormal range.
            if (index < groups[LEFT]) {
              if (0 < value) {
                set(groups, LEFT, index);
              }
            }

            if (groups[RIGHT] < index) {
              set(groups, RIGHT, index);
            }
          } else {
            if (0 < value) {
              set(groups, STICKY, 1);
            }
          }
        }

        offset += 1;
      }

      cursor += 1;
    }

    if (offset < END * GROUP) {
      while (offset % GROUP != 0) limit GROUP {
        long last = offset / GROUP;
        set(groups, last, groups[last] * radix);
        offset += 1;
      }
    }
  }

  private void halve(borrow mut words groups, long base) {
    long index = groups[LEFT];
    long carry = 0;
    while (index < groups[RIGHT] + 1) limit END {
      long value = groups[index] + carry * base;
      set(groups, index, value / 2);
      carry = value % 2;
      index += 1;
    }

    if (carry == 1) {
      if (index < END) {
        set(groups, index, base / 2);
        set(groups, RIGHT, index);
      } else {
        set(groups, STICKY, 1);
      }
    }

    long left = groups[LEFT];
    if (left < POINT - 1) {
      if (groups[left] == 0) {
        set(groups, LEFT, left + 1);
      }
    }
  }

  // Once the whole part fits in one bit, doubling the fraction gives
  // the next bit and leaves the exact remainder in the same window.
  private long nextBit(borrow mut words groups, long base) {
    long index = groups[RIGHT];
    long carry = 0;
    while (POINT - 1 < index) limit END {
      long value = 2 * groups[index] + carry;
      set(groups, index, value % base);
      carry = value / base;
      index -= 1;
    }

    return carry;
  }

  private long rounded(borrow mut words groups, long base, long scale) {
    long exponent = scale;
    while (POINT - 1 != groups[LEFT]) limit 1024 {
      halve(groups, base);
      exponent += 1;
      assert(exponent < 1024);
    }

    while (1 < groups[POINT - 1]) limit 48 {
      halve(groups, base);
      exponent += 1;
      assert(exponent < 1024);
    }

    long significand = groups[POINT - 1];
    // A hexadecimal exponent can leave three bits above the radix point.
    // Stop at the minimum normal exponent even if the leading bit is zero.
    while (-1022 < exponent) limit 1025 {
      if (significand != 0) {
        break;
      }

      significand = nextBit(groups, base);
      exponent -= 1;
    }

    long bit = 0;
    while (bit < 52) limit 52 {
      significand = significand * 2 + nextBit(groups, base);
      bit += 1;
    }

    // The leading bit contributes one to the biased exponent. Subnormal
    // values have no leading bit. A carry can make them normal again.
    long result = (exponent + 1022) * HIDDEN + significand;
    if (nextBit(groups, base) == 1) {
      long tail = significand % 2 + groups[STICKY];
      long index = POINT;
      while (index < groups[RIGHT] + 1) limit END {
        tail += groups[index];
        index += 1;
      }

      if (0 < tail) {
        result += 1;
      }
    }

    assert(result < 0x7ff0000000000000);
    return result;
  }

  private long magnitude(borrow byteview archive, long first, long end, borrow mut words groups) {
    long radix = 10;
    long base = 1000000000000;
    long start = first;
    if (archive[start] == 48) {
      if (start + 1 < end) {
        long prefix = archive[start + 1];
        if (prefix == 88) {
          prefix += 32;
        }

        if (prefix == 120) {
          radix = 16;
          base = 281474976710656;
          start += 2;
        }
      }
    }

    long last = archive[end - 1];
    if (last < 97) {
      last += 32;
    }

    if (last == 100) {
      end -= 1;
    }

    if (last == 102) {
      end -= 1;
    }

    long point = -1;
    long count = 0;
    long cursor = start;
    boolean zero = true;
    while (cursor < end) limit LIMIT {
      long scalar = archive[cursor];
      if (scalar == PUNCTUATION_DOT) {
        assert(point == -1);
        point = count;
      } else {
        long value = digit(scalar);
        if (value < radix) {} else {
          break;
        }

        if (value != 0) {
          zero = false;
        }

        count += 1;
      }

      cursor += 1;
    }

    assert(0 < count);
    if (point < 0) {
      point = count;
    }

    long exponent = power(archive, cursor, end, radix);
    if (zero) {
      return 0;
    }

    long scale = 0;
    if (radix == 16) {
      scale = (exponent % 4 + 4) % 4;
      exponent = (exponent - scale) / 4;
    }

    fill(groups, archive, start, cursor, point + exponent, radix);
    return rounded(groups, base, scale);
  }

  /// The scanner separates punctuation. Join adjacent numeric fragments
  /// only. A unary minus may be separate and also applies to zero.
  public long gateAngleBits(
    borrow mut words frame,
    borrow byteview archive,
    long first,
    long end
  ) {
    assert(first < end);
    long sign = 0;
    if (frame[SYMBOL + first] == PUNCTUATION_MINUS) {
      first += 1;
      assert(first < end);
      sign = SIGN;
    }

    long start = frame[POSITION + first];
    assert(digit(archive[start]) < 10);
    long cursor = start;
    while (first < end) limit LIMIT {
      assert(frame[POSITION + first] == cursor);
      cursor += frame[TOKEN_SIZE + first];
      first += 1;
    }

    assert(cursor - start < LIMIT + 1);
    region scratch = new region(/* bytes= */ ARENA, /* allocations= */ 1);
    words groups = allocate(scratch, RIGHT + 1);
    long result = magnitude(archive, start, cursor, groups);
    drop(groups);
    drop(scratch);
    return sign + result;
  }
}
