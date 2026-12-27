//! Exports the bounded compiler, verifier, and scanner as one entryless dependency graph.

module wheeler.compiler.library;

import wheeler.compiler.codec;
import wheeler.compiler.codegen;
import wheeler.compiler.driver;
import wheeler.compiler.library_strings;
import wheeler.compiler.parser;
import wheeler.compiler.verifier;

classical class CompilerLibrary {}
