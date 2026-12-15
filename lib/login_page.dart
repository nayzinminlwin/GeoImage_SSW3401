import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  // Controllers let the submit handler read the values entered in each field.
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _loading = false;

  Future<void> _submit(bool register) async {
    // Prevent repeated auth requests while Firebase is processing this one.
    setState(() => _loading = true);
    try {
      final auth = FirebaseAuth.instance;
      if (register) {
        // Remove accidental surrounding spaces from email, but preserve password input.
        await auth.createUserWithEmailAndPassword(
          email: _email.text.trim(),
          password: _pass.text,
        );
      } else {
        await auth.signInWithEmailAndPassword(
          email: _email.text.trim(),
          password: _pass.text,
        );
      }
    } on FirebaseAuthException catch (e) {
      // Firebase provides user-facing details for common sign-in and registration errors.
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message ?? 'Auth failed')));
      }
    }
    // The page may have been closed while the authentication request was pending.
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Geo Image')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Geo Image Login', style: TextStyle(fontSize: 24), textAlign: TextAlign.center),
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
            ),
            TextField(
              controller: _pass,
              decoration: const InputDecoration(labelText: 'Password'),
              // Hide the password while it is being entered.
              obscureText: true,
            ),
            const SizedBox(height: 24),
            // Replace both actions with a progress indicator until auth completes.
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else ...[
              FilledButton(
                onPressed: () => _submit(false),
                child: const Text('Login'),
              ),
              TextButton(
                onPressed: () => _submit(true),
                child: const Text('Register'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
