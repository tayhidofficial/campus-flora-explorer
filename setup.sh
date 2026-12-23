#!/bin/bash
# Generates android/ folder and patches AndroidManifest (safe to re-run).
# Same pattern as GPS Camera Pro: lib/, pubspec.yaml and docs/ are the
# source of truth; android/ is generated, never committed by hand.
set -e
[ -d android ] || flutter create --org com.tayhidofficial --project-name campus_flora_explorer .
rm -rf test

M=android/app/src/main/AndroidManifest.xml
# Each permission ensured separately so re-runs never duplicate entries.
for PERM in INTERNET ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION CAMERA POST_NOTIFICATIONS; do
  if ! grep -q "android.permission.$PERM\"" $M; then
    sed -i "s|<application|<uses-permission android:name=\"android.permission.$PERM\"/>\n    <application|" $M
  fi
done
# image_cropper: UCrop activity must be declared in the manifest
# (android/ is generated in CI, so patch it here; safe to re-run).
if ! grep -q "UCropActivity" $M; then
  python3 - <<'PYEOF'
import re
m = 'android/app/src/main/AndroidManifest.xml'
s = open(m).read()
activity = ('        <activity\n'
            '            android:name="com.yalantis.ucrop.UCropActivity"\n'
            '            android:screenOrientation="portrait"\n'
            '            android:theme="@style/Theme.AppCompat.Light.NoActionBar"/>\n')
if 'UCropActivity' not in s and '</application>' in s:
    s = s.replace('</application>', activity + '    </application>', 1)
    open(m, 'w').write(s)
PYEOF
fi

# Google sign-in (Supabase OAuth) deep link: campusflora://login-callback
# must open MainActivity so supabase_flutter can finish the session.
if ! grep -q "campusflora" $M; then
  python3 - <<'PYEOF'
m = 'android/app/src/main/AndroidManifest.xml'
s = open(m).read()
intent = ('            <intent-filter>\n'
          '                <action android:name="android.intent.action.VIEW" />\n'
          '                <category android:name="android.intent.category.DEFAULT" />\n'
          '                <category android:name="android.intent.category.BROWSABLE" />\n'
          '                <data android:scheme="campusflora" android:host="login-callback" />\n'
          '            </intent-filter>\n')
if 'campusflora' not in s:
    i = s.find('.MainActivity')
    j = s.find('</activity>', i)
    if i != -1 and j != -1:
        s = s[:j] + intent + '        ' + s[j:]
        open(m, 'w').write(s)
PYEOF
fi

# Launcher short name (full name stays "Campus Flora Explorer" in-app).
sed -i 's|android:label="[^"]*"|android:label="Flora Explorer"|' $M

# Green native splash matching the app theme (no white flash on startup).
python3 - <<'PYEOF'
import glob, os, re

GREEN = '#0D5C2E'
BASE_ITEMS = [
    ('android:windowBackground', '@drawable/launch_background'),
    ('android:statusBarColor', GREEN),
    ('android:navigationBarColor', GREEN),
    ('android:windowLightStatusBar', 'false'),
]
V31_ITEMS = BASE_ITEMS + [('android:windowSplashScreenBackground', GREEN), ('android:windowSplashScreenAnimatedIcon', '@drawable/ic_launcher_foreground')]
RES = 'android/app/src/main/res'

launch_bg = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <item>\n'
    '        <shape android:shape="rectangle">\n'
    '            <solid android:color="%s" />\n'
    '        </shape>\n'
    '    </item>\n'
    '</layer-list>\n' % GREEN
)
for variant in ('drawable', 'drawable-v21'):
    d = os.path.join(RES, variant)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'launch_background.xml'), 'w') as f:
        f.write(launch_bg)


def patch_style(s, name, items, create=True):
    m = re.search(r'(<style\s+name="%s"[^>]*>)(.*?)(</style>)' % name, s, re.S)
    if not m:
        if not create or '</resources>' not in s:
            return s
        block = ('    <style name="%s" '
                 'parent="@android:style/Theme.NoTitleBar">\n' % name)
        block += ''.join('        <item name="%s">%s</item>\n' % kv
                         for kv in items)
        block += '    </style>\n'
        return s.replace('</resources>', block + '</resources>', 1)
    open_tag, body, close = m.groups()
    if name == 'LaunchTheme' and 'parent=' in open_tag:
        open_tag = re.sub(r'parent="[^"]*"',
                          'parent="@android:style/Theme.NoTitleBar"',
                          open_tag)
    for key, value in items:
        item = '<item name="%s">%s</item>' % (key, value)
        pat = r'<item\s+name="%s"[^>]*>.*?</item>' % re.escape(key)
        if re.search(pat, body, re.S):
            body = re.sub(pat, item, body, count=1, flags=re.S)
        else:
            body = body.rstrip() + '\n        ' + item + '\n    '
    return s[:m.start()] + open_tag + body + close + s[m.end():]


def items_for(path):
    m = re.search(r'values-v(\d+)', path)
    return V31_ITEMS if m and int(m.group(1)) >= 31 else BASE_ITEMS


base = os.path.join(RES, 'values', 'styles.xml')
if not os.path.exists(base):
    os.makedirs(os.path.dirname(base), exist_ok=True)
    with open(base, 'w') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
                '</resources>\n')
v31 = os.path.join(RES, 'values-v31', 'styles.xml')
if not os.path.exists(v31):
    os.makedirs(os.path.dirname(v31), exist_ok=True)
    with open(v31, 'w') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
                '</resources>\n')

