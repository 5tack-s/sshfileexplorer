// a malformed display sequence must not unwind the ssh stream subscription.
// replaying the failed chunk could duplicate commands
// or replies that the emulator has already processed
void writeTerminalOutput(
  void Function(String) write,
  String text,
  void Function(StackTrace) report,
) {
  try {
    write(text);
  } on RangeError catch (_, stack) {
    report(stack);
    // the emulator can retain the unconsumed suffix in its parser queue.
    // flush it, restore normal attributes and ensure the cursor is visible.
    try {
      write('\x1b[0m\x1b[?25h');
    } on RangeError catch (_, retryStack) {
      report(retryStack);
    }
  }
}
