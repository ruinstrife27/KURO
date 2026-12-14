import 'package:flutter/material.dart';

/// Asks for the name of a new playlist. Closes with the trimmed name, or with
/// nothing when cancelled or left empty.
///
/// The text field's controller belongs to this dialog's own state, so it lives
/// exactly as long as the field does, including while the dialog fades out.
/// (Disposing it from the code that opened the dialog, as soon as the route
/// completes, leaves the fading field holding a disposed controller.)
Future<String?> showNewPlaylistDialog(
  BuildContext context, {
  String title = 'New playlist',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => NewPlaylistDialog(title: title),
  );
}

class NewPlaylistDialog extends StatefulWidget {
  const NewPlaylistDialog({super.key, this.title = 'New playlist'});

  final String title;

  @override
  State<NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<NewPlaylistDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(hintText: 'Playlist name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text(
            'Create',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

/// Asks for a new name for an existing playlist. Closes with the trimmed name,
/// or with null when cancelled, left empty, or unchanged.
Future<String?> showRenamePlaylistDialog(
  BuildContext context, {
  required String currentTitle,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => RenamePlaylistDialog(currentTitle: currentTitle),
  );
}

class RenamePlaylistDialog extends StatefulWidget {
  const RenamePlaylistDialog({super.key, required this.currentTitle});

  final String currentTitle;

  @override
  State<RenamePlaylistDialog> createState() => _RenamePlaylistDialogState();
}

class _RenamePlaylistDialogState extends State<RenamePlaylistDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.currentTitle,
  );

  @override
  void initState() {
    super.initState();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.currentTitle.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty || name == widget.currentTitle.trim()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pop(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename playlist'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(hintText: 'Playlist name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text(
            'Save',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}
