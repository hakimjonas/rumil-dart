/// The `MSCK REPAIR TABLE` and `REPAIR TABLE` statement grammar.
///
/// The rule follows the pinned `(MSCK)? REPAIR TABLE identifierReference
/// (option=(ADD|DROP|SYNC) PARTITIONS)?` alternative. The pinned rule has no
/// `PARTITION (...)` spec, so `REPAIR TABLE t PARTITION (...)` is rejected.
library;

import 'package:rumil/rumil.dart';

import 'expression.dart';
import 'lexer.dart';
import 'query.dart';
import 'tokens.dart';

/// The repair subset.
final class SqlRepairGrammar {
  /// Builds the repair grammar on [grammar]'s name parser.
  SqlRepairGrammar(this.grammar);

  /// The statement grammar this repair subset is attached to.
  final SqlGrammar grammar;

  /// `[MSCK] REPAIR TABLE name [(ADD|DROP|SYNC) PARTITIONS]`.
  late final SqlGreenParser statement = sqlNode(SqlSyn.repair, [
    optionalPart(_keyword('msck')),
    singlePart(_keyword('repair')),
    singlePart(_keyword('table')),
    singlePart(grammar.ddl.objectName),
    optionalListPart(_partitionsAction),
  ]);

  /// `ADD PARTITIONS`, `DROP PARTITIONS`, or `SYNC PARTITIONS`.
  late final SqlGreenListParser _partitionsAction = greenSeq([
    singlePart(_keyword('add') | _keyword('drop') | _keyword('sync')),
    singlePart(_keyword('partitions')),
  ]);

  SqlGreenParser _keyword(String word) => keywordToken(word);
}
