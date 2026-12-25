//! Checks the root class before handing its selected cases to the test runner.

module wheeler.runtime.testing.runners.test_source_tests;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.runtime.testing.runners.test_discovered_descriptors;
import wheeler.runtime.testing.runners.test_source_metadata;
import wheeler.runtime.testing.runners.test_source_plan;
import wheeler.runtime.testing.runners.test_source_type_bindings;
import wheeler.runtime.testing.test_limits;

classical class TestSourceTests {
  private const long MAX_CASES = MAX_TEST_CASES;
  private const long MAX_TAGS = 64;

  // The scanner and the callable index each need one row per token. The
  // remaining columns hold the module range, tag matches, and pending cases.
  private const long TOKEN_WORDS = 4 * MAX_COMPILER_TOKENS;
  private const long CASE_WORDS = 2 + 4 * MAX_TAGS + 5 * MAX_CASES;
  private const long DISCOVERY_BYTES = MAX_TEST_SOURCE_BYTES + MAX_CASES * 255 + (
    TOKEN_WORDS + CASE_WORDS
  ) * 8;

  /// A valid class with no tests may still have an entry. The runner needs
  /// to distinguish that case from a class it could not parse.
  public record SourceTestDiscovery(long count, boolean matched, boolean admitted) {}

  private record SourceTestRows(long count, boolean supported, long nextToken) {}

  private record SelectedCases(long count, long kind, long stepLimit, boolean valid) {}

  // The source bytes and the descriptor request stay fixed as we walk the
  // class. Only the number of cases and the scratch tables change.
  private record DiscoveryRequest(
    long planStart,
    long planLength,
    long rootOrdinal,
    long descriptorStart,
    long caseCount,
    long selectionStart,
    long selectionCount,
    boolean constructDescriptors,
    boolean qualifyModule,
    boolean allowSelectedTagAbsence,
    long rootModuleStart,
    long rootModuleLength
  ) {}

  private long readUnsigned32LittleEndian(borrow byteview input, long offset) {
    return input[offset] + input[offset + 1] * 256 + input[offset + 2] * 65536 + input[offset + 3]
      * 16777216;
  }

  private boolean discoveredNameMatches(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long nameToken,
    borrow byteview descriptor,
    long descriptorStart,
    long descriptorLength,
    borrow byteview targetName,
    long caseIndex
  ) {
    long targetLength = bufferLength(targetName);
    long nameLength = tokenLengths[nameToken];
    long suffixLength = 0;
    if (-1 < caseIndex) {
      suffixLength = 3;
      if (9 < caseIndex) {
        suffixLength = 4;
      }

      if (99 < caseIndex) {
        suffixLength = 5;
      }
    }

    if (descriptorLength != targetLength + nameLength + suffixLength + 2) {
      return false;
    }

    long offset = 0;
    while (offset < targetLength) limit 255 {
      if (descriptor[descriptorStart + offset] != targetName[offset]) {
        return false;
      }

      offset += 1;
    }

    if (descriptor[descriptorStart + targetLength] != 58) {
      return false;
    }

    if (descriptor[descriptorStart + targetLength + 1] != 58) {
      return false;
    }

    long nameStart = tokenStarts[nameToken];
    offset = 0;
    while (offset < nameLength) limit 255 {
      if (
        descriptor[descriptorStart + targetLength + 2 + offset] != utf8Scalar(
          source,
          nameStart + offset
        )
      ) {
        return false;
      }

      offset += 1;
    }

    if (-1 < caseIndex) {
      long suffixStart = descriptorStart + targetLength + 2 + nameLength;
      if (descriptor[suffixStart] != 91) {
        return false;
      }

      if (caseIndex < 10) {
        if (descriptor[suffixStart + 1] != 48 + caseIndex) {
          return false;
        }
      } else {
        if (caseIndex < 100) {
          if (descriptor[suffixStart + 1] != 48 + caseIndex / 10) {
            return false;
          }

          if (descriptor[suffixStart + 2] != 48 + caseIndex % 10) {
            return false;
          }
        } else {
          if (descriptor[suffixStart + 1] != 48 + caseIndex / 100) {
            return false;
          }

          if (descriptor[suffixStart + 2] != 48 + caseIndex / 10 % 10) {
            return false;
          }

          if (descriptor[suffixStart + 3] != 48 + caseIndex % 10) {
            return false;
          }
        }
      }

      if (descriptor[descriptorStart + descriptorLength - 1] != 93) {
        return false;
      }
    }

    return true;
  }

  private long matchingDescriptor(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long nameToken,
    borrow byteview descriptors,
    long descriptorStart,
    long caseCount,
    borrow byteview targetName,
    long caseIndex
  ) {
    long cursor = descriptorStart;
    long selected = -1;
    long testcase = 0;
    while (testcase < caseCount) limit MAX_CASES {
      long nameLength = descriptors[cursor];
      long nameStart = cursor + 1;
      if (
        discoveredNameMatches(
          source,
          tokenStarts,
          tokenLengths,
          nameToken,
          descriptors,
          nameStart,
          nameLength,
          targetName,
          caseIndex
        )
      ) {
        assert(selected < 0);
        selected = testcase;
      }

      long artifactLengthOffset = nameStart + nameLength;
      long artifactLength = readUnsigned32LittleEndian(descriptors, artifactLengthOffset);
      cursor = artifactLengthOffset + 4 + artifactLength;
      testcase += 1;
    }

    return selected;
  }

  // The member parser checked the parameter and the parentheses around
  // cases. Only the literals between those parentheses belong to the runner.
  private SourceTestRows parameterRows(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long tokenCount,
    long firstValue,
    boolean longRows,
    borrow mut words rowValues
  ) {
    long cursor = firstValue;
    long rowCount = 0;
    while (rowCount < MAX_CASES) limit MAX_CASES {
      if (tokenCount < cursor + 1) {
        return new SourceTestRows(rowCount, false, 0);
      }

      long value = 0;
      if (longRows) {
        long width = signedNumberWidth(source, tokenKinds, tokenStarts, cursor);
        if (width < 1) {
          return new SourceTestRows(rowCount, false, 0);
        }

        if (signedNumberValid(source, tokenStarts, tokenLengths, cursor) == false) {
          return new SourceTestRows(rowCount, false, 0);
        }

        value = parsedSignedNumber(source, tokenStarts, tokenLengths, cursor);
        cursor += width;
      } else {
        long valueWordCode = sourceTokenCode(source, tokenStarts, tokenLengths, cursor);
        if (valueWordCode == TOKEN_TRUE) {
          value = 1;
        } else {
          if (valueWordCode != TOKEN_FALSE) {
            return new SourceTestRows(rowCount, false, 0);
          }
        }

        cursor += 1;
      }

      long prior = 0;
      while (prior < rowCount) limit MAX_CASES {
        if (rowValues[prior] == value) {
          return new SourceTestRows(rowCount, false, 0);
        }

        prior += 1;
      }

      set(rowValues, rowCount, value);
      rowCount += 1;

      if (tokenCount < cursor + 1) {
        return new SourceTestRows(rowCount, false, 0);
      }

      if (
        punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_PAREN)
      ) {
        return new SourceTestRows(rowCount, true, cursor + 1);
      }

      if (punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_COMMA)) {
        cursor += 1;
      } else {
        return new SourceTestRows(rowCount, false, 0);
      }
    }

    return new SourceTestRows(rowCount, false, 0);
  }

  private boolean uniqueCallableName(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words names,
    long count,
    long nameToken
  ) {
    long prior = 0;
    while (prior < count) limit MAX_COMPILER_TOKENS {
      if (sameTokenText(source, tokenStarts, tokenLengths, names[prior], nameToken)) {
        return false;
      }

      prior += 1;
    }

    return true;
  }

  // A parameterless test contributes one case with no row suffix. All
  // tests share the same tag filter, step limits, and descriptor checks.
  private SelectedCases selectCases(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long tokenCount,
    SourceMemberFront member,
    borrow byteview input,
    DiscoveryRequest request,
    borrow mut words rowValues,
    borrow mut words knownTags,
    borrow mut words declarationMatches,
    borrow mut words metadataTagStarts,
    borrow mut words metadataTagEnds
  ) {
    long caseKind = 1;
    SourceTestRows rows = new SourceTestRows(1, true, member.parameterClose + 1);
    if (member.parameterClose != member.nameToken + 2) {
      if (member.parameterClose != member.nameToken + 4) {
        return new SelectedCases(0, 0, 0, false);
      }

      long cases = member.parameterClose + 1;
      if (sourceTokenCode(source, tokenStarts, tokenLengths, cases) != TOKEN_CASES) {
        return new SelectedCases(0, 0, 0, false);
      }

      caseKind = 2;
      if (
        sourceTokenCode(source, tokenStarts, tokenLengths, member.nameToken + 2) == TOKEN_BOOLEAN
      ) {
        caseKind = 3;
      }

      rows = parameterRows(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        member.bodyOpen,
        cases + 2,
        caseKind == 2,
        rowValues
      );
      if (rows.supported == false) {
        return new SelectedCases(0, 0, 0, false);
      }
    }

    SourceTestMetadata metadata = validatedTestMetadata(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      tokenCount,
      rows.nextToken,
      input,
      request.selectionStart,
      request.selectionCount,
      knownTags,
      declarationMatches,
      metadataTagStarts,
      metadataTagEnds
    );
    if (metadata.selected == false) {
      return new SelectedCases(0, caseKind, 0, metadata.supported);
    }

    return new SelectedCases(rows.count, caseKind, metadata.stepLimit, metadata.supported);
  }

  /// Check every class member, including those the tag filter will skip.
  /// Keep the descriptors private until the last declaration matches.
  public SourceTestDiscovery discoverRootTests(
    borrow byteview input,
    long planStart,
    long planLength,
    long rootOrdinal,
    long descriptorStart,
    long caseCount,
    borrow byteview targetName,
    long selectionStart,
    long selectionCount,
    boolean constructDescriptors,
    boolean qualifyModule,
    boolean allowSelectedTagAbsence,
    long rootModuleStart,
    long rootModuleLength,
    borrow mut bytes callerNames,
    borrow mut words callerNameLengths,
    borrow mut words callerKinds,
    borrow mut words callerValues,
    borrow mut words callerStepLimits
  ) {
    assert(bufferLength(callerNames) == MAX_CASES * 255);
    assert(bufferLength(callerNameLengths) == MAX_CASES);
    assert(bufferLength(callerKinds) == MAX_CASES);
    assert(bufferLength(callerValues) == MAX_CASES);
    assert(bufferLength(callerStepLimits) == MAX_CASES);

    long sourceLength = validatedSourceLength(input, planStart, planLength, rootOrdinal);
    region arena = new region(/* bytes= */ DISCOVERY_BYTES, /* allocations= */ 16);
    bytes sourceBytes = allocateBytes(arena, sourceLength);
    copyValidatedSource(input, planStart, planLength, rootOrdinal, sourceBytes);
    utf8 source = freezeUtf8(sourceBytes);

    words tokenKinds = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(arena, MAX_COMPILER_TOKENS);
    words callableNames = allocate(arena, MAX_COMPILER_TOKENS);
    words moduleRange = allocate(arena, 2);

    words rowValues = allocate(arena, MAX_CASES);
    words knownTags = allocate(arena, MAX_TAGS);
    words declarationMatches = allocate(arena, MAX_TAGS);
    words metadataTagStarts = allocate(arena, MAX_TAGS);
    words metadataTagEnds = allocate(arena, MAX_TAGS);

    bytes constructedNames = allocateBytes(arena, MAX_CASES * 255);
    words constructedNameLengths = allocate(arena, MAX_CASES);
    words caseKinds = allocate(arena, MAX_CASES);
    words caseValues = allocate(arena, MAX_CASES);
    words caseStepLimits = allocate(arena, MAX_CASES);

    DiscoveryRequest request = new DiscoveryRequest(
      planStart,
      planLength,
      rootOrdinal,
      descriptorStart,
      caseCount,
      selectionStart,
      selectionCount,
      constructDescriptors,
      qualifyModule,
      allowSelectedTagAbsence,
      rootModuleStart,
      rootModuleLength
    );

    long tokenCount = scanSemanticTokens(source, tokenKinds, tokenStarts, tokenLengths);
    long body = checkedBody(
      input,
      request,
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      moduleRange,
      tokenCount
    );

    SourceTestDiscovery result = discoverMembers(
      input,
      targetName,
      request,
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      rowValues,
      knownTags,
      declarationMatches,
      metadataTagStarts,
      metadataTagEnds,
      tokenCount,
      body,
      callableNames,
      constructedNames,
      constructedNameLengths,
      caseKinds,
      caseValues,
      caseStepLimits
    );

    if (result.matched) {
      publishCases(
        result.count,
        constructDescriptors,
        constructedNames,
        constructedNameLengths,
        caseKinds,
        caseValues,
        caseStepLimits,
        callerNames,
        callerNameLengths,
        callerKinds,
        callerValues,
        callerStepLimits
      );
    }

    drop(caseStepLimits);
    drop(caseValues);
    drop(caseKinds);
    drop(constructedNameLengths);
    drop(constructedNames);

    drop(metadataTagEnds);
    drop(metadataTagStarts);
    drop(declarationMatches);
    drop(knownTags);
    drop(rowValues);

    drop(moduleRange);
    drop(callableNames);
    drop(tokenLengths);
    drop(tokenStarts);
    drop(tokenKinds);
    drop(source);
    drop(arena);
    return result;
  }

  private long checkedBody(
    borrow byteview input,
    DiscoveryRequest request,
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words moduleRange,
    long tokenCount
  ) {
    assert(0 < tokenCount);
    long body = moduleBodyStart(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      moduleRange,
      tokenCount
    );
    assert(-1 < body);
    assert(classPrefixValid(source, tokenKinds, tokenStarts, tokenLengths, body, tokenCount));

    boolean valid = validRootMemberTypes(
      input,
      request.planStart,
      request.planLength,
      request.rootOrdinal,
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      tokenCount,
      body
    );
    if (valid == false) {
      return -1;
    }

    return body;
  }

  private SourceTestDiscovery discoverMembers(
    borrow byteview input,
    borrow byteview targetName,
    DiscoveryRequest request,
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words rowValues,
    borrow mut words knownTags,
    borrow mut words declarationMatches,
    borrow mut words metadataTagStarts,
    borrow mut words metadataTagEnds,
    long tokenCount,
    long body,
    borrow mut words callableNames,
    borrow mut bytes constructedNames,
    borrow mut words constructedNameLengths,
    borrow mut words caseKinds,
    borrow mut words caseValues,
    borrow mut words caseStepLimits
  ) {
    if (body < 0) {
      return new SourceTestDiscovery(0, false, false);
    }

    // checkedBody walked through the final class brace. Each member now
    // takes us straight to the next declaration or to that last token.
    long discovered = 0;
    long matchedDeclarations = 0;
    boolean supported = true;
    long callableCount = 0;
    long token = body + 4;
    while (token < tokenCount - 1) limit MAX_COMPILER_TOKENS {
      SourceMemberFront member = sourceMemberFront(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        tokenCount,
        token
      );
      if (member.valid == false) {
        supported = false;
        break;
      }

      if (member.kind == 0) {
        if (
          uniqueCallableName(
            source,
            tokenStarts,
            tokenLengths,
            callableNames,
            callableCount,
            member.nameToken
          ) == false
        ) {
          supported = false;
          break;
        }

        set(callableNames, callableCount, member.nameToken);
        callableCount += 1;
      }

      token = member.nextToken;
      if (member.effects != MEMBER_TEST) {
        continue;
      }

      SelectedCases rows = selectCases(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        tokenCount,
        member,
        input,
        request,
        rowValues,
        knownTags,
        declarationMatches,
        metadataTagStarts,
        metadataTagEnds
      );
      if (rows.valid == false) {
        supported = false;
        break;
      }

      if (MAX_CASES - discovered < rows.count) {
        supported = false;
        break;
      }

      matchedDeclarations += bindCases(
        source,
        tokenStarts,
        tokenLengths,
        member.nameToken,
        targetName,
        input,
        request,
        rows,
        rowValues,
        discovered,
        constructedNames,
        constructedNameLengths,
        caseKinds,
        caseValues,
        caseStepLimits
      );
      discovered += rows.count;
    }

    if (request.allowSelectedTagAbsence == false) {
      long selectedTag = 0;
      while (selectedTag < request.selectionCount) limit MAX_CASES {
        if (knownTags[selectedTag] == 0) {
          supported = false;
        }

        selectedTag += 1;
      }
    }

    boolean matched = supported;
    if (request.constructDescriptors == false) {
      if (discovered != request.caseCount) {
        matched = false;
      }
    }

    if (matchedDeclarations != discovered) {
      matched = false;
    }

    return new SourceTestDiscovery(discovered, matched, supported);
  }

  // New descriptors follow declaration order. When the caller already has
  // descriptors, use the name and row suffix to find each destination.
  private long bindCases(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long nameToken,
    borrow byteview targetName,
    borrow byteview input,
    DiscoveryRequest request,
    SelectedCases rows,
    borrow mut words rowValues,
    long first,
    borrow mut bytes constructedNames,
    borrow mut words constructedNameLengths,
    borrow mut words caseKinds,
    borrow mut words caseValues,
    borrow mut words caseStepLimits
  ) {
    long matched = 0;
    long row = 0;
    while (row < rows.count) limit MAX_CASES {
      long suffix = -1;
      long value = 0;
      if (1 < rows.kind) {
        suffix = row;
        value = rowValues[row];
      }

      long destination = first + row;
      if (request.constructDescriptors) {
        writeDiscoveredCaseName(
          source,
          tokenStarts,
          tokenLengths,
          nameToken,
          targetName,
          input,
          request.rootModuleStart,
          request.rootModuleLength,
          request.qualifyModule,
          suffix,
          destination,
          constructedNames,
          constructedNameLengths
        );
      } else {
        destination = matchingDescriptor(
          source,
          tokenStarts,
          tokenLengths,
          nameToken,
          input,
          request.descriptorStart,
          request.caseCount,
          targetName,
          suffix
        );
      }

      if (-1 < destination) {
        set(caseKinds, destination, rows.kind);
        set(caseValues, destination, value);
        set(caseStepLimits, destination, rows.stepLimit);
        matched += 1;
      }

      row += 1;
    }

    return matched;
  }

  // A match means every selected row has a destination. Copy just those
  // rows so unused space and names from the caller survive unchanged.
  private void publishCases(
    long count,
    boolean constructDescriptors,
    borrow byteview names,
    borrow mut words nameLengths,
    borrow mut words kinds,
    borrow mut words values,
    borrow mut words stepLimits,
    borrow mut bytes callerNames,
    borrow mut words callerNameLengths,
    borrow mut words callerKinds,
    borrow mut words callerValues,
    borrow mut words callerStepLimits
  ) {
    long row = 0;
    while (row < count) limit MAX_CASES {
      set(callerKinds, row, kinds[row]);
      set(callerValues, row, values[row]);
      set(callerStepLimits, row, stepLimits[row]);

      if (constructDescriptors) {
        long length = nameLengths[row];
        long nameByte = 0;
        while (nameByte < length) limit 255 {
          long offset = row * 255 + nameByte;
          setByte(callerNames, offset, names[offset]);
          nameByte += 1;
        }

        set(callerNameLengths, row, length);
      }

      row += 1;
    }
  }
}
