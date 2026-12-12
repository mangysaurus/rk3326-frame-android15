#!/usr/bin/env python3
"""Check that a downloaded WebView APK is signed with the certificate this Android build requires.

Third-party mirrors (APKPure etc.) have shipped modified APKs before. Android only accepts a WebView
provider whose signature matches the list in the framework-res resource overlay, so compare against
exactly that list before installing.

usage:
  adb pull "$(adb shell 'find /system/product/overlay -name "framework-res__*rro_product.apk"' | head -1 | tr -d '\r')" rro.apk
  verify-webview-signature.py rro.apk com.google.android.webview@VERSION@armeabi-v7a.apk
needs: androguard  (pip install androguard)
"""
import sys, zipfile, re, base64, hashlib
try:
    from loguru import logger; logger.remove()
except ImportError:
    pass
from androguard.core.axml import AXMLPrinter
from androguard.core.apk import APK

rro, apk_path = sys.argv[1], sys.argv[2]
req = {}
z = zipfile.ZipFile(rro)
for n in z.namelist():
    if n.startswith("res/xml") and n.endswith(".xml"):
        x = AXMLPrinter(z.read(n)).get_xml().decode(errors="ignore")
        for m in re.finditer(r'<webviewprovider[^>]*packageName="([^"]+)"[^>]*>(.*?)</webviewprovider>', x, re.S):
            req[m.group(1)] = [hashlib.sha256(base64.b64decode(s.strip())).hexdigest()
                               for s in re.findall(r"<signature>([^<]+)</signature>", m.group(2))]

a = APK(apk_path)
pkg = a.get_package()
print("APK:", pkg, a.get_androidversion_name(), "minSdk", a.get_min_sdk_version())
print("system requires for %s: %s" % (pkg, [s[:16] for s in req.get(pkg, [])] or "NOT A KNOWN PROVIDER"))
certs = [(hashlib.sha256(c.dump()).hexdigest(), c.subject.human_friendly) for c in a.get_certificates()]
for h, subj in certs:
    print("APK cert:", h, "|", subj)
ok = any(h in req.get(pkg, []) for h, _ in certs)
print("MATCH - safe to install" if ok else "NO MATCH - do not install")
sys.exit(0 if ok else 1)
