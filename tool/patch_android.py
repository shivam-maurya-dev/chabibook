"""Patch the flutter-create-generated android/ folder for ChabiBook.

CI generates android/ with `flutter create . --project-name chabibook
--org com.shivammaurya`; this script then:
  * copies native Kotlin + res from android-native/ (incl. MainActivity
    replacement: FlutterFragmentActivity + FLAG_SECURE),
  * strips INTERNET / ACCESS_NETWORK_STATE from the merged manifest
    (tools:node="remove" — ChabiBook is fully offline),
  * allowBackup=false + dataExtractionRules + fullBackupContent
    (cloud backup and device transfer exclude everything),
  * declares the AutofillService + AutofillUnlockActivity,
  * adds USE_BIOMETRIC permission,
  * release signing from android/key.properties (PKCS12; build FAILS if
    missing, never a debug-signed fallback),
  * R8 minify/shrink OFF,
  * androidx.biometric + fragment dependencies for the native code.
compileSdk is left exactly as flutter create generated it.
Idempotent: safe to run repeatedly.
"""
import pathlib
import re
import shutil
import sys

root = pathlib.Path(__file__).resolve().parent.parent
main_dir = root / "android/app/src/main"
manifest = main_dir / "AndroidManifest.xml"
native_dir = root / "android-native"

if not manifest.exists():
    print("ERROR: android/app/src/main/AndroidManifest.xml not found. "
          "Run `flutter create . --project-name chabibook "
          "--org com.shivammaurya` first.")
    sys.exit(1)
if not native_dir.is_dir():
    print("ERROR: android-native/ folder missing.")
    sys.exit(1)

# ---------------------------------------------------------------- copy native
for src_sub, dst_sub in (("kotlin", "kotlin"), ("res", "res")):
    src = native_dir / src_sub
    if not src.is_dir():
        continue
    for path in src.rglob("*"):
        if path.is_file():
            dst = main_dir / dst_sub / path.relative_to(src)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, dst)
print("native kotlin/res copied from android-native/")

# ---------------------------------------------------------------- manifest
s = manifest.read_text()

# xmlns:tools (needed for tools:node="remove")
if "xmlns:tools" not in s:
    s = re.sub(
        r"(<manifest\b[^>]*?)(>)",
        r'\1 xmlns:tools="http://schemas.android.com/tools"\2',
        s, count=1, flags=re.S,
    )

# Offline guarantee: remove INTERNET + ACCESS_NETWORK_STATE from the
# merged manifest even if a plugin tries to add them.
for perm in ("INTERNET", "ACCESS_NETWORK_STATE"):
    remove_line = (
        f'    <uses-permission android:name="android.permission.{perm}" '
        f'tools:node="remove" />\n'
    )
    if f'android.permission.{perm}" tools:node="remove"' in s:
        continue
    # Replace a plain declaration of the same permission if present.
    plain = re.compile(
        r'[ \t]*<uses-permission android:name="android\.permission\.'
        + perm + r'"\s*/>\n?'
    )
    if plain.search(s):
        s = plain.sub(remove_line, s, count=1)
    else:
        s = re.sub(r"(<manifest[\s\S]*?>\n)",
                   lambda m: m.group(1) + remove_line, s, count=1)

# Biometric permission
if "USE_BIOMETRIC" not in s:
    s = re.sub(
        r"(<manifest[\s\S]*?>\n)",
        lambda m: m.group(1)
        + '    <uses-permission android:name="android.permission.USE_BIOMETRIC" />\n',
        s, count=1,
    )

# <application> attrs: no backup, no cloud/D2D extraction.
app_match = re.search(r"<application\b[^>]*>", s, flags=re.S)
if not app_match:
    print("ERROR: no <application> tag in manifest")
    sys.exit(1)
app_tag = app_match.group(0)
for attr, value in (
    ("android:allowBackup", "false"),
    ("android:dataExtractionRules", "@xml/data_extraction_rules"),
    ("android:fullBackupContent", "@xml/backup_rules"),
):
    if attr in app_tag:
        app_tag = re.sub(attr + r'="[^"]*"', f'{attr}="{value}"', app_tag)
    else:
        app_tag = app_tag[:-1].rstrip() + f'\n        {attr}="{value}">'
s = s[:app_match.start()] + app_tag + s[app_match.end():]

# Autofill service + unlock activity declarations.
decls = ""
if "ChabiAutofillService" not in s:
    decls += """        <service
            android:name=".ChabiAutofillService"
            android:exported="true"
            android:label="ChabiBook"
            android:permission="android.permission.BIND_AUTOFILL_SERVICE"
            tools:targetApi="26">
            <intent-filter>
                <action android:name="android.service.autofill.AutofillService" />
            </intent-filter>
            <meta-data
                android:name="android.autofill.service"
                android:resource="@xml/autofill_service" />
        </service>
"""
if "AutofillUnlockActivity" not in s:
    decls += """        <activity
            android:name=".AutofillUnlockActivity"
            android:exported="false"
            android:excludeFromRecents="true"
            android:theme="@android:style/Theme.Material.Light.NoActionBar" />
"""
if decls:
    if "    </application>" in s:
        s = s.replace("    </application>", decls + "    </application>", 1)
    else:
        s = s.replace("</application>", decls + "</application>", 1)

