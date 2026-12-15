# GeoImage

GeoImage is a Flutter app for taking photos and saving them with capture time and optional GPS coordinates. Photos are kept on the device and can also be uploaded to the signed-in user's Firebase account.

## Features

- Sign in or create an account with Firebase Authentication.
- Capture a photo and optionally attach the device's location.
- View saved photo details and browse personal cloud uploads.
- Edit upload captions or delete cloud photos.
- Use the responsive interface on mobile and wider screens.

## Requirements

- Flutter SDK compatible with the project's Dart SDK constraint (`^3.14.0`).
- A configured Firebase project with Email/Password Authentication, Cloud Firestore, and Cloud Storage enabled.

## Run locally

```sh
flutter pub get
flutter run
```

Firebase platform options are generated in `lib/firebase_options.dart`. The current configuration supports Android and Web; configure additional platforms with the FlutterFire CLI before running on them.
