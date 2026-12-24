import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Selection container delegate for the virtualized chat list.
///
/// Each child selectable is a [ChatMessageSelectionRow] representing one
/// message. Joining their selected text with `'\n'` preserves clean line breaks
/// when copying across multiple messages, even in a `reverse: true` [ListView].
class ChatListSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final content = super.getSelectedContent();
    if (content == null || content.plainText.isEmpty) return null;
    var text = content.plainText;
    if (text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    return text.isEmpty ? null : SelectedContent(plainText: text);
  }
}

/// Selection container delegate for a single chat message row.
///
/// Concatenates text fragments and inline [SelectableEmote] codes directly,
/// terminates each selected row with a single `'\n'` (the final trailing
/// `'\n'` is stripped by [ChatListSelectionDelegate]), and makes triple-click
/// select the entire message row including any inline emotes.
class _MessageRowSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final content = super.getSelectedContent();
    if (content == null || content.plainText.isEmpty) return null;
    return SelectedContent(plainText: '${content.plainText}\n');
  }

  @override
  SelectionResult handleSelectParagraph(SelectParagraphSelectionEvent event) {
    final result = super.handleSelectParagraph(event);
    if (result != SelectionResult.none) {
      handleSelectAll(const SelectAllSelectionEvent());
      return SelectionResult.end;
    }
    return result;
  }
}

/// Wraps a single message row's selectable text in a [SelectionContainer] when
/// hosted inside a [SelectionArea], with zero overhead when outside one.
class ChatMessageSelectionRow extends StatefulWidget {
  const ChatMessageSelectionRow({super.key, required this.child});

  final Widget child;

  @override
  State<ChatMessageSelectionRow> createState() =>
      _ChatMessageSelectionRowState();
}

class _ChatMessageSelectionRowState extends State<ChatMessageSelectionRow> {
  _MessageRowSelectionDelegate? _delegate;

  @override
  void dispose() {
    _delegate?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registrar = SelectionContainer.maybeOf(context);
    if (registrar == null) {
      return widget.child;
    }
    _delegate ??= _MessageRowSelectionDelegate();
    return SelectionContainer(
      registrar: registrar,
      delegate: _delegate!,
      child: widget.child,
    );
  }
}

/// Makes an inline chat emote participate in [SelectionArea] selection and
/// copy as its [copyText] (emote code, plus any zero-width overlay codes).
///
/// When not inside a [SelectionArea], renders [child] directly with zero
/// selection overhead.
class SelectableEmote extends StatelessWidget {
  const SelectableEmote({
    super.key,
    required this.copyText,
    required this.child,
  });

  final String copyText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final registrar = SelectionContainer.maybeOf(context);
    if (registrar == null) {
      return child;
    }
    final selectionColor =
        DefaultSelectionStyle.of(context).selectionColor ??
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.32);
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: _SelectableEmoteLeaf(
        copyText: copyText,
        selectionColor: selectionColor,
        registrar: registrar,
        child: SelectionContainer.disabled(child: child),
      ),
    );
  }
}

class _SelectableEmoteLeaf extends SingleChildRenderObjectWidget {
  const _SelectableEmoteLeaf({
    required this.copyText,
    required this.selectionColor,
    required this.registrar,
    required super.child,
  });

  final String copyText;
  final Color selectionColor;
  final SelectionRegistrar registrar;

