# Financial Planner

A household financial planner for Android tablets and Windows, built with
Flutter. Data stays on the device: no accounts, no bank connections, no cloud.

- [What is implemented, test results and limitations](docs/REPORT.md)
- [Financial Advisor: scope and limitations](docs/ADVISER_REPORT.md)
- [Financial accuracy report](docs/FINANCIAL_ACCURACY.md)
- [Tax sources and assumptions](docs/TAX_SOURCES.md)

## Get a build

Open the latest **Flutter CI** run under *Actions* and download:

- `financial-planner-android-apk`: copy the APK to the tablet and open it.
- `financial-planner-windows`: unzip and run `budget_plan.exe`. Keep the folder together.

The Windows build is not code-signed, so SmartScreen may warn the first time.

## Android signing

So that later versions can update the installed app, add two repository secrets
(*Settings → Secrets and variables → Actions*):

- `ANDROID_KEYSTORE_BASE64`: a PKCS12 keystore with the key alias `planner`, base64 encoded
- `ANDROID_KEYSTORE_PASSWORD`: its password (store and key)

Without them each build is signed with a temporary key. Never commit the keystore.

## Develop

The `android/` and `windows/` folders are generated, not committed:

```sh
flutter create --platforms=android --org ca.fadyf --project-name budget_plan .
python3 tool/prepare_platforms.py android   # or: windows
flutter pub get
flutter analyze
flutter test
flutter test integration_test -d <device>    # erases the app's data on that device
```

| Folder | Contents |
|---|---|
| `lib/engine` | Tax, schedules, projections, household figures, insights |
| `lib/data` | SQLite schema, migrations, audit log, backup |
| `lib/screens`, `lib/ui` | Interface, themes, charts, forms |
| `lib/services` | File dialogs, CSV and PDF export |
