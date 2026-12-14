"""Turns the Firebase project's google-services.json (the MIJWIZ_GOOGLE_SERVICES
secret, in env GS; raw JSON or base64) into firebase_defines.json for
`flutter build --dart-define-from-file`. Without the secret it writes {} and
the app is built without accounts. Prints which parts were found, never the values."""
import base64
import json
import os

PACKAGE = "com.khaledzaid.mijwiz"
raw = (os.environ.get("GS") or "").strip()
out = {}
if raw:
    if not raw.startswith("{"):
        raw = base64.b64decode(raw).decode("utf-8")
    j = json.loads(raw)
    info = j["project_info"]
    client = next(c for c in j["client"]
                  if c["client_info"]["android_client_info"]["package_name"] == PACKAGE)
    web = ""
    oauth = list(client.get("oauth_client", []))
    other = (client.get("services", {}).get("appinvite_service", {}) or {}).get("other_platform_oauth_client", [])
    for o in oauth + list(other):
        if o.get("client_type") == 3:
            web = o["client_id"]
            break
    android_ok = any(o.get("client_type") == 1 for o in oauth)
    out = {
        "FB_API_KEY": client["api_key"][0]["current_key"],
        "FB_APP_ID": client["client_info"]["mobilesdk_app_id"],
        "FB_PROJECT_ID": info["project_id"],
        "FB_SENDER_ID": info["project_number"],
        "FB_BUCKET": info.get("storage_bucket", ""),
        "FB_WEB_CLIENT_ID": web,
    }
    print("Firebase project:", info["project_id"])
    print("Android sign-in client (SHA-1 registered):", "yes" if android_ok else "NO")
    print("Web client for Google sign-in:", "yes" if web else "NO")
    if not web or not android_ok:
        print("::warning::google-services.json has no Google sign-in clients; download it again after enabling Google sign-in.")
else:
    print("::warning::MIJWIZ_GOOGLE_SERVICES is not set; building without accounts.")
json.dump(out, open("firebase_defines.json", "w"))
