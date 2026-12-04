import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GeoImage',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _kImage = 'image_path';
  static const _kLat = 'latitude';
  static const _kLng = 'longitude';
  static const _kTime = 'captured_at';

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
    if (!mounted) return;
    setState(() {
      // Only show the photo if the file still exists on disk
      _imagePath = (path != null && File(path).existsSync()) ? path : null;
      _lat = prefs.getDouble(_kLat);
      _lng = prefs.getDouble(_kLng);
      _capturedAt = prefs.getString(_kTime);
    });
  }

  Future<void> _clear() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_kImage);
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
    await prefs.remove(_kImage);
    await prefs.remove(_kLat);
    await prefs.remove(_kLng);
    await prefs.remove(_kTime);
    if (!mounted) return;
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        action: settings
            ? SnackBarAction(label: 'SETTINGS', onPressed: openAppSettings)
            : null,
      ));
  }

  /// Returns null (instead of crashing) if location can't be obtained.
  Future<Position?> _getPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _toast('Location services are off. Photo saved without GPS tag.');
      return null;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }

    if (perm == LocationPermission.denied) {
      _toast('Location permission denied. Photo saved without GPS tag.');
      return null;
    }
    if (perm == LocationPermission.deniedForever) {
      _toast('Location permanently denied. Enable it in settings.',
          settings: true);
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
      _toast('Could not get a GPS fix. Photo saved without GPS tag.');
      return null;
    }
  }

  Future<void> _capture() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // 1. Camera permission
      final cam = await Permission.camera.request();
      if (cam.isPermanentlyDenied) {
        _toast('Camera permission permanently denied. Enable it in settings.',
            settings: true);
        return;
      }
      if (!cam.isGranted) {
        _toast('Camera permission is required to take a photo.');
        return;
      }

      // 2. Take photo
      final shot = await ImagePicker()
          .pickImage(source: ImageSource.camera, imageQuality: 80);
      if (shot == null) return; // user cancelled

      // 3. Copy to permanent storage (picker path is temporary)
      final dir = await getApplicationDocumentsDirectory();
      final saved = await File(shot.path).copy(
        p.join(dir.path, 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg'),
      );

      // 4. Get GPS (may be null if denied)
      final pos = await _getPosition();

      // 5. Cache locally BEFORE any cloud step
      final now = DateTime.now().toIso8601String();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kImage, saved.path);
      await prefs.setString(_kTime, now);
      if (pos != null) {
        await prefs.setDouble(_kLat, pos.latitude);
        await prefs.setDouble(_kLng, pos.longitude);
      } else {
        await prefs.remove(_kLat);
        await prefs.remove(_kLng);
      }

      if (!mounted) return;
      setState(() {
        _imagePath = saved.path;
        _lat = pos?.latitude;
        _lng = pos?.longitude;
        _capturedAt = now;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- UI ----------

  String _formatTime(String? iso) {
    if (iso == null) return '—';
    return DateTime.parse(iso).toLocal().toString().split('.').first;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('GeoImage'), centerTitle: true),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Photo preview
              Container(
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
                            Icon(Icons.photo_camera_outlined,
                                size: 56, color: cs.outline),
                            const SizedBox(height: 8),
                            const Text('No photo yet'),
                          ],
                        )
                      : Image.file(
                          File(_imagePath!),
                          key: ValueKey(_imagePath),
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              const SizedBox(height: 16),

              // Coordinates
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
              if (_imagePath != null && _lat == null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'No GPS tag (location unavailable or denied)',
                    style: TextStyle(color: cs.error),
                  ),
                ),
              const SizedBox(height: 24),

              // Buttons
              FilledButton.icon(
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
                onPressed: (_imagePath == null || _busy) ? null : _clear,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Clear saved data'),
              ),
            ],
          ),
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
                Text(label, style: Theme.of(context).textTheme.labelSmall),
                Text(value, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }
}