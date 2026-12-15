import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'feed_page.dart';

import 'firebase_options.dart';
import 'login_page.dart';

Future<void> main() async {
  // Flutter plugins need an initialized binding before Firebase can be configured.
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GeoImage',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: StreamBuilder<User?>(
        // Keep the entry screen in sync with sign-in and sign-out events.
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (_, snap) =>
            snap.hasData ? const HomePage() : const LoginPage(),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Keep these keys stable so saved photo details remain readable across launches.
  static const _kImage = 'image_path';
  static const _kLat = 'latitude';
  static const _kLng = 'longitude';
  static const _kTime = 'captured_at';

  // These values drive both the preview and the metadata shown on screen.
  String? _imagePath;
  double? _lat;
  double? _lng;
  String? _capturedAt;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadCache();
  }

  // ---------- Local cache (SharedPreferences) ----------

  Future<void> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_kImage);
    // The preference lookup is asynchronous, so the page may have been disposed.
    if (!mounted) return;
    setState(() {
      // Preferences can outlive the file, so discard stale image paths.
      _imagePath = (path != null && File(path).existsSync()) ? path : null;
      _lat = prefs.getDouble(_kLat);
      _lng = prefs.getDouble(_kLng);
      _capturedAt = prefs.getString(_kTime);
    });
  }

  Future<void> _clear() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_kImage);
    // The saved image is app-owned; remove it along with its cached metadata.
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
    await prefs.remove(_kImage);
    await prefs.remove(_kLat);
    await prefs.remove(_kLng);
    await prefs.remove(_kTime);
    if (!mounted) return;
    // Keep the visible state in sync with the data removed from storage.
    setState(() {
      _imagePath = null;
      _lat = null;
      _lng = null;
      _capturedAt = null;
    });
  }

  // ---------- Sensors & permissions ----------

  void _toast(String msg, {bool settings = false}) {
    if (!mounted) return;
    // Replace any earlier notice so the latest permission or GPS result is visible.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          action: settings
              ? SnackBarAction(label: 'SETTINGS', onPressed: openAppSettings)
              : null,
        ),
      );
  }

  /// Returns null (instead of crashing) if location can't be obtained.
  Future<Position?> _getPosition() async {
    // Location is optional: keep the photo workflow available without GPS.
    if (!await Geolocator.isLocationServiceEnabled()) {
      _toast('Location services are off. Photo saved without GPS tag.');
      return null;
    }

    var perm = await Geolocator.checkPermission();

    // Request permission if it is denied, but don't crash if the user refuses.
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }

    // A denied GPS request should not prevent saving the photo itself.
    if (perm == LocationPermission.denied) {
      _toast('Location permission denied. Photo saved without GPS tag.');
      return null;
    }
    if (perm == LocationPermission.deniedForever) {
      _toast(
        'Location permanently denied. Enable it in settings.',
        settings: true,
      );
      return null;
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      // Location lookup can time out or fail even after permission is granted.
      _toast('Could not get a GPS fix. Photo saved without GPS tag.');
      return null;
    }
  }

  Future<void> _capture() async {
    // Prevent overlapping picker and location requests.
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Camera access is required, unlike location access.
      final cam = await Permission.camera.request();
      if (cam.isPermanentlyDenied) {
        _toast(
          'Camera permission permanently denied. Enable it in settings.',
          settings: true,
        );
        return;
      }
      if (!cam.isGranted) {
        _toast('Camera permission is required to take a photo.');
        return;
      }

      // A null result means the user closed the camera without taking a photo.
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );
      if (shot == null) return; // user cancelled

      // Keep a durable copy because the picker may clean up its temporary file.
      final dir = await getApplicationDocumentsDirectory();
      final saved = await File(shot.path).copy(
        p.join(dir.path, 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg'),
      );

      // Retrieve GPS after capture so a location failure does not lose the photo.
      final pos = await _getPosition();

      // Persist the complete result locally so it is available after app restarts.
      final now = DateTime.now().toIso8601String();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kImage, saved.path);
      await prefs.setString(_kTime, now);
      if (pos != null) {
        await prefs.setDouble(_kLat, pos.latitude);
        await prefs.setDouble(_kLng, pos.longitude);
      } else {
        // Avoid showing coordinates left over from an earlier photo.
        await prefs.remove(_kLat);
        await prefs.remove(_kLng);
      }

      if (!mounted) return;
      setState(() async {
        _imagePath = saved.path;
        _lat = pos?.latitude;
        _lng = pos?.longitude;
        _capturedAt = now;
        
        try {
          // Store each user's photos under their own Firestore and Storage paths.
          final uid = FirebaseAuth.instance.currentUser!.uid;
          final doc = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('photos')
              .doc();
          final ref = FirebaseStorage.instance.ref('users/$uid/photos/${doc.id}.jpg');
          await ref.putFile(saved).timeout(const Duration(seconds: 20));
          // Firestore keeps searchable metadata and the URL for the uploaded image.
          await doc.set({
            'imageUrl': await ref.getDownloadURL(),
            'storagePath': ref.fullPath,
            'caption': '',
            'lat': pos?.latitude,
            'lng': pos?.longitude,
            'createdAt': FieldValue.serverTimestamp(),
          });
          _toast('Uploaded to cloud');
        } catch (_) {
          // Local saving already completed, so an upload error does not discard the photo.
          _toast('Saved locally, but upload failed. Check your connection.');
        }
      });
    } finally {
      // Also re-enable the button after cancellation or an error.
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- UI ----------

  String _formatTime(String? iso) {
    if (iso == null) return '—';
    // Store timestamps consistently, but display them in the device's timezone.
    return DateTime.parse(iso).toLocal().toString().split('.').first;
  }

  Widget _photoCard(ColorScheme cs) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: _imagePath == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.photo_camera_outlined,
                    size: 56,
                    color: cs.outline,
                  ),
                  const SizedBox(height: 8),
                  const Text('No photo yet'),
                ],
              )
            : Image.file(
                File(_imagePath!),
                key: ValueKey(_imagePath),
                fit: BoxFit.cover,
                // Show a neutral fallback if a cached path points to an unreadable file.
                errorBuilder: (_, __, ___) => Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    size: 56,
                    color: cs.outline,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _details(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _InfoTile(
                icon: Icons.my_location,
                label: 'Latitude',
                value: _lat?.toStringAsFixed(6) ?? '—',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _InfoTile(
                icon: Icons.explore_outlined,
                label: 'Longitude',
                value: _lng?.toStringAsFixed(6) ?? '—',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _InfoTile(
          icon: Icons.access_time,
          label: 'Captured',
          value: _formatTime(_capturedAt),
        ),
        if (_imagePath != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                // This confirms device storage only; cloud upload may still fail.
                const Expanded(child: Text('Saved locally on this device')),
              ],
            ),
          ),
        if (_imagePath != null && _lat == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'No GPS tag (location unavailable or denied)',
              style: TextStyle(color: cs.error),
            ),
          ),
        const SizedBox(height: 24),
        FilledButton.icon(
          // Disable capture while the camera/location workflow is in progress.
          onPressed: _busy ? null : _capture,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_a_photo),
          label: Text(_busy ? 'Working…' : 'Take photo & tag location'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          // Keep the clear action unavailable when there is nothing to remove.
          onPressed: (_imagePath == null || _busy) ? null : _clear,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Clear saved data'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('GeoImage'),
        actions: [
          IconButton(
            // Open the feed without replacing the current capture screen.
            onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const FeedPage())),
            icon: const Icon(Icons.photo_library),
          ),
          IconButton(
            // Firebase's auth-state stream then redirects to the login screen.
            onPressed: FirebaseAuth.instance.signOut,
            icon: const Icon(Icons.logout),
          ),
        ], 
        centerTitle: true
      ),
      
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Use side-by-side content on wider screens and a stacked layout on phones.
            final wide = constraints.maxWidth >= 700;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: _photoCard(cs)),
                            const SizedBox(width: 24),
                            Expanded(flex: 4, child: _details(cs)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _photoCard(cs),
                            const SizedBox(height: 16),
                            _details(cs),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // A shared tile keeps coordinate and capture-time metadata visually consistent.
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                FittedBox(
                  // Scale long values down to fit instead of overflowing the tile.
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
