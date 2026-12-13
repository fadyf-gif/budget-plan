"""Applies the app's identity to the runner folders that `flutter create`
generates in CI. Usage: python tool/prepare_platforms.py android|windows"""
import base64, os, re, shutil, sys

def replace(path, old, new):
    text = open(path, encoding='utf-8').read()
    if old not in text:
        sys.exit(f'{path}: expected text not found: {old!r}')
    open(path, 'w', encoding='utf-8').write(text.replace(old, new))

def android():
    replace('android/app/src/main/AndroidManifest.xml',
            'android:label="budget_plan"', 'android:label="Financial Planner"')
    shutil.copytree('platform/android/res', 'android/app/src/main/res',
                    dirs_exist_ok=True)
    keystore = os.environ.get('ANDROID_KEYSTORE_BASE64', '').strip()
    if not keystore:
        print('::warning::No signing key secret. This APK is signed with a '
              'temporary key, so a later build cannot update it in place.')
        return
    if not os.environ.get('ANDROID_KEYSTORE_PASSWORD'):
        sys.exit('ANDROID_KEYSTORE_PASSWORD is not set.')
    open('android/app/release.jks', 'wb').write(base64.b64decode(keystore))
    gradle = 'android/app/build.gradle.kts'
    replace(gradle, '    buildTypes {', '''    signingConfigs {
        create("release") {
            storeFile = file("release.jks")
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = "planner"
            keyPassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        }
    }

    buildTypes {''')
    replace(gradle, 'signingConfigs.getByName("debug")',
            'signingConfigs.getByName("release")')

def windows():
    path = 'windows/runner/main.cpp'
    replace(path, 'L"budget_plan"', 'L"Financial Planner"')
    shutil.copy('platform/windows/app_icon.ico',
                'windows/runner/resources/app_icon.ico')

{'android': android, 'windows': windows}[sys.argv[1]]()
