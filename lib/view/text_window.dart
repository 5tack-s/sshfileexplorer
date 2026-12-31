import 'package:flutter/material.dart';

class TextWindow extends StatelessWidget {
  const TextWindow({super.key, required this.controller, required this.focus,
    required this.readOnly});

  final TextEditingController controller;
  final FocusNode focus;
  final bool readOnly;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focus,
    readOnly: readOnly,
    expands: true,
    maxLines: null,
    autocorrect: false,
    enableSuggestions: false,
    smartDashesType: SmartDashesType.disabled,
    smartQuotesType: SmartQuotesType.disabled,
    textAlignVertical: TextAlignVertical.top,
    style: const TextStyle(fontFamily: 'monospace'),
    decoration: const InputDecoration(
      border: InputBorder.none,
      contentPadding: EdgeInsets.all(16),
    ),
  );
}
