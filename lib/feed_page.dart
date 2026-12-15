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
    if (text != null) await d.reference.update({'caption': text});
  }

  Future<void> _delete(DocumentSnapshot<Map<String, dynamic>> d) async {
    await FirebaseStorage.instance.ref(d['storagePath']).delete();
    await d.reference.delete();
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
                            onPressed: () => _delete(d)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );
}