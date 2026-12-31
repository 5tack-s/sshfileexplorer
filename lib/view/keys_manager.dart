import 'package:material_ui/material_ui.dart';
import 'package:sshfileexplorer/controller/prober_controller.dart';

class KeysManager extends StatefulWidget {
  final ProberController pc;
  const KeysManager({super.key, required this.pc});

  @override
  State<StatefulWidget> createState() => _KeysManager();
}

class _KeysManager extends State<KeysManager> {
  ProberController get pc => widget.pc;
  List<ListTile> getKeys() {
    List<ListTile> list = [];
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text("Key Manager"),
      ),
      body: Stack(
        children: [
          Column(children: [ListTile(title: const Text("keynes"))]),
          Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsetsGeometry.all(5),
              child: const ElevatedButton(onPressed: null, child: Text("+")),
            ),
          ),
        ],
      ),
    );
  }
}
