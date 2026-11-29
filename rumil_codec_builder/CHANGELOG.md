## 0.12.0

Constraints on `rumil_codec` and `rumil_parsers` moved to `^0.12.0`.
Version aligned with the family 0.12.0 release. No functional changes.

## 0.11.2

Dependency-constraint patch: `build` widened from `<5.0.0` to `<6.0.0` so
build 5.0.0 is supported and the package's pub.dev dependency-freshness
check passes. No functional changes. The current `build_runner` and
`build_test` require build 5.x as well, so local development resolves the
same major.

## 0.11.1

Dependency-constraint patch: `analyzer` widened from `<14.0.0` to
`<15.0.0` so the latest analyzer (14.x) is supported and the package's
pub.dev dependency-freshness check passes. No functional changes; the
generator's test suite passes unchanged against analyzer 14.3.0.

## 0.11.0

- Dependency constraints bumped to `rumil_codec: ^0.11.0`,
  `rumil_parsers: ^0.11.0`. Version aligned with the rumil-dart family
  0.11.0 release. No functional changes in this package.

## 0.10.0

- Dependency constraints bumped to `rumil_codec: ^0.10.0`,
  `rumil_parsers: ^0.10.0`. Version aligned with the rumil-dart family
  0.10.0 release. No functional changes in this package.

## 0.7.0

- Depends on `rumil_codec: ^0.7.0`, `rumil_parsers: ^0.7.0`. Version
  aligned with the rumil-dart monorepo 0.7.0 release. No functional
  changes in this package.

## 0.6.0

- Depends on `rumil_codec: ^0.6.0`, `rumil_parsers: ^0.6.0`. Version
  aligned with the rumil-dart monorepo 0.6.0 release.

## 0.5.0

- Depends on `rumil_codec: ^0.5.0`, `rumil_parsers: ^0.5.0`. Version aligned.

## 0.4.0

- Fix: `rumil_parsers` dev dependency uses version constraint (was path).
- Depends on `rumil_codec: ^0.4.0`. Version aligned.

## 0.3.0

- AstEncoderGenerator: generates AstEncoder<T, JsonValue> for @AstSerializable classes.
- Sealed class support with type discriminator field.

## 0.2.0

- Depends on rumil_codec ^0.2.0 (version aligned).

## 0.1.1

- Move sample code to example/ for correct pub.dev analysis
- Tighten analyzer dependency lower bound
- Add doc comments to public API

## 0.1.0

- Core parser combinators: sealed Parser ADT with 26 subtypes, external interpreter, defunctionalized trampoline
- Warth seed-growth left recursion via `rule()`
- Stack-safe to 10M+ operations
- Typed errors with source location (line, column, offset)
- Lazy error construction via `late final` thunks
- RadixNode O(m) string matching
- Full combinator DSL: `.zip()`, `.thenSkip()`, `.skipThen()`, `|`, `.map`, `.flatMap`, `.many`, `.sepBy`, `.chainl1`, `.chainr1`, `.between`, `.capture`, `.memoize`
- Format parsers: JSON (RFC 8259), CSV (RFC 4180), XML, TOML (v1.0.0), YAML (simplified 1.2), Proto3 schema
- AST decoders for JSON, TOML, YAML with `ObjectAccessor` pattern
- Formula evaluator with operator precedence via `chainl1`, variables, custom functions
- Binary codec: ZigZag, LEB128 Varint, BinaryCodec with `xmap` + `product2`–`product6` composition
- build_runner codegen for `@binarySerializable` classes and sealed hierarchies
