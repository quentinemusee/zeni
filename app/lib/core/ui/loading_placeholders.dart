import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a soft block in place of every text and icon of [child] while it is
/// [active]: what is there is about to change, and the page keeps its shape.
/// A light crosses each block, on its own; with animations disabled, the
/// blocks stay still.
///
/// What must stay readable meanwhile, as the title of a section, goes in a
/// [KeepWhileLoading].
class LoadingPlaceholders extends StatefulWidget {
  /// Creates the placeholders over [child].
  const new({required this.active, required this.child, super.key});

  /// Whether the blocks show.
  final bool active;

  /// What they stand for.
  final Widget child;

  /// The time a light takes to cross a block, and to come back.
  static const period = Duration(milliseconds: 1400);

  @override
  State<LoadingPlaceholders> createState() => _LoadingPlaceholdersState();
}

class _LoadingPlaceholdersState extends State<LoadingPlaceholders>
    with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: LoadingPlaceholders.period,
  );

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moves = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (moves) {
      if (!_light.isAnimating) _light.repeat();
    } else if (_light.isAnimating) {
      _light.stop();
    }
    final scheme = Theme.of(context).colorScheme;
    return _Blocks(
      active: widget.active,
      light: moves ? _light : null,
      // Opaque: the text below must not show through.
      color: Color.alphaBlend(
        scheme.onSurface.withValues(alpha: 0.12),
        scheme.surface,
      ),
      shine: scheme.surface.withValues(alpha: 0.09),
      child: widget.child,
    );
  }
}

/// One block that stands for something still to come, where there is no text
/// yet to take its place: the first figures of a page.
class PlaceholderBlock extends StatelessWidget {
  /// Creates a block.
  const new({required this.width, this.height = 16, super.key});

  /// How wide it is; it never goes past what is available.
  final double width;

  /// How high it is.
  final double height;

  @override
  Widget build(BuildContext context) => LoadingPlaceholders(
    active: true,
    child: _Text(width: width, height: height),
  );
}

/// An empty box that the placeholders take for a text.
class _Text extends LeafRenderObjectWidget {
  const new({required this.width, required this.height});

  final double width;
  final double height;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderText(
    additionalConstraints: BoxConstraints.tightFor(
      width: width,
      height: height,
    ),
  );

  @override
  void updateRenderObject(BuildContext context, _RenderText renderObject) =>
      renderObject.additionalConstraints = BoxConstraints.tightFor(
        width: width,
        height: height,
      );
}

class _RenderText extends RenderConstrainedBox {
  new({required super.additionalConstraints});
}

/// Keeps [child] as it is inside a [LoadingPlaceholders]: what does not
/// change with the data, and tells where the user is.
class KeepWhileLoading extends SingleChildRenderObjectWidget {
  /// Creates the exception around [child].
  const new({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKept();
}

class _RenderKept extends RenderProxyBox;

class _Blocks extends SingleChildRenderObjectWidget {
  const new({
    required this.active,
    required this.light,
    required this.color,
    required this.shine,
    required Widget super.child,
  });

  final bool active;
  final Animation<double>? light;
  final Color color;
  final Color shine;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBlocks(active: active, light: light, color: color, shine: shine);

  @override
  void updateRenderObject(BuildContext context, _RenderBlocks renderObject) =>
      renderObject
        ..active = active
        ..light = light
        ..color = color
        ..shine = shine;
}

class _RenderBlocks extends RenderProxyBox {
  new({
    required this._active,
    required this._light,
    required this._color,
    required this._shine,
  });

  bool _active;
  bool get active => _active;
  set active(bool value) {
    if (value == _active) return;
    _active = value;
    markNeedsPaint();
  }

  Animation<double>? _light;
  Animation<double>? get light => _light;
  set light(Animation<double>? value) {
    if (value == _light) return;
    if (attached) _light?.removeListener(markNeedsPaint);
    _light = value;
    if (attached) value?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  Color _shine;
  Color get shine => _shine;
  set shine(Color value) {
    if (value == _shine) return;
    _shine = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _light?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _light?.removeListener(markNeedsPaint);
    super.detach();
  }

  /// How many bands make a light.
  static const _bands = 8;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!_active) return;
    final blocks = <Rect>[];
    final own = child;
    if (own != null) _collect(own, Offset.zero & size, blocks);
    if (blocks.isEmpty) return;
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..clipRect(Offset.zero & size);
    final base = Paint()..color = _color;
    final shine = Paint()..color = _shine;
    final phase = _light?.value;
    for (final block in blocks) {
      final shape = RRect.fromRectAndRadius(
        block,
        Radius.circular((block.height * 0.25).clamp(2, 6)),
      );
      canvas.drawRRect(shape, base);
      if (phase == null) continue;
      // A light of its own crosses each block, from before its left edge to
      // after its right one. Plain bands rather than a gradient: every phone
      // draws them.
      final width = block.width.clamp(32, 120) * 0.8;
      final center = block.left - width + phase * (block.width + 2 * width);
      canvas
        ..save()
        ..clipRRect(shape);
      // Narrower and narrower bands, one over the other: soft at the edges.
      for (var band = _bands; band > 0; band--) {
        final half = width * band / _bands / 2;
        canvas.drawRect(
          Rect.fromLTRB(center - half, block.top, center + half, block.bottom),
          shine,
        );
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// Adds to [blocks] where the texts under [node] are drawn, within
  /// [visible], both as this object sees them.
  void _collect(RenderObject node, Rect visible, List<Rect> blocks) {
    if (node is _RenderKept) return;
    // What is not drawn has no block.
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderOpacity && node.opacity == 0) return;
    if (node is RenderAnimatedOpacity && node.opacity.value == 0) return;
    if (node is RenderBox && !node.hasSize) return;
    var within = visible;
    if (node is RenderBox && (node is RenderAbstractViewport)) {
      within = visible.intersect(_place(node, Offset.zero & node.size));
      if (within.isEmpty) return;
    }
    if (node is _RenderText) {
      final block = _place(node, Offset.zero & node.size).intersect(within);
      if (block.width > 2 && block.height > 2) blocks.add(block);
      return;
    }
    if (node is RenderParagraph) {
      final text = node.text.toPlainText();
      // An icon tells what a line is about, whatever its figures become.
      if (text.trim().isEmpty || _isIcon(node.text)) return;
      // A block for each line, as wide as what is written on it.
      final lines = <Rect>[];
      for (final box in node.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      )) {
        final part = box.toRect();
        if (lines.isNotEmpty && lines.last.overlaps(part.inflate(2))) {
          lines.last = lines.last.expandToInclude(part);
        } else {
          lines.add(part);
        }
      }
      for (final line in lines) {
        // Just past the letters, so that none shows at the edges.
        final block = _place(node, line.inflate(1)).intersect(within);
        if (block.width > 2 && block.height > 2) blocks.add(block);
      }
      return;
    }
    void visit(RenderObject child) => _collect(child, within, blocks);
    // What a screen reader is told to skip is still on the screen; the rest
    // follows what it would read, which leaves out what is not shown.
    if (node is RenderExcludeSemantics || node is RenderSemanticsAnnotations) {
      node.visitChildren(visit);
    } else {
      node.visitChildrenForSemantics(visit);
    }
  }

  Rect _place(RenderBox box, Rect part) =>
      MatrixUtils.transformRect(box.getTransformTo(this), part);

  bool _isIcon(InlineSpan span) =>
      span.style?.fontFamily?.contains('Icons') ?? false;
}
