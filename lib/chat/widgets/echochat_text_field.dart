import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/echochat_theme.dart';

/// Shared single- and multi-line text input used across all of EchoChat.
///
/// Guarantees consistent geometry (48 px single-line height, 14 px corner
/// radius, filled surface, no floating-label mix, centered text/hint/prefix/
/// suffix baseline).
class EchoChatTextField extends StatelessWidget {
  const EchoChatTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.label,
    this.hintText,
    this.prefixIcon,
    this.suffixIcon,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.maxLength,
    this.minLines = 1,
    this.maxLines = 1,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.inputFormatters,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;

  /// Optional static caption displayed cleanly above the field (never floating).
  final String? label;
  final String? hintText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final int? maxLength;
  final int minLines;
  final int maxLines;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter>? inputFormatters;

  bool get _isSingleLine => maxLines == 1 && minLines == 1;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ext = context.echoChatTheme;

    const textStyle = TextStyle(fontSize: 13.5, height: 20.0 / 13.5);
    final hintStyle = textStyle.copyWith(
      color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
    );

    final radius = BorderRadius.circular(EchoChatSizing.inputRadius);
    final enabledBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.38),
      ),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    );
    final disabledBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.22),
      ),
    );

    final decoration = InputDecoration(
      filled: true,
      fillColor: ext.inputSurface,
      hintText: hintText,
      hintStyle: hintStyle,
      hintMaxLines: 1,
      counterText: '',
      floatingLabelBehavior: FloatingLabelBehavior.never,
      isDense: true,
      isCollapsed: true,
      alignLabelWithHint: !_isSingleLine,
      constraints: _isSingleLine
          ? const BoxConstraints(
              minHeight: EchoChatSizing.inputHeight,
              maxHeight: EchoChatSizing.inputHeight,
            )
          : const BoxConstraints(minHeight: EchoChatSizing.inputHeight),
      contentPadding: EdgeInsets.only(
        left: prefixIcon != null ? 0 : 14,
        right: suffixIcon != null ? 0 : 14,
        top: 14,
        bottom: 14,
      ),
      prefixIcon: prefixIcon == null
          ? null
          : SizedBox(
              width: 40,
              height: EchoChatSizing.inputHeight,
              child: Center(child: prefixIcon),
            ),
      prefixIconConstraints: const BoxConstraints(
        minWidth: 40,
        maxWidth: 40,
        minHeight: EchoChatSizing.inputHeight,
        maxHeight: EchoChatSizing.inputHeight,
      ),
      suffixIcon: suffixIcon == null
          ? null
          : SizedBox(
              width: 40,
              height: EchoChatSizing.inputHeight,
              child: Center(child: suffixIcon),
            ),
      suffixIconConstraints: const BoxConstraints(
        minWidth: 40,
        maxWidth: 40,
        minHeight: EchoChatSizing.inputHeight,
        maxHeight: EchoChatSizing.inputHeight,
      ),
      border: enabledBorder,
      enabledBorder: enabledBorder,
      focusedBorder: focusedBorder,
      disabledBorder: disabledBorder,
    );

    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      autofocus: autofocus,
      obscureText: obscureText,
      maxLength: maxLength,
      minLines: minLines,
      maxLines: obscureText ? 1 : maxLines,
      textAlignVertical: TextAlignVertical.center,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: textStyle.copyWith(
        color: enabled
            ? scheme.onSurface
            : scheme.onSurface.withValues(alpha: 0.45),
      ),
      decoration: decoration,
    );

    final wrappedField = _isSingleLine
        ? SizedBox(height: EchoChatSizing.inputHeight, child: field)
        : field;

    if (label == null || label!.isEmpty) return wrappedField;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        wrappedField,
      ],
    );
  }
}