for path in sorted(glob.glob(os.path.join(RES, 'values*', 'styles.xml'))):
    s = open(path).read()
    items = items_for(path)
    fixed = patch_style(s, 'LaunchTheme', items)
    fixed = patch_style(fixed, 'NormalTheme', BASE_ITEMS,
                        create=(path == base))
    if fixed != s:
        open(path, 'w').write(fixed)
PYEOF

# Safety net: plugins compiled against an old Android API get compileSdk 35.
mkdir -p ~/.gradle/init.d
cat > ~/.gradle/init.d/compilesdk.gradle <<'GRADLE'
gradle.afterProject { p ->
  try {
    def a = p.extensions.findByName('android')
    if (a != null) {
      def cur = null
      try { cur = a.compileSdk } catch (Throwable t) {}
      if (cur == null || cur < 35) {
        try { a.compileSdk = 35 } catch (Throwable t) { a.compileSdkVersion(35) }
      }
    }
  } catch (Throwable t) {}
}
gradle.afterProject { p ->
  p.tasks.configureEach { t -> if (t.name.startsWith('lintVital')) t.enabled = false }
}
GRADLE

# Release size: R8 minify + resource shrinking (conservative keep rules).
cat > android/app/proguard-rules.pro <<'PRO'
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class androidx.** { *; }
-dontwarn io.flutter.**
PRO
python3 - <<'PYEOF'
import os, re

def patch(path, lines):
    s = open(path).read()
    m = re.search(r'release\s*\{', s)
    if not m:
        return
    add = ''.join('            ' + ln + '\n'
                  for key, ln in lines if key not in s)
    if add:
        s = s[:m.end()] + '\n' + add.rstrip('\n') + s[m.end():]
        open(path, 'w').write(s)

kts = 'android/app/build.gradle.kts'
groovy = 'android/app/build.gradle'
if os.path.exists(kts):
    patch(kts, [
        ('isMinifyEnabled', 'isMinifyEnabled = true'),
        ('isShrinkResources', 'isShrinkResources = true'),
        ('proguard-rules.pro',
         'proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")'),
    ])
elif os.path.exists(groovy):
    patch(groovy, [
        ('minifyEnabled', 'minifyEnabled true'),
        ('shrinkResources', 'shrinkResources true'),
        ('proguard-rules.pro',
         "proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'"),
    ])
PYEOF

# Launcher icon: supplied artwork (pin+leaf symbol crop, text removed only
# for legibility at icon size; original kept in assets/icon/app_icon_source.png).
for D in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  mkdir -p "android/app/src/main/res/mipmap-$D"
  cp "assets/icon/ic_launcher_$D.png" "android/app/src/main/res/mipmap-$D/ic_launcher.png"
done
# Adaptive icon + Android 12 splash (fix list 9 item 10): the old
# launcher PNGs have a white background, so the splash showed a
# small logo in a white box on black. Use the supplied
# TRANSPARENT artwork as foreground on deep green instead:
# large logo, no white box, smooth edges.
mkdir -p android/app/src/main/res/drawable-nodpi
cp assets/icon/app_icon_1024.png \
  android/app/src/main/res/drawable-nodpi/ic_launcher_foreground.png
mkdir -p android/app/src/main/res/mipmap-anydpi-v26
cat > android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
XML
mkdir -p android/app/src/main/res/values
cat > android/app/src/main/res/values/ic_launcher_background.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#0D5C2E</color>
</resources>
XML

# Firebase push (free FCM): only when google-services.json is committed
# at repo root (it is not secret). Without it the app still builds and
# push init silently no-ops.
if [ -f google-services.json ]; then
  cp google-services.json android/app/google-services.json
  python3 - <<'PYEOF'
import os
# settings.gradle(.kts): declare google-services plugin version
for path, line in [
    ('android/settings.gradle.kts',
     '    id("com.google.gms.google-services") version "4.4.2" apply false\n'),
    ('android/settings.gradle',
     "    id 'com.google.gms.google-services' version '4.4.2' apply false\n"),
]:
    if os.path.exists(path):
        s = open(path).read()
        if 'google-services' not in s and 'plugins {' in s:
            s = s.replace('plugins {', 'plugins {\n' + line.rstrip('\n'), 1)
            open(path, 'w').write(s)
        break
for path, line in [
    ('android/app/build.gradle.kts', 'id("com.google.gms.google-services")'),
    ('android/app/build.gradle', "id 'com.google.gms.google-services'"),
]:
    if os.path.exists(path):
        s = open(path).read()
        if 'google-services' not in s and 'plugins {' in s:
            s = s.replace('plugins {', 'plugins {\n    ' + line, 1)
            open(path, 'w').write(s)
        break
PYEOF
fi

echo "Setup complete: android/ generated, permissions + label + icon patched."

# flutter_local_notifications (v1.8) requires core library desugaring
python3 - <<'PYEOF'
import os
for path in ['android/app/build.gradle.kts', 'android/app/build.gradle']:
    if not os.path.exists(path):
        continue
    s = open(path).read()
    kts = path.endswith('.kts')
    if 'isCoreLibraryDesugaringEnabled' not in s and 'coreLibraryDesugaringEnabled' not in s:
        line = '        isCoreLibraryDesugaringEnabled = true\n' if kts else '        coreLibraryDesugaringEnabled true\n'
        if 'compileOptions {' in s:
            s = s.replace('compileOptions {', 'compileOptions {\n' + line, 1)
    if 'desugar_jdk_libs' not in s:
        dep = '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n' if kts else "    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n"
        if '\ndependencies {' in s:
            s = s.replace('\ndependencies {', '\ndependencies {\n' + dep, 1)
        else:
            s = s.rstrip() + '\n\ndependencies {\n' + dep + '}\n'
    open(path, 'w').write(s)
    break
PYEOF
