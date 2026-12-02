# Build Your Android `.apk` (2 Ways)

This Flutter app is pre-configured for your live Mumbai Google Cloud Run console:
`https://vaccine-console-1093678942930.asia-south1.run.app`

---

## Option A — Build `.apk` Locally (if Flutter is installed on your PC)
Unzip `vaccine_monitor_flutter.zip`, open a terminal inside `vaccine_monitor_flutter`, and run:

```bash
flutter create --platforms=android --org=com.coldchain --project-name=vaccine_coldchain_monitor .
```

Open `android/app/src/main/AndroidManifest.xml` and verify this line is right above `<application>`:
```xml
<uses-permission android:name="android.permission.INTERNET" />
```

Then compile the release `.apk`:
```bash
flutter pub get
flutter build apk --release
```

Your installable APK will be at:
`build/app/outputs/flutter-apk/app-release.apk`
Copy it to your Android phone and tap to install.

---

## Option B — Build `.apk` in the Cloud for Free (No Android Studio Needed)
1. Create a new repository on GitHub and upload the contents of `vaccine_monitor_flutter` (including the `.github/workflows/build_apk.yml` file).
2. Open the **Actions** tab on GitHub → click **Build Android APK** → wait ~3 minutes.
3. Download **`vaccine-coldchain-monitor-apk`** at the bottom of the run, unzip `app-release.apk`, and install it directly on your Android phone.