  @override
  _RenderSelectableEmote createRenderObject(BuildContext context) {
    return _RenderSelectableEmote(
      copyText: copyText,
      selectionColor: selectionColor,
      registrar: registrar,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSelectableEmote renderObject,
  ) {
    renderObject
      ..copyText = copyText
      ..selectionColor = selectionColor
      ..registrar = registrar;
  }
}

class _RenderSelectableEmote extends RenderProxyBox
    with Selectable, SelectionRegistrant {
  _RenderSelectableEmote({
    required this._copyText,
    required this._selectionColor,
    required SelectionRegistrar registrar,
  }) {
    this.registrar = registrar;
  }

  String _copyText;
  Color _selectionColor;

  // Atomic selection edges: null (unset), 0 (before emote), or 1 (after emote).
  int? _start;
  int? _end;

  LayerLink? _startHandle;
  LayerLink? _endHandle;

  final ValueNotifier<SelectionGeometry> _geometry =
      ValueNotifier<SelectionGeometry>(
        const SelectionGeometry(
          status: SelectionStatus.none,
          hasContent: true,
        ),
      );

  bool get _isSelected => _start != null && _end != null && _start != _end;

  set copyText(String value) {
    if (_copyText == value) return;
    _copyText = value;
  }

  set selectionColor(Color value) {
    if (_selectionColor == value) return;
    _selectionColor = value;
    if (_isSelected) markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing =>
      _startHandle != null || _endHandle != null;

  @override
  SelectionGeometry get value => _geometry.value;

  @override
  void addListener(VoidCallback listener) => _geometry.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _geometry.removeListener(listener);

  @override
  int get contentLength => _copyText.length;

  @override
  List<Rect> get boundingBoxes =>
      hasSize ? <Rect>[Offset.zero & size] : const <Rect>[];

  @override
  SelectedContent? getSelectedContent() {
    return _isSelected ? SelectedContent(plainText: _copyText) : null;
  }

  @override
  SelectedContentRange? getSelection() {
    if (!_isSelected) return null;
    final startOffset = _start == 0 ? 0 : _copyText.length;
    final endOffset = _end == 0 ? 0 : _copyText.length;
    return SelectedContentRange(startOffset: startOffset, endOffset: endOffset);
  }

  @override
  void pushHandleLayers(LayerLink? startHandle, LayerLink? endHandle) {
    if (_startHandle == startHandle && _endHandle == endHandle) return;
    _startHandle = startHandle;
    _endHandle = endHandle;
    if (!attached) return;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  void _updateGeometry() {
    final next = _computeGeometry();
    if (_geometry.value != next) {
      _geometry.value = next;
      markNeedsPaint();
    }
  }

  SelectionGeometry _computeGeometry() {
    if (!hasSize || !_isSelected) {
      return const SelectionGeometry(
        status: SelectionStatus.none,
        hasContent: true,
      );
    }
    final forward = _start! < _end!;
    final leftPoint = SelectionPoint(
      localPosition: Offset(0, size.height),
      lineHeight: size.height,
      handleType: TextSelectionHandleType.left,
    );
    final rightPoint = SelectionPoint(
      localPosition: Offset(size.width, size.height),
      lineHeight: size.height,
      handleType: TextSelectionHandleType.right,
    );
    return SelectionGeometry(
      startSelectionPoint: forward ? leftPoint : rightPoint,
      endSelectionPoint: forward ? rightPoint : leftPoint,
      selectionRects: <Rect>[Offset.zero & size],
      status: SelectionStatus.uncollapsed,
      hasContent: true,
    );
  }

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    if (!hasSize) return SelectionResult.none;
    switch (event.type) {
      case SelectionEventType.startEdgeUpdate:
        return _handleEdgeUpdate(
          event as SelectionEdgeUpdateEvent,
          forEnd: false,
        );
      case SelectionEventType.endEdgeUpdate:
        return _handleEdgeUpdate(
          event as SelectionEdgeUpdateEvent,
          forEnd: true,
        );
      case SelectionEventType.clear:
        _start = null;
        _end = null;
        _updateGeometry();
        return SelectionResult.none;
      case SelectionEventType.selectAll:
        _start = 0;
        _end = 1;
        _updateGeometry();
        return SelectionResult.none;
      case SelectionEventType.selectWord:
        return _handleSelectAtPoint(
          (event as SelectWordSelectionEvent).globalPosition,
        );
      case SelectionEventType.selectParagraph:
        return _handleSelectAtPoint(
          (event as SelectParagraphSelectionEvent).globalPosition,
        );
      case SelectionEventType.granularlyExtendSelection:
        return _handleGranularExtend(event as GranularlyExtendSelectionEvent);
      case SelectionEventType.directionallyExtendSelection:
        return _handleDirectionalExtend(
          event as DirectionallyExtendSelectionEvent,
        );
    }
  }

  SelectionResult _handleEdgeUpdate(
    SelectionEdgeUpdateEvent event, {
    required bool forEnd,
  }) {
    final local = globalToLocal(event.globalPosition);
    final rect = Offset.zero & size;
    final res = SelectionUtils.getResultBasedOnRect(rect, local);
    final edge = switch (res) {
      SelectionResult.previous => 0,
      SelectionResult.next => 1,
      SelectionResult.end =>
        forEnd
            ? (local.dx < size.width * 0.25 ? 0 : 1)
            : (local.dx > size.width * 0.75 ? 1 : 0),
      SelectionResult.pending || SelectionResult.none => 0,
    };
    if (forEnd) {
      _end = edge;
      _start ??= edge;
    } else {
      _start = edge;
      _end ??= edge;
    }
    _updateGeometry();
    return res;
  }

  SelectionResult _handleSelectAtPoint(Offset globalPosition) {
    final local = globalToLocal(globalPosition);
    final rect = Offset.zero & size;
    final res = SelectionUtils.getResultBasedOnRect(rect, local);
    if (res == SelectionResult.end) {
      _start = 0;
      _end = 1;
      _updateGeometry();
      return SelectionResult.end;
    }
    return res;
  }

  SelectionResult _handleGranularExtend(GranularlyExtendSelectionEvent event) {
    if (event.isEnd) {
      if (event.forward) {
        if (_end == 1) return SelectionResult.next;
        _start ??= 0;
        _end = 1;
        _updateGeometry();
        return SelectionResult.end;
      } else {
        if (_end == 0) return SelectionResult.previous;
        _start ??= 1;
        _end = 0;
        _updateGeometry();
        return SelectionResult.end;
      }
    } else {
      if (event.forward) {
        if (_start == 1) return SelectionResult.next;
        _end ??= 0;
        _start = 1;
        _updateGeometry();
        return SelectionResult.end;
      } else {
        if (_start == 0) return SelectionResult.previous;
        _end ??= 1;
        _start = 0;
        _updateGeometry();
        return SelectionResult.end;
      }
    }
  }

  SelectionResult _handleDirectionalExtend(
    DirectionallyExtendSelectionEvent event,
  ) {
    switch (event.direction) {
      case SelectionExtendDirection.previousLine:
      case SelectionExtendDirection.backward:
        if (event.isEnd) {
          _end = 0;
          _start ??= 1;
        } else {
          _start = 0;
          _end ??= 1;
        }
        _updateGeometry();
        return SelectionResult.previous;
      case SelectionExtendDirection.nextLine:
      case SelectionExtendDirection.forward:
        if (event.isEnd) {
          _end = 1;
          _start ??= 0;
        } else {
          _start = 1;
          _end ??= 0;
        }
        _updateGeometry();
        return SelectionResult.next;
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    if (_isSelected) {
      _updateGeometry();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_isSelected) {
      final paint = Paint()..color = _selectionColor;
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(offset & size, const Radius.circular(4)),
        paint,
      );
    }
    super.paint(context, offset);

    final startLink = _startHandle;
    final endLink = _endHandle;
    final geom = _geometry.value;
    if (startLink != null && geom.startSelectionPoint != null) {
      context.pushLayer(
        LeaderLayer(
          link: startLink,
          offset: offset + geom.startSelectionPoint!.localPosition,
        ),
        (_, _) {},
        Offset.zero,
      );
    }
    if (endLink != null && geom.endSelectionPoint != null) {
      context.pushLayer(
        LeaderLayer(
          link: endLink,
          offset: offset + geom.endSelectionPoint!.localPosition,
        ),
        (_, _) {},
        Offset.zero,
      );
    }
  }

  @override
  void dispose() {
    _geometry.dispose();
    super.dispose();
  }
}
