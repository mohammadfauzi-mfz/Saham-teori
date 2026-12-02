"""Patch proyek android hasil `flutter create` : signing release (keystore tetap),
desugaring (flutter_local_notifications) dan izin manifest. Gagal keras bila pola tidak ketemu."""
import re, sys, pathlib

root = pathlib.Path('android')
kts = root / 'app' / 'build.gradle.kts'
grv = root / 'app' / 'build.gradle'
manifest = root / 'app' / 'src' / 'main' / 'AndroidManifest.xml'

def die(m):
    print('PATCH GAGAL:', m); sys.exit(1)

if kts.exists():
    s = kts.read_text()
    s = re.sub(r'(compileOptions\s*\{)', r'\1\n        isCoreLibraryDesugaringEnabled = true', s, count=1)
    sign = '''    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("KS_FILE"))
            storePassword = System.getenv("KS_PASS")
            keyAlias = System.getenv("KS_ALIAS")
            keyPassword = System.getenv("KS_KEYPASS")
        }
    }

'''
    if 'buildTypes {' not in s: die('buildTypes tidak ditemukan (kts)')
    s = s.replace('buildTypes {', '    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n\n' + sign + '    buildTypes {', 1)
    s, n = re.subn(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', 'signingConfig = signingConfigs.getByName("release")', s)
    if n != 1: die('signingConfig debug tidak ditemukan (kts)')
    s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    if 'isCoreLibraryDesugaringEnabled' not in s: die('compileOptions tidak ditemukan (kts)')
    s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', s)
    kts.write_text(s)
elif grv.exists():
    s = grv.read_text()
    s = re.sub(r'(compileOptions\s*\{)', r'\1\n        coreLibraryDesugaringEnabled true', s, count=1)
    sign = '''    signingConfigs {
        release {
            storeFile file(System.getenv("KS_FILE"))
            storePassword System.getenv("KS_PASS")
            keyAlias System.getenv("KS_ALIAS")
            keyPassword System.getenv("KS_KEYPASS")
        }
    }

'''
    if 'buildTypes {' not in s: die('buildTypes tidak ditemukan (groovy)')
    s = s.replace('buildTypes {', '    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n\n' + sign + '    buildTypes {', 1)
    s, n = re.subn(r'signingConfig\s+signingConfigs\.debug', 'signingConfig signingConfigs.release', s)
    if n != 1: die('signingConfig debug tidak ditemukan (groovy)')
    s += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
    if 'coreLibraryDesugaringEnabled' not in s: die('compileOptions tidak ditemukan (groovy)')
    s = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', s)
    grv.write_text(s)
else:
    die('build.gradle(.kts) tidak ada')

m = manifest.read_text()
perms = ''.join('    <uses-permission android:name="android.permission.%s"/>\n' % p for p in
                ['INTERNET', 'POST_NOTIFICATIONS', 'REQUEST_INSTALL_PACKAGES', 'RECEIVE_BOOT_COMPLETED', 'WAKE_LOCK',
                 'SYSTEM_ALERT_WINDOW', 'FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_SPECIAL_USE', 'QUERY_ALL_PACKAGES'])
m = m.replace('<application', perms + '    <application', 1)
if 'xmlns:tools' not in m:
    m = m.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
m = re.sub(r'android:label="[^"]*"', 'android:label="Saham Teori"', m, count=1)
svc = '''        <service android:name="flutter.overlay.window.flutter_overlay_window.OverlayService"
            android:exported="false"
            android:foregroundServiceType="specialUse">
            <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Indikator teknikal forex melayang di atas aplikasi lain"/>
        </service>
'''
svc += '''        <service android:name="id.flutter.flutter_background_service.BackgroundService"
            android:exported="false"
            android:foregroundServiceType="specialUse"
            tools:replace="android:exported,android:foregroundServiceType">
            <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Pemantau zona beli/jual forex berkala"/>
        </service>
'''
if '</application>' not in m: die('</application> tidak ditemukan')
m = m.replace('</application>', svc + '    </application>', 1)
manifest.write_text(m)
print('patch android OK')

# --- Widget layar utama 4x1 (SahamWidget) ---
import shutil
wsrc = pathlib.Path('tools') / 'widget'
res = root / 'app' / 'src' / 'main' / 'res'
for d in ('layout', 'drawable', 'xml'):
    (res / d).mkdir(parents=True, exist_ok=True)
shutil.copy(wsrc / 'saham_widget.xml', res / 'layout' / 'saham_widget.xml')
shutil.copy(wsrc / 'saham_widget_bg.xml', res / 'drawable' / 'saham_widget_bg.xml')
shutil.copy(wsrc / 'saham_widget_pill.xml', res / 'drawable' / 'saham_widget_pill.xml')
shutil.copy(wsrc / 'saham_widget_info.xml', res / 'xml' / 'saham_widget_info.xml')
kt = root / 'app' / 'src' / 'main' / 'kotlin' / 'mfz' / 'sahamteori' / 'widget'
kt.mkdir(parents=True, exist_ok=True)
shutil.copy(wsrc / 'SahamWidget.kt', kt / 'SahamWidget.kt')
m = manifest.read_text()
rcv = '''        <receiver android:name="mfz.sahamteori.widget.SahamWidget" android:exported="true">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/saham_widget_info"/>
        </receiver>
'''
m = m.replace('</application>', rcv + '    </application>', 1)
manifest.write_text(m)
print('patch widget OK')
