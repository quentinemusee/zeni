import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Forbids string literals containing letters as arguments of widget
/// constructors (and of a few text-carrying classes such as `TextSpan` and
/// `InputDecoration`) in `lib/`.
///
/// Every user-visible text must come from the generated localizations.
/// Non-text arguments (restoration ids, hero tags, asset names...) are allowed
/// by parameter name; anything else can be silenced with
/// `// ignore: avoid_hardcoded_ui_strings` and a justification.
class AvoidHardcodedUiStrings extends AnalysisRule {
  /// Creates the rule.
  new() : super(name: code.lowerCaseName, description: code.problemMessage);

  /// The diagnostic reported by this rule.
  static const code = LintCode(
    'avoid_hardcoded_ui_strings',
    'User-visible text must not be hardcoded.',
    correctionMessage:
        'Add the text to the ARB files and use AppLocalizations.',
  );

  /// Named parameters that never hold user-visible text.
  static const allowedParameters = {
    'debugLabel',
    'fontFamily',
    'heroTag',
    'package',
    'restorationId',
    'restorationScopeId',
    'semanticsIdentifier',
  };

  /// Classes, besides widgets, whose string arguments are displayed.
  static const textCarryingClasses = {'InputDecoration', 'TextSpan'};

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    if (!context.isInLibDir) return;
    registry.addInstanceCreationExpression(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  new(this.rule);

  final AnalysisRule rule;

  static final _letter = RegExp(r'\p{L}', unicode: true);

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.staticType;
    if (type is! InterfaceType || !_carriesText(type)) return;
    // `Image.asset('...')` and friends take asset names, not text.
    if (node.constructorName.name?.name == 'asset') return;

    for (final argument in node.argumentList.arguments) {
      if (argument case NamedArgument(:final name)
          when AvoidHardcodedUiStrings.allowedParameters.contains(
            name.lexeme,
          )) {
        continue;
      }
      final value = argument.argumentExpression;
      if (_isHardcodedText(value)) rule.reportAtNode(value);
    }
  }

  bool _carriesText(InterfaceType type) {
    if (AvoidHardcodedUiStrings.textCarryingClasses.contains(
      type.element.name,
    )) {
      return true;
    }
    return [type, ...type.allSupertypes].any(
      (t) =>
          t.element.name == 'Widget' &&
          t.element.library.uri.toString().startsWith('package:flutter/'),
    );
  }

  bool _isHardcodedText(Expression expression) => switch (expression) {
    SimpleStringLiteral(:final value) => _letter.hasMatch(value),
    StringInterpolation(:final elements) =>
      elements.whereType<InterpolationString>().any(
        (e) => _letter.hasMatch(e.value),
      ),
    AdjacentStrings(:final strings) => strings.any(_isHardcodedText),
    _ => false,
  };
}
