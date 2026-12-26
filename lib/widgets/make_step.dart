import 'package:flutter/material.dart';

import '../models.dart';
import '../screens/starred_page.dart' show pickTask;
import '../store.dart';

/// Item 73: asks which task [task] should become a step of, and what to do with steps of its own,
/// then turns it into that step, keeping everything it has. Gives back how to undo it, or null
/// when nothing was changed.
Future<VoidCallback?> askMakeStep(BuildContext context, AppStore store, Task task) async {
  final messenger = ScaffoldMessenger.of(context);
  final parent = await pickTask(context, store.data, title: 'Make "${task.title}" a step of', exclude: task);
  if (parent == null || !context.mounted) return null;
  var own = OwnSteps.keep;
  if (task.steps.isNotEmpty) {
    final n = task.steps.length;
    final picked = await showDialog<OwnSteps>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('"${task.title}" has $n step${n == 1 ? '' : 's'} of its own'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, OwnSteps.keep),
            child: const Text('Keep them inside (back when it is split out)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, OwnSteps.addToParent),
            child: Text('Add them to "${parent.title}" as steps'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, OwnSteps.splitOut),
            child: const Text('Split them out as tasks of their own'),
          ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return null;
    own = picked;
  }
  final (_, undo) = store.makeStep(task, parent, own: own);
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text('"${task.title}" is now a step of "${parent.title}"'),
      action: SnackBarAction(label: 'Undo', onPressed: undo),
    ));
  return undo;
}
