import 'package:flutter/material.dart';

import '../../app/design_tokens.dart';
import 'cg_text_field.dart';

/// Handicap Index input with a `+` button for plus handicaps.
///
/// Decimal keypads have no `+` key on iPhone and on many Android keyboards, so
/// the button adds or removes it. Read the text with `parseHandicapInput`.
class CgHandicapField extends StatelessWidget {
  const CgHandicapField({super.key, required this.controller, this.hint});

  final TextEditingController controller;
  final String? hint;

  static final RegExp _leadingSign = RegExp(r'^\s*[+-]\s*');

  static bool _isPlus(String text) => _leadingSign.hasMatch(text);

  void _togglePlus() {
    final text = controller.text;
    final unsigned = text.replaceFirst(_leadingSign, '').trimLeft();
    final next = _isPlus(text) ? unsigned : '+$unsigned';
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final selected = _isPlus(value.text);
                return IconButton(
                  tooltip: 'Plus handicap',
                  isSelected: selected,
                  onPressed: _togglePlus,
                  icon: const Icon(Icons.add, size: 20),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 48),
                    foregroundColor:
                        selected ? Colors.white : CgColors.green700,
                    backgroundColor:
                        selected ? CgColors.green700 : CgColors.inputBg,
                    side: BorderSide(
                      color: selected ? CgColors.green700 : CgColors.gray200,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: CgTextField(
                controller: controller,
                hint: hint,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Better than 0? Tap + (e.g., +4.3)',
          style: TextStyle(fontSize: 13, color: CgColors.gray500),
        ),
      ],
    );
  }
}
