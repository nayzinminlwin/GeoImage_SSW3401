import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  CollectionReference<Map<String, dynamic>> get _col => FirebaseFirestore
      .instance
      .collection('users')
      .doc(FirebaseAuth.instance.currentUser!.uid)
      .collection('photos');

  void _msg(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _edit(
      BuildContext context, DocumentSnapshot<Map<String, dynamic>> d) async {
    final c = TextEditingController(text: d['caption']);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit caption'),
        content: TextField(controller: c),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (text == null) return;
    try {
      await d.reference
          .update({'caption': text}).timeout(const Duration(seconds: 10));
      if (context.mounted) _msg(context, 'Caption updated');
    } catch (_) {
      if (context.mounted) _msg(context, 'Update not confirmed. Check your connection.');
    }
  }

  Future<void> _delete(
    BuildContext context, DocumentSnapshot<Map<String, dynamic>> d) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete this photo?'),
      content: const Text('This cannot be undone.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await FirebaseStorage.instance
        .ref(d['storagePath'])
        .delete()
        .timeout(const Duration(seconds: 10));
    await d.reference.delete();
    if (context.mounted) _msg(context, 'Deleted');
  } catch (_) {
    if (context.mounted) _msg(context, 'Delete failed. Check your connection.');
  }
}

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My uploads')),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _col.orderBy('createdAt', descending: true).snapshots(),
          builder: (_, snap) {
            if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = snap.data!.docs;
            if (docs.isEmpty) return const Center(child: Text('No uploads yet'));
            return ListView(
              children: [
                for (final d in docs)
                  ListTile(
                    leading: Image.network(d['imageUrl'],
                        width: 56, height: 56, fit: BoxFit.cover),
                    title: Text(d['caption'] == '' ? '(no caption)' : d['caption']),
                    subtitle: Text('${d['lat'] ?? '—'}, ${d['lng'] ?? '—'}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () => _edit(context, d)),
                        IconButton(
                            icon: const Icon(Icons.delete),
                            onPressed: () => _delete(context, d)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );
}