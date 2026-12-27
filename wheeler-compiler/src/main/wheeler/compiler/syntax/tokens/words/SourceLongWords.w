//! Classifies long source words through exact length-bearing ASCII lanes.

module wheeler.compiler.source_long_words;

import wheeler.compiler.keyword_tokens;

classical class SourceLongWords {
  private boolean sameWordLanes(long head, long tail, long expectedHead, long expectedTail) {
    boolean sameHead = head == expectedHead;
    if (sameHead == false) {
      return false;
    }

    return tail == expectedTail;
  }

  /// Classifies the exact two-lane spellings longer than eight ASCII bytes.
  public long sourceLongWordCode(long head, long tail) {
    if (tail < 128) {
      return 0;
    }

    if (sameWordLanes(head, tail, 139553654921263587, 29929)) {
      return TOKEN_WRITE_ASCII;
    }

    long allocateBytesHead = 127142469400296037;
    long allocateBytesTail = 52332147443;
    boolean allocateBytesWord = sameWordLanes(head, tail, allocateBytesHead, allocateBytesTail);
    if (allocateBytesWord == true) {
      return TOKEN_ALLOCATE_BYTES;
    }

    if (sameWordLanes(head, tail, allocateBytesHead, 3371248)) {
      return TOKEN_ALLOCATE_MAP;
    }

    if (sameWordLanes(head, tail, 138436431891166825, 228)) {
      return TOKEN_UTF8_VALID;
    }

    if (sameWordLanes(head, tail, 138436431851551470, 244)) {
      return TOKEN_UTF8_COUNT;
    }

    long bufferLengthHead = 127744793202435685;
    long bufferLengthTail = 500824680;
    boolean bufferLengthWord = sameWordLanes(head, tail, bufferLengthHead, bufferLengthTail);
    if (bufferLengthWord == true) {
      return TOKEN_BUFFER_LENGTH;
    }

    long classicalHead = 128267992457441761;
    long classicalTail = 236;
    boolean classicalWord = sameWordLanes(head, tail, classicalHead, classicalTail);
    if (classicalWord == true) {
      return TOKEN_CLASSICAL;
    }

    long equivalentHead = 129416567113414245;
    long equivalentTail = 30580;
    boolean equivalentWord = sameWordLanes(head, tail, equivalentHead, equivalentTail);
    if (equivalentWord == true) {
      return TOKEN_EQUIVALENT;
    }

    long freezeUtf8Head = 129983364292242164;
    long freezeUtf8Tail = 29496;
    boolean freezeUtf8Word = sameWordLanes(head, tail, freezeUtf8Head, freezeUtf8Tail);
    if (freezeUtf8Word == true) {
      return TOKEN_FREEZE_UTF8;
    }

    long protectedHead = 135613211406301797;
    long protectedTail = 228;
    boolean protectedWord = sameWordLanes(head, tail, protectedHead, protectedTail);
    if (protectedWord == true) {
      return TOKEN_PROTECTED;
    }

    long rotateRight32Head = 136726083903514985;
    long rotateRight32Tail = 62228601266;
    boolean rotateRight32Word = sameWordLanes(head, tail, rotateRight32Head, rotateRight32Tail);
    if (rotateRight32Word == true) {
      return TOKEN_ROTATE_RIGHT_32;
    }

    long setOutputLengthHead = 137245048562333813;
    long setOutputLengthTail = 1075762033195624;
    boolean outputWord = sameWordLanes(head, tail, setOutputLengthHead, setOutputLengthTail);
    if (outputWord == true) {
      return TOKEN_SET_OUTPUT_LENGTH;
    }

    long undefinedHead = 138409987005904741;
    long undefinedTail = 228;
    boolean undefinedWord = sameWordLanes(head, tail, undefinedHead, undefinedTail);
    if (undefinedWord == true) {
      return TOKEN_UNDEFINED;
    }

    long utf8ScalarHead = 138436431884906732;
    long utf8ScalarTail = 28914;
    boolean utf8ScalarWord = sameWordLanes(head, tail, utf8ScalarHead, utf8ScalarTail);
    if (utf8ScalarWord == true) {
      return TOKEN_UTF8_SCALAR;
    }

    long utf8WidthHead = 138436431893394036;
    long utf8WidthTail = 232;
    boolean utf8WidthWord = sameWordLanes(head, tail, utf8WidthHead, utf8WidthTail);
    if (utf8WidthWord == true) {
      return TOKEN_UTF8_WIDTH;
    }

    return 0;
  }
}