manifest.write_text(s)
print("manifest patched (no INTERNET, no backup, autofill declared)")

# ---------------------------------------------------------------- gradle
SIGN_MARKER = "CHABI_RELEASE_SIGNING"
DEPS = (
    ("androidx.biometric:biometric:1.1.0", "biometric"),
    ("androidx.fragment:fragment:1.6.2", "fragment"),
)

for name in ("build.gradle.kts", "build.gradle"):
    gradle = root / "android/app" / name
    if not gradle.exists():
        continue
    g = gradle.read_text()
    kts = name.endswith(".kts")

    # ---- release signing (KharchaBook pattern) ----
    if SIGN_MARKER not in g:
        if kts:
            # Imports at the very top + unqualified names: fully-qualified
            # java.* does not resolve in Gradle Kotlin DSL (the `java`
            # project extension accessor shadows the java package).
            if "import java.util.Properties" not in g:
                g = ("import java.io.FileInputStream\n"
                     "import java.util.Properties\n\n") + g
            header = """
// CHABI_RELEASE_SIGNING
val keystorePropertiesFile = rootProject.file("key.properties")
if (!keystorePropertiesFile.exists()) {
    throw GradleException(
        "android/key.properties missing - release signing secrets " +
        "required. Refusing to build a debug-signed APK.")
}
val keystoreProperties = Properties()
keystoreProperties.load(FileInputStream(keystorePropertiesFile))

"""
            g = g.replace("\nandroid {", "\n" + header + "android {", 1)
            signing_configs = """
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
            storeType = "PKCS12"
        }
    }
"""
            g = g.replace("\n    buildTypes {",
                          signing_configs + "    buildTypes {", 1)
            g = g.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")')
        else:
            header = """
// CHABI_RELEASE_SIGNING
def keystorePropertiesFile = rootProject.file("key.properties")
if (!keystorePropertiesFile.exists()) {
    throw new org.gradle.api.GradleException(
        "android/key.properties missing - release signing secrets " +
        "required. Refusing to build a debug-signed APK.")
}
def keystoreProperties = new Properties()
keystoreProperties.load(new FileInputStream(keystorePropertiesFile))

"""
            g = g.replace("\nandroid {", "\n" + header + "android {", 1)
            signing_configs = """
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
            storeType 'PKCS12'
        }
    }
"""
            g = g.replace("\n    buildTypes {",
                          signing_configs + "    buildTypes {", 1)
            g = g.replace("signingConfig signingConfigs.debug",
                          "signingConfig signingConfigs.release")
        print(f"release signing patched in {name} "
              "(key.properties required, no debug fallback)")
    else:
        print(f"release signing already patched in {name}")

    # ---- R8 minify OFF ----
    if "isMinifyEnabled" not in g and "minifyEnabled" not in g:
        if kts:
            g = re.sub(
                r'(getByName\("release"\) \{|release \{)',
                r"\1\n            isMinifyEnabled = false"
                r"\n            isShrinkResources = false",
                g, count=1,
            )
        else:
            g = g.replace(
                "release {",
                "release {\n            minifyEnabled false"
                "\n            shrinkResources false",
                1,
            )
        print(f"R8 minify OFF in {name}")

    # ---- native dependencies ----
    missing = [coord for coord, marker in DEPS if marker not in g]
    if missing:
        if kts:
            lines = "".join(
                f'    implementation("{coord}")\n' for coord in missing)
            if "dependencies {" in g:
                g = g.replace("dependencies {", "dependencies {\n" + lines, 1)
            else:
                g += "\ndependencies {\n" + lines + "}\n"
        else:
            lines = "".join(
                f"    implementation '{coord}'\n" for coord in missing)
            if "dependencies {" in g:
                g = g.replace("dependencies {", "dependencies {\n" + lines, 1)
            else:
                g += "\ndependencies {\n" + lines + "}\n"
        print(f"native dependencies added to {name}: {', '.join(missing)}")

    # ---- minSdk 26 ----
    # Autofill needs API 26+ and androidx.biometric needs 23+; pinning
    # 26 keeps the manifest merger happy whatever flutter's default is.
    # (compileSdk is deliberately left as generated.)
    g2 = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 26", g)
    g2 = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion",
                "minSdkVersion 26", g2)
    if g2 != g:
        g = g2
        print(f"minSdk pinned to 26 in {name}")

    gradle.write_text(g)
    break
else:
    print("ERROR: no android/app/build.gradle(.kts) found")
    sys.exit(1)

print("android patch done")
