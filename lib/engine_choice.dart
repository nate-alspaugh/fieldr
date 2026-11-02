import 'coverage_engine.dart';
import 'engines/reread_engine.dart';
import 'judge_model.dart';

CoverageEngine buildEngine(Judge judge) => RereadEngine(judge);
